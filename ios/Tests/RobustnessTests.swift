import AVFoundation
import XCTest
@testable import Sajilo

// Version 1.3, "never leaves her stuck": a video with a piece whose file is gone still plays in the
// editor, but it is never saved with a hole in it; and the room a video takes on the phone is counted
// file by file. No test here needs the network or depends on timing.

final class RobustnessTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-robust-" + UUID().uuidString, isDirectory: true)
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

    /// A video of two pieces: a good one, and after it one whose file is not in the media folder.
    /// (A video in which no piece at all can be read is refused by every build: EngineTests checks that.)
    private func projectWithOneLostPiece() async throws -> Project {
        try copySample("sample_landscape.mp4", as: "good.mp4")
        let good = try await MediaProbe.videoClip(fileName: "good.mp4", mediaFolder: folder)
        let lost = Clip(kind: .video, fileName: "gone.mp4", sourceDuration: 3,
                        displayWidth: 640, displayHeight: 360, hasAudio: false)
        var project = Project(name: "Hole")
        project.clips = [good, lost]
        return project
    }

    // MARK: - A piece whose file is gone

    /// The editor stays forgiving: the lost piece keeps its time and shows as plain background.
    func testPreviewStillBuildsWithALostPiece() async throws {
        let project = try await projectWithOneLostPiece()
        XCTAssertFalse(RenderOptions.preview.failOnMissing, "The preview must stay forgiving")

        let built = try await CompositionBuilder.build(project: project, mediaFolder: folder,
                                                       options: RenderOptions.preview)
        XCTAssertEqual(built.duration, project.layout.total, accuracy: 0.05,
                       "The lost piece must keep its time in the preview")
        XCTAssertFalse(built.videoComposition.instructions.isEmpty)
    }

    /// Saving is not forgiving: the same video is refused, and the error names the lost file.
    func testSavingRefusesALostPiece() async throws {
        let project = try await projectWithOneLostPiece()
        XCTAssertTrue(RenderOptions.export(.small).failOnMissing, "Saving must refuse a lost piece")
        XCTAssertTrue(RenderOptions.export(.high).failOnMissing, "Saving must refuse a lost piece")

        var sawMissingMedia = false
        var namedFile = ""
        var otherProblem = ""
        do {
            _ = try await CompositionBuilder.build(project: project, mediaFolder: folder,
                                                   options: RenderOptions.export(.small))
            otherProblem = "the build did not throw"
        } catch let error as EngineError {
            if case .missingMedia(let name) = error {
                sawMissingMedia = true
                namedFile = name
            } else {
                otherProblem = "the build threw \(error)"
            }
        } catch {
            otherProblem = "the build threw \(error)"
        }
        XCTAssertTrue(sawMissingMedia, "Saving a video with a lost piece must throw EngineError.missingMedia: \(otherProblem)")
        XCTAssertEqual(namedFile, "gone.mp4")

        // The control: without the lost piece the very same video is built for saving.
        var whole = project
        whole.clips.removeLast()
        let finished = whole
        let built = try await CompositionBuilder.build(project: finished, mediaFolder: folder,
                                                       options: RenderOptions.export(.small))
        XCTAssertEqual(built.duration, finished.layout.total, accuracy: 0.05)
    }

    // MARK: - The room a video takes

    /// Laid out like a project folder: one file beside a `media` folder and one file inside it.
    func testBytesAddsUpTheFilesOfAFolder() throws {
        let media = folder.appendingPathComponent("media", isDirectory: true)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: 1_000).write(to: folder.appendingPathComponent("project.json"))
        try Data(repeating: 0x42, count: 2_500).write(to: media.appendingPathComponent("clip.bin"))

        let counted: Int64 = ProjectStore.bytes(in: folder)
        XCTAssertEqual(counted, 3_500, "The two files hold 1000 and 2500 bytes")

        let nothing: Int64 = ProjectStore.bytes(in: folder.appendingPathComponent("not-there", isDirectory: true))
        XCTAssertEqual(nothing, 0, "A folder that is not there takes no room")
    }
}
