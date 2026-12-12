import UIKit
import XCTest
@testable import Sajilo

// The stills that make the screens come up with their pictures in them: the read of the memory
// cache that never decodes (`Thumbnailer.cached`) and the cover picture kept beside a project.
// Every test works in a folder of its own, so the cache of another test can never answer for it.

final class StillsTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-stills-" + UUID().uuidString, isDirectory: true)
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

    /// Copies a sample from the app bundle into this test's folder under the clip's file name.
    private func copySample(_ resource: String, as fileName: String) throws {
        let name = resource as NSString
        let found = Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension)
        let source = try XCTUnwrap(found, "The sample \(resource) is missing from the app bundle")
        try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent(fileName))
    }

    private func subfolder(_ name: String) throws -> URL {
        let url = folder.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A plain picture of exactly `width` x `height` pixels: orange above, blue below.
    private func drawnPicture(width: Int, height: Int) -> UIImage {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height / 2))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2))
        }
    }

    // MARK: - The read that never decodes

    func testCachedGivesOnlyWhatWasMade() async throws {
        try copySample("sample_photo_exif6.jpg", as: "photo.jpg")
        try copySample("sample_portrait.mov", as: "p.mov")
        let mediaFolder: URL = folder
        let photo = try MediaProbe.photoClip(fileName: "photo.jpg", mediaFolder: mediaFolder)
        let video = try await MediaProbe.videoClip(fileName: "p.mov", mediaFolder: mediaFolder)

        // Nothing asked for these clips yet.
        XCTAssertNil(Thumbnailer.cached(for: photo, mediaFolder: mediaFolder, maxPixel: 320))
        XCTAssertNil(Thumbnailer.cached(for: video, mediaFolder: mediaFolder, maxPixel: 320))

        // The photo: after `image` was awaited, the same size is there without any work.
        let madePhoto = await Thumbnailer.image(for: photo, mediaFolder: mediaFolder, sourceTime: nil, maxPixel: 320)
        let photoPicture = try XCTUnwrap(madePhoto, "No still of the photo")
        let keptPhoto = try XCTUnwrap(Thumbnailer.cached(for: photo, mediaFolder: mediaFolder, maxPixel: 320),
                                      "The still that was just made must be in memory")
        XCTAssertEqual(keptPhoto.size, photoPicture.size)
        // Another size is another picture: it was never made.
        XCTAssertNil(Thumbnailer.cached(for: photo, mediaFolder: mediaFolder, maxPixel: 200))

        // The video: the plain call (its beginning, 320 pixels) is the one the film strip makes.
        let madeVideo = await Thumbnailer.image(for: video, mediaFolder: mediaFolder)
        let videoPicture = try XCTUnwrap(madeVideo, "No still of the video")
        let keptVideo = try XCTUnwrap(Thumbnailer.cached(for: video, mediaFolder: mediaFolder),
                                      "The still that was just made must be in memory")
        XCTAssertEqual(keptVideo.size, videoPicture.size)
        // Another moment of the same file was never made.
        XCTAssertNil(Thumbnailer.cached(for: video, mediaFolder: mediaFolder, sourceTime: 1.0, maxPixel: 320))

        // A still that may be a second off (the one the automatic edit judges light on) is a picture,
        // but it never stands in for the exact frame of that moment.
        let near = await Thumbnailer.image(for: video, mediaFolder: mediaFolder, sourceTime: 1.0,
                                           maxPixel: 320, tolerance: 1.0)
        XCTAssertNotNil(near, "No loose still of the video")
        XCTAssertNil(Thumbnailer.cached(for: video, mediaFolder: mediaFolder, sourceTime: 1.0, maxPixel: 320))

        // A clip whose file is gone: nil, never a crash.
        let lost = Clip(kind: .video, fileName: "gone.mp4", sourceDuration: 3,
                        displayWidth: 640, displayHeight: 360, hasAudio: false)
        XCTAssertNil(Thumbnailer.cached(for: lost, mediaFolder: mediaFolder))
    }

    // MARK: - The cover kept beside the project

    func testCoverIsKeptBesideTheProject() throws {
        let home = try subfolder("project")
        let hourAgo = Date(timeIntervalSinceNow: -3600)
        let inAnHour = Date(timeIntervalSinceNow: 3600)

        // Nothing kept yet.
        XCTAssertNil(Thumbnailer.keptCover(in: home))
        XCTAssertFalse(Thumbnailer.coverIsCurrent(in: home, since: hourAgo))

        let picture = drawnPicture(width: 120, height: 200)
        Thumbnailer.keepCover(picture, in: home)

        let kept = try XCTUnwrap(Thumbnailer.keptCover(in: home), "The cover that was just kept must come back")
        XCTAssertEqual(kept.size.width, 120, accuracy: 0.5)
        XCTAssertEqual(kept.size.height, 200, accuracy: 0.5)

        // It is a real picture file in the project's own folder, so it is there after the app was closed.
        let file = home.appendingPathComponent("cover.jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "cover.jpg was not written")
        let data = try Data(contentsOf: file)
        let stored = try XCTUnwrap(UIImage(data: data), "cover.jpg is not a picture")
        let pixels = try XCTUnwrap(stored.cgImage)
        XCTAssertEqual(pixels.width, 120)
        XCTAssertEqual(pixels.height, 200)

        // Made after a change an hour ago: current. A change later than the cover: not current.
        XCTAssertTrue(Thumbnailer.coverIsCurrent(in: home, since: hourAgo))
        XCTAssertFalse(Thumbnailer.coverIsCurrent(in: home, since: inAnHour))

        // A project that never had a cover.
        let empty = try subfolder("empty")
        XCTAssertNil(Thumbnailer.keptCover(in: empty))
        XCTAssertFalse(Thumbnailer.coverIsCurrent(in: empty, since: hourAgo))
    }
}
