import CoreGraphics
import CoreImage
import UIKit
import XCTest
@testable import Sajilo

// The moving things of the effects (`EffectParticles`): falling paper, rising hearts, fireworks.
// Every kind must give a see-through layer of exactly the canvas, show a fair number of things at its
// poster moment, give the same picture for the same moment and another picture for another moment, and
// never crash on odd input. The pixels are counted in a bitmap drawn by the engine's own Core Image
// context, the way the compositor draws a frame.
// With SHOTS_DIR set, two moments of every kind are written there for a person to look at.

final class ParticleTests: XCTestCase {

    private let tall = CGRect(x: 0, y: 0, width: 360, height: 640)
    private let wide = CGRect(x: 0, y: 0, width: 640, height: 360)

    private var kindsWithThings: [EffectKind] {
        return EffectKind.allCases.filter { $0.hasParticles }
    }

    private var kindsWithoutThings: [EffectKind] {
        return EffectKind.allCases.filter { !$0.hasParticles }
    }

    // MARK: - Helpers

    /// What a layer shows, counted pixel by pixel.
    private struct Tally {
        var pixels: Int = 0
        /// Pixels that are not see-through.
        var seen: Int = 0
        /// Pixels with real colour: well visible, and red, green and blue not all alike.
        var coloured: Int = 0
        /// How many of the four corner pixels are fully opaque.
        var opaqueCorners: Int = 0

        /// The part of the picture that is not see-through, 0 to 1.
        var share: Double {
            return pixels > 0 ? Double(seen) / Double(pixels) : 0
        }
    }

    /// Collects what went wrong on other queues, behind a lock.
    private final class Complaints {
        private let lock = NSLock()
        private var lines: [String] = []

        func add(_ line: String) {
            lock.lock()
            lines.append(line)
            lock.unlock()
        }

        var all: [String] {
            lock.lock()
            defer { lock.unlock() }
            return lines
        }
    }

