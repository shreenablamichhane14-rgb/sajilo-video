import AVFoundation
import UIKit
import XCTest
@testable import Sajilo

// The second engine pass: green screen and fun sounds, through the real builder and compositor.
// The green sample is 640x360, 3 s: flat bright green with a solid red square in its exact centre.
// The other samples (two videos, one photo) have no green along their left edge, and the two videos
// carry a solid red band along the top and a solid blue band along the bottom of their upright picture.

// MARK: - Helpers outside the test class

/// A picture scaled into a small RGBA bitmap. Row 0 is the TOP of the picture.
private struct ExtrasPixelGrid {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init?(image: CGImage, width: Int = 96, height: Int = 96) {
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let drawn = data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.width = width
        self.height = height
        self.bytes = data
    }

    /// The average colour of a rectangle given as fractions of the picture (0,0 = top left).
    func average(x0: Double, x1: Double, y0: Double, y1: Double) -> (r: Double, g: Double, b: Double) {
        let firstColumn = min(max(Int((x0 * Double(width)).rounded(.up)), 0), width - 1)
        let lastColumn = min(max(Int((x1 * Double(width)).rounded(.down)) - 1, firstColumn), width - 1)
        let firstRow = min(max(Int((y0 * Double(height)).rounded(.up)), 0), height - 1)
        let lastRow = min(max(Int((y1 * Double(height)).rounded(.down)) - 1, firstRow), height - 1)
        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var count = 0.0
        for row in firstRow...lastRow {
            for column in firstColumn...lastColumn {
                let offset = (row * width + column) * 4
                red += Double(bytes[offset])
                green += Double(bytes[offset + 1])
                blue += Double(bytes[offset + 2])
                count += 1
            }
        }
        return (red / count, green / count, blue / count)
    }
}

/// The top left corner area of a frame: green in the untouched green sample, far from its red square.
private func extrasCorner(_ grid: ExtrasPixelGrid) -> (r: Double, g: Double, b: Double) {
    return grid.average(x0: 0.02, x1: 0.12, y0: 0.03, y1: 0.15)
}

/// The middle of a frame: inside the red square of the green sample when that fills a wide canvas.
private func extrasCentre(_ grid: ExtrasPixelGrid) -> (r: Double, g: Double, b: Double) {
    return grid.average(x0: 0.45, x1: 0.55, y0: 0.42, y1: 0.58)
}

private func extrasIsGreen(_ color: (r: Double, g: Double, b: Double)) -> Bool {
    return color.g > 100 && color.g > color.r + 40 && color.g > color.b + 40
}

private func extrasIsBlue(_ color: (r: Double, g: Double, b: Double)) -> Bool {
    return color.b > 120 && color.b > color.r + 50 && color.b > color.g + 50
}

private func extrasIsRed(_ color: (r: Double, g: Double, b: Double)) -> Bool {
    return color.r > 120 && color.r > color.g + 60 && color.r > color.b + 60
}

/// The largest difference between two colours in any one channel, 0 to 255.
private func extrasDistance(_ first: (r: Double, g: Double, b: Double),
                            _ second: (r: Double, g: Double, b: Double)) -> Double {
    return max(abs(first.r - second.r), max(abs(first.g - second.g), abs(first.b - second.b)))
}

private func extrasText(_ color: (r: Double, g: Double, b: Double)) -> String {
    return "rgb \(Int(color.r)) \(Int(color.g)) \(Int(color.b))"
}

/// Collects what the validation of a video composition complains about, so a failure explains itself.
private final class ExtrasValidationLog: NSObject, AVVideoCompositionValidationHandling {
    var problems: [String] = []

    func videoComposition(_ videoComposition: AVVideoComposition,
                          shouldContinueValidatingAfterFindingInvalidValueForKey key: String) -> Bool {
        problems.append("invalid value for key \(key)")
        return true
    }

    func videoComposition(_ videoComposition: AVVideoComposition,
                          shouldContinueValidatingAfterFindingEmptyTimeRange timeRange: CMTimeRange) -> Bool {
        problems.append("no instruction from \(timeRange.start.seconds) for \(timeRange.duration.seconds) s")
        return true
    }

    func videoComposition(_ videoComposition: AVVideoComposition,
                          shouldContinueValidatingAfterFindingInvalidTimeRangeIn videoCompositionInstruction: AVVideoCompositionInstructionProtocol) -> Bool {
        let range = videoCompositionInstruction.timeRange
        problems.append("bad instruction time range from \(range.start.seconds) for \(range.duration.seconds) s")
        return true
    }
}

