import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import XCTest
@testable import Sajilo

// The polish engine: what it measures, what it decides, that the colour cube on the phone does what the
// function says, and that the builder hands every clip's tuning to the compositor.
// The expected numbers come from the prototype the engine was tuned with on real photographs: the same
// pixels are made here by the same whole-number formulas.

final class PolishTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-polish-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        folder = url
    }

    override func tearDownWithError() throws {
        if let url = folder {
            try? FileManager.default.removeItem(at: url)
        }
        folder = nil
        try super.tearDownWithError()
    }

    // MARK: Helpers

    /// The pixels the prototype measured.
    private func meter(_ name: String) -> PolishMeter {
        var meter = PolishMeter()
        for i in 0..<4096 {
            switch name {
            case "dark":
                let base = (i * 97) % 160
                meter.add(red: base, green: (base * 3) / 4, blue: base / 2)
            case "hazy":
                let base = 40 + (i * 61) % 150
                meter.add(red: base, green: base, blue: min(base + 10, 255))
            case "rich":
                let base = (i * 151) % 256
                meter.add(red: base, green: 255 - base, blue: (i * 7) % 256)
            case "night":
                if i % 16 == 0 {
                    meter.add(red: 230, green: 230, blue: 200)
                } else {
                    meter.add(red: i % 12, green: i % 10, blue: i % 14)
                }
            default:
                meter.add(red: 120, green: 120, blue: 124)
            }
        }
        return meter
    }

    private func check(_ name: String, black: Double, white: Double, gamma: Double, curve: Double,
                       vibrance: Double, dim: Double, file: StaticString = #filePath, line: UInt = #line) {
        let tuning = PolishRenderer.tuning(from: meter(name))
        XCTAssertEqual(tuning.black, black, accuracy: 0.011, "\(name): black", file: file, line: line)
        XCTAssertEqual(tuning.white, white, accuracy: 0.011, "\(name): white", file: file, line: line)
        XCTAssertEqual(tuning.gamma, gamma, accuracy: 0.011, "\(name): gamma", file: file, line: line)
        XCTAssertEqual(tuning.curve, curve, accuracy: 0.011, "\(name): curve", file: file, line: line)
        XCTAssertEqual(tuning.vibrance, vibrance, accuracy: 0.011, "\(name): vibrance", file: file, line: line)
        XCTAssertEqual(tuning.dim, dim, accuracy: 0.011, "\(name): dim", file: file, line: line)
    }

    /// One pixel of a picture, rendered the way the engine renders: red, green, blue and alpha, 0...1,
    /// sRGB, the colours multiplied by the alpha.
    private func pixel(of image: CIImage, x: Int, y: Int) -> [Double] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        LookRenderer.context.render(image, toBitmap: &bytes, rowBytes: 4,
                                    bounds: CGRect(x: x, y: y, width: 1, height: 1),
                                    format: CIFormat.RGBA8, colorSpace: space)
        return bytes.map { Double($0) / 255.0 }
    }

    private func flat(red: Double, green: Double, blue: Double, alpha: Double = 1, width: Int = 8, height: Int = 8) -> CIImage {
        let color = CIColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
        return CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    }

    private func sampleURL(_ resource: String) throws -> URL {
        let name = resource as NSString
        let found = Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension)
        return try XCTUnwrap(found, "The sample \(resource) is missing from the app bundle")
    }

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

    private func saveShot(_ image: UIImage?, _ name: String) {
        guard let picture = image,
              let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty,
              let data = picture.jpegData(compressionQuality: 0.9) else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent("gallery-polish-\(name).jpg"))
    }

    /// The tunings the compositor is handed, by clip.
    private func tunings(in built: BuiltComposition) -> [UUID: PolishTuning?] {
        var found: [UUID: PolishTuning?] = [:]
        for entry in built.videoComposition.instructions {
            guard let instruction = entry as? RenderInstruction else { continue }
            for layer in instruction.layers {
                found[layer.clip.id] = layer.polish
            }
        }
        return found
    }

    // MARK: The function

    func testTheFunctionMatchesThePrototype() {
        let tuning = PolishTuning(black: 0.12, white: 0.84, gamma: 0.87, curve: 0.07, vibrance: 1.13, dim: 0)
        let cases: [[Double]] = [
            [0.2, 0.2, 0.2, 0.1389, 0.1389, 0.1389],
            [0.5, 0.4, 0.3, 0.5880, 0.4340, 0.2758],
            [0.9, 0.9, 0.9, 0.9744, 0.9744, 0.9744],
            [1.0, 1.0, 1.0, 1.0000, 1.0000, 1.0000],
            [0.8, 0.3, 0.1, 0.9212, 0.2884, 0.0000],
            [0.05, 0.1, 0.02, 0.0000, 0.0000, 0.0000],
            [0.6, 0.7, 0.95, 0.7049, 0.8347, 1.0000]
        ]
        for entry in cases {
            let out = PolishRenderer.corrected(red: entry[0], green: entry[1], blue: entry[2], tuning: tuning)
            let name = "(\(entry[0]), \(entry[1]), \(entry[2]))"
            XCTAssertEqual(out.red, entry[3], accuracy: 0.0015, "red of \(name)")
            XCTAssertEqual(out.green, entry[4], accuracy: 0.0015, "green of \(name)")
            XCTAssertEqual(out.blue, entry[5], accuracy: 0.0015, "blue of \(name)")
        }
    }

    func testThePlainTuningChangesNoColour() {
        XCTAssertTrue(PolishTuning.plain.leavesColoursAlone)
        let probes: [[Double]] = [[0, 0, 0], [0.2, 0.5, 0.9], [0.9, 0.9, 0.9], [1, 1, 1], [0.86, 0.87, 1.0]]
        for probe in probes {
            let out = PolishRenderer.corrected(red: probe[0], green: probe[1], blue: probe[2], tuning: PolishTuning.plain)
            XCTAssertEqual(out.red, probe[0], accuracy: 0.000001)
            XCTAssertEqual(out.green, probe[1], accuracy: 0.000001)
            XCTAssertEqual(out.blue, probe[2], accuracy: 0.000001)
        }
        // And the picture itself comes back, not a copy that went through a cube.
        let picture = flat(red: 0.3, green: 0.6, blue: 0.9)
        XCTAssertTrue(PolishRenderer.correct(picture, tuning: PolishTuning.plain) === picture)
    }

    // MARK: What is measured and decided

    func testWhatIsMeasuredGivesThePrototypesTuning() {
        check("dark", black: 0.00, white: 0.80, gamma: 0.87, curve: 0.07, vibrance: 1.13, dim: 0.30)
        check("hazy", black: 0.12, white: 0.84, gamma: 1.00, curve: 0.05, vibrance: 1.19, dim: 0.00)
        check("rich", black: 0.15, white: 0.85, gamma: 1.00, curve: 0.05, vibrance: 1.00, dim: 0.00)
        check("night", black: 0.00, white: 0.93, gamma: 1.00, curve: 0.05, vibrance: 1.15, dim: 1.00)
    }

    func testAPictureWithNothingToMeasureIsLeftAlone() {
        XCTAssertEqual(PolishRenderer.tuning(from: meter("flat")), PolishTuning.plain, "one flat colour")
        XCTAssertEqual(PolishRenderer.tuning(from: PolishMeter()), PolishTuning.plain, "no pixels at all")
        var few = PolishMeter()
        few.add(red: 0, green: 0, blue: 0)
        few.add(red: 255, green: 255, blue: 255)
        XCTAssertEqual(PolishRenderer.tuning(from: few), PolishTuning.plain, "too few pixels")
    }

    func testADarkClipGetsBrighterAndANightStaysDark() {
        let dark = PolishRenderer.tuning(from: meter("dark"))
        let lifted = PolishRenderer.corrected(red: 0.3, green: 0.3, blue: 0.3, tuning: dark)
        XCTAssertGreaterThan(lifted.red, 0.36, "A clip that came out dark must be brightened")
        XCTAssertLessThan(lifted.red, 0.50, "but never by more than the engine's limits allow")

        let night = PolishRenderer.tuning(from: meter("night"))
        let kept = PolishRenderer.corrected(red: 0.1, green: 0.1, blue: 0.1, tuning: night)
        XCTAssertEqual(kept.red, 0.1, accuracy: 0.03, "A picture that is dark on purpose stays dark")
        XCTAssertEqual(night.dim, 1.0, accuracy: 0.011, "and is treated as a dark clip when it is finished")
    }

    func testAHazyClipGetsItsBlacksBack() {
        let hazy = PolishRenderer.tuning(from: meter("hazy"))
        let floor = PolishRenderer.corrected(red: 0.16, green: 0.16, blue: 0.16, tuning: hazy)
        XCTAssertLessThan(floor.red, 0.08, "The lifted black of a hazy clip must come down")
        let top = PolishRenderer.corrected(red: 0.74, green: 0.74, blue: 0.74, tuning: hazy)
        XCTAssertGreaterThan(top.red, 0.80, "and its dull white must come up")
    }

    func testNothingIsCutOffAndWhiteStaysWhite() {
        for name in ["dark", "hazy", "rich", "night"] {
            let tuning = PolishRenderer.tuning(from: meter(name))
            var last = -1.0
            var steps = 0
            for step in 0...1000 {
                let value = Double(step) / 1000.0
                let out = PolishRenderer.corrected(red: value, green: value, blue: value, tuning: tuning)
                XCTAssertGreaterThanOrEqual(out.red, last - 0.000000001, "\(name): the tone curve falls at \(value)")
                if out.red > last + 0.0000001 { steps += 1 }
                last = out.red
            }
            XCTAssertEqual(last, 1.0, accuracy: 0.0005, "\(name): white must land on white")
            // The upper tenth of the inputs still gives different outputs: the highlights are rolled
            // off, not cut flat.
            let nearTop = PolishRenderer.corrected(red: 0.93, green: 0.93, blue: 0.93, tuning: tuning)
            XCTAssertLessThan(nearTop.red, 0.9995, "\(name): a bright grey must not be cut to white")
            XCTAssertGreaterThan(steps, 700, "\(name): too many inputs fall onto the same output")
        }
    }

    func testTheMeterReadsAPicture() throws {
        let space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8,
                                              bytesPerRow: 800, space: space,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
        let image = try XCTUnwrap(context.makeImage())

        var meter = PolishMeter()
        XCTAssertTrue(meter.add(image))
        XCTAssertEqual(meter.total, 96 * 48, "The picture is measured at 96 pixels on its longer side")
        XCTAssertEqual(meter.level(under: 0.25), 0.0, accuracy: 0.02, "the dark half")
        XCTAssertEqual(meter.level(under: 0.75), 1.0, accuracy: 0.02, "the bright half")
        // Black and white have no colour (one step of rounding per pixel at the very most).
        XCTAssertLessThanOrEqual(meter.chromaSum, 96 * 48, "black and white have no colour")
    }

    // MARK: The cube on the phone

    func testTheCubeDoesWhatTheFunctionSays() {
        let tuning = PolishTuning(black: 0.12, white: 0.84, gamma: 0.87, curve: 0.07, vibrance: 1.13, dim: 0)
        let probes: [[Double]] = [[0.5, 0.4, 0.3], [0.2, 0.2, 0.2], [0.6, 0.7, 0.95], [0.8, 0.3, 0.1], [0.3, 0.8, 0.5]]
        for probe in probes {
            let picture = flat(red: probe[0], green: probe[1], blue: probe[2])
            let out = PolishRenderer.correct(picture, tuning: tuning)
            XCTAssertEqual(out.extent, picture.extent, "The picture keeps its size")
            let seen = pixel(of: out, x: 3, y: 3)
            let wanted = PolishRenderer.corrected(red: probe[0], green: probe[1], blue: probe[2], tuning: tuning)
            let name = "(\(probe[0]), \(probe[1]), \(probe[2]))"
            XCTAssertEqual(seen[0], wanted.red, accuracy: 0.035, "red of \(name)")
            XCTAssertEqual(seen[1], wanted.green, accuracy: 0.035, "green of \(name)")
            XCTAssertEqual(seen[2], wanted.blue, accuracy: 0.035, "blue of \(name)")
            XCTAssertEqual(seen[3], 1.0, accuracy: 0.01, "an opaque picture stays opaque")
        }
    }

    /// A green-screen clip is see-through when it is corrected. Its alpha must stay, and its colour
    /// must be the corrected colour, not one darkened or brightened by the alpha.
    func testASeeThroughPictureKeepsItsAlpha() {
        let tuning = PolishTuning(black: 0.12, white: 0.84, gamma: 0.87, curve: 0.07, vibrance: 1.13, dim: 0)
        let picture = flat(red: 0.5, green: 0.4, blue: 0.3, alpha: 0.5)
        let before = pixel(of: picture, x: 3, y: 3)
        XCTAssertEqual(before[3], 0.5, accuracy: 0.02, "The test picture itself must be half see-through")
        let seen = pixel(of: PolishRenderer.correct(picture, tuning: tuning), x: 3, y: 3)
        XCTAssertEqual(seen[3], 0.5, accuracy: 0.03, "The alpha must stay")
        guard seen[3] > 0.1 else { return }
        let wanted = PolishRenderer.corrected(red: 0.5, green: 0.4, blue: 0.3, tuning: tuning)
        XCTAssertEqual(seen[0] / seen[3], wanted.red, accuracy: 0.07, "red under the alpha")
        XCTAssertEqual(seen[1] / seen[3], wanted.green, accuracy: 0.07, "green under the alpha")
        XCTAssertEqual(seen[2] / seen[3], wanted.blue, accuracy: 0.07, "blue under the alpha")
    }

    // MARK: The finishing

    func testFinishingKeepsTheFrameAndAFlatColour() {
        let canvas = CGRect(x: 0, y: 0, width: 180, height: 320)
        let picture = flat(red: 0.4, green: 0.5, blue: 0.6, width: 180, height: 320)
        for dim in [0.0, 0.5, 1.0] {
            var tuning = PolishTuning.plain
            tuning.dim = dim
            let out = PolishRenderer.finish(picture, canvasRect: canvas, tuning: tuning)
            XCTAssertEqual(out.extent, canvas, "dim \(dim): the finished picture is exactly the canvas")
            for point in [[90, 160], [0, 0], [179, 319], [0, 319], [179, 0]] {
                let seen = pixel(of: out, x: point[0], y: point[1])
                XCTAssertEqual(seen[0], 0.4, accuracy: 0.02, "dim \(dim): red at \(point)")
                XCTAssertEqual(seen[1], 0.5, accuracy: 0.02, "dim \(dim): green at \(point)")
                XCTAssertEqual(seen[2], 0.6, accuracy: 0.02, "dim \(dim): blue at \(point)")
                XCTAssertEqual(seen[3], 1.0, accuracy: 0.01, "dim \(dim): opaque at \(point), no dark rim")
            }
        }
        // A canvas too small to finish comes back as it is.
        let tiny = flat(red: 0.4, green: 0.5, blue: 0.6, width: 20, height: 20)
        let same = PolishRenderer.finish(tiny, canvasRect: tiny.extent, tuning: PolishTuning.plain)
        XCTAssertTrue(same === tiny)
    }

    /// A picture that leaves part of the canvas free (a wide video on a tall canvas) is finished alone:
    /// it keeps its own place and size, its border between two pixels included, and nothing of it
    /// spills into the free room, where the background is put afterwards.
    func testFinishingKeepsAPictureThatIsSmallerThanTheCanvas() {
        let canvas = CGRect(x: 0, y: 0, width: 360, height: 640)
        let place = CGRect(x: 0, y: 218.75, width: 360, height: 202.5)
        let picture = CIImage(color: CIColor(red: 0.8, green: 0.6, blue: 0.2)).cropped(to: place)
        let out = PolishRenderer.finish(picture, canvasRect: canvas, tuning: PolishTuning.plain)
        // Core Image keeps a cut picture's outline on whole pixels (218.75 to 421.25 becomes 218 to 422), so
        // the outline to keep is the picture's own.
        XCTAssertEqual(out.extent, picture.extent, "the finished picture keeps its own outline")
        XCTAssertEqual(picture.extent.minY, place.minY, accuracy: 1.0)
        XCTAssertEqual(picture.extent.height, place.height, accuracy: 2.0)

        let inside = pixel(of: out, x: 180, y: 320)
        XCTAssertEqual(inside[0], 0.8, accuracy: 0.02)
        XCTAssertEqual(inside[1], 0.6, accuracy: 0.02)
        XCTAssertEqual(inside[2], 0.2, accuracy: 0.02)
        XCTAssertEqual(inside[3], 1.0, accuracy: 0.01)
        // Just inside the border the colour is the same: no bright or dark line along it.
        let nearBorder = pixel(of: out, x: 180, y: 220)
        XCTAssertEqual(nearBorder[0], 0.8, accuracy: 0.02)
        XCTAssertEqual(nearBorder[3], 1.0, accuracy: 0.01)
        // The free room stays free.
        XCTAssertEqual(pixel(of: out, x: 180, y: 100)[3], 0.0, accuracy: 0.01)
        XCTAssertEqual(pixel(of: out, x: 180, y: 600)[3], 0.0, accuracy: 0.01)
    }

    /// Sharpening shows at an edge: the dark side just beside it gets a little darker and the bright
    /// side a little brighter, while the flat areas away from it stay as they are.
    func testFinishingMakesAnEdgeCrisper() {
        let canvas = CGRect(x: 0, y: 0, width: 540, height: 960)
        let left = CIImage(color: CIColor(red: 0.3, green: 0.3, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 270, height: 960))
        let right = CIImage(color: CIColor(red: 0.7, green: 0.7, blue: 0.7)).cropped(to: CGRect(x: 270, y: 0, width: 270, height: 960))
        let picture = left.composited(over: right).cropped(to: canvas)
        let out = PolishRenderer.finish(picture, canvasRect: canvas, tuning: PolishTuning.plain)
        XCTAssertEqual(out.extent, canvas)

        let darkSide = pixel(of: out, x: 269, y: 480)[0]
        let brightSide = pixel(of: out, x: 270, y: 480)[0]
        XCTAssertLessThanOrEqual(darkSide, 0.3 + 0.006, "The dark side of the edge must not get lighter")
        XCTAssertGreaterThanOrEqual(brightSide, 0.7 - 0.006, "The bright side of the edge must not get darker")
        let moved = (0.3 - darkSide) + (brightSide - 0.7)
        XCTAssertGreaterThan(moved, 0.006, "The edge must be crisper than it was")

        XCTAssertEqual(pixel(of: out, x: 100, y: 480)[0], 0.3, accuracy: 0.012, "A flat area stays as it is")
        XCTAssertEqual(pixel(of: out, x: 440, y: 480)[0], 0.7, accuracy: 0.012, "A flat area stays as it is")
    }

    // MARK: Measuring real files, and the builder

    func testAFileIsMeasuredAndAMissingOneIsNot() async throws {
        try copySample("sample_photo.jpg", as: "p.jpg")
        try copySample("sample_landscape.mp4", as: "v.mp4")
        let photo = try MediaProbe.photoClip(fileName: "p.jpg", mediaFolder: folder)
        let video = try await MediaProbe.videoClip(fileName: "v.mp4", mediaFolder: folder)

        let photoTuning = await PolishAnalyser.measure(photo, mediaFolder: folder)
        XCTAssertNotNil(photoTuning, "A photo that can be read must be measured")
        let videoTuning = await PolishAnalyser.measure(video, mediaFolder: folder)
        XCTAssertNotNil(videoTuning, "A video that can be read must be measured")

        var gone = photo
        gone.fileName = "not-there.jpg"
        let none = await PolishAnalyser.measure(gone, mediaFolder: folder)
        XCTAssertNil(none, "A file that is not there cannot be measured")

        let all = await PolishAnalyser.tunings(for: [photo, video, gone, photo], mediaFolder: folder)
        XCTAssertEqual(all.count, 2, "Two files can be measured; the same file is measured once")
        XCTAssertEqual(all["p.jpg"], photoTuning)
        XCTAssertEqual(all["v.mp4"], videoTuning)
        // A second time the answers come from memory and are the same.
        let again = await PolishAnalyser.tunings(for: [video, photo], mediaFolder: folder)
        XCTAssertEqual(again, all)
    }

    func testTheBuilderHandsEveryClipItsTuning() async throws {
        try copySample("sample_photo.jpg", as: "p.jpg")
        try copySample("sample_landscape.mp4", as: "v.mp4")
        var photo = try MediaProbe.photoClip(fileName: "p.jpg", mediaFolder: folder)
        photo.photoDuration = 2
        let video = try await MediaProbe.videoClip(fileName: "v.mp4", mediaFolder: folder)

        var project = Project(name: "Polish")
        project.clips = [video, photo]
        XCTAssertFalse(project.polish, "A project made in code starts without the polish engine")
        let plain = project
        project.polish = true
        let polished = project

        let builtPlain = try await CompositionBuilder.build(project: plain, mediaFolder: folder,
                                                            options: RenderOptions.preview)
        for (_, tuning) in tunings(in: builtPlain) {
            XCTAssertNil(tuning, "With the engine off no clip may carry a tuning")
        }

        let builtPolished = try await CompositionBuilder.build(project: polished, mediaFolder: folder,
                                                               options: RenderOptions.preview)
        let found = tunings(in: builtPolished)
        XCTAssertEqual(found.count, 2, "Both clips must reach the compositor")
        for clip in [video, photo] {
            let tuning: PolishTuning? = found[clip.id] ?? nil
            XCTAssertNotNil(tuning, "With the engine on the clip \(clip.fileName) must carry its tuning")
        }

        // Switching the engine changes how the video looks, not what it is made of: the preview swaps
        // the new look in without building the player's item again.
        XCTAssertEqual(CompositionBuilder.structureKey(for: plain), CompositionBuilder.structureKey(for: polished))
        XCTAssertEqual(builtPlain.duration, builtPolished.duration, accuracy: 0.001)

        // A frame of each, for a person to look at after the run, and proof that both can be drawn.
        let before = await Thumbnailer.projectFrame(project: plain, mediaFolder: folder, at: 0.5, shortSide: 360)
        let after = await Thumbnailer.projectFrame(project: polished, mediaFolder: folder, at: 0.5, shortSide: 360)
        XCTAssertNotNil(before)
        XCTAssertNotNil(after)
        saveShot(before, "video-off")
        saveShot(after, "video-on")
    }

    /// An old video (saved before 1.6) has no word about the polish engine: it must open and stay as
    /// it was. A new one keeps its choice through saving and opening.
    func testASavedVideoKeepsItsChoice() throws {
        var project = Project(name: "Kept")
        project.polish = true
        let data = try JSONEncoder().encode(project)
        let opened = try JSONDecoder().decode(Project.self, from: data)
        XCTAssertTrue(opened.polish)

        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var old = json
        old.removeValue(forKey: "polish")
        let oldData = try JSONSerialization.data(withJSONObject: old)
        let openedOld = try JSONDecoder().decode(Project.self, from: oldData)
        XCTAssertFalse(openedOld.polish, "A video from an older version must look as it did")
    }

    // MARK: Pictures a person can look at after the run

    /// The sample photo made dark and made hazy, each without and with the engine.
    func testGalleryOfRepairedPhotos() async throws {
        let source = try sampleURL("sample_photo.jpg")
        let original = try XCTUnwrap(CIImage(contentsOf: source))

        let darker = CIFilter.exposureAdjust()
        darker.inputImage = original
        darker.ev = -1.4
        let dark = try XCTUnwrap(darker.outputImage)

        let haze = CIFilter.colorMatrix()
        haze.inputImage = original
        haze.rVector = CIVector(x: 0.72, y: 0, z: 0, w: 0)
        haze.gVector = CIVector(x: 0, y: 0.72, z: 0, w: 0)
        haze.bVector = CIVector(x: 0, y: 0, z: 0.72, w: 0)
        haze.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        haze.biasVector = CIVector(x: 0.035, y: 0.035, z: 0.035, w: 0)
        let hazy = try XCTUnwrap(haze.outputImage)

        let space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let kinds: [(name: String, image: CIImage)] = [("asis", original), ("dark", dark), ("hazy", hazy)]
        for kind in kinds {
            let fileName = "gallery-\(kind.name).jpg"
            let target = folder.appendingPathComponent(fileName)
            let data = try XCTUnwrap(LookRenderer.context.jpegRepresentation(of: kind.image.cropped(to: original.extent),
                                                                             colorSpace: space))
            try data.write(to: target)
            var clip = try MediaProbe.photoClip(fileName: fileName, mediaFolder: folder)
            clip.photoDuration = 2

            var project = Project(name: "Gallery \(kind.name)")
            project.clips = [clip]
            let before = await Thumbnailer.projectFrame(project: project, mediaFolder: folder, at: 1.0, shortSide: 480)
            project.polish = true
            let after = await Thumbnailer.projectFrame(project: project, mediaFolder: folder, at: 1.0, shortSide: 480)
            XCTAssertNotNil(before, "\(kind.name): the frame without the engine")
            XCTAssertNotNil(after, "\(kind.name): the frame with the engine")
            saveShot(before, "\(kind.name)-off")
            saveShot(after, "\(kind.name)-on")

            let tuning = await PolishAnalyser.measure(clip, mediaFolder: folder)
            XCTAssertNotNil(tuning, "\(kind.name): the photo must be measured")
            if kind.name == "dark", let found = tuning {
                XCTAssertLessThan(found.white, 0.999, "The darkened photo must get its whites back")
            }
            if kind.name == "hazy", let found = tuning {
                XCTAssertGreaterThan(found.black, 0.02, "The hazy photo must get its blacks back")
            }
        }
    }
}
