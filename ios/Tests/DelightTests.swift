import AVFoundation
import CoreImage
import XCTest
@testable import Sajilo

// Version 1.5, the polish round: every second photo steps back instead of coming closer, and the opening
// and closing words of a style stand on a soft dark veil, with larger letters on a wide video. These
// tests check the numbers behind that. No test here renders a frame, needs the network or depends on timing.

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
}