/// The synchronous validation call, kept in a function that is not async on purpose.
private func extrasValidate(_ videoComposition: AVVideoComposition, asset: AVAsset, log: ExtrasValidationLog) -> Bool {
    let range = CMTimeRange(start: .zero, duration: asset.duration)
    return videoComposition.isValid(for: asset, timeRange: range, validationDelegate: log)
}

// MARK: - Tests

final class ExtrasTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-extras-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        folder = url
    }

    override func tearDownWithError() throws {
        if let used = folder {
            try? FileManager.default.removeItem(at: used)
        }
        folder = nil
        try super.tearDownWithError()
    }

    // MARK: Sample media

    private func extrasSampleURL(_ resource: String) -> URL? {
        let name = resource as NSString
        return Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension)
    }

    /// Copies a sample from the app bundle into this test's media folder under `fileName`.
    private func extrasCopySample(_ resource: String, as fileName: String) throws {
        let source = try XCTUnwrap(extrasSampleURL(resource), "The sample \(resource) is missing from the app bundle")
        let target = folder.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.copyItem(at: source, to: target)
    }

    /// The green sample as a clip in the media folder. The test is skipped while the app has no such sample.
    private func extrasGreenClip() async throws -> Clip {
        guard extrasSampleURL("sample_green.mp4") != nil else {
            throw XCTSkip("sample_green.mp4 is not in the app bundle")
        }
        try extrasCopySample("sample_green.mp4", as: "green.mp4")
        return try await MediaProbe.videoClip(fileName: "green.mp4", mediaFolder: folder)
    }

    private func extrasProject(_ name: String, _ clips: [Clip], canvas: CanvasFormat = .wide) -> Project {
        var project = Project(name: name)
        project.clips = clips
        project.canvas = canvas
        // White on purpose: a green-screen clip must never show the project background.
        project.background = .white
        return project
    }

    // MARK: Pictures

    /// When SHOTS_DIR is set the frame is also written there, so a person can look at it after the run.
    private func extrasSaveShot(_ image: CGImage, _ name: String) {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.85) else { return }
        try? data.write(to: directory.appendingPathComponent("engine-extras-\(name).jpg"))
    }

    /// One finished frame of a project, made by the real builder and compositor.
    private func extrasFrame(_ project: Project, at time: Double, _ name: String) async throws -> ExtrasPixelGrid {
        let picture = await Thumbnailer.projectFrame(project: project, mediaFolder: folder, at: time)
        let shown = try XCTUnwrap(picture, "\(name): no frame came back")
        let image = try XCTUnwrap(shown.cgImage, "\(name): the frame has no pixels")
        extrasSaveShot(image, name)
        return try XCTUnwrap(ExtrasPixelGrid(image: image), "\(name): the frame could not be read")
    }

    // MARK: - Green screen

    /// a. The green goes, the plain colour shows instead, the red square stays.
    func testGreenClipOverPlainColour() async throws {
        let clip = try await extrasGreenClip()

        // Control: untouched, the corner really is green. So "not green any more" means something.
        let untouched = try await extrasFrame(extrasProject("Untouched", [clip]), at: 1.0, "green-untouched")
        let untouchedCorner = extrasCorner(untouched)
        XCTAssertTrue(extrasIsGreen(untouchedCorner),
                      "Without the green screen the corner of the sample must be green, it is \(extrasText(untouchedCorner))")

        var keyed = clip
        keyed.chroma = ChromaKey(hue: 0.33, strength: 0.5, backdropColor: .blue)
        let grid = try await extrasFrame(extrasProject("Over blue", [keyed]), at: 1.0, "green-over-blue")
        let corner = extrasCorner(grid)
        let centre = extrasCentre(grid)
        print("SAJILO-TEST: green over blue: corner \(extrasText(corner)), centre \(extrasText(centre))")
        XCTAssertTrue(extrasIsBlue(corner), "The corner must show the blue backdrop, it is \(extrasText(corner))")
        XCTAssertTrue(extrasIsRed(centre), "The red square must stay, the centre is \(extrasText(centre))")

        // A backdrop file that is not there falls back to the plain colour: a photo, then a video.
        var lostPhoto = clip
        lostPhoto.chroma = ChromaKey(hue: 0.33, strength: 0.5, backdropFileName: "gone.jpg",
                                     backdropIsVideo: false, backdropColor: .blue)
        let lostPhotoGrid = try await extrasFrame(extrasProject("Lost photo", [lostPhoto]), at: 1.0, "green-lost-photo")
        let lostPhotoCorner = extrasCorner(lostPhotoGrid)
        XCTAssertTrue(extrasIsBlue(lostPhotoCorner),
                      "A missing backdrop photo must fall back to the blue, the corner is \(extrasText(lostPhotoCorner))")

        var lostVideo = clip
        lostVideo.chroma = ChromaKey(hue: 0.33, strength: 0.5, backdropFileName: "gone.mp4",
                                     backdropIsVideo: true, backdropColor: .blue)
        let lostVideoGrid = try await extrasFrame(extrasProject("Lost video", [lostVideo]), at: 1.0, "green-lost-video")
        let lostVideoCorner = extrasCorner(lostVideoGrid)
        XCTAssertTrue(extrasIsBlue(lostVideoCorner),
                      "A missing backdrop video must fall back to the blue, the corner is \(extrasText(lostVideoCorner))")
    }

    /// b. A photo behind the clip.
    func testGreenClipOverPhotoBackdrop() async throws {
        let clip = try await extrasGreenClip()
        try extrasCopySample("sample_photo.jpg", as: "back.jpg")

        var keyed = clip
        keyed.chroma = ChromaKey(hue: 0.33, strength: 0.5, backdropFileName: "back.jpg",
                                 backdropIsVideo: false, backdropColor: .pink)
        let grid = try await extrasFrame(extrasProject("Over a photo", [keyed]), at: 1.0, "green-over-photo")
        let corner = extrasCorner(grid)
        let centre = extrasCentre(grid)
        print("SAJILO-TEST: green over photo: corner \(extrasText(corner)), centre \(extrasText(centre))")
        XCTAssertFalse(extrasIsGreen(corner), "The corner must not be green any more, it is \(extrasText(corner))")
        XCTAssertTrue(extrasIsRed(centre), "The red square must stay, the centre is \(extrasText(centre))")

        // The photo really is behind it: over the plain pink alone the same corner looks different.
        var plain = clip
        plain.chroma = ChromaKey(hue: 0.33, strength: 0.5, backdropColor: .pink)
        let plainGrid = try await extrasFrame(extrasProject("Over pink", [plain]), at: 1.0, "green-over-pink")
        let plainCorner = extrasCorner(plainGrid)
        XCTAssertGreaterThan(extrasDistance(corner, plainCorner), 40,
                             "The corner shows the plain colour (\(extrasText(plainCorner))), not the backdrop photo")
    }

    /// c. A video behind the clip, on its own track.
    func testGreenClipOverVideoBackdrop() async throws {
        let clip = try await extrasGreenClip()
        try extrasCopySample("sample_landscape.mp4", as: "back.mp4")

        var keyed = clip
        keyed.chroma = ChromaKey(hue: 0.33, strength: 0.5, backdropFileName: "back.mp4",
                                 backdropIsVideo: true, backdropColor: .blue)
        let project = extrasProject("Over a video", [keyed])

        let built = try await CompositionBuilder.build(project: project, mediaFolder: folder,
                                                       options: RenderOptions.preview)
        let videoIDs = built.composition.tracks(withMediaType: .video).map { Int($0.trackID) }.sorted()
        print("SAJILO-TEST: green over video: video tracks \(videoIDs), "
              + "\(built.videoComposition.instructions.count) instructions, \(String(format: "%.2f", built.duration)) s")
        XCTAssertEqual(videoIDs, [1, 7], "The clip belongs on track 1 and its backdrop video on track 7")
        XCTAssertEqual(built.structureKey, CompositionBuilder.structureKey(for: project))

        let log = ExtrasValidationLog()
        let valid = extrasValidate(built.videoComposition, asset: built.composition, log: log)
        XCTAssertTrue(valid, "The video composition is not valid: \(log.problems.joined(separator: "; "))")

        let grid = try await extrasFrame(project, at: 1.0, "green-over-video")
        let corner = extrasCorner(grid)
        let centre = extrasCentre(grid)
        print("SAJILO-TEST: green over video: corner \(extrasText(corner)), centre \(extrasText(centre))")
        XCTAssertFalse(extrasIsGreen(corner), "The corner must not be green any more, it is \(extrasText(corner))")
        XCTAssertFalse(extrasIsBlue(corner),
                       "The corner shows the plain fallback colour, so the backdrop video gave no frame: \(extrasText(corner))")
        XCTAssertTrue(extrasIsRed(centre), "The red square must stay, the centre is \(extrasText(centre))")

        // The backdrop video is part of the structure: over the plain colour the key is another one.
        var plain = project
        plain.clips[0].chroma = ChromaKey(hue: 0.33, strength: 0.5, backdropColor: .blue)
        XCTAssertNotEqual(CompositionBuilder.structureKey(for: project), CompositionBuilder.structureKey(for: plain),
                          "A backdrop video must change the structure key")
    }

    /// A backdrop video is turned upright like any clip, and it takes the place of the project background.
    func testBackdropVideoIsUprightAndReplacesTheBackground() async throws {
        let clip = try await extrasGreenClip()
        try extrasCopySample("sample_portrait.mov", as: "tall.mov")

        var keyed = clip
        keyed.chroma = ChromaKey(hue: 0.33, strength: 0.5, backdropFileName: "tall.mov",
                                 backdropIsVideo: true, backdropColor: .pink)
        // An upright canvas: the wide green clip sits in the middle, the backdrop shows above and below it.
        let project = extrasProject("Upright backdrop", [keyed], canvas: .vertical)
        let grid = try await extrasFrame(project, at: 1.0, "green-upright-backdrop")
        let top = grid.average(x0: 0.04, x1: 0.30, y0: 0.02, y1: 0.09)
        let bottom = grid.average(x0: 0.04, x1: 0.30, y0: 0.91, y1: 0.98)
        let beside = grid.average(x0: 0.02, x1: 0.12, y0: 0.46, y1: 0.54)
        let centre = grid.average(x0: 0.45, x1: 0.55, y0: 0.47, y1: 0.53)
        print("SAJILO-TEST: upright backdrop: top \(extrasText(top)), bottom \(extrasText(bottom)), "
              + "beside the square \(extrasText(beside)), centre \(extrasText(centre))")
        XCTAssertTrue(extrasIsRed(top), "The red band of the backdrop video must be at the top, there is \(extrasText(top))")
        XCTAssertTrue(extrasIsBlue(bottom), "The blue band of the backdrop video must be at the bottom, there is \(extrasText(bottom))")
        XCTAssertFalse(extrasIsGreen(beside), "Beside the red square the green must be gone, there is \(extrasText(beside))")
        XCTAssertTrue(extrasIsRed(centre), "The red square must stay, the centre is \(extrasText(centre))")
    }

    /// Inside a transition each of the two clips brings its own backdrop video (tracks 7 and 8).
    func testGreenScreenInsideATransition() async throws {
        let clip = try await extrasGreenClip()
        try extrasCopySample("sample_landscape.mp4", as: "wide.mp4")
        try extrasCopySample("sample_portrait.mov", as: "tall.mov")

        var first = clip
        first.chroma = ChromaKey(hue: 0.33, strength: 0.5, backdropFileName: "wide.mp4",
                                 backdropIsVideo: true, backdropColor: .blue)
        var second = clip
        second.id = UUID()
        second.chroma = ChromaKey(hue: 0.33, strength: 0.5, backdropFileName: "tall.mov",
                                  backdropIsVideo: true, backdropColor: .blue)
        var project = extrasProject("Transition", [first, second])
        project.transition = .dissolve
        let finished = project
        let layout = finished.layout
        XCTAssertEqual(layout.segments.count, 2)
        let overlap = layout.segments[1].transitionIn
        XCTAssertGreaterThan(overlap, 0.3, "The two clips must overlap for this test")

        let built = try await CompositionBuilder.build(project: finished, mediaFolder: folder,
                                                       options: RenderOptions.preview)
        let videoIDs = built.composition.tracks(withMediaType: .video).map { Int($0.trackID) }.sorted()
        print("SAJILO-TEST: green transition: video tracks \(videoIDs), "
              + "\(built.videoComposition.instructions.count) instructions, \(String(format: "%.2f", built.duration)) s")
        XCTAssertEqual(videoIDs, [1, 2, 7, 8], "Two clips on tracks 1 and 2, their backdrop videos on tracks 7 and 8")

        let log = ExtrasValidationLog()
        let valid = extrasValidate(built.videoComposition, asset: built.composition, log: log)
        XCTAssertTrue(valid, "The video composition is not valid: \(log.problems.joined(separator: "; "))")

        // The first clip alone, the middle of the transition, the second clip alone.
        let turn = layout.segments[1].start
        let moments: [(String, Double)] = [
            ("first", turn - 0.5),
            ("middle", turn + overlap / 2),
            ("second", turn + overlap + 0.5)
        ]
        for (name, time) in moments {
            let grid = try await extrasFrame(finished, at: time, "green-transition-\(name)")
            let corner = extrasCorner(grid)
            let centre = extrasCentre(grid)
            print("SAJILO-TEST: green transition \(name): corner \(extrasText(corner)), centre \(extrasText(centre))")
            XCTAssertFalse(extrasIsGreen(corner), "\(name): the corner must not be green, it is \(extrasText(corner))")
            XCTAssertFalse(extrasIsBlue(corner),
                           "\(name): the corner shows the plain fallback colour, a backdrop video gave no frame: \(extrasText(corner))")
            XCTAssertTrue(extrasIsRed(centre), "\(name): the red square must stay, the centre is \(extrasText(centre))")
        }
    }

    // MARK: - Fun sounds

    /// d. Fun sounds get their own audio tracks, from 20 up, and never make the video longer.
    func testFunSoundsGetTheirOwnTracks() async throws {
        let catalog = BuiltInSounds.all
        guard let firstSound = catalog.first else {
            throw XCTSkip("The catalog of fun sounds is empty")
        }
        let secondSound = catalog.count > 1 ? catalog[1] : firstSound
        XCTAssertNotNil(BuiltInSounds.url(forID: firstSound.id),
                        "The file of the fun sound \(firstSound.id) is missing from the app bundle")
        XCTAssertNotNil(BuiltInSounds.url(forID: secondSound.id),
                        "The file of the fun sound \(secondSound.id) is missing from the app bundle")

        try extrasCopySample("sample_landscape.mp4", as: "a.mp4")
        let clip = try await MediaProbe.videoClip(fileName: "a.mp4", mediaFolder: folder)
        let quiet = extrasProject("Quiet", [clip])
        let total = quiet.layout.total
        var loud = quiet
        loud.soundEffects = [
            SoundEffect(soundID: firstSound.id, start: 0.5, volume: 0.8),
            // Close to the end: what does not fit any more is cut off.
            SoundEffect(soundID: secondSound.id, start: max(total - 0.3, 0.6), volume: 0.5)
        ]
        let loudProject = loud

        let builtQuiet = try await CompositionBuilder.build(project: quiet, mediaFolder: folder,
                                                            options: RenderOptions.preview)
        let builtLoud = try await CompositionBuilder.build(project: loudProject, mediaFolder: folder,
                                                           options: RenderOptions.preview)
        let quietIDs = builtQuiet.composition.tracks(withMediaType: .audio).map { Int($0.trackID) }.sorted()
        let loudIDs = builtLoud.composition.tracks(withMediaType: .audio).map { Int($0.trackID) }.sorted()
        print("SAJILO-TEST: fun sounds \(firstSound.id) and \(secondSound.id): audio tracks \(quietIDs) without, \(loudIDs) with")
        XCTAssertGreaterThan(loudIDs.count, quietIDs.count, "Fun sounds must add audio tracks")
        XCTAssertTrue(loudIDs.contains(20), "The first fun sound track must have the ID 20, the tracks are \(loudIDs)")
        XCTAssertNotNil(builtLoud.audioMix, "Fun sounds need an audio mix for their volume")
        XCTAssertEqual(builtLoud.duration, builtQuiet.duration, accuracy: 0.001,
                       "Fun sounds must not change the length of the video")
        XCTAssertLessThanOrEqual(builtLoud.composition.duration.seconds, builtLoud.duration + 0.05,
                                 "A fun sound must be cut at the end of the video")
        XCTAssertEqual(builtLoud.structureKey, CompositionBuilder.structureKey(for: loudProject))

        // The structure follows which sound plays when, never how loud.
        let key = CompositionBuilder.structureKey(for: loudProject)
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: quiet), "Fun sounds must change the structure key")
        var moved = loudProject
        moved.soundEffects[0].start = 1.1
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: moved),
                          "A new start of a fun sound must change the structure key")
        var louder = loudProject
        louder.soundEffects[0].volume = 0.2
        XCTAssertEqual(key, CompositionBuilder.structureKey(for: louder),
                       "The volume of a fun sound must not change the structure key")
    }

    /// A fun sound this app does not ship is skipped: no track for it and no error.
    func testUnknownFunSoundIsSkipped() async throws {
        try extrasCopySample("sample_landscape.mp4", as: "a.mp4")
        let clip = try await MediaProbe.videoClip(fileName: "a.mp4", mediaFolder: folder)
        let quiet = extrasProject("Quiet", [clip])
        var odd = quiet
        odd.soundEffects = [SoundEffect(soundID: "no-such-sound", start: 0.5)]
        let oddProject = odd

        let builtQuiet = try await CompositionBuilder.build(project: quiet, mediaFolder: folder,
                                                            options: RenderOptions.preview)
        let builtOdd = try await CompositionBuilder.build(project: oddProject, mediaFolder: folder,
                                                          options: RenderOptions.preview)
        XCTAssertEqual(builtOdd.composition.tracks(withMediaType: .audio).count,
                       builtQuiet.composition.tracks(withMediaType: .audio).count,
                       "An unknown fun sound must not add a track")
        XCTAssertEqual(builtOdd.duration, builtQuiet.duration, accuracy: 0.001)
    }

    // MARK: - Structure key

    /// e. The key follows the shape of the picture, backdrop videos and fun sounds, and nothing that is only drawn.
    func testStructureKeyFollowsShapeBackdropVideoAndFunSounds() async throws {
        let clip = Clip(kind: .video, fileName: "a.mp4", sourceDuration: 4,
                        displayWidth: 640, displayHeight: 360, hasAudio: true)
        var base = Project(name: "Key")
        base.clips = [clip]
        base.canvas = .original
        let key = CompositionBuilder.structureKey(for: base)
        XCTAssertEqual(key, CompositionBuilder.structureKey(for: base), "The key must be stable")

        // On the "original" canvas the first clip decides the shape of the picture: a quarter turn
        // changes the render size, so it must change the key.
        var turned = base
        turned.clips[0].rotation = 1
        XCTAssertNotEqual(base.renderSize(shortSide: 540), turned.renderSize(shortSide: 540))
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: turned),
                          "A quarter turn of the first clip on the original canvas must change the key")

        // A half turn keeps the shape, and on a fixed canvas no turn changes it.
        var halfTurn = base
        halfTurn.clips[0].rotation = 2
        XCTAssertEqual(key, CompositionBuilder.structureKey(for: halfTurn), "A half turn keeps the shape and the key")
        var fixed = base
        fixed.canvas = .wide
        var fixedTurned = fixed
        fixedTurned.clips[0].rotation = 1
        XCTAssertEqual(CompositionBuilder.structureKey(for: fixed), CompositionBuilder.structureKey(for: fixedTurned),
                       "On a fixed canvas a turn must not change the key")

        // Green screen: only a backdrop VIDEO changes the tracks.
        var green = base
        green.clips[0].chroma = ChromaKey()
        let greenKey = CompositionBuilder.structureKey(for: green)
        XCTAssertEqual(key, greenKey, "A green screen over a plain colour must not change the key")
        var look = green
        look.clips[0].chroma = ChromaKey(hue: 0.62, strength: 0.9, backdropFileName: "back.jpg",
                                         backdropIsVideo: false, backdropColor: .pink)
        XCTAssertEqual(greenKey, CompositionBuilder.structureKey(for: look),
                       "Hue, strength, a backdrop photo and the backdrop colour must not change the key")
        var moving = green
        moving.clips[0].chroma = ChromaKey(backdropFileName: "back.mp4", backdropIsVideo: true)
        let movingKey = CompositionBuilder.structureKey(for: moving)
        XCTAssertNotEqual(greenKey, movingKey, "A backdrop video must change the key")
        var otherMoving = moving
        otherMoving.clips[0].chroma = ChromaKey(backdropFileName: "other.mp4", backdropIsVideo: true)
        XCTAssertNotEqual(movingKey, CompositionBuilder.structureKey(for: otherMoving),
                          "Another backdrop video must change the key")

        // Fun sounds: which sound and when, never how loud.
        var sounds = base
        sounds.soundEffects = [SoundEffect(soundID: "applause", start: 1.0, volume: 0.8)]
        let soundKey = CompositionBuilder.structureKey(for: sounds)
        XCTAssertNotEqual(key, soundKey, "A fun sound must change the key")
        var later = sounds
        later.soundEffects[0].start = 2.0
        XCTAssertNotEqual(soundKey, CompositionBuilder.structureKey(for: later), "The start of a fun sound must change the key")
        var other = sounds
        other.soundEffects[0].soundID = "bell"
        XCTAssertNotEqual(soundKey, CompositionBuilder.structureKey(for: other), "Another fun sound must change the key")
        var louder = sounds
        louder.soundEffects[0].volume = 0.1
        XCTAssertEqual(soundKey, CompositionBuilder.structureKey(for: louder), "The volume of a fun sound must not change the key")
    }
}
