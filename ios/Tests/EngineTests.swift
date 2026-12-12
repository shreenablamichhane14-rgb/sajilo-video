import AVFoundation
import UIKit
import XCTest
@testable import Sajilo

// The smoke test of the engine: probing, thumbnails, building, and real exports of the sample media
// that ship in the app bundle. Every sample has a solid red band across the top 12 percent of its
// upright picture and a solid blue band across the bottom 12 percent, so "is it upright" can be
// checked without eyes.

// MARK: - Helpers outside the test class

private struct TestTimeoutError: Error, CustomStringConvertible {
    let seconds: Double
    var description: String { "The work did not finish within \(Int(seconds)) seconds" }
}

private final class TestProgressBox: @unchecked Sendable {
    var values: [Double] = []
}

/// A picture scaled into a small RGBA bitmap. Row 0 is the TOP of the picture.
private struct TestPixelGrid {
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

    /// The colour at a point given as fractions of the picture (0,0 = top left).
    func color(x: Double, y: Double) -> (r: Double, g: Double, b: Double) {
        let column = min(max(Int(x * Double(width)), 0), width - 1)
        let row = min(max(Int(y * Double(height)), 0), height - 1)
        let offset = (row * width + column) * 4
        return (Double(bytes[offset]), Double(bytes[offset + 1]), Double(bytes[offset + 2]))
    }

    /// The average colour of a rectangle given as fractions of the picture (y from the top).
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

/// Collects what the validation of a video composition complains about, so a failure explains itself.
private final class TestValidationLog: NSObject, AVVideoCompositionValidationHandling {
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
private func testValidate(_ videoComposition: AVVideoComposition, asset: AVAsset, log: TestValidationLog) -> Bool {
    let range = CMTimeRange(start: .zero, duration: asset.duration)
    return videoComposition.isValid(for: asset, timeRange: range, validationDelegate: log)
}

// MARK: - Tests

final class EngineTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-tests-" + UUID().uuidString, isDirectory: true)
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

    private func sampleURL(_ resource: String) throws -> URL {
        let name = resource as NSString
        let found = Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension)
        return try XCTUnwrap(found, "The sample \(resource) is missing from the app bundle")
    }

    /// Copies a sample from the app bundle into this test's media folder under the clip's file name.
    @discardableResult
    private func copySample(_ resource: String, as fileName: String) throws -> URL {
        let source = try sampleURL(resource)
        let target = folder.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.copyItem(at: source, to: target)
        return target
    }

