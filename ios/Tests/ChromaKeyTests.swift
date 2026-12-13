import AVFoundation
import CoreGraphics
import CoreImage
import CoreVideo
import UIKit
import XCTest
@testable import Sajilo

final class ChromaKeyTests: XCTestCase {

    private let side = 64
    private let ciContext = CIContext()

    // MARK: - Helpers

    private func flatImage(red: CGFloat, green: CGFloat, blue: CGFloat) -> CIImage {
        let color = CIColor(red: red, green: green, blue: blue)
        return CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: side, height: side))
    }

    /// Renders the 64x64 picture to RGBA8 (sRGB, premultiplied), 4 bytes a pixel.
    private func renderBytes(_ image: CIImage) -> [UInt8] {
        return renderBytes(image, bounds: CGRect(x: 0, y: 0, width: side, height: side))
    }

    /// Renders a rectangle of whole pixels to RGBA8 (sRGB, premultiplied), 4 bytes a pixel.
    private func renderBytes(_ image: CIImage, bounds: CGRect) -> [UInt8] {
        let width = Int(bounds.width)
        let height = Int(bounds.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let rowBytes = width * 4
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        bytes.withUnsafeMutableBytes { buffer in
            if let base = buffer.baseAddress {
                ciContext.render(image,
                                 toBitmap: base,
                                 rowBytes: rowBytes,
                                 bounds: bounds,
                                 format: CIFormat.RGBA8,
                                 colorSpace: colorSpace)
            }
        }
        return bytes
    }

    private func pixel(_ bytes: [UInt8], x: Int, y: Int) -> (r: Double, g: Double, b: Double, a: Double) {
        return pixel(bytes, x: x, y: y, width: side)
    }

    /// One pixel of a bitmap that is `width` pixels wide.
    private func pixel(_ bytes: [UInt8], x: Int, y: Int, width: Int) -> (r: Double, g: Double, b: Double, a: Double) {
        let offset = (y * width + x) * 4
        return (r: Double(bytes[offset]) / 255.0,
                g: Double(bytes[offset + 1]) / 255.0,
                b: Double(bytes[offset + 2]) / 255.0,
                a: Double(bytes[offset + 3]) / 255.0)
    }

    /// The largest difference between two bitmaps in any one byte. 255 when their sizes differ.
    private func largestDifference(_ first: [UInt8], _ second: [UInt8]) -> Int {
        guard first.count == second.count else { return 255 }
        var largest = 0
        for index in 0..<first.count {
            let gap = abs(Int(first[index]) - Int(second[index]))
            if gap > largest { largest = gap }
        }
        return largest
    }

    /// The smallest alpha byte of a bitmap: 255 means opaque everywhere.
    private func lowestAlpha(_ bytes: [UInt8]) -> Int {
        var lowest = 255
        var index = 3
        while index < bytes.count {
            let alpha = Int(bytes[index])
            if alpha < lowest { lowest = alpha }
            index += 4
        }
        return lowest
    }

    /// How far the brightest pixel is from the darkest one, as red + green + blue (0 to 765).
    private func brightnessSpread(_ bytes: [UInt8]) -> Int {
        var darkest = 765
        var brightest = 0
        var index = 0
        while index + 2 < bytes.count {
            let sum = Int(bytes[index]) + Int(bytes[index + 1]) + Int(bytes[index + 2])
            if sum < darkest { darkest = sum }
            if sum > brightest { brightest = sum }
            index += 4
        }
        return brightest - darkest
    }

    /// A red square in the middle of a green picture, `size` pixels each way. The square is half as wide.
    private func redSquareOnGreen(size: Int) -> CIImage {
        let whole = CGRect(x: 0, y: 0, width: size, height: size)
        let green = CIImage(color: CIColor(red: 0, green: 1, blue: 0)).cropped(to: whole)
        let square = CGRect(x: size / 4, y: size / 4, width: size / 2, height: size / 2)
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: square)
        return red.composited(over: green)
    }

    /// A picture with a plain border colour and a grey block in the middle.
    private func borderedImage(border: UIColor, width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            border.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.6, green: 0.55, blue: 0.5, alpha: 1).setFill()
            context.fill(CGRect(x: width * 0.3, y: height * 0.3, width: width * 0.4, height: height * 0.4))
        }
    }

    /// A one-channel mask as Vision hands it out: `value(x, y)` from 0 to 255, row 0 at the top.
    private func makeMask(width: Int, height: Int, value: (Int, Int) -> UInt8) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        let attributes: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_OneComponent8,
                                         attributes as CFDictionary, &made)
        guard status == kCVReturnSuccess, let buffer = made else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width {
                pixels[y * rowBytes + x] = value(x, y)
            }
        }
        return buffer
    }

    /// When SHOTS_DIR is set the picture is written there as gallery-green-<name>.jpg, so a person can
    /// look at it after the run.
    private func saveShot(_ image: CIImage, rect: CGRect, _ name: String) {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty else { return }
        guard let cgImage = ciContext.createCGImage(image, from: rect) else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.85) else { return }
        try? data.write(to: directory.appendingPathComponent("gallery-green-\(name).jpg"))
    }

    private var wantsShots: Bool {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return false }
        return !path.isEmpty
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

    // MARK: - removeColor

    func testGreenIsRemovedAndRedSquareStays() {
        let green = flatImage(red: 0, green: 1, blue: 0)
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0))
            .cropped(to: CGRect(x: 24, y: 24, width: 16, height: 16))
        let picture = red.composited(over: green)

        let keyed = ChromaKeyRenderer.removeColor(from: picture, hue: 0.33, strength: 0.5)
        XCTAssertEqual(keyed.extent, picture.extent, "the result keeps the input extent")

        let bytes = renderBytes(keyed)

        let corner = pixel(bytes, x: 2, y: 2)
        XCTAssertLessThan(corner.a, 0.1, "a green corner must be see-through")
        let otherCorner = pixel(bytes, x: 61, y: 61)
        XCTAssertLessThan(otherCorner.a, 0.1, "the opposite green corner must be see-through")

        let centre = pixel(bytes, x: 32, y: 32)
        XCTAssertGreaterThan(centre.a, 0.9, "the red square must stay opaque")
        XCTAssertGreaterThan(centre.r, 0.8, "the red square must still be red")
        XCTAssertLessThan(centre.g, 0.2, "the red square must not turn green")
        XCTAssertLessThan(centre.b, 0.2, "the red square must not turn blue")
    }

    func testMidGreyStaysOpaque() {
        let grey = flatImage(red: 0.5, green: 0.5, blue: 0.5)
        let keyed = ChromaKeyRenderer.removeColor(from: grey, hue: 0.33, strength: 1.0)
        let bytes = renderBytes(keyed)

        let points = [(2, 2), (32, 32), (61, 61), (10, 50)]
        for point in points {
            let value = pixel(bytes, x: point.0, y: point.1)
            XCTAssertGreaterThan(value.a, 0.99, "grey must stay fully opaque at \(point)")
            XCTAssertEqual(value.r, 0.5, accuracy: 0.05, "grey must keep its colour at \(point)")
            XCTAssertEqual(value.g, 0.5, accuracy: 0.05, "grey must keep its colour at \(point)")
            XCTAssertEqual(value.b, 0.5, accuracy: 0.05, "grey must keep its colour at \(point)")
        }
    }

    func testBlueIsRemovedWithBlueHue() {
        let blue = flatImage(red: 0, green: 0, blue: 1)
        let keyed = ChromaKeyRenderer.removeColor(from: blue, hue: 0.62, strength: 0.5)
        let bytes = renderBytes(keyed)

        XCTAssertLessThan(pixel(bytes, x: 2, y: 2).a, 0.1, "blue must be see-through with a blue key")
        XCTAssertLessThan(pixel(bytes, x: 32, y: 32).a, 0.1, "blue must be see-through with a blue key")

        // The green key must leave the same blue picture alone.
        let untouched = ChromaKeyRenderer.removeColor(from: blue, hue: 0.33, strength: 0.5)
        let untouchedBytes = renderBytes(untouched)
        XCTAssertGreaterThan(pixel(untouchedBytes, x: 32, y: 32).a, 0.9, "a green key must not remove blue")
    }

    // MARK: - Spill

    /// Skin lit by the green cloth: its hue lies half way from skin (0.06) to the key (0.33). It stays
    /// visible and loses its green cast.
    func testSkinWithGreenSpillLosesTheCast() {
        let spill = flatImage(red: 0.78, green: 0.87, blue: 0.35)
        let before = pixel(renderBytes(spill), x: 32, y: 32)
        // Control: the picture really has the cast this test is about.
        XCTAssertGreaterThan(before.g, before.r + 0.05, "the test colour must start with more green than red")

        let keyed = ChromaKeyRenderer.removeColor(from: spill, hue: 0.33, strength: 0.5, edge: 0)
        let after = pixel(renderBytes(keyed), x: 32, y: 32)
        print("SAJILO-TEST: spill on skin: before \(before), after \(after)")

        XCTAssertGreaterThan(after.a, 0.6, "a colour half way to the key must stay mostly visible")
        // The bytes are premultiplied, all four by the same alpha: the channels can be compared as they are.
        XCTAssertLessThanOrEqual(after.g, max(after.r, after.b) + 0.03,
                                 "green must come down to the larger of red and blue")
        XCTAssertEqual(after.r / after.a, before.r, accuracy: 0.06, "red must stay as it was")
        XCTAssertEqual(after.b / after.a, before.b, accuracy: 0.06, "blue must stay as it was")
    }

    /// A white shirt with a green tint comes out neutral and stays opaque.
    func testWhiteClothWithGreenTintTurnsNeutral() {
        let tinted = flatImage(red: 0.8, green: 0.9, blue: 0.8)
        let before = pixel(renderBytes(tinted), x: 32, y: 32)
        XCTAssertGreaterThan(before.g, before.r + 0.05, "the test colour must start with a green tint")

        let keyed = ChromaKeyRenderer.removeColor(from: tinted, hue: 0.33, strength: 0.5, edge: 0)
        let after = pixel(renderBytes(keyed), x: 32, y: 32)
        print("SAJILO-TEST: spill on white cloth: before \(before), after \(after)")

        XCTAssertGreaterThan(after.a, 0.95, "a pale cloth must stay")
        XCTAssertEqual(after.g, after.r, accuracy: 0.03, "the green tint must be gone")
        XCTAssertEqual(after.r, 0.8, accuracy: 0.05, "the cloth keeps its brightness")
        XCTAssertEqual(after.b, 0.8, accuracy: 0.05, "the cloth keeps its brightness")
    }

    /// Colours far from the key hue are not touched by the spill step: skin, yellow, red, blue.
    func testColoursFarFromTheKeyKeepTheirColour() {
        let samples: [(name: String, r: CGFloat, g: CGFloat, b: CGFloat)] = [
            (name: "skin", r: 0.87, g: 0.67, b: 0.55),
            (name: "yellow", r: 1.0, g: 0.9, b: 0.1),
            (name: "red", r: 1.0, g: 0.0, b: 0.0),
            (name: "blue", r: 0.0, g: 0.0, b: 1.0),
            (name: "white", r: 1.0, g: 1.0, b: 1.0),
            (name: "black", r: 0.0, g: 0.0, b: 0.0)
        ]
        for sample in samples {
            let picture = flatImage(red: sample.r, green: sample.g, blue: sample.b)
            let keyed = ChromaKeyRenderer.removeColor(from: picture, hue: 0.33, strength: 0.5)
            let value = pixel(renderBytes(keyed), x: 32, y: 32)
            XCTAssertGreaterThan(value.a, 0.97, "\(sample.name) must stay opaque")
            XCTAssertEqual(value.r, Double(sample.r), accuracy: 0.03, "\(sample.name) must keep its red")
            XCTAssertEqual(value.g, Double(sample.g), accuracy: 0.03, "\(sample.name) must keep its green")
            XCTAssertEqual(value.b, Double(sample.b), accuracy: 0.03, "\(sample.name) must keep its blue")
        }
    }

    // MARK: - Edge

    /// With an edge the outline of what stays is pulled in and softened; the middle is not touched.
    func testEdgePullsTheOutlineInAndKeepsTheMiddle() {
        let size = 240
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let picture = redSquareOnGreen(size: size)

        let hard = ChromaKeyRenderer.removeColor(from: picture, hue: 0.33, strength: 0.5, edge: 0)
        let soft = ChromaKeyRenderer.removeColor(from: picture, hue: 0.33, strength: 0.5, edge: 0.6)
        XCTAssertEqual(hard.extent, picture.extent, "the result keeps the input extent")
        XCTAssertEqual(soft.extent, picture.extent, "the result keeps the input extent with an edge too")

        let hardBytes = renderBytes(hard, bounds: bounds)
        let softBytes = renderBytes(soft, bounds: bounds)

        // The rim: the outermost three pixels of the square (60 to 179), all the way round. The square
        // sits in the exact middle, so it does not matter which way up the bitmap is.
        var rimTotal = 0
        var hardRim = 0
        var softRim = 0
        var softOutermost = 0
        for y in 60..<180 {
            for x in 60..<180 {
                let inside = x >= 63 && x < 177 && y >= 63 && y < 177
                if inside { continue }
                rimTotal += 1
                let outermost = x == 60 || x == 179 || y == 60 || y == 179
                if pixel(hardBytes, x: x, y: y, width: size).a > 0.98 { hardRim += 1 }
                if pixel(softBytes, x: x, y: y, width: size).a > 0.98 {
                    softRim += 1
                    if outermost { softOutermost += 1 }
                }
            }
        }
        print("SAJILO-TEST: edge: \(rimTotal) rim pixels, fully opaque \(hardRim) without an edge, \(softRim) with 0.6")
        // Control: without an edge the square is opaque right up to its rim.
        XCTAssertEqual(hardRim, rimTotal, "with edge 0 the whole rim of the square must be opaque")
        XCTAssertLessThan(softRim, hardRim, "with an edge fewer rim pixels may be fully opaque")
        XCTAssertEqual(softOutermost, 0, "with an edge no pixel on the very outline may be fully opaque")

        for bytes in [hardBytes, softBytes] {
            let middle = pixel(bytes, x: 120, y: 120, width: size)
            XCTAssertGreaterThan(middle.a, 0.98, "the middle of the square must stay opaque")
            XCTAssertGreaterThan(middle.r, 0.9, "the middle of the square must stay red")
            XCTAssertLessThan(middle.g, 0.1, "the middle of the square must not turn green")
            let outside = pixel(bytes, x: 10, y: 10, width: size)
            XCTAssertLessThan(outside.a, 0.05, "the green around the square must be see-through")
        }
    }

    /// A picture larger than the size the outline is worked out on (720) takes the same road.
    func testEdgeOnALargePicture() {
        let size = 900
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let picture = redSquareOnGreen(size: size)
        let keyed = ChromaKeyRenderer.removeColor(from: picture, hue: 0.33, strength: 0.5, edge: 1.0)
        XCTAssertEqual(keyed.extent, picture.extent, "the result keeps the input extent")

        let bytes = renderBytes(keyed, bounds: bounds)
        let middle = pixel(bytes, x: 450, y: 450, width: size)
        XCTAssertGreaterThan(middle.a, 0.98, "the middle of the square must stay opaque")
        XCTAssertGreaterThan(middle.r, 0.9, "the middle of the square must stay red")
        XCTAssertLessThan(pixel(bytes, x: 20, y: 20, width: size).a, 0.05, "the green must be see-through")
        // The very outline of the square (225 to 674) is softened on every side.
        XCTAssertLessThan(pixel(bytes, x: 225, y: 450, width: size).a, 0.9, "the left outline must be softened")
        XCTAssertLessThan(pixel(bytes, x: 674, y: 450, width: size).a, 0.9, "the right outline must be softened")
        XCTAssertLessThan(pixel(bytes, x: 450, y: 225, width: size).a, 0.9, "one flat outline must be softened")
        XCTAssertLessThan(pixel(bytes, x: 450, y: 674, width: size).a, 0.9, "the other flat outline must be softened")
        // Thirty pixels inside the outline nothing is taken away.
        XCTAssertGreaterThan(pixel(bytes, x: 255, y: 450, width: size).a, 0.98, "well inside the square nothing may go")
    }

    // MARK: - cutOut

    func testCutOutInColourModeIsRemoveColor() {
        let size = 96
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let picture = redSquareOnGreen(size: size)

        let key = ChromaKey(hue: 0.33, strength: 0.5, mode: ChromaMode.color, edge: 1.0)
        let throughKey = ChromaKeyRenderer.cutOut(picture, key: key)
        XCTAssertEqual(throughKey.extent, picture.extent, "the result keeps the input extent")
        let throughKeyBytes = renderBytes(throughKey, bounds: bounds)
        let directBytes = renderBytes(ChromaKeyRenderer.removeColor(from: picture, hue: 0.33, strength: 0.5, edge: 1.0),
                                      bounds: bounds)
        XCTAssertLessThanOrEqual(largestDifference(throughKeyBytes, directBytes), 1,
                                 "cutOut in colour mode must be removeColor with the key's values")

        // Control: another edge gives another picture, so the comparison above can fail.
        let otherBytes = renderBytes(ChromaKeyRenderer.removeColor(from: picture, hue: 0.33, strength: 0.5, edge: 0),
                                     bounds: bounds)
        XCTAssertGreaterThan(largestDifference(throughKeyBytes, otherBytes), 20,
                             "the edge of the key must reach the picture")
    }

    /// No cloth, and nobody in the picture: nothing crashes and the picture keeps its place and size.
    /// Whether the phone looked and found nobody (all see-through) or could not look (unchanged) is
    /// printed, not judged: a simulator may not be able to look.
    func testPersonModeWithoutPeopleKeepsTheExtent() {
        let bounds = CGRect(x: 0, y: 0, width: 320, height: 240)
        let picture = CIImage(color: CIColor(red: 0.3, green: 0.5, blue: 0.7)).cropped(to: bounds)
        let key = ChromaKey(mode: ChromaMode.person, edge: 0.4)

        let result = ChromaKeyRenderer.cutOut(picture, key: key)
        XCTAssertEqual(result.extent, picture.extent, "person mode keeps the input extent")

        let bytes = renderBytes(result, bounds: bounds)
        XCTAssertEqual(bytes.count, 320 * 240 * 4)
        let middle = pixel(bytes, x: 160, y: 120, width: 320)
        print("SAJILO-TEST: person mode on a plain picture: alpha in the middle \(middle.a)")

        // The second call uses the same request again.
        let again = PersonCutout.cutOut(picture, edge: 0)
        XCTAssertEqual(again.extent, picture.extent, "person mode keeps the input extent the second time too")
    }

    /// The half of the person cut that does not need Vision: a mask whose left half is "person". The
    /// mask has its own size (here four times the picture) and is stretched over the picture.
    func testPersonMaskCutsThePicture() throws {
        let bounds = CGRect(x: 0, y: 0, width: 128, height: 96)
        let picture = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: bounds)
        let made = makeMask(width: 512, height: 384) { x, _ in
            return x < 256 ? 255 : 0
        }
        let mask = try XCTUnwrap(made, "the test mask could not be made")

        for edge in [0.0, 1.0] {
            let cut = PersonCutout.cutOut(picture, mask: mask, edge: edge)
            XCTAssertEqual(cut.extent, picture.extent, "edge \(edge): the result keeps the input extent")
            let bytes = renderBytes(cut, bounds: bounds)

            let person = pixel(bytes, x: 24, y: 48, width: 128)
            XCTAssertGreaterThan(person.a, 0.95, "edge \(edge): where the mask is bright the picture stays")
            XCTAssertGreaterThan(person.r, 0.9, "edge \(edge): what stays keeps its colour")
            let room = pixel(bytes, x: 104, y: 48, width: 128)
            XCTAssertLessThan(room.a, 0.05, "edge \(edge): where the mask is dark the picture is see-through")

            // A person who reaches the border of the picture is not faded out along that border.
            XCTAssertGreaterThan(pixel(bytes, x: 0, y: 0, width: 128).a, 0.95, "edge \(edge): one left corner stays")
            XCTAssertGreaterThan(pixel(bytes, x: 0, y: 95, width: 128).a, 0.95, "edge \(edge): the other left corner stays")
        }

        // With an edge the outline is pulled in (by two pixels of this mask, half a pixel of the picture)
        // and softened: on the last column of the person less of the picture is left.
        let plain = renderBytes(PersonCutout.cutOut(picture, mask: mask, edge: 0), bounds: bounds)
        let cleaned = renderBytes(PersonCutout.cutOut(picture, mask: mask, edge: 1.0), bounds: bounds)
        let plainRim = pixel(plain, x: 63, y: 48, width: 128)
        let cleanedRim = pixel(cleaned, x: 63, y: 48, width: 128)
        print("SAJILO-TEST: person mask: alpha at the outline \(plainRim.a) without an edge, \(cleanedRim.a) with 1.0")
        XCTAssertLessThan(cleanedRim.a, plainRim.a - 0.1, "an edge must pull the outline of the person in")
    }

    // MARK: - Backdrops

    func testEveryBackdropIsOpaqueAndExactlyTheCanvas() {
        let canvas = CGRect(x: 0, y: 0, width: 64, height: 96)
        let drawn: [ChromaBackdropColor] = [.sky, .sunset, .studio, .stage, .garden]

        for color in ChromaBackdropColor.allCases {
            let picture = ChromaBackdropArt.image(for: color, canvasRect: canvas)
            XCTAssertEqual(picture.extent, canvas, "\(color.rawValue): the backdrop must be exactly the canvas")
            let bytes = renderBytes(picture, bounds: canvas)
            XCTAssertGreaterThanOrEqual(lowestAlpha(bytes), 254, "\(color.rawValue): the backdrop must be opaque everywhere")

            let spread = brightnessSpread(bytes)
            if drawn.contains(color) {
                // A ready-made picture is a picture: it has light and dark places.
                XCTAssertGreaterThan(spread, 60, "\(color.rawValue): the ready-made picture is one flat colour")
                // Asked again, the kept picture comes back.
                let again = renderBytes(ChromaBackdropArt.image(for: color, canvasRect: canvas), bounds: canvas)
                XCTAssertLessThanOrEqual(largestDifference(bytes, again), 1, "\(color.rawValue): the same picture every time")
            } else {
                XCTAssertLessThanOrEqual(spread, 3, "\(color.rawValue): a plain colour must be flat")
            }
        }
    }

    func testTheFourOldBackdropColoursAreUnchanged() {
        let canvas = CGRect(x: 0, y: 0, width: 64, height: 96)
        let expected: [(color: ChromaBackdropColor, r: Double, g: Double, b: Double)] = [
            (color: .black, r: 0.0, g: 0.0, b: 0.0),
            (color: .white, r: 1.0, g: 1.0, b: 1.0),
            (color: .blue, r: 0.16, g: 0.45, b: 0.9),
            (color: .pink, r: 1.0, g: 0.6, b: 0.75),
            // `blur` is drawn by the compositor from the clip itself. Here it is black.
            (color: .blur, r: 0.0, g: 0.0, b: 0.0)
        ]
        for entry in expected {
            let picture = ChromaBackdropArt.image(for: entry.color, canvasRect: canvas)
            let bytes = renderBytes(picture, bounds: canvas)
            let places = [(3, 3), (32, 48), (60, 92)]
            for place in places {
                let value = pixel(bytes, x: place.0, y: place.1, width: 64)
                // One step of a byte is 0.004: the colour must be the old one to within two steps.
                XCTAssertEqual(value.r, entry.r, accuracy: 0.01, "\(entry.color.rawValue) red at \(place)")
                XCTAssertEqual(value.g, entry.g, accuracy: 0.01, "\(entry.color.rawValue) green at \(place)")
                XCTAssertEqual(value.b, entry.b, accuracy: 0.01, "\(entry.color.rawValue) blue at \(place)")
                XCTAssertGreaterThan(value.a, 0.99, "\(entry.color.rawValue) must be opaque at \(place)")
            }
        }
    }

    /// A canvas larger than the kept picture (shorter side 540), and one that does not start at zero.
    func testBackdropOnALargeAndAMovedCanvas() {
        let large = CGRect(x: 0, y: 0, width: 600, height: 800)
        let sky = ChromaBackdropArt.image(for: .sky, canvasRect: large)
        XCTAssertEqual(sky.extent, large, "the enlarged backdrop must be exactly the canvas")
        let skyBytes = renderBytes(sky, bounds: large)
        XCTAssertGreaterThanOrEqual(lowestAlpha(skyBytes), 254, "the enlarged backdrop must be opaque to its border")
        XCTAssertGreaterThan(brightnessSpread(skyBytes), 60, "the enlarged backdrop is still a picture")

        let moved = CGRect(x: 10, y: 20, width: 64, height: 96)
        for color in [ChromaBackdropColor.sunset, ChromaBackdropColor.pink] {
            let picture = ChromaBackdropArt.image(for: color, canvasRect: moved)
            XCTAssertEqual(picture.extent, moved, "\(color.rawValue): a moved canvas must be filled exactly")
            let bytes = renderBytes(picture, bounds: moved)
            XCTAssertGreaterThanOrEqual(lowestAlpha(bytes), 254, "\(color.rawValue): a moved canvas must be opaque")
        }
    }

    /// The small pictures on the buttons of the panel.
    func testSwatchesForTheButtons() throws {
        let size = CGSize(width: 96, height: 54)
        for color in ChromaBackdropColor.allCases {
            let swatch = ChromaBackdropArt.swatch(for: color, pixelSize: size)
            switch color {
            case .black, .white, .blue, .pink, .blur:
                XCTAssertNil(swatch, "\(color.rawValue) is a plain colour: the button shows the colour itself")
            case .sky, .sunset, .studio, .stage, .garden:
                let picture = try XCTUnwrap(swatch, "\(color.rawValue) must have a small picture")
                XCTAssertEqual(picture.width, 96)
                XCTAssertEqual(picture.height, 54)
            }
        }

        // "My own room, blurred": the small picture keeps its size.
        let source = try XCTUnwrap(ciContext.createCGImage(redSquareOnGreen(size: 64),
                                                          from: CGRect(x: 0, y: 0, width: 64, height: 64)))
        let soft = try XCTUnwrap(ChromaBackdropArt.blurredSwatch(of: source), "the blurred picture could not be made")
        XCTAssertEqual(soft.width, 64)
        XCTAssertEqual(soft.height, 64)
    }

    /// For a person to look at (SHOTS_DIR): the five ready-made pictures, upright and wide.
    func testGalleryOfTheReadyMadeBackdrops() throws {
        guard wantsShots else {
            throw XCTSkip("SHOTS_DIR is not set: no pictures to write")
        }
        let upright = CGRect(x: 0, y: 0, width: 540, height: 960)
        let wide = CGRect(x: 0, y: 0, width: 960, height: 540)
        let drawn: [ChromaBackdropColor] = [.sky, .sunset, .studio, .stage, .garden]
        for color in drawn {
            saveShot(ChromaBackdropArt.image(for: color, canvasRect: upright), rect: upright, color.rawValue)
            saveShot(ChromaBackdropArt.image(for: color, canvasRect: wide), rect: wide, color.rawValue + "-wide")
        }
    }

    // MARK: - The green sample

    /// A real frame of the green sample (640x360, a red square on green, out of a video file): the green
    /// goes, the square stays, and no pixel that stays keeps a green cast.
    func testGreenSampleFrameIsKeyedClean() async throws {
        guard let url = Bundle.main.url(forResource: "sample_green", withExtension: "mp4") else {
            throw XCTSkip("sample_green.mp4 is not in the app bundle")
        }
        let frame = try await decodeFrame(of: url, at: 1.0)
        let picture = CIImage(cgImage: frame)
        let extent = picture.extent
        let width = Int(extent.width)
        let height = Int(extent.height)
        XCTAssertGreaterThan(width, 100)
        XCTAssertGreaterThan(height, 100)

        // How many pixels are visible and clearly more green than red and blue.
        func greenCastCount(_ bytes: [UInt8]) -> Int {
            var count = 0
            var index = 0
            while index + 3 < bytes.count {
                let alpha = Double(bytes[index + 3]) / 255.0
                if alpha > 0.5 {
                    let red = Double(bytes[index]) / 255.0 / alpha
                    let green = Double(bytes[index + 1]) / 255.0 / alpha
                    let blue = Double(bytes[index + 2]) / 255.0 / alpha
                    if green - max(red, blue) > 0.08 { count += 1 }
                }
                index += 4
            }
            return count
        }

        // Control: untouched, most of the frame is green.
        let untouched = renderBytes(picture, bounds: extent)
        let greenBefore = greenCastCount(untouched)
        XCTAssertGreaterThan(greenBefore, width * height / 4, "the untouched sample must be mostly green")

        let key = ChromaKey(hue: 0.33, strength: 0.5)
        let keyed = ChromaKeyRenderer.cutOut(picture, key: key)
        XCTAssertEqual(keyed.extent, extent, "the result keeps the input extent")
        let bytes = renderBytes(keyed, bounds: extent)
        let greenAfter = greenCastCount(bytes)
        print("SAJILO-TEST: green sample: \(greenBefore) green pixels before, \(greenAfter) left with a green cast")
        XCTAssertEqual(greenAfter, 0, "no pixel that stays may keep a green cast")

        let corner = pixel(bytes, x: 8, y: 8, width: width)
        XCTAssertLessThan(corner.a, 0.1, "the green corner must be see-through")
        let middle = pixel(bytes, x: width / 2, y: height / 2, width: width)
        XCTAssertGreaterThan(middle.a, 0.95, "the red square must stay opaque")
        XCTAssertGreaterThan(middle.r, 0.8, "the red square must stay red")
        XCTAssertLessThan(middle.g, 0.2, "the red square must not turn green")

        // For a person to look at: the keyed sample over two of the ready-made pictures, and the corner
        // of the square four times enlarged over white, without an edge (left) and with the usual one.
        if wantsShots {
            let sky = ChromaBackdropArt.image(for: .sky, canvasRect: extent)
            saveShot(keyed.composited(over: sky), rect: extent, "sample-over-sky")
            let sunset = ChromaBackdropArt.image(for: .sunset, canvasRect: extent)
            saveShot(keyed.composited(over: sunset), rect: extent, "sample-over-sunset")

            let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1))
            let rimPart = CGRect(x: extent.midX - 120, y: extent.midY + 40, width: 80, height: 80)
            let sheetRect = CGRect(x: 0, y: 0, width: 660, height: 320)
            let hard = ChromaKeyRenderer.removeColor(from: picture, hue: 0.33, strength: 0.5, edge: 0)
            var sheet = white.cropped(to: sheetRect)
            let pieces: [(image: CIImage, offset: CGFloat)] = [(image: hard, offset: 0), (image: keyed, offset: 340)]
            for piece in pieces {
                let enlarge = CGAffineTransform(translationX: -rimPart.minX, y: -rimPart.minY)
                    .concatenating(CGAffineTransform(scaleX: 4, y: 4))
                    .concatenating(CGAffineTransform(translationX: piece.offset, y: 0))
                let enlarged = piece.image
                    .cropped(to: rimPart)
                    .samplingNearest()
                    .transformed(by: enlarge)
                sheet = enlarged.composited(over: sheet)
            }
            saveShot(sheet, rect: sheetRect, "sample-rim")
        }
    }

    // MARK: - detectHue

    func testDetectHueFindsGreenBorder() {
        let image = borderedImage(border: UIColor(red: 0, green: 1, blue: 0, alpha: 1), width: 320, height: 200)
        guard let hue = ChromaKeyRenderer.detectHue(in: image) else {
            XCTFail("a green border must give a hue")
            return
        }
        XCTAssertEqual(hue, 0.333, accuracy: 0.04)
    }

    func testDetectHueFindsBlueBorder() {
        let image = borderedImage(border: UIColor(red: 0, green: 0, blue: 1, alpha: 1), width: 200, height: 200)
        guard let hue = ChromaKeyRenderer.detectHue(in: image) else {
            XCTFail("a blue border must give a hue")
            return
        }
        XCTAssertEqual(hue, 0.667, accuracy: 0.04)
    }

    func testDetectHueIsNilForFourColourBorder() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let size = CGSize(width: 200, height: 200)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { context in
            UIColor(red: 1, green: 0, blue: 0, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            UIColor(red: 0, green: 1, blue: 0, alpha: 1).setFill()
            context.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
            UIColor(red: 0, green: 0, blue: 1, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 100, width: 100, height: 100))
            UIColor(red: 1, green: 1, blue: 0, alpha: 1).setFill()
            context.fill(CGRect(x: 100, y: 100, width: 100, height: 100))
        }
        XCTAssertNil(ChromaKeyRenderer.detectHue(in: image), "four border colours are not one background")
    }

    func testDetectHueIsNilForGrey() {
        let image = borderedImage(border: UIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1), width: 200, height: 200)
        XCTAssertNil(ChromaKeyRenderer.detectHue(in: image), "a grey border has no key colour")
    }
}
