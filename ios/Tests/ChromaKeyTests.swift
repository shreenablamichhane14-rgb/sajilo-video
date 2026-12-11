import CoreGraphics
import CoreImage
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
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let rowBytes = side * 4
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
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
        let offset = (y * side + x) * 4
        return (r: Double(bytes[offset]) / 255.0,
                g: Double(bytes[offset + 1]) / 255.0,
                b: Double(bytes[offset + 2]) / 255.0,
                a: Double(bytes[offset + 3]) / 255.0)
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
