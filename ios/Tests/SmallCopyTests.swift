import AVFoundation
import UIKit
import XCTest
@testable import Sajilo

// The "smaller copy for sending" is made from the finished file, not from the project.
// An upright video is saved as it is saved for the gallery (1080 x 1920), then shrunk, and the copy
// is looked at: still upright, shorter side 720, the same length, its sound still there.
// The sample carries a solid red band across the top and a solid blue band across the bottom of its
// upright picture, so "is it upright" is checked without eyes.

// MARK: - Helpers outside the test class

private struct SmallCopyTimeoutError: Error, CustomStringConvertible {
    let seconds: Double
    var description: String { "The work did not finish within \(Int(seconds)) seconds" }
}

private final class SmallCopyProgressBox: @unchecked Sendable {
    var values: [Double] = []
}

/// What the tests ask of a video file.
private struct SmallCopyFacts {
    /// The picture as it is shown (a turn written into the file is applied).
    let width: Double
    let height: Double
    let seconds: Double
    let hasSound: Bool
    /// The file holds a turn instead of upright pixels.
    let turned: Bool
}

/// A picture scaled into a small RGBA bitmap. Row 0 is the TOP of the picture.
private struct SmallCopyPixelGrid {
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

// MARK: - Tests

final class SmallCopyTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-smallcopy-" + UUID().uuidString, isDirectory: true)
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

    // MARK: Looking at a file

    private func fileSize(_ url: URL) -> Int64 {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let number = attributes[.size] as? NSNumber else { return 0 }
        return number.int64Value
    }

    private func facts(of url: URL, _ name: String) async throws -> SmallCopyFacts {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let time = try await asset.load(.duration)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(videoTracks.first, "\(name): the file has no video track")
        let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
        let shown = CGRect(origin: .zero, size: size).applying(transform)
        return SmallCopyFacts(width: Double(shown.width), height: Double(shown.height), seconds: time.seconds,
                              hasSound: !audioTracks.isEmpty, turned: !transform.isIdentity)
    }

    /// One line for the log: pixel size, file size, length, sound.
    private func describe(_ name: String, _ facts: SmallCopyFacts, bytes: Int64) -> String {
        let pixels: String = "\(Int(facts.width))x\(Int(facts.height)) pixels"
        let tag: String = facts.turned ? " (with a rotation tag)" : ""
        let length: String = String(format: "%.2f", facts.seconds)
        let sound: String = facts.hasSound ? "yes" : "no"
        return "SAJILO-TEST: small copy: \(name): \(pixels)\(tag), \(bytes) bytes, \(length) s, sound \(sound)"
    }

