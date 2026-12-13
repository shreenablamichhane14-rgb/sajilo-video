import AVFoundation
import CoreGraphics
import CoreImage
import UIKit
import XCTest
@testable import Sajilo

// Version 1.5, the polish round: every second photo steps back instead of coming closer, and the opening
// and closing words of a style stand on a soft dark veil, with larger letters on a wide video. These
// tests check the numbers behind that. Since 1.6 also the pictures on the style tiles: her first clip in
// each style's look with its moving effect. The only pictures drawn here are those small tile pictures;
// no test renders a video frame, needs the network or depends on timing.

final class DelightTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-delight-" + UUID().uuidString, isDirectory: true)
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

    // MARK: Helpers

    /// Copies a sample from the app bundle into this test's media folder under the clip's file name.
    private func copySample(_ resource: String, as fileName: String) throws {
        let name = resource as NSString
        let found = Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension)
        let source = try XCTUnwrap(found, "The sample \(resource) is missing from the app bundle")
        let target = folder.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.copyItem(at: source, to: target)
    }

    /// One video of 8 seconds with the given upright size: long enough for opening and closing words.
    private func oneVideoProject(_ name: String, width: Double, height: Double) -> Project {
        var project = Project(name: name)
        project.clips = [Clip(kind: .video, fileName: "a.mp4", sourceDuration: 8,
                              displayWidth: width, displayHeight: height, hasAudio: true)]
        return project
    }

    /// The opening and closing words a style put on a video.
    private func styleWords(of project: Project) -> [TextOverlay] {
        return project.overlays.filter { $0.fromTemplate && $0.kind == OverlayKind.text }
    }

    // MARK: - The veil behind a style's words

    /// No veil before and after the time of the words, a veil that rises to the whole and falls again
    /// while they show, and never any veil behind a text that does not ask for one. Then: which texts
    /// ask for one.
    func testTheVeilComesAndGoesWithTheWordsOfAStyle() async {
        // Words in the middle of a video: they fade in and out, and so does the veil, over 0.8 s.
        let middle = RenderOverlay(image: CIImage.empty(), start: 2, end: 6,
                                   fadesIn: true, fadesOut: true, dims: true)
        XCTAssertEqual(middle.veil(at: 1.0), 0, accuracy: 0.0001, "No veil before the words")
        XCTAssertEqual(middle.veil(at: 2.0), 0, accuracy: 0.0001, "The veil starts from nothing")
        XCTAssertEqual(middle.veil(at: 2.4), 0.5, accuracy: 0.001, "Half the veil after 0.4 s")
        XCTAssertGreaterThan(middle.veil(at: 2.6), middle.veil(at: 2.2), "The veil must rise")
        XCTAssertEqual(middle.veil(at: 2.8), 1, accuracy: 0.001, "The whole veil after 0.8 s")
        XCTAssertEqual(middle.veil(at: 4.0), 1, accuracy: 0.0001, "The whole veil while the words stay")
        XCTAssertEqual(middle.veil(at: 5.6), 0.5, accuracy: 0.001, "Half the veil 0.4 s before the end")
        XCTAssertEqual(middle.veil(at: 6.0), 0, accuracy: 0.0001, "No veil when the words end")
        XCTAssertEqual(middle.veil(at: 7.0), 0, accuracy: 0.0001, "No veil after the words")

        // Opening words begin with the video: the veil is there from the first frame and only goes.
        let opening = RenderOverlay(image: CIImage.empty(), start: 0, end: 3.5,
                                    fadesIn: false, fadesOut: true, dims: true)
        XCTAssertEqual(opening.veil(at: 0.0), 1, accuracy: 0.0001, "The whole veil on the first frame")
        XCTAssertEqual(opening.veil(at: 3.1), 0.5, accuracy: 0.001, "Half the veil 0.4 s before the end")
        XCTAssertEqual(opening.veil(at: 4.0), 0, accuracy: 0.0001, "No veil after the opening words")

        // The control: the very same text without `dims` never gives a veil, though it shows fully.
        let own = RenderOverlay(image: CIImage.empty(), start: 2, end: 6,
                                fadesIn: true, fadesOut: true, dims: false)
        let times: [Double] = [0.0, 2.0, 2.4, 2.8, 4.0, 5.6, 6.0, 7.0]
        for time in times {
            XCTAssertEqual(own.veil(at: time), 0, accuracy: 0.0001, "No veil at \(time) s behind her own text")
        }
        XCTAssertEqual(own.opacity(at: 4.0), 1, accuracy: 0.0001, "Her own text itself is fully shown")

        // Which texts ask for a veil, as the builder decides it: the opening words of a style do, her
        // own text of the same length does not, and neither does a sticker that a style put there.
        let asked: [TextOverlay] = [
            TextOverlay(text: "Namaste", start: 0, duration: 3.5, fromTemplate: true),
            TextOverlay(text: "Namaste", start: 0, duration: 3.5),
            TextOverlay(kind: .sticker, text: "*", size: 0.2, x: 0.5, y: 0.5, start: 0, duration: 3.5,
                        fromTemplate: true)
        ]
        let canvas = CGSize(width: 320, height: 240)
        let made: [RenderOverlay] = await OverlayRenderer.renderAll(asked, canvas: canvas, total: 20)
        XCTAssertEqual(made.count, 3, "Each of the three must be drawn")
        let withVeil: [Bool] = made.map { $0.dims }
        XCTAssertEqual(withVeil, [true, false, false], "Only the words of a style dim the picture")
    }

    // MARK: - Larger letters on a wide video

    /// A style writes its words larger on a wide video and as large as before on an upright or square
    /// one, and the same style a second time changes nothing on either.
    func testTheWordsOfAStyleAreLargerOnAWideVideo() throws {
        let template = try XCTUnwrap(TemplateLibrary.template(id: "birthday"), "The style birthday is missing")
        XCTAssertGreaterThan(VideoTemplate.wideWordsSize, VideoTemplate.wordsSize)

        // Filmed sideways, 16:9.
        var wide = oneVideoProject("Wide", width: 1920, height: 1080)
        template.apply(to: &wide)
        let wideWords = styleWords(of: wide)
        XCTAssertEqual(wideWords.count, 2, "An 8 second video gets opening and closing words")
        for words in wideWords {
            XCTAssertEqual(words.size, VideoTemplate.wideWordsSize, accuracy: 0.0001, "Wide: \(words.text)")
        }

        // Filmed upright, 9:16: the size the words always had.
        var tall = oneVideoProject("Tall", width: 1080, height: 1920)
        template.apply(to: &tall)
        let tallWords = styleWords(of: tall)
        XCTAssertEqual(tallWords.count, 2, "An 8 second video gets opening and closing words")
        for words in tallWords {
            XCTAssertEqual(words.size, VideoTemplate.wordsSize, accuracy: 0.0001, "Upright: \(words.text)")
        }

        // A square shape chosen for the wide video: not wide any more when the style is put on.
        var square = oneVideoProject("Square", width: 1920, height: 1080)
        square.canvas = .square
        template.apply(to: &square)
        for words in styleWords(of: square) {
            XCTAssertEqual(words.size, VideoTemplate.wordsSize, accuracy: 0.0001, "Square: \(words.text)")
        }

        // The same style once more finds the same shape, so nothing changes.
        var wideAgain = wide
        template.apply(to: &wideAgain)
        XCTAssertEqual(wideAgain, wide, "The same style a second time must change nothing on a wide video")
        var tallAgain = tall
        template.apply(to: &tallAgain)
        XCTAssertEqual(tallAgain, tall, "The same style a second time must change nothing on an upright video")
    }

    // MARK: - Every second photo steps back

    /// The builder numbers the photos of a video 0, 1, 2 in their order. The compositor lets the even
    /// ones come closer and the odd ones step back.
    func testThreePhotosAreNumberedInTheirOrder() async throws {
        let names: [String] = ["one.jpg", "two.jpg", "three.jpg"]
        var clips: [Clip] = []
        for name in names {
            try copySample("sample_photo.jpg", as: name)
            var photo = try MediaProbe.photoClip(fileName: name, mediaFolder: folder)
            photo.photoDuration = 1
            clips.append(photo)
        }
        var project = Project(name: "Three photos")
        project.clips = clips
        let finished = project

        let built = try await CompositionBuilder.build(project: finished, mediaFolder: folder,
                                                       options: RenderOptions.preview)
        XCTAssertEqual(built.duration, finished.layout.total, accuracy: 0.05)

        // What the compositor is handed: the photo layers of every stretch of the video, by their clip.
        var numbers: [UUID: Int] = [:]
        for entry in built.videoComposition.instructions {
            guard let instruction = entry as? RenderInstruction else { continue }
            for layer in instruction.layers where layer.kind == .photo {
                numbers[layer.clip.id] = layer.photoIndex
            }
        }
        XCTAssertEqual(numbers.count, 3, "Every photo must reach the compositor as a photo layer")
        XCTAssertEqual(numbers[clips[0].id] ?? -1, 0, "The first photo comes closer")
        XCTAssertEqual(numbers[clips[1].id] ?? -1, 1, "The second photo steps back")
        XCTAssertEqual(numbers[clips[2].id] ?? -1, 2, "The third photo comes closer again")
    }

    // MARK: - The pictures on the style tiles

    /// A small still with something in it, as a photo has: a sky, a field, a sun and a red house.
    private func tileStill() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 240), format: format)
        return renderer.image { context in
            UIColor(red: 0.45, green: 0.62, blue: 0.85, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 320, height: 140))
            UIColor(red: 0.35, green: 0.55, blue: 0.25, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 140, width: 320, height: 100))
            UIColor(red: 0.98, green: 0.88, blue: 0.55, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 220, y: 24, width: 60, height: 60))
            UIColor(red: 0.78, green: 0.25, blue: 0.22, alpha: 1).setFill()
            context.fill(CGRect(x: 60, y: 96, width: 80, height: 96))
        }
    }

    /// The red, green, blue and alpha bytes of a picture, drawn at its own pixel size.
    private func channels(of image: UIImage) throws -> (width: Int, height: Int, values: [UInt8]) {
        let picture: CGImage = try XCTUnwrap(image.cgImage, "The picture has no pixels")
        let width: Int = picture.width
        let height: Int = picture.height
        var values: [UInt8] = [UInt8](repeating: 0, count: width * height * 4)
        let space: CGColorSpace = CGColorSpaceCreateDeviceRGB()
        let info: UInt32 = CGImageAlphaInfo.premultipliedLast.rawValue
        let drawn: Bool = values.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: info) else { return false }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        XCTAssertTrue(drawn, "The picture could not be read")
        return (width: width, height: height, values: values)
    }

    /// How far apart two pictures of the same size are: the mean difference of red, green and blue, from
    /// 0 (the very same) to 1.
    private func difference(_ first: UIImage, _ second: UIImage) throws -> Double {
        let one = try channels(of: first)
        let two = try channels(of: second)
        XCTAssertEqual(one.width, two.width, "Both pictures must be of one size")
        XCTAssertEqual(one.height, two.height, "Both pictures must be of one size")
        guard one.values.count == two.values.count, one.values.count >= 4 else { return 0 }
        var sum: Double = 0
        var index: Int = 0
        while index + 3 < one.values.count {
            sum += abs(Double(one.values[index]) - Double(two.values[index]))
            sum += abs(Double(one.values[index + 1]) - Double(two.values[index + 1]))
            sum += abs(Double(one.values[index + 2]) - Double(two.values[index + 2]))
            index += 4
        }
        let pixels: Double = Double(one.values.count / 4)
        return sum / (pixels * 3 * 255)
    }

    private func saveTileShot(_ image: UIImage, _ name: String) {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty,
              let data = image.jpegData(compressionQuality: 0.9) else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent("gallery-styles-\(name).jpg"))
    }

    /// Every style tile shows the same still in the style's own look with its own moving effect: a picture
    /// of the tile's size, clearly unlike the plain picture of "No style", and unlike every other style that
    /// shares its look. "Simple" moves nothing and is only checked for its size.
    func testEveryStyleTileShowsItsOwnPicture() throws {
        let still = tileStill()
        let rect: CGRect = TemplateTileArt.canvasRect
        let plain = try XCTUnwrap(TemplateTileArt.plainPicture(on: still), "The plain picture of No style")
        let plainPixels: CGImage = try XCTUnwrap(plain.cgImage)
        XCTAssertEqual(plainPixels.width, Int(rect.width))
        XCTAssertEqual(plainPixels.height, Int(rect.height))
        saveTileShot(plain, "plain")

        var pictures: [String: UIImage] = [:]
        for template in TemplateLibrary.all {
            let picture = try XCTUnwrap(TemplateTileArt.picture(for: template, on: still), "\(template.id): no picture")
            let pixels: CGImage = try XCTUnwrap(picture.cgImage, template.id)
            XCTAssertEqual(pixels.width, Int(rect.width), template.id)
            XCTAssertEqual(pixels.height, Int(rect.height), template.id)
            pictures[template.id] = picture
            saveTileShot(picture, template.id)
        }

        // The control: the same style drawn a second time is the very same picture, so a difference
        // below comes from the style and not from the drawing.
        let birthday = try XCTUnwrap(TemplateLibrary.template(id: "birthday"))
        let firstDrawing = try XCTUnwrap(pictures["birthday"])
        let secondDrawing = try XCTUnwrap(TemplateTileArt.picture(for: birthday, on: still))
        let same: Double = try difference(firstDrawing, secondDrawing)
        XCTAssertEqual(same, 0, accuracy: 0.0001, "The same style must give the same picture")

        for template in TemplateLibrary.all where template.id != "simple" {
            let picture = try XCTUnwrap(pictures[template.id])
            let apart: Double = try difference(picture, plain)
            XCTAssertGreaterThan(apart, 0.02, "\(template.id): its tile must look unlike the plain picture")
        }

        // Styles with the same look are told apart by their moving effect.
        let styles: [VideoTemplate] = TemplateLibrary.all
        var pairs: Int = 0
        for first in 0..<styles.count {
            for second in (first + 1)..<styles.count where styles[first].filter == styles[second].filter {
                let one = try XCTUnwrap(pictures[styles[first].id])
                let two = try XCTUnwrap(pictures[styles[second].id])
                let apart: Double = try difference(one, two)
                XCTAssertGreaterThan(apart, 0.002,
                                     "\(styles[first].id) and \(styles[second].id) must not look the same")
                pairs += 1
            }
        }
        XCTAssertGreaterThan(pairs, 0, "This test needs two styles with the same look")
    }

    /// The tiles get their pictures from her first clip, made one after another and kept: the Styles panel
    /// shows at once what the first question made, and nothing is made twice.
    @MainActor
    func testTheTilePicturesAreMadeFromTheFirstClipAndKept() async throws {
        try copySample("sample_photo.jpg", as: "first.jpg")
        let clip = try MediaProbe.photoClip(fileName: "first.jpg", mediaFolder: folder)
        var project = Project(name: "Tiles")
        project.clips = [clip]
        let source = project
        let key: String = TemplateTileArt.key(for: source)
        XCTAssertFalse(key.isEmpty)
        XCTAssertTrue(TemplateTileArt.keptPictures(for: key).isEmpty, "A new clip has no pictures yet")

        // The first question: one picture for every style, in the order of the tiles.
        let width: Int = Int(TemplateTileArt.canvasRect.width)
        var asked: [String] = []
        await TemplateTileArt.makeMissing(for: source, mediaFolder: folder, withPlain: false) { name, picture in
            asked.append(name)
            XCTAssertEqual(picture.cgImage?.width ?? 0, width, name)
        }
        XCTAssertEqual(asked, TemplateLibrary.all.map { $0.id })

        // The Styles panel afterwards: the styles are kept, only the plain picture of "No style" is made.
        var panel: [String] = []
        await TemplateTileArt.makeMissing(for: source, mediaFolder: folder, withPlain: true) { name, _ in
            panel.append(name)
        }
        XCTAssertEqual(panel, [TemplateTileArt.plainKey])
        XCTAssertEqual(TemplateTileArt.keptPictures(for: key).count, TemplateLibrary.all.count + 1)

        // Once more: everything is there, nothing is made.
        var again: [String] = []
        await TemplateTileArt.makeMissing(for: source, mediaFolder: folder, withPlain: true) { name, _ in
            again.append(name)
        }
        XCTAssertTrue(again.isEmpty)

        // Another first clip is another key, with no pictures yet.
        var other = source
        other.clips.insert(Clip(kind: .photo, fileName: "second.jpg", sourceDuration: 0,
                                displayWidth: 1200, displayHeight: 900, hasAudio: false), at: 0)
        XCTAssertNotEqual(TemplateTileArt.key(for: other), key)

        // A video without a clip, or whose first file is gone: no picture and no failure.
        var nothing: [String] = []
        await TemplateTileArt.makeMissing(for: Project(name: "Empty"), mediaFolder: folder, withPlain: true) { name, _ in
            nothing.append(name)
        }
        await TemplateTileArt.makeMissing(for: other, mediaFolder: folder, withPlain: true) { name, _ in
            nothing.append(name)
        }
        XCTAssertTrue(nothing.isEmpty)
        XCTAssertTrue(TemplateTileArt.keptPictures(for: TemplateTileArt.key(for: other)).isEmpty)
    }
}