    /// The picture as RGBA bytes (sRGB, premultiplied alpha, four a pixel), drawn by the engine's own
    /// Core Image context.
    private func bytes(of image: CIImage, in rect: CGRect) -> [UInt8] {
        let width: Int = Int(rect.width)
        let height: Int = Int(rect.height)
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Void in
            if let base = buffer.baseAddress {
                LookRenderer.context.render(image, toBitmap: base, rowBytes: width * 4, bounds: rect,
                                            format: CIFormat.RGBA8, colorSpace: space)
            }
        }
        return data
    }

    private func tally(_ data: [UInt8], width: Int, height: Int) -> Tally {
        var result = Tally()
        guard width > 0, height > 0, data.count >= width * height * 4 else { return result }
        result.pixels = width * height
        var offset: Int = 0
        for _ in 0..<(width * height) {
            let alpha: Int = Int(data[offset + 3])
            if alpha >= 24 {
                result.seen += 1
                if alpha >= 128 {
                    let red: Int = Int(data[offset])
                    let green: Int = Int(data[offset + 1])
                    let blue: Int = Int(data[offset + 2])
                    let highest: Int = max(red, max(green, blue))
                    let lowest: Int = min(red, min(green, blue))
                    if highest - lowest >= 40 {
                        result.coloured += 1
                    }
                }
            }
            offset += 4
        }
        let corners: [Int] = [0, width - 1, (height - 1) * width, height * width - 1]
        for corner in corners {
            if Int(data[corner * 4 + 3]) >= 250 {
                result.opaqueCorners += 1
            }
        }
        return result
    }

    /// Draws the layer and counts what it shows.
    private func measure(_ layer: CIImage, in canvas: CGRect) -> Tally {
        let width: Int = Int(canvas.width)
        let height: Int = Int(canvas.height)
        return tally(bytes(of: layer, in: canvas), width: width, height: height)
    }

    /// How many pixels differ clearly in opacity between two pictures of the same size.
    private func changedPixels(_ first: [UInt8], _ second: [UInt8]) -> Int {
        guard first.count == second.count else { return max(first.count, second.count) / 4 }
        var changed: Int = 0
        var offset: Int = 3
        while offset < first.count {
            let gap: Int = Int(first[offset]) - Int(second[offset])
            if gap > 8 || gap < -8 {
                changed += 1
            }
            offset += 4
        }
        return changed
    }

    /// How many of all the values of two pictures differ by more than `allowed` levels.
    private func differingValues(_ first: [UInt8], _ second: [UInt8], allowed: Int) -> Int {
        guard first.count == second.count else { return max(first.count, second.count) }
        var differing: Int = 0
        var index: Int = 0
        while index < first.count {
            let gap: Int = Int(first[index]) - Int(second[index])
            if gap > allowed || gap < -allowed {
                differing += 1
            }
            index += 1
        }
        return differing
    }

    /// Nothing to see: no layer at all, or a layer without one visible pixel.
    private func assertNothingDrawn(_ layer: CIImage?, _ what: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        guard let made = layer else { return }
        let extent: CGRect = made.extent
        guard !extent.isInfinite, !extent.isNull,
              extent.minX.isFinite, extent.minY.isFinite,
              extent.width >= 1, extent.height >= 1,
              extent.width <= 4096, extent.height <= 4096 else { return }
        let width: Int = Int(extent.width.rounded(.up))
        let height: Int = Int(extent.height.rounded(.up))
        let rect = CGRect(x: extent.minX, y: extent.minY, width: CGFloat(width), height: CGFloat(height))
        let found: Tally = tally(bytes(of: made, in: rect), width: width, height: height)
        XCTAssertEqual(found.seen, 0, "\(what): something was drawn", file: file, line: line)
    }

    /// When SHOTS_DIR is set, two moments of the kind are written there side by side, over a picture
    /// that is dark at the top and lighter at the bottom, so a person can look at them after the run.
    private func saveGallery(_ kind: EffectKind) {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty else { return }
        let canvas = CGRect(x: 0, y: 0, width: 540, height: 960)
        let sheet = CGRect(x: 0, y: 0, width: 1090, height: 960)
        let lowerHalf = CGRect(x: 0, y: 0, width: 1090, height: 480)
        let moment: Double = EffectParticles.posterTime(for: kind)

        var picture: CIImage = CIImage(color: CIColor(red: 0.12, green: 0.15, blue: 0.26)).cropped(to: sheet)
        let lighter: CIImage = CIImage(color: CIColor(red: 0.46, green: 0.38, blue: 0.33)).cropped(to: lowerHalf)
        picture = lighter.composited(over: picture)
        if let first = EffectParticles.layer(for: kind, canvasRect: canvas, time: moment) {
            picture = first.composited(over: picture)
        }
        if let second = EffectParticles.layer(for: kind, canvasRect: canvas, time: moment + 0.4) {
            let moved: CIImage = second.transformed(by: CGAffineTransform(translationX: 550, y: 0))
            picture = moved.composited(over: picture)
        }
        guard let image = LookRenderer.context.createCGImage(picture, from: sheet),
              let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.88) else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent("gallery-particles-\(kind.rawValue).jpg"))
    }

    // MARK: - Tests

    /// Every kind of moving thing gives a layer of exactly the canvas, at any moment and in any shape.
    func testEveryKindGivesALayerOfExactlyTheCanvas() {
        XCTAssertEqual(kindsWithThings.count, 10, "ten effects are things that move over the picture")
        let canvases: [CGRect] = [tall, wide]
        let moments: [Double] = [0, 0.5, 2.25, 9.75]
        // A canvas that is drawn at half the size, with odd numbers, and one that does not start at zero.
        let oddCanvases: [CGRect] = [
            CGRect(x: 0, y: 0, width: 1301, height: 731),
            CGRect(x: 12, y: 30, width: 360, height: 640)
        ]
        for kind in kindsWithThings {
            for canvas in canvases {
                let size: String = "\(Int(canvas.width)) x \(Int(canvas.height))"
                for moment in moments {
                    let name: String = "\(kind.rawValue) at \(moment) s on \(size)"
                    guard let layer = EffectParticles.layer(for: kind, canvasRect: canvas, time: moment) else {
                        XCTFail("\(name): no layer")
                        continue
                    }
                    XCTAssertEqual(layer.extent, canvas, "\(name): the layer is not exactly the canvas")
                }
            }
            for canvas in oddCanvases {
                let name: String = "\(kind.rawValue) on \(Int(canvas.width)) x \(Int(canvas.height))"
                guard let layer = EffectParticles.layer(for: kind, canvasRect: canvas, time: 2.25) else {
                    XCTFail("\(name): no layer")
                    continue
                }
                XCTAssertEqual(layer.extent, canvas, "\(name): the layer is not exactly the canvas")
            }
        }
    }

    /// At its poster moment every kind shows a fair number of things, and it is a layer, not a cover.
    func testPosterMomentShowsAFairNumberOfThings() {
        let canvases: [CGRect] = [tall, wide]
        for kind in kindsWithThings {
            let moment: Double = EffectParticles.posterTime(for: kind)
            XCTAssertTrue(moment.isFinite && moment >= 0, "\(kind.rawValue): \(moment) is no moment for a still")
            for canvas in canvases {
                let name: String = "\(kind.rawValue) on \(Int(canvas.width)) x \(Int(canvas.height))"
                guard let layer = EffectParticles.layer(for: kind, canvasRect: canvas, time: moment) else {
                    XCTFail("\(name): no layer at its poster moment")
                    continue
                }
                let found: Tally = measure(layer, in: canvas)
                let percent: String = String(format: "%.2f", found.share * 100)
                print("SAJILO-TEST: particles: \(name) at \(moment) s: \(found.seen) pixels seen (\(percent) percent)")
                print("SAJILO-TEST: particles: \(name): \(found.coloured) coloured, \(found.opaqueCorners) opaque corners")
                XCTAssertGreaterThan(found.share, 0.005,
                                     "\(name): hardly anything to see, only \(found.seen) pixels")
                XCTAssertLessThan(found.share, 0.8,
                                  "\(name): the things cover nearly the whole picture")
                XCTAssertLessThan(found.opaqueCorners, 4,
                                  "\(name): all four corners are opaque, this is a cover and not a layer")
            }
            saveGallery(kind)
        }
    }

    /// The same moment twice is the same picture, and another moment is another picture.
    func testSameMomentSamePixelsOtherMomentOtherPixels() {
        for kind in kindsWithThings {
            let moment: Double = EffectParticles.posterTime(for: kind)
            guard let first = EffectParticles.layer(for: kind, canvasRect: tall, time: moment),
                  let again = EffectParticles.layer(for: kind, canvasRect: tall, time: moment),
                  let later = EffectParticles.layer(for: kind, canvasRect: tall, time: moment + 0.4) else {
                XCTFail("\(kind.rawValue): no layer")
                continue
            }
            let firstBytes: [UInt8] = bytes(of: first, in: tall)
            let againBytes: [UInt8] = bytes(of: again, in: tall)
            let laterBytes: [UInt8] = bytes(of: later, in: tall)
            if firstBytes != againBytes {
                // One level up or down is rounding while the bitmap is drawn, not another picture.
                let differing: Int = differingValues(firstBytes, againBytes, allowed: 1)
                print("SAJILO-TEST: particles: \(kind.rawValue): the same moment twice is not the same bytes")
                XCTAssertEqual(differing, 0,
                               "\(kind.rawValue): the same moment gave two different pictures")
            }
            let moved: Int = changedPixels(firstBytes, laterBytes)
            print("SAJILO-TEST: particles: \(kind.rawValue): \(moved) pixels changed in 0.4 s")
            XCTAssertGreaterThan(moved, 300, "\(kind.rawValue): hardly anything moved in 0.4 s")
        }
    }

    /// The effects that change the picture itself, and no effect at all, have no moving things.
    func testKindsWithoutThingsGiveNoLayer() {
        let canvases: [CGRect] = [tall, wide]
        XCTAssertTrue(kindsWithoutThings.contains(EffectKind.none), "no effect has no moving things")
        XCTAssertEqual(kindsWithThings.count + kindsWithoutThings.count, EffectKind.allCases.count)
        for kind in kindsWithoutThings {
            for canvas in canvases {
                XCTAssertNil(EffectParticles.layer(for: kind, canvasRect: canvas, time: 0),
                             "\(kind.rawValue) must give no layer")
                XCTAssertNil(EffectParticles.layer(for: kind, canvasRect: canvas, time: 2.25),
                             "\(kind.rawValue) must give no layer")
            }
            XCTAssertTrue(EffectParticles.posterTime(for: kind).isFinite,
                          "\(kind.rawValue): the poster moment must be a number")
        }
    }

    /// The flowers, the balloons and the butterflies are emoji drawn with Core Text. Real colour in the
    /// layer (red, green and blue not all alike) shows that they were really drawn.
    func testEmojiKindsHoldRealColour() {
        // Control: snow is white, so the same count finds next to nothing in it.
        let snowMoment: Double = EffectParticles.posterTime(for: EffectKind.snow)
        if let snow = EffectParticles.layer(for: EffectKind.snow, canvasRect: tall, time: snowMoment) {
            let found: Tally = measure(snow, in: tall)
            XCTAssertGreaterThan(found.seen, 500, "the snow must be there for the control to mean anything")
            XCTAssertLessThan(found.coloured, 40, "white snow must not count as coloured")
        } else {
            XCTFail("snow: no layer")
        }

        let emojiKinds: [EffectKind] = [EffectKind.petals, EffectKind.balloons, EffectKind.butterflies]
        for kind in emojiKinds {
            let moment: Double = EffectParticles.posterTime(for: kind)
            guard let layer = EffectParticles.layer(for: kind, canvasRect: tall, time: moment) else {
                XCTFail("\(kind.rawValue): no layer")
                continue
            }
            let found: Tally = measure(layer, in: tall)
            print("SAJILO-TEST: particles: \(kind.rawValue): \(found.coloured) coloured pixels of \(found.seen) seen")
            XCTAssertGreaterThan(found.coloured, 300,
                                 "\(kind.rawValue): no real colour in the layer, the emoji were not drawn")
        }
    }

    /// A large canvas is drawn at half the size and enlarged, and every size is a fraction of the
    /// shorter side: the same things fill the same part of the picture in the preview and in the
    /// saved video.
    func testEverySizeShowsTheSameThings() {
        let small = CGRect(x: 0, y: 0, width: 360, height: 640)
        let medium = CGRect(x: 0, y: 0, width: 720, height: 1280)
        let large = CGRect(x: 0, y: 0, width: 1080, height: 1920)
        let kind: EffectKind = EffectKind.hearts
        let moment: Double = EffectParticles.posterTime(for: kind)
        guard let smallLayer = EffectParticles.layer(for: kind, canvasRect: small, time: moment),
              let mediumLayer = EffectParticles.layer(for: kind, canvasRect: medium, time: moment),
              let largeLayer = EffectParticles.layer(for: kind, canvasRect: large, time: moment) else {
            XCTFail("hearts: no layer")
            return
        }
        XCTAssertEqual(mediumLayer.extent, medium)
        XCTAssertEqual(largeLayer.extent, large, "a canvas drawn at half the size must still give the whole canvas")
        let smallShare: Double = measure(smallLayer, in: small).share
        let mediumShare: Double = measure(mediumLayer, in: medium).share
        let largeShare: Double = measure(largeLayer, in: large).share
        let smallText: String = String(format: "%.4f", smallShare)
        let mediumText: String = String(format: "%.4f", mediumShare)
        let largeText: String = String(format: "%.4f", largeShare)
        print("SAJILO-TEST: particles: hearts fill \(smallText) of 360 x 640, \(mediumText) of 720 x 1280")
        print("SAJILO-TEST: particles: hearts fill \(largeText) of 1080 x 1920")
        XCTAssertGreaterThan(smallShare, 0.005, "hearts: hardly anything to see")
        XCTAssertEqual(mediumShare, smallShare, accuracy: smallShare * 0.25,
                       "hearts fill another part of the picture at 720 x 1280 than at 360 x 640")
        XCTAssertEqual(largeShare, smallShare, accuracy: smallShare * 0.25,
                       "hearts fill another part of the picture at 1080 x 1920 than at 360 x 640")
    }

    /// The effects run for ever: an hour into a video every kind still shows its things. Fireworks have
    /// quiet moments between two bursts, so the first of three moments that shows enough counts.
    func testAnHourInEveryKindStillRuns() {
        let moments: [Double] = [3600.25, 3600.80, 3601.35]
        for kind in kindsWithThings {
            var best: Double = 0
            for moment in moments {
                guard let layer = EffectParticles.layer(for: kind, canvasRect: tall, time: moment) else {
                    XCTFail("\(kind.rawValue): no layer at \(moment) s")
                    continue
                }
                XCTAssertEqual(layer.extent, tall, "\(kind.rawValue) at \(moment) s: the layer is not exactly the canvas")
                best = max(best, measure(layer, in: tall).share)
                if best > 0.005 {
                    break
                }
            }
            XCTAssertGreaterThan(best, 0.005, "\(kind.rawValue): hardly anything to see an hour in")
        }
    }

    /// The preview and a save may ask at the same moment, each on its own queue. The kept pictures
    /// (emoji, soft discs) must stand that.
    func testSeveralQueuesAtOnce() {
        let kinds: [EffectKind] = kindsWithThings
        guard !kinds.isEmpty else {
            XCTFail("no effect has moving things")
            return
        }
        let canvas: CGRect = tall
        let complaints = Complaints()
        DispatchQueue.concurrentPerform(iterations: 40) { (index: Int) -> Void in
            let kind: EffectKind = kinds[index % kinds.count]
            let moment: Double = Double(index) * 0.37
            if let layer = EffectParticles.layer(for: kind, canvasRect: canvas, time: moment) {
                if layer.extent != canvas {
                    complaints.add("\(kind.rawValue): wrong extent")
                }
            } else {
                complaints.add("\(kind.rawValue): no layer")
            }
        }
        let all: [String] = complaints.all
        XCTAssertTrue(all.isEmpty, "asked from several queues at once: \(all)")
    }

    /// A canvas of one pixel, a time that is not a number or lies before zero: nothing is drawn and
    /// nothing crashes, for every effect there is.
    func testOddInputsNeverCrash() {
        let oddCanvases: [CGRect] = [
            CGRect(x: 0, y: 0, width: 1, height: 1),
            CGRect.zero,
            CGRect.null,
            CGRect.infinite,
            CGRect(x: 0, y: 0, width: 0.5, height: 400),
            CGRect(x: 0, y: 0, width: 400, height: 1.5),
            CGRect(x: 0, y: 0, width: CGFloat.nan, height: 100),
            CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 100)
        ]
        let oddMoments: [Double] = [Double.nan, Double.infinity, -Double.infinity, -0.0005, -1, -3600]
        for kind in EffectKind.allCases {
            for canvas in oddCanvases {
                let layer: CIImage? = EffectParticles.layer(for: kind, canvasRect: canvas, time: 1.0)
                assertNothingDrawn(layer, "\(kind.rawValue) on a canvas of \(canvas.width) x \(canvas.height)")
            }
            for moment in oddMoments {
                let layer: CIImage? = EffectParticles.layer(for: kind, canvasRect: tall, time: moment)
                assertNothingDrawn(layer, "\(kind.rawValue) at \(moment) s")
            }
            // Thin canvases and moments far away are drawn like any other: only no crash is asked.
            _ = EffectParticles.layer(for: kind, canvasRect: CGRect(x: 0, y: 0, width: 3, height: 2000), time: 1.0)
            _ = EffectParticles.layer(for: kind, canvasRect: CGRect(x: 0, y: 0, width: 2000, height: 3), time: 1.0)
            _ = EffectParticles.layer(for: kind, canvasRect: CGRect(x: 0, y: 0, width: 2, height: 2), time: 1.0)
            _ = EffectParticles.layer(for: kind, canvasRect: tall, time: 1.0e12)
            _ = EffectParticles.layer(for: kind, canvasRect: tall, time: Double.greatestFiniteMagnitude)
            XCTAssertTrue(EffectParticles.posterTime(for: kind).isFinite)
        }
    }
}
