import AVFoundation
import XCTest
@testable import Sajilo

// Version 1.4, "fast and smooth": the builder keeps the files it opened between builds, so a change to
// the video does not open every file again. These tests check that a build served from what is kept
// gives the same video, that forgetting everything is harmless, and that what is kept never hides a
// file that is gone or was written again. No test here needs the network or depends on timing.

final class SourceShelfTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-shelf-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        folder = url
    }

    override func tearDownWithError() throws {
        // Nothing of this test stays behind for the next one.
        CompositionBuilder.forgetSources()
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

    /// Two videos and a photo with a soft blend between them, a text, and a bundled tune when there is one:
    /// video files, the black carrier of the photo and a sound file all go through what is kept.
    private func mixedProject() async throws -> Project {
        try copySample("sample_landscape.mp4", as: "first.mp4")
        try copySample("sample_portrait.mov", as: "second.mov")
        try copySample("sample_photo.jpg", as: "third.jpg")
        let first = try await MediaProbe.videoClip(fileName: "first.mp4", mediaFolder: folder)
        let second = try await MediaProbe.videoClip(fileName: "second.mov", mediaFolder: folder)
        var third = try MediaProbe.photoClip(fileName: "third.jpg", mediaFolder: folder)
        third.photoDuration = 2

        var project = Project(name: "Shelf")
        project.clips = [first, second, third]
        project.transition = .dissolve
        project.overlays = [TextOverlay(text: "Namaste", style: .boxed)]
        if let tune = BuiltInMusic.all.first, BuiltInMusic.url(forID: tune.id) != nil {
            project.music = MusicTrack(builtInID: tune.id, title: tune.titleEN, volume: 0.4)
        }
        return project
    }

    /// Builds for export and reports the file name a refused build names, or what else happened.
    private func refusedFile(_ project: Project, mediaFolder: URL) async -> (name: String?, problem: String) {
        do {
            _ = try await CompositionBuilder.build(project: project, mediaFolder: mediaFolder,
                                                   options: RenderOptions.export(.small))
            return (nil, "the build did not throw")
        } catch let error as EngineError {
            if case .missingMedia(let name) = error {
                return (name, "")
            }
            return (nil, "the build threw \(error)")
        } catch {
            return (nil, "the build threw \(error)")
        }
    }

    // MARK: - The same video from what is kept

    /// (a) The second build of the same project is served from what the first one opened, and it is
    /// the same video. (b) After everything is forgotten a third build still works.
    func testBuildingAgainGivesTheSameVideo() async throws {
        let project = try await mixedProject()
        let mediaFolder: URL = folder
        let videoFile = mediaFolder.appendingPathComponent("first.mp4")
        let carrierFile = try XCTUnwrap(Bundle.main.url(forResource: "carrier", withExtension: "mp4"))

        // The control: the video of this test (its folder is new) is not kept before its first build.
        CompositionBuilder.forgetSources()
        XCTAssertFalse(CompositionBuilder.keepsSource(at: videoFile), "Nothing may be kept before the first build")

        let first = try await CompositionBuilder.build(project: project, mediaFolder: mediaFolder,
                                                       options: RenderOptions.preview)
        XCTAssertEqual(first.duration, project.layout.total, accuracy: 0.05)
        XCTAssertTrue(CompositionBuilder.keepsSource(at: videoFile), "The first build must keep the video it opened")
        XCTAssertTrue(CompositionBuilder.keepsSource(at: carrierFile), "The first build must keep the carrier of the photo")

        let second = try await CompositionBuilder.build(project: project, mediaFolder: mediaFolder,
                                                        options: RenderOptions.preview)
        XCTAssertEqual(second.duration, first.duration, accuracy: 0.0001)
        XCTAssertEqual(second.videoComposition.instructions.count, first.videoComposition.instructions.count)
        XCTAssertEqual(second.composition.duration.seconds, first.composition.duration.seconds, accuracy: 0.0001)
        XCTAssertEqual(second.composition.tracks(withMediaType: .video).count,
                       first.composition.tracks(withMediaType: .video).count)
        XCTAssertEqual(second.composition.tracks(withMediaType: .audio).count,
                       first.composition.tracks(withMediaType: .audio).count)
        XCTAssertEqual(second.structureKey, first.structureKey)
        XCTAssertEqual(second.audioMix == nil, first.audioMix == nil)
        print("SAJILO-TEST: shelf: \(first.videoComposition.instructions.count) instructions, "
              + "\(first.composition.tracks.count) tracks, \(String(format: "%.2f", first.duration)) s, twice the same")

        // Files that were kept still hand out real frames: one from a video, one from the photo.
        let videoPicture = await Thumbnailer.projectFrame(project: project, mediaFolder: mediaFolder,
                                                          at: 1.0, shortSide: 180)
        XCTAssertNotNil(videoPicture, "No frame from a video that was kept")
        let photoPicture = await Thumbnailer.projectFrame(project: project, mediaFolder: mediaFolder,
                                                          at: first.duration - 0.5, shortSide: 180)
        XCTAssertNotNil(photoPicture, "No frame from the photo on a carrier that was kept")

        // (b) Forgetting everything is harmless: the next build opens the files again.
        CompositionBuilder.forgetSources()
        XCTAssertFalse(CompositionBuilder.keepsSource(at: videoFile), "Forgetting must let go of the video")

        let third = try await CompositionBuilder.build(project: project, mediaFolder: mediaFolder,
                                                       options: RenderOptions.preview)
        XCTAssertEqual(third.duration, first.duration, accuracy: 0.0001)
        XCTAssertEqual(third.videoComposition.instructions.count, first.videoComposition.instructions.count)
        XCTAssertTrue(CompositionBuilder.keepsSource(at: videoFile), "The build after forgetting must keep the video again")
    }

    // MARK: - What is kept never hides a lost file

    /// (c) A piece whose file is deleted after a first good build is refused for saving, by name.
    func testALostFileIsNotServedFromWhatIsKept() async throws {
        try copySample("sample_landscape.mp4", as: "stays.mp4")
        try copySample("sample_portrait.mov", as: "goes.mov")
        let stays = try await MediaProbe.videoClip(fileName: "stays.mp4", mediaFolder: folder)
        let goes = try await MediaProbe.videoClip(fileName: "goes.mov", mediaFolder: folder)
        var project = Project(name: "Lost later")
        project.clips = [stays, goes]
        let finished = project
        let mediaFolder: URL = folder
        let lostFile = mediaFolder.appendingPathComponent("goes.mov")

        // The control: with both files there, the very same video is built for saving, and both are kept.
        let whole = try await CompositionBuilder.build(project: finished, mediaFolder: mediaFolder,
                                                       options: RenderOptions.export(.small))
        XCTAssertEqual(whole.duration, finished.layout.total, accuracy: 0.05)
        XCTAssertTrue(CompositionBuilder.keepsSource(at: lostFile), "The first build must keep the file that goes later")

        try FileManager.default.removeItem(at: lostFile)
        XCTAssertFalse(CompositionBuilder.keepsSource(at: lostFile), "A file that is gone must not be served")

        let refused = await refusedFile(finished, mediaFolder: mediaFolder)
        XCTAssertEqual(refused.name, "goes.mov",
                       "Saving after the file was deleted must throw EngineError.missingMedia: \(refused.problem)")

        // The editor stays forgiving: the lost piece keeps its time.
        let preview = try await CompositionBuilder.build(project: finished, mediaFolder: mediaFolder,
                                                         options: RenderOptions.preview)
        XCTAssertEqual(preview.duration, whole.duration, accuracy: 0.05)

        // And once the file is back, saving works again.
        try copySample("sample_portrait.mov", as: "goes.mov")
        let again = try await CompositionBuilder.build(project: finished, mediaFolder: mediaFolder,
                                                       options: RenderOptions.export(.small))
        XCTAssertEqual(again.duration, whole.duration, accuracy: 0.05)
    }

    /// A file that was written again under the same name is opened anew, not taken from what is kept.
    func testAFileWrittenAgainIsOpenedAnew() async throws {
        try copySample("sample_green.mp4", as: "piece.mp4")
        var clip = try await MediaProbe.videoClip(fileName: "piece.mp4", mediaFolder: folder)
        // Two seconds: both the file of now and the one that replaces it are longer than that.
        clip.trimEnd = min(clip.trimEnd, 2)
        var project = Project(name: "Written again")
        project.clips = [clip]
        let finished = project
        let mediaFolder: URL = folder
        let file = mediaFolder.appendingPathComponent("piece.mp4")

        let before = try await CompositionBuilder.build(project: finished, mediaFolder: mediaFolder,
                                                        options: RenderOptions.preview)
        XCTAssertTrue(CompositionBuilder.keepsSource(at: file), "The first build must keep the file")

        // Another video (another size on the disk) takes the place of the file.
        try copySample("sample_landscape.mp4", as: "piece.mp4")
        XCTAssertFalse(CompositionBuilder.keepsSource(at: file), "A file that was written again must not be served")

        let after = try await CompositionBuilder.build(project: finished, mediaFolder: mediaFolder,
                                                       options: RenderOptions.preview)
        XCTAssertEqual(after.duration, before.duration, accuracy: 0.05)
        XCTAssertTrue(CompositionBuilder.keepsSource(at: file), "The new file must be kept in its turn")
    }
}