    /// A sound file in the media folder made from a sample's tone: an .m4a when the extraction works,
    /// otherwise a plain copy of the sample (so one broken part does not hide the others).
    private func makeSound(from resource: String, named base: String) async -> String? {
        guard let source = try? sampleURL(resource) else { return nil }
        let extracted = base + ".m4a"
        do {
            try await MediaProbe.extractAudio(from: source, to: folder.appendingPathComponent(extracted))
            return extracted
        } catch {
            print("SAJILO-TEST: extractAudio failed for \(resource): \(error)")
        }
        let copied = base + "." + (resource as NSString).pathExtension
        do {
            try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent(copied))
            return copied
        } catch {
            return nil
        }
    }

    private func starSticker() -> String {
        // A star, written as a number so this file holds no emoji.
        if let scalar = Unicode.Scalar(UInt32(0x2B50)) {
            return String(Character(scalar))
        }
        return "*"
    }

    // MARK: Pictures

    private func decodeFrame(of url: URL, at seconds: Double) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let stamp = CMTime(value: Int64((seconds * 600).rounded()), timescale: 600)
        let result = try await generator.image(at: stamp)
        return result.image
    }

    private func assertNotFlat(_ image: CGImage, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let grid = TestPixelGrid(image: image, width: 32, height: 32) else {
            XCTFail("\(name): the frame could not be read", file: file, line: line)
            return
        }
        var lowest = (r: 255.0, g: 255.0, b: 255.0)
        var highest = (r: 0.0, g: 0.0, b: 0.0)
        let stops = [0.06, 0.28, 0.5, 0.72, 0.94]
        for y in stops {
            for x in stops {
                let c = grid.color(x: x, y: y)
                lowest = (min(lowest.r, c.r), min(lowest.g, c.g), min(lowest.b, c.b))
                highest = (max(highest.r, c.r), max(highest.g, c.g), max(highest.b, c.b))
            }
        }
        let spread = max(highest.r - lowest.r, max(highest.g - lowest.g, highest.b - lowest.b))
        print("SAJILO-TEST: \(name) colour spread over 25 points: \(Int(spread)) of 255")
        XCTAssertGreaterThan(spread, 24, "\(name): the frame is one flat colour", file: file, line: line)
    }

    /// The samples carry a red band at the top and a blue band at the bottom of their upright picture.
    private func assertRedTopBlueBottom(_ image: CGImage, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let grid = TestPixelGrid(image: image) else {
            XCTFail("\(name): the frame could not be read", file: file, line: line)
            return
        }
        let top = grid.average(x0: 0.25, x1: 0.75, y0: 0.02, y1: 0.09)
        let bottom = grid.average(x0: 0.25, x1: 0.75, y0: 0.91, y1: 0.98)
        print("SAJILO-TEST: \(name) top centre rgb \(Int(top.r)) \(Int(top.g)) \(Int(top.b)), "
              + "bottom centre rgb \(Int(bottom.r)) \(Int(bottom.g)) \(Int(bottom.b))")
        let topIsRed = top.r > 120 && top.r > top.g + 60 && top.r > top.b + 60
        let bottomIsBlue = bottom.b > 120 && bottom.b > bottom.r + 60 && bottom.b > bottom.g + 60
        XCTAssertTrue(topIsRed, "\(name): the top centre is not red, the picture is not upright", file: file, line: line)
        XCTAssertTrue(bottomIsBlue, "\(name): the bottom centre is not blue, the picture is not upright", file: file, line: line)
    }

    // MARK: Things a person can look at after the run

    private func shotsFolder() -> URL? {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func saveShot(_ image: CGImage, _ name: String) {
        guard let directory = shotsFolder(),
              let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.85) else { return }
        try? data.write(to: directory.appendingPathComponent("engine-\(name).jpg"))
    }

    private func saveMovie(_ url: URL, _ name: String) {
        guard let directory = shotsFolder() else { return }
        let target = directory.appendingPathComponent("engine-\(name).mp4")
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.copyItem(at: url, to: target)
    }

    private func fileSize(_ url: URL) -> Int64 {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let number = attributes[.size] as? NSNumber else { return 0 }
        return number.int64Value
    }

    /// The middle of the part of a clip that is not shared with a neighbour by a transition.
    private func cleanMiddle(of segment: TimelineSegment) -> Double {
        let from = segment.start + segment.transitionIn
        let to = segment.end - segment.transitionOut
        return (from + to) / 2
    }

    // MARK: Exports

    /// Runs `work`, but gives up (and cancels it) after `seconds`.
    private func withTimeLimit(seconds: Double, _ work: @escaping @Sendable () async throws -> Void) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await work()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw TestTimeoutError(seconds: seconds)
            }
            _ = try await group.next()
            group.cancelAll()
        }
    }

    private func runExport(_ project: Project, quality: ExportQuality, name: String) async throws -> URL {
        let output = folder.appendingPathComponent("out-\(name).mp4")
        let mediaFolder: URL = folder
        let box = TestProgressBox()
        let started = Date()
        try await withTimeLimit(seconds: 300) {
            try await VideoExporter.export(project: project, mediaFolder: mediaFolder, quality: quality, to: output,
                                           progress: { value in
                                               box.values.append(value)
                                           })
        }
        let took = Date().timeIntervalSince(started)
        print("SAJILO-TEST: export \(name) took \(String(format: "%.1f", took)) s, \(box.values.count) progress reports")
        XCTAssertEqual(box.values.last ?? -1, 1.0, accuracy: 0.0001, "The last progress report must be 1.0")
        XCTAssertFalse(box.values.contains { $0 < 0 || $0 > 1 }, "Progress must stay between 0 and 1")
        return output
    }

    private func checkExport(at url: URL, project: Project, quality: ExportQuality, name: String) async throws {
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "\(name): no file was written")
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let time = try await asset.load(.duration)
        let seconds = time.seconds
        let expectedSeconds = project.layout.total
        XCTAssertEqual(seconds, expectedSeconds, accuracy: 0.15, "\(name): wrong length")

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(audioTracks.isEmpty, "\(name): the file has no sound track")
        let track = try XCTUnwrap(videoTracks.first, "\(name): the file has no video track")
        let size = try await track.load(.naturalSize)
        let expectedSize = project.renderSize(shortSide: quality.shortSide)
        XCTAssertEqual(size.width, expectedSize.width, accuracy: 0.5, "\(name): wrong width")
        XCTAssertEqual(size.height, expectedSize.height, accuracy: 0.5, "\(name): wrong height")

        print("SAJILO-TEST: export \(name): \(Int(size.width))x\(Int(size.height)) pixels, "
              + "\(fileSize(url)) bytes, \(String(format: "%.2f", seconds)) s (expected \(String(format: "%.2f", expectedSeconds)) s)")

        let middle = try await decodeFrame(of: url, at: seconds / 2)
        saveShot(middle, "export-\(name)-middle")
        assertNotFlat(middle, "export \(name) middle frame")
        saveMovie(url, name)
    }

    // MARK: - Probe

    func testProbeVideos() async throws {
        try copySample("sample_portrait.mov", as: "p.mov")
        try copySample("sample_landscape.mp4", as: "l.mp4")
        try copySample("carrier.mp4", as: "carrier.mp4")

        let portrait = try await MediaProbe.videoClip(fileName: "p.mov", mediaFolder: folder)
        XCTAssertEqual(portrait.kind, .video)
        XCTAssertEqual(portrait.fileName, "p.mov")
        XCTAssertEqual(portrait.displayWidth, 360, accuracy: 0.5)
        XCTAssertEqual(portrait.displayHeight, 640, accuracy: 0.5)
        XCTAssertTrue(portrait.hasAudio)
        XCTAssertEqual(portrait.sourceDuration, 3, accuracy: 0.25)
        XCTAssertEqual(portrait.trimStart, 0, accuracy: 0.0001)
        XCTAssertEqual(portrait.trimEnd, portrait.sourceDuration, accuracy: 0.0001)

        let landscape = try await MediaProbe.videoClip(fileName: "l.mp4", mediaFolder: folder)
        XCTAssertEqual(landscape.displayWidth, 640, accuracy: 0.5)
        XCTAssertEqual(landscape.displayHeight, 360, accuracy: 0.5)
        XCTAssertTrue(landscape.hasAudio)
        XCTAssertEqual(landscape.sourceDuration, 4, accuracy: 0.25)

        let carrier = try await MediaProbe.videoClip(fileName: "carrier.mp4", mediaFolder: folder)
        XCTAssertFalse(carrier.hasAudio)
        XCTAssertEqual(carrier.sourceDuration, 60, accuracy: 0.5)

        var missingThrew = false
        do {
            _ = try await MediaProbe.videoClip(fileName: "not-there.mp4", mediaFolder: folder)
        } catch {
            missingThrew = true
        }
        XCTAssertTrue(missingThrew, "A missing file must throw")

        try copySample("sample_photo.jpg", as: "photo.jpg")
        var photoThrew = false
        do {
            _ = try await MediaProbe.videoClip(fileName: "photo.jpg", mediaFolder: folder)
        } catch {
            photoThrew = true
        }
        XCTAssertTrue(photoThrew, "A file with no video track must throw")
    }

    func testProbePhotos() async throws {
        try copySample("sample_photo.jpg", as: "plain.jpg")
        try copySample("sample_photo_exif6.jpg", as: "turned.jpg")

        let plain = try MediaProbe.photoClip(fileName: "plain.jpg", mediaFolder: folder)
        XCTAssertEqual(plain.kind, .photo)
        XCTAssertEqual(plain.displayWidth, 1200, accuracy: 0.5)
        XCTAssertEqual(plain.displayHeight, 900, accuracy: 0.5)
        XCTAssertEqual(plain.sourceDuration, 0, accuracy: 0.0001)
        XCTAssertFalse(plain.hasAudio)

        // Stored as 1200x900 with EXIF orientation 6: the upright picture is 900x1200.
        let turned = try MediaProbe.photoClip(fileName: "turned.jpg", mediaFolder: folder)
        XCTAssertEqual(turned.kind, .photo)
        XCTAssertEqual(turned.displayWidth, 900, accuracy: 0.5)
        XCTAssertEqual(turned.displayHeight, 1200, accuracy: 0.5)

        XCTAssertThrowsError(try MediaProbe.photoClip(fileName: "not-there.jpg", mediaFolder: folder))
    }

    func testDurationAndExtractAudio() async throws {
        let video = try copySample("sample_landscape.mp4", as: "l.mp4")
        let seconds = await MediaProbe.duration(of: video)
        XCTAssertEqual(seconds, 4, accuracy: 0.25)

        let nothing = await MediaProbe.duration(of: folder.appendingPathComponent("not-there.mp4"))
        XCTAssertEqual(nothing, 0, accuracy: 0.0001)

        let sound = folder.appendingPathComponent("sub/sound.m4a")
        try await MediaProbe.extractAudio(from: video, to: sound)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sound.path))
        let soundSeconds = await MediaProbe.duration(of: sound)
        XCTAssertEqual(soundSeconds, 4, accuracy: 0.3)
        print("SAJILO-TEST: extracted sound: \(fileSize(sound)) bytes, \(String(format: "%.2f", soundSeconds)) s")

        // A second run replaces the file that is already there.
        try await MediaProbe.extractAudio(from: video, to: sound)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sound.path))

        // The black carrier video has no sound at all.
        let silent = try copySample("carrier.mp4", as: "carrier.mp4")
        var silentThrew = false
        do {
            try await MediaProbe.extractAudio(from: silent, to: folder.appendingPathComponent("none.m4a"))
        } catch {
            silentThrew = true
        }
        XCTAssertTrue(silentThrew, "A file with no sound must throw")
    }

    // MARK: - Thumbnails

    func testThumbnails() async throws {
        try copySample("sample_portrait.mov", as: "p.mov")
        try copySample("sample_photo_exif6.jpg", as: "turned.jpg")
        let video = try await MediaProbe.videoClip(fileName: "p.mov", mediaFolder: folder)
        let photo = try MediaProbe.photoClip(fileName: "turned.jpg", mediaFolder: folder)

        let videoPicture = await Thumbnailer.image(for: video, mediaFolder: folder, sourceTime: 1.0, maxPixel: 200)
        let videoImage = try XCTUnwrap(try XCTUnwrap(videoPicture, "No thumbnail of the portrait video").cgImage)
        XCTAssertGreaterThan(videoImage.height, videoImage.width, "The portrait video thumbnail must be upright")
        XCTAssertLessThanOrEqual(max(videoImage.width, videoImage.height), 200)
        saveShot(videoImage, "thumb-portrait-video")
        assertRedTopBlueBottom(videoImage, "thumbnail of the portrait video")

        let again = await Thumbnailer.image(for: video, mediaFolder: folder)
        XCTAssertNotNil(again, "The default call (trim start, 320 pixels) must work too")

        let photoPicture = await Thumbnailer.image(for: photo, mediaFolder: folder, sourceTime: nil, maxPixel: 240)
        let photoImage = try XCTUnwrap(try XCTUnwrap(photoPicture, "No thumbnail of the photo").cgImage)
        XCTAssertGreaterThan(photoImage.height, photoImage.width, "The EXIF 6 photo thumbnail must be upright")
        XCTAssertLessThanOrEqual(max(photoImage.width, photoImage.height), 240)
        saveShot(photoImage, "thumb-exif-photo")
        assertRedTopBlueBottom(photoImage, "thumbnail of the EXIF 6 photo")

        let videoStrip = await Thumbnailer.strip(for: video, mediaFolder: folder, count: 5, maxPixel: 120)
        XCTAssertEqual(videoStrip.count, 5)
        let photoStrip = await Thumbnailer.strip(for: photo, mediaFolder: folder, count: 3)
        XCTAssertEqual(photoStrip.count, 3)

        // A filter keeps the size and really changes the picture: mono has no colour left.
        let source = UIImage(cgImage: photoImage)
        let untouched = Thumbnailer.apply(filter: .none, to: source)
        XCTAssertEqual(untouched.size, source.size)
        let mono = Thumbnailer.apply(filter: .mono, to: source)
        XCTAssertEqual(mono.size, source.size)
        let monoImage = try XCTUnwrap(mono.cgImage)
        XCTAssertEqual(monoImage.width, photoImage.width)
        XCTAssertEqual(monoImage.height, photoImage.height)
        let grid = try XCTUnwrap(TestPixelGrid(image: monoImage))
        let band = grid.average(x0: 0.25, x1: 0.75, y0: 0.02, y1: 0.09)
        print("SAJILO-TEST: mono filter on the red band gives rgb \(Int(band.r)) \(Int(band.g)) \(Int(band.b))")
        XCTAssertLessThan(abs(band.r - band.g), 30, "Mono must take the colour out of the red band")
        XCTAssertLessThan(abs(band.r - band.b), 30, "Mono must take the colour out of the red band")
        saveShot(monoImage, "thumb-filter-mono")

        // A clip whose file is gone gives nil and an empty strip, never a crash.
        let lost = Clip(kind: .video, fileName: "gone.mp4", sourceDuration: 3,
                        displayWidth: 640, displayHeight: 360, hasAudio: false)
        let lostPicture = await Thumbnailer.image(for: lost, mediaFolder: folder)
        XCTAssertNil(lostPicture)
        let lostStrip = await Thumbnailer.strip(for: lost, mediaFolder: folder, count: 4)
        XCTAssertTrue(lostStrip.isEmpty)
    }

    // MARK: - Building

    func testStructureKey() {
        var first = Clip(kind: .video, fileName: "a.mp4", sourceDuration: 4,
                         displayWidth: 640, displayHeight: 360, hasAudio: true)
        first.trimEnd = 3
        var still = Clip(kind: .photo, fileName: "c.jpg", sourceDuration: 0,
                         displayWidth: 1200, displayHeight: 900, hasAudio: false)
        still.photoDuration = 2
        var base = Project(name: "Key")
        base.clips = [first, still]
        base.canvas = .vertical
        base.transition = .dissolve
        base.music = MusicTrack(fileName: "song.m4a", title: "Song", volume: 0.4)
        let key = CompositionBuilder.structureKey(for: base)
        XCTAssertEqual(key, CompositionBuilder.structureKey(for: base), "The key must be stable")

        // Looks and volumes never change the structure.
        var look = base
        look.clips[0].filter = .mono
        look.clips[0].brightness = 0.5
        look.clips[0].contrast = -0.2
        look.clips[0].saturation = 0.3
        look.clips[0].warmth = -0.4
        look.clips[0].rotation = 1
        look.clips[0].mirrored = true
        look.clips[0].fill = true
        look.clips[0].volume = 0.2
        look.background = .white
        look.overlays = [TextOverlay(text: "Hello")]
        look.music?.volume = 0.9
        XCTAssertEqual(key, CompositionBuilder.structureKey(for: look), "Looks, overlays and volumes must not change the key")

        // Everything that moves media on the timeline does.
        var changed = base
        changed.clips[0].trimEnd = 2
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: changed), "trim")
        changed = base
        changed.clips[0].speed = 2
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: changed), "speed")
        changed = base
        changed.clips[1].photoDuration = 3
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: changed), "photo duration")
        changed = base
        changed.clips = [still, first]
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: changed), "clip order")
        changed = base
        changed.transition = .none
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: changed), "transition")
        changed = base
        changed.canvas = .square
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: changed), "canvas")
        changed = base
        changed.music = nil
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: changed), "music")
        changed = base
        changed.voiceOvers = [VoiceOver(fileName: "voice.m4a", start: 0.5, duration: 1)]
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: changed), "voice-over")
    }

    func testBuildRefusesAnEmptyProject() async throws {
        var sawEmptyProject = false
        do {
            _ = try await CompositionBuilder.build(project: Project(name: "Empty"), mediaFolder: folder,
                                                   options: RenderOptions.preview)
        } catch let error as EngineError {
            if case .emptyProject = error { sawEmptyProject = true }
        } catch {
            sawEmptyProject = false
        }
        XCTAssertTrue(sawEmptyProject, "An empty project must throw EngineError.emptyProject")

        // Only clips whose files are gone: nothing can be built.
        var lost = Project(name: "Lost")
        lost.clips = [Clip(kind: .video, fileName: "gone.mp4", sourceDuration: 3,
                           displayWidth: 640, displayHeight: 360, hasAudio: false)]
        let finishedLost = lost
        var lostThrew = false
        do {
            _ = try await CompositionBuilder.build(project: finishedLost, mediaFolder: folder,
                                                   options: RenderOptions.preview)
        } catch {
            lostThrew = true
        }
        XCTAssertTrue(lostThrew, "A project with no readable media must throw")
    }

    func testBuildWithEveryFeatureIsValid() async throws {
        try copySample("sample_landscape.mp4", as: "a.mp4")
        try copySample("sample_portrait.mov", as: "b.mov")
        try copySample("sample_photo_exif6.jpg", as: "c.jpg")
        try copySample("sample_photo.jpg", as: "d.jpg")

        // One video split in two (these continue each other), a slow turned mirrored video, two photos.
        let whole = try await MediaProbe.videoClip(fileName: "a.mp4", mediaFolder: folder)
        var firstHalf = whole
        firstHalf.trimEnd = 2
        firstHalf.filter = .vivid
        firstHalf.brightness = 0.2
        var secondHalf = whole
        secondHalf.id = UUID()
        secondHalf.trimStart = 2
        secondHalf.filter = .noir
        secondHalf.volume = 0
        var slow = try await MediaProbe.videoClip(fileName: "b.mov", mediaFolder: folder)
        slow.trimStart = 0.5
        slow.trimEnd = 1.5
        slow.speed = 0.5
        slow.rotation = 3
        slow.mirrored = true
        slow.fill = true
        slow.contrast = 0.3
        slow.volume = 2
        var turnedPhoto = try MediaProbe.photoClip(fileName: "c.jpg", mediaFolder: folder)
        turnedPhoto.photoDuration = 2
        turnedPhoto.filter = .sepia
        turnedPhoto.warmth = 0.5
        var plainPhoto = try MediaProbe.photoClip(fileName: "d.jpg", mediaFolder: folder)
        plainPhoto.photoDuration = 1.5
        plainPhoto.fill = true
        plainPhoto.rotation = 2
        plainPhoto.saturation = -0.5

        var project = Project(name: "Everything")
        project.clips = [firstHalf, secondHalf, slow, turnedPhoto, plainPhoto]
        project.canvas = .square
        project.background = .blur
        project.transition = .fadeBlack
        var overlays: [TextOverlay] = []
        for (index, style) in TextStyle.allCases.enumerated() {
            overlays.append(TextOverlay(text: index % 2 == 0 ? "Namaste" : "नमस्ते साथी",
                                        style: style, size: 0.06, x: 0.5, y: 0.12 + 0.13 * Double(index),
                                        start: Double(index) * 0.7, duration: index == 0 ? nil : 2))
        }
        overlays.append(TextOverlay(kind: .sticker, text: starSticker(), size: 0.2, x: 0.85, y: 0.5, start: 1, duration: 3))
        project.overlays = overlays

        let musicFile = await makeSound(from: "sample_landscape.mp4", named: "music")
        if let tune = BuiltInMusic.all.first, BuiltInMusic.url(forID: tune.id) != nil {
            project.music = MusicTrack(builtInID: tune.id, title: tune.titleEN, volume: 0.4, startOffset: 0.5, loops: true)
        } else {
            project.music = MusicTrack(fileName: try XCTUnwrap(musicFile), title: "Tone", volume: 0.4,
                                       startOffset: 0.5, loops: true)
        }
        // Two voice-overs that overlap each other.
        let voiceFile = await makeSound(from: "sample_portrait.mov", named: "voice")
        let voiceName = try XCTUnwrap(voiceFile)
        project.voiceOvers = [
            VoiceOver(fileName: voiceName, start: 0.5, duration: 1.5, volume: 1),
            VoiceOver(fileName: voiceName, start: 1.2, duration: 1.5, volume: 0.6)
        ]
        let finished = project
        let layout = finished.layout

        let built = try await CompositionBuilder.build(project: finished, mediaFolder: folder, options: RenderOptions.preview)
        XCTAssertEqual(built.duration, layout.total, accuracy: 0.05)
        XCTAssertEqual(built.composition.duration.seconds, layout.total, accuracy: 0.05)
        XCTAssertEqual(built.layout, layout)
        XCTAssertEqual(built.renderSize, finished.renderSize(shortSide: 540))
        XCTAssertEqual(built.videoComposition.renderSize, finished.renderSize(shortSide: 540))
        XCTAssertEqual(built.structureKey, CompositionBuilder.structureKey(for: finished))
        XCTAssertNotNil(built.audioMix, "A project with music and voice-overs needs an audio mix")
        XCTAssertFalse(built.composition.tracks(withMediaType: .video).isEmpty)
        XCTAssertFalse(built.composition.tracks(withMediaType: .audio).isEmpty)
        print("SAJILO-TEST: every-feature build: \(built.composition.tracks.count) tracks, "
              + "\(built.videoComposition.instructions.count) instructions, \(String(format: "%.2f", built.duration)) s, "
              + "\(Int(built.renderSize.width))x\(Int(built.renderSize.height))")

        let log = TestValidationLog()
        let valid = testValidate(built.videoComposition, asset: built.composition, log: log)
        if !log.problems.isEmpty {
            print("SAJILO-TEST: validation problems: \(log.problems.joined(separator: "; "))")
        }
        XCTAssertTrue(valid, "The video composition is not valid: \(log.problems.joined(separator: "; "))")

        let item = built.makePlayerItem()
        XCTAssertNotNil(item.videoComposition)

        // A few finished frames through the real compositor, without an export.
        let moments: [(String, Double)] = [
            ("start", 0.1),
            ("split", 2.0),
            ("slow", cleanMiddle(of: layout.segments[2])),
            ("transition", layout.segments[3].start + layout.segments[3].transitionIn / 2),
            ("photo", cleanMiddle(of: layout.segments[3])),
            ("end", layout.total - 0.1)
        ]
        for (name, time) in moments {
            let picture = await Thumbnailer.projectFrame(project: finished, mediaFolder: folder, at: time, shortSide: 360)
            let frame = try XCTUnwrap(try XCTUnwrap(picture, "No frame at \(name)").cgImage)
            XCTAssertEqual(frame.width, 360)
            XCTAssertEqual(frame.height, 360)
            saveShot(frame, "everything-\(name)")
        }
    }

    // MARK: - Orientation, checked without eyes

    func testPicturesAreUpright() async throws {
        try copySample("sample_portrait.mov", as: "p.mov")
        try copySample("sample_landscape.mp4", as: "l.mp4")
        try copySample("sample_photo_exif6.jpg", as: "turned.jpg")
        try copySample("sample_photo.jpg", as: "plain.jpg")

        // Each clip alone on a canvas of its own shape, so it fills the frame exactly.
        let portrait = try await MediaProbe.videoClip(fileName: "p.mov", mediaFolder: folder)
        let landscape = try await MediaProbe.videoClip(fileName: "l.mp4", mediaFolder: folder)
        let turned = try MediaProbe.photoClip(fileName: "turned.jpg", mediaFolder: folder)
        let plain = try MediaProbe.photoClip(fileName: "plain.jpg", mediaFolder: folder)

        let cases: [(name: String, clip: Clip, canvas: CanvasFormat, width: Int, height: Int)] = [
            ("portrait-video", portrait, .vertical, 360, 640),
            ("landscape-video", landscape, .wide, 640, 360),
            ("exif-photo", turned, .original, 360, 480),
            ("plain-photo", plain, .original, 480, 360)
        ]
        for entry in cases {
            var project = Project(name: entry.name)
            project.clips = [entry.clip]
            project.canvas = entry.canvas
            project.background = .black
            let finished = project
            let picture = await Thumbnailer.projectFrame(project: finished, mediaFolder: folder, at: 1.0, shortSide: 360)
            let frame = try XCTUnwrap(try XCTUnwrap(picture, "No frame for \(entry.name)").cgImage)
            XCTAssertEqual(frame.width, entry.width, "\(entry.name): wrong frame width")
            XCTAssertEqual(frame.height, entry.height, "\(entry.name): wrong frame height")
            saveShot(frame, "upright-\(entry.name)")
            assertRedTopBlueBottom(frame, "rendered \(entry.name)")
            assertNotFlat(frame, "rendered \(entry.name)")
        }

        // The user's own half turn puts the blue band on top: the check above is not passing by accident.
        var upsideDown = portrait
        upsideDown.rotation = 2
        var flipped = Project(name: "flipped")
        flipped.clips = [upsideDown]
        flipped.canvas = .vertical
        let finishedFlipped = flipped
        let flippedPicture = await Thumbnailer.projectFrame(project: finishedFlipped, mediaFolder: folder, at: 1.0, shortSide: 360)
        let flippedFrame = try XCTUnwrap(try XCTUnwrap(flippedPicture, "No frame for the half turn").cgImage)
        saveShot(flippedFrame, "upright-control-half-turn")
        let grid = try XCTUnwrap(TestPixelGrid(image: flippedFrame))
        let top = grid.average(x0: 0.25, x1: 0.75, y0: 0.02, y1: 0.09)
        let bottom = grid.average(x0: 0.25, x1: 0.75, y0: 0.91, y1: 0.98)
        XCTAssertTrue(top.b > top.r + 60, "After a half turn the blue band must be on top")
        XCTAssertTrue(bottom.r > bottom.b + 60, "After a half turn the red band must be at the bottom")
    }

    // MARK: - Real exports

    /// Wide canvas, small quality: 2 videos and 1 photo with a filter, adjustments, a quarter turn, double
    /// speed, a trim, text and a sticker, looping music, a voice-over and a dissolve.
    func testExportWideWithEveryFeature() async throws {
        try copySample("sample_landscape.mp4", as: "a.mp4")
        try copySample("sample_portrait.mov", as: "b.mov")
        try copySample("sample_photo.jpg", as: "c.jpg")

        var first = try await MediaProbe.videoClip(fileName: "a.mp4", mediaFolder: folder)
        first.filter = .vivid
        first.brightness = 0.2
        first.contrast = 0.1
        var second = try await MediaProbe.videoClip(fileName: "b.mov", mediaFolder: folder)
        second.trimStart = 0.5
        second.trimEnd = 2.5
        second.speed = 2
        second.rotation = 1
        second.volume = 0.5
        var third = try MediaProbe.photoClip(fileName: "c.jpg", mediaFolder: folder)
        third.photoDuration = 2
        third.saturation = -0.3

        var project = Project(name: "Wide")
        project.clips = [first, second, third]
        project.canvas = .wide
        project.background = .blur
        project.transition = .dissolve
        project.overlays = [
            TextOverlay(text: "Sajilo Video", style: .boxed, size: 0.07, x: 0.5, y: 0.82),
            TextOverlay(text: "नमस्ते", style: .banner, size: 0.08, x: 0.5, y: 0.3, start: 1, duration: 2.5),
            TextOverlay(kind: .sticker, text: starSticker(), size: 0.2, x: 0.85, y: 0.3, start: 0.5, duration: 4)
        ]
        let musicFile = await makeSound(from: "sample_landscape.mp4", named: "music")
        project.music = MusicTrack(fileName: try XCTUnwrap(musicFile), title: "Tone", volume: 0.4,
                                   startOffset: 0.2, loops: true)
        let voiceFile = await makeSound(from: "sample_portrait.mov", named: "voice")
        project.voiceOvers = [VoiceOver(fileName: try XCTUnwrap(voiceFile), start: 0.5, duration: 1.5, volume: 1)]
        let finished = project

        XCTAssertEqual(finished.renderSize(shortSide: ExportQuality.small.shortSide), CGSize(width: 1280, height: 720))
        let output = try await runExport(finished, quality: .small, name: "wide")
        try await checkExport(at: output, project: finished, quality: .small, name: "wide")

        // The photo sits on a blurred background here: look at it too.
        let photoTime = cleanMiddle(of: finished.layout.segments[2])
        let photoFrame = try await decodeFrame(of: output, at: photoTime)
        saveShot(photoFrame, "export-wide-photo")
        assertNotFlat(photoFrame, "export wide photo frame")
    }

    /// Upright canvas, high quality: a portrait video and an EXIF photo that fill the frame (so their
    /// orientation can be checked in the finished file), then a landscape video at double speed.
    func testExportVerticalKeepsPicturesUpright() async throws {
        try copySample("sample_portrait.mov", as: "a.mov")
        try copySample("sample_photo_exif6.jpg", as: "b.jpg")
        try copySample("sample_landscape.mp4", as: "c.mp4")

        let first = try await MediaProbe.videoClip(fileName: "a.mov", mediaFolder: folder)
        var second = try MediaProbe.photoClip(fileName: "b.jpg", mediaFolder: folder)
        second.photoDuration = 2
        second.fill = true
        var third = try await MediaProbe.videoClip(fileName: "c.mp4", mediaFolder: folder)
        third.speed = 2
        third.mirrored = true
        third.filter = .warm
        third.warmth = 0.3

        var project = Project(name: "Vertical")
        project.clips = [first, second, third]
        project.canvas = .vertical
        project.background = .black
        project.transition = .slide
        // Overlays stay away from the top and bottom bands that the orientation check reads.
        project.overlays = [
            TextOverlay(text: "नमस्ते", style: .yellow, size: 0.08, x: 0.5, y: 0.5, start: 0.5, duration: 3),
            TextOverlay(kind: .sticker, text: starSticker(), size: 0.2, x: 0.8, y: 0.3)
        ]
        let musicFile = await makeSound(from: "sample_landscape.mp4", named: "music")
        project.music = MusicTrack(fileName: try XCTUnwrap(musicFile), title: "Tone", volume: 0.5, startOffset: 0, loops: true)
        let finished = project
        let layout = finished.layout

        XCTAssertEqual(finished.renderSize(shortSide: ExportQuality.high.shortSide), CGSize(width: 1080, height: 1920))
        let output = try await runExport(finished, quality: .high, name: "vertical")
        try await checkExport(at: output, project: finished, quality: .high, name: "vertical")

        let videoFrame = try await decodeFrame(of: output, at: cleanMiddle(of: layout.segments[0]))
        saveShot(videoFrame, "export-vertical-portrait-video")
        assertRedTopBlueBottom(videoFrame, "exported portrait video")

        let photoFrame = try await decodeFrame(of: output, at: cleanMiddle(of: layout.segments[1]))
        saveShot(photoFrame, "export-vertical-exif-photo")
        assertRedTopBlueBottom(photoFrame, "exported EXIF 6 photo")

        let lastFrame = try await decodeFrame(of: output, at: cleanMiddle(of: layout.segments[2]))
        saveShot(lastFrame, "export-vertical-landscape-video")
        assertNotFlat(lastFrame, "export vertical landscape frame")
    }

    func testExportCanBeCancelled() async throws {
        try copySample("sample_landscape.mp4", as: "a.mp4")
        let clip = try await MediaProbe.videoClip(fileName: "a.mp4", mediaFolder: folder)
        var project = Project(name: "Cancel")
        project.clips = [clip]
        let finished = project
        let mediaFolder: URL = folder
        let output = mediaFolder.appendingPathComponent("out-cancel.mp4")

        let task = Task {
            try await VideoExporter.export(project: finished, mediaFolder: mediaFolder, quality: .high, to: output,
                                           progress: { _ in })
        }
        task.cancel()
        var sawCancelled = false
        do {
            try await task.value
        } catch let error as EngineError {
            if case .cancelled = error { sawCancelled = true }
        } catch {
            sawCancelled = error is CancellationError
        }
        XCTAssertTrue(sawCancelled, "A cancelled export must throw EngineError.cancelled")
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path), "A cancelled export must leave no file")
    }

    // MARK: - Diagnostic (never fails)

    /// How do the fixed-size presets treat an upright picture? Prints what comes out.
    func testDiagnosticPresetsOnPortraitCanvas() async {
        do {
            try copySample("sample_portrait.mov", as: "p.mov")
            let clip = try await MediaProbe.videoClip(fileName: "p.mov", mediaFolder: folder)
            var project = Project(name: "Diagnostic")
            project.clips = [clip]
            project.canvas = .vertical
            let finished = project
            let built = try await CompositionBuilder.build(project: finished, mediaFolder: folder,
                                                           options: RenderOptions.export(.high))
            print("SAJILO-TEST: diagnostic render size \(Int(built.renderSize.width))x\(Int(built.renderSize.height))")

            let presets: [(String, String)] = [
                ("1920x1080", AVAssetExportPreset1920x1080),
                ("1280x720", AVAssetExportPreset1280x720),
                ("960x540", AVAssetExportPreset960x540)
            ]
            for (label, preset) in presets {
                let output = folder.appendingPathComponent("diagnostic-\(label).mp4")
                do {
                    try await exportDirectly(built, preset: preset, to: output)
                    let asset = AVURLAsset(url: output)
                    let tracks = try await asset.loadTracks(withMediaType: .video)
                    var sizeText = "no video track"
                    if let track = tracks.first {
                        let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
                        sizeText = "\(Int(size.width))x\(Int(size.height)) pixels"
                        if !transform.isIdentity { sizeText += " (with a rotation tag)" }
                    }
                    let time = try await asset.load(.duration)
                    print("SAJILO-TEST: diagnostic preset \(label) on a 1080x1920 canvas: \(sizeText), "
                          + "\(fileSize(output)) bytes, \(String(format: "%.2f", time.seconds)) s")
                    saveMovie(output, "diagnostic-\(label)")
                } catch {
                    print("SAJILO-TEST: diagnostic preset \(label) failed: \(error)")
                }
            }
        } catch {
            print("SAJILO-TEST: diagnostic could not be set up: \(error)")
        }
    }

    private func exportDirectly(_ built: BuiltComposition, preset: String, to output: URL) async throws {
        guard let session = AVAssetExportSession(asset: built.composition, presetName: preset) else {
            throw EngineError.exportFailed("No export session for \(preset)")
        }
        session.videoComposition = built.videoComposition
        session.audioMix = built.audioMix
        session.outputURL = output
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.audioTimePitchAlgorithm = .spectral
        try await withTimeLimit(seconds: 180) {
            try await SajiloExportRunner.run(session, failureText: "The diagnostic export failed")
        }
    }
}