    private func decodeFrame(of url: URL, at seconds: Double) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let stamp = CMTime(value: Int64((seconds * 600).rounded()), timescale: 600)
        let result = try await generator.image(at: stamp)
        return result.image
    }

    /// The sample carries a red band at the top and a blue band at the bottom of its upright picture.
    private func assertRedTopBlueBottom(_ image: CGImage, _ name: String,
                                        file: StaticString = #filePath, line: UInt = #line) {
        guard let grid = SmallCopyPixelGrid(image: image) else {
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

    private func saveMovie(_ url: URL, _ name: String) {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent("engine-\(name).mp4")
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.copyItem(at: url, to: target)
    }

    // MARK: Running slow work

    /// Runs `work`, but gives up (and cancels it) after `seconds`.
    private func smallCopyWithTimeLimit(seconds: Double, _ work: @escaping @Sendable () async throws -> Void) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await work()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw SmallCopyTimeoutError(seconds: seconds)
            }
            _ = try await group.next()
            group.cancelAll()
        }
    }

    // MARK: - The smaller copy of an upright video

    func testSmallCopyOfAnUprightVideoIsUprightWithShortSide720() async throws {
        try copySample("sample_portrait.mov", as: "a.mov")
        let clip = try await MediaProbe.videoClip(fileName: "a.mov", mediaFolder: folder)
        var project = Project(name: "Small copy")
        project.clips = [clip]
        project.canvas = .vertical
        project.background = .black
        let finished = project
        XCTAssertEqual(finished.renderSize(shortSide: ExportQuality.high.shortSide), CGSize(width: 1080, height: 1920))

        // The video itself, the way "Save video" makes it.
        let mediaFolder: URL = folder
        let source = mediaFolder.appendingPathComponent("out-upright.mp4")
        try await smallCopyWithTimeLimit(seconds: 300) {
            try await VideoExporter.export(project: finished, mediaFolder: mediaFolder, quality: .high, to: source,
                                           progress: { _ in })
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "The video itself was not written")
        let sourceFacts = try await facts(of: source, "the video itself")
        XCTAssertEqual(sourceFacts.width, 1080, accuracy: 0.5, "The video itself has the wrong width")
        XCTAssertEqual(sourceFacts.height, 1920, accuracy: 0.5, "The video itself has the wrong height")
        let sourceBytes = fileSize(source)

        // The smaller copy, made from that file.
        let copy = mediaFolder.appendingPathComponent("out-upright-small.mp4")
        let box = SmallCopyProgressBox()
        let started = Date()
        try await smallCopyWithTimeLimit(seconds: 300) {
            try await VideoExporter.shrink(fileAt: source, to: copy, progress: { value in
                box.values.append(value)
            })
        }
        let took = Date().timeIntervalSince(started)
        XCTAssertEqual(box.values.last ?? -1, 1.0, accuracy: 0.0001, "The last progress report must be 1.0")
        XCTAssertFalse(box.values.contains { $0 < 0 || $0 > 1 }, "Progress must stay between 0 and 1")

        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path), "The smaller copy was not written")
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "Making the copy must leave the video itself alone")
        XCTAssertEqual(fileSize(source), sourceBytes, "Making the copy must not change the video itself")
        let copyFacts = try await facts(of: copy, "the smaller copy")
        let copyBytes = fileSize(copy)
        print(describe("the video itself", sourceFacts, bytes: sourceBytes))
        print(describe("the copy", copyFacts, bytes: copyBytes))
        let tookText: String = String(format: "%.1f", took)
        print("SAJILO-TEST: small copy: made in \(tookText) s, \(box.values.count) progress reports")
        saveMovie(copy, "small-copy")

        XCTAssertGreaterThan(copyBytes, 0, "The smaller copy is an empty file")
        XCTAssertGreaterThan(copyFacts.height, copyFacts.width, "The smaller copy of an upright video must be upright")
        XCTAssertEqual(min(copyFacts.width, copyFacts.height), 720, accuracy: 0.5,
                       "The shorter side of the smaller copy must be 720 pixels")
        XCTAssertEqual(max(copyFacts.width, copyFacts.height), 1280, accuracy: 0.5,
                       "A 1080 x 1920 video must become 720 x 1280")
        XCTAssertEqual(copyFacts.seconds, sourceFacts.seconds, accuracy: 0.2, "The smaller copy has another length")
        if sourceFacts.hasSound {
            XCTAssertTrue(copyFacts.hasSound, "The smaller copy lost its sound")
        }

        // Upright, checked on the picture itself: red on top, blue at the bottom, in both files.
        let middle = min(sourceFacts.seconds, copyFacts.seconds) / 2
        let sourceFrame = try await decodeFrame(of: source, at: middle)
        assertRedTopBlueBottom(sourceFrame, "the video itself")
        let copyFrame = try await decodeFrame(of: copy, at: middle)
        XCTAssertGreaterThan(copyFrame.height, copyFrame.width, "A frame of the smaller copy must be upright")
        assertRedTopBlueBottom(copyFrame, "the smaller copy")

        // Cancel works as it does for the video itself: the error says so and no file is left.
        let stopped = mediaFolder.appendingPathComponent("out-upright-stopped.mp4")
        let task = Task {
            try await VideoExporter.shrink(fileAt: source, to: stopped, progress: { _ in })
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
        XCTAssertTrue(sawCancelled, "A cancelled smaller copy must throw EngineError.cancelled")
        XCTAssertFalse(FileManager.default.fileExists(atPath: stopped.path), "A cancelled smaller copy must leave no file")
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "Cancel must leave the video itself alone")
    }

    // MARK: - A finished file that cannot be read

    /// The screen falls back to making the copy from the project when it hears `missingMedia`,
    /// so a file that is gone and a file that is no video must both say exactly that.
    func testSmallCopyOfAFileThatCannotBeReadNamesIt() async throws {
        let photo = try copySample("sample_photo.jpg", as: "photo.jpg")
        let gone = folder.appendingPathComponent("gone.mp4")
        let cases: [(name: String, url: URL)] = [("gone.mp4", gone), ("photo.jpg", photo)]
        for entry in cases {
            let output = folder.appendingPathComponent("small-" + entry.name + ".mp4")
            var named = ""
            var problem = ""
            do {
                try await VideoExporter.shrink(fileAt: entry.url, to: output, progress: { _ in })
                problem = "nothing was thrown"
            } catch let error as EngineError {
                if case .missingMedia(let name) = error {
                    named = name
                } else {
                    problem = "another engine error: \(error)"
                }
            } catch {
                problem = "another error: \(error)"
            }
            XCTAssertEqual(named, entry.name, "\(entry.name): EngineError.missingMedia with the file name was expected, \(problem)")
            XCTAssertFalse(FileManager.default.fileExists(atPath: output.path), "\(entry.name): no file may be left")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: photo.path), "The file that was asked about must stay")
    }
}
