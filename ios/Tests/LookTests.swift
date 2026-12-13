import CoreGraphics
import CoreImage
import UIKit
import XCTest
@testable import Sajilo

// The looks of a clip: the eleven stock looks of the first versions and the twelve colour grades of
// 1.6 (`LookGrades`), drawn through `LookRenderer` the way the compositor and the Look panel draw them.
// The pixels are read from a bitmap drawn by the engine's own Core Image context.
// With SHOTS_DIR set, every look is written there on the app's test photo for a person to look at.

final class LookTests: XCTestCase {

    private let width: Int = 96
    private let height: Int = 72

    /// Two pictures count as clearly different when they are this far apart: the mean difference of
    /// red, green and blue in levels of 255. On the test photo the two closest grades are about 10
    /// apart and the gentlest grade moves the photo by about 8, so 3 leaves a wide margin.
    private let clearlyDifferent: Double = 3.0

    /// Ten colours that matter, red, green and blue of each one after the other: brown skin in the
    /// sun and in the shade, sky, a leaf, tika red, a marigold, grey, white, black and a night blue.
    private let probes: [Double] = [
        0.78, 0.52, 0.36,
        0.45, 0.29, 0.21,
        0.35, 0.55, 0.85,
        0.25, 0.55, 0.20,
        0.80, 0.10, 0.12,
        0.95, 0.65, 0.05,
        0.50, 0.50, 0.50,
        1.00, 1.00, 1.00,
        0.00, 0.00, 0.00,
        0.10, 0.12, 0.20
    ]

    // MARK: - Helpers

    /// What went wrong on other threads, kept behind a lock.
    private final class Misses {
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

    /// The app's test photo squeezed into `width` x `height` and drawn once into plain pixels: opaque
    /// and starting at zero, the way the compositor hands a clip to a look.
    private func samplePicture(width: Int, height: Int) throws -> CIImage {
        let url: URL = try XCTUnwrap(Bundle.main.url(forResource: "sample_photo", withExtension: "jpg"),
                                     "sample_photo.jpg is not in the app bundle")
        let photo: CIImage = try XCTUnwrap(CIImage(contentsOf: url), "sample_photo.jpg cannot be read")
        let size: CGRect = photo.extent
        let rect: CGRect = CGRect(x: 0, y: 0, width: width, height: height)
        let scaleX: CGFloat = rect.width / max(size.width, 1)
        let scaleY: CGFloat = rect.height / max(size.height, 1)
        let placing: CGAffineTransform = CGAffineTransform(translationX: -size.minX, y: -size.minY)
            .concatenating(CGAffineTransform(scaleX: scaleX, y: scaleY))
        let placed: CIImage = photo.transformed(by: placing).cropped(to: rect)
        let drawn: CGImage = try XCTUnwrap(LookRenderer.context.createCGImage(placed, from: rect),
                                           "the test photo cannot be drawn")
        return CIImage(cgImage: drawn)
    }

    /// One look on a picture, with none of the four adjustments.
    private func look(_ kind: FilterKind, strength: Double = 1, on picture: CIImage) -> CIImage {
        return LookRenderer.apply(filter: kind, brightness: 0, contrast: 0, saturation: 0, warmth: 0,
                                  strength: strength, to: picture)
    }

    /// The picture inside `bounds` as RGBA bytes (sRGB, premultiplied, four a pixel), drawn by the
    /// engine's own Core Image context.
    private func pixels(of image: CIImage, in bounds: CGRect) -> [UInt8] {
        let columns: Int = Int(bounds.width)
        let rows: Int = Int(bounds.height)
        let rowBytes: Int = columns * 4
        var data = [UInt8](repeating: 0, count: columns * rows * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        data.withUnsafeMutableBytes { buffer in
            if let base = buffer.baseAddress {
                LookRenderer.context.render(image, toBitmap: base, rowBytes: rowBytes, bounds: bounds,
                                            format: CIFormat.RGBA8, colorSpace: space)
            }
        }
        return data
    }

    /// The mean difference of red, green and blue between two pictures, in levels of 255.
    private func meanDifference(_ first: [UInt8], _ second: [UInt8]) -> Double {
        guard first.count == second.count, first.count >= 4 else { return 0 }
        var total: Int = 0
        var index: Int = 0
        while index + 3 < first.count {
            total += abs(Int(first[index]) - Int(second[index]))
            total += abs(Int(first[index + 1]) - Int(second[index + 1]))
            total += abs(Int(first[index + 2]) - Int(second[index + 2]))
            index += 4
        }
        return Double(total) / Double((first.count / 4) * 3)
    }

    /// The largest difference of any one value (red, green, blue or alpha) between two pictures.
    /// 255 when the two cannot be compared.
    private func largestDifference(_ first: [UInt8], _ second: [UInt8]) -> Int {
        guard first.count == second.count, !first.isEmpty else { return 255 }
        var largest: Int = 0
        var index: Int = 0
        while index < first.count {
            largest = max(largest, abs(Int(first[index]) - Int(second[index])))
            index += 1
        }
        return largest
    }

    /// How far, at its worst value, `middle` lies outside the range between `first` and `second`.
    /// 0 when every value of `middle` lies between the two. 255 when the three cannot be compared.
    private func farthestOutside(_ middle: [UInt8], between first: [UInt8], and second: [UInt8]) -> Int {
        guard middle.count == first.count, middle.count == second.count, !middle.isEmpty else { return 255 }
        var worst: Int = 0
        var index: Int = 0
        while index < middle.count {
            let low: Int = Int(min(first[index], second[index]))
            let high: Int = Int(max(first[index], second[index]))
            let value: Int = Int(middle[index])
            if value < low { worst = max(worst, low - value) }
            if value > high { worst = max(worst, value - high) }
            index += 1
        }
        return worst
    }

    /// The lowest alpha of all pixels. 255 is fully opaque.
    private func lowestAlpha(_ data: [UInt8]) -> Int {
        guard data.count >= 4 else { return 0 }
        var lowest: Int = 255
        var index: Int = 3
        while index < data.count {
            lowest = min(lowest, Int(data[index]))
            index += 4
        }
        return lowest
    }

    /// The brightest red, green or blue value of all pixels.
    private func brightestValue(_ data: [UInt8]) -> Int {
        var brightest: Int = 0
        var index: Int = 0
        while index + 3 < data.count {
            brightest = max(brightest, Int(data[index]))
            brightest = max(brightest, Int(data[index + 1]))
            brightest = max(brightest, Int(data[index + 2]))
            index += 4
        }
        return brightest
    }

    private func oneDecimal(_ value: Double) -> String {
        return String(format: "%.1f", value)
    }

    /// One of the stock looks, drawn by `LookRenderer` and drawn by the stock filter itself: the same.
    private func assertStock(_ kind: FilterKind, _ filterName: String, _ parameters: [String: Any],
                             picture: CIImage, frame: CGRect,
                             file: StaticString = #filePath, line: UInt = #line) {
        let ours: [UInt8] = pixels(of: look(kind, on: picture), in: frame)
        let stock: [UInt8] = pixels(of: picture.applyingFilter(filterName, parameters: parameters), in: frame)
        XCTAssertLessThanOrEqual(largestDifference(ours, stock), 1,
                                 "\(kind.rawValue) is no longer the stock filter \(filterName)",
                                 file: file, line: line)
    }

    /// What the ten probe colours become in a grade, worked out by the script the grades were tuned
    /// with: red, green and blue of each, in the order of `probes`. Empty for a look that is no grade.
    private func tunedColours(for kind: FilterKind) -> [Double] {
        switch kind {
        case .cinema:
            return [0.822091, 0.520658, 0.335160, 0.420712, 0.256167, 0.173894,
                    0.330094, 0.724399, 0.843590, 0.252472, 0.567343, 0.346950,
                    0.849556, 0.041045, 0.069828, 0.977451, 0.681098, 0.000000,
                    0.476836, 0.517024, 0.536020, 1.000000, 0.970000, 0.890000,
                    0.000000, 0.040352, 0.093163, 0.060402, 0.151027, 0.251797]
        case .golden:
            return [0.857051, 0.581217, 0.342161, 0.558973, 0.364854, 0.226198,
                    0.396940, 0.589592, 0.833457, 0.289884, 0.608241, 0.128899,
                    0.907310, 0.090212, 0.046614, 0.974797, 0.678422, 0.000000,
                    0.581588, 0.536702, 0.417652, 1.000000, 0.970000, 0.860000,
                    0.063248, 0.029263, 0.000000, 0.170162, 0.151627, 0.158695]
        case .sunset:
            return [0.846721, 0.509075, 0.354320, 0.512305, 0.295907, 0.217217,
                    0.335498, 0.510002, 0.894758, 0.233227, 0.526844, 0.165445,
                    0.899179, 0.049461, 0.131392, 0.977315, 0.604732, 0.000000,
                    0.532996, 0.448503, 0.480888, 1.000000, 0.930000, 0.830000,
                    0.063568, 0.000000, 0.131111, 0.136903, 0.070807, 0.283838]
        case .rose:
            return [0.792706, 0.510340, 0.400012, 0.524798, 0.327381, 0.267297,
                    0.423520, 0.528235, 0.828143, 0.330932, 0.534213, 0.262723,
                    0.818414, 0.156116, 0.233701, 0.921260, 0.604379, 0.109300,
                    0.560698, 0.485608, 0.533840, 0.967324, 0.895304, 0.939908,
                    0.097375, 0.053934, 0.084226, 0.199960, 0.158698, 0.277352]
        case .pastel:
            return [0.753402, 0.587654, 0.485654, 0.524703, 0.401572, 0.340007,
                    0.515202, 0.631160, 0.784081, 0.438233, 0.608167, 0.424276,
                    0.701783, 0.305258, 0.317508, 0.859581, 0.714677, 0.394631,
                    0.589946, 0.600228, 0.603656, 0.955350, 0.957269, 0.957909,
                    0.205392, 0.217976, 0.224193, 0.289291, 0.312796, 0.363121]
        case .forest:
            return [0.773445, 0.541194, 0.365304, 0.403331, 0.273333, 0.192523,
                    0.284189, 0.580167, 0.854661, 0.000000, 0.530667, 0.039284,
                    0.807615, 0.123767, 0.109886, 0.946613, 0.684723, 0.004693,
                    0.435039, 0.513810, 0.430470, 0.970000, 1.000000, 0.970000,
                    0.000000, 0.035431, 0.030235, 0.064123, 0.138278, 0.173100]
        case .moonlight:
            return [0.556415, 0.429039, 0.370658, 0.265050, 0.200778, 0.177407,
                    0.323844, 0.459661, 0.660937, 0.236740, 0.412904, 0.281355,
                    0.445608, 0.195704, 0.223444, 0.700116, 0.584779, 0.313093,
                    0.372419, 0.417643, 0.462395, 0.894395, 0.939395, 0.964395,
                    0.000000, 0.015000, 0.060000, 0.061749, 0.093132, 0.184465]
        case .film:
            return [0.724432, 0.547745, 0.404568, 0.456164, 0.336467, 0.256669,
                    0.432762, 0.561240, 0.727428, 0.344481, 0.542475, 0.284496,
                    0.678818, 0.215146, 0.197103, 0.840848, 0.657222, 0.245187,
                    0.527434, 0.522875, 0.487190, 0.931201, 0.926191, 0.889477,
                    0.109947, 0.133917, 0.100044, 0.186828, 0.216890, 0.223650]
        case .drama:
            return [0.748351, 0.568747, 0.458221, 0.368490, 0.274157, 0.226990,
                    0.426402, 0.575889, 0.740364, 0.297669, 0.511997, 0.274591,
                    0.592744, 0.209711, 0.220634, 0.857243, 0.729045, 0.369628,
                    0.530192, 0.530417, 0.530791, 1.000000, 1.000000, 1.000000,
                    0.000000, 0.006000, 0.016000, 0.048952, 0.061633, 0.105693]
        case .dream:
            return [0.813745, 0.539732, 0.441300, 0.565730, 0.364833, 0.309266,
                    0.471110, 0.580228, 0.874898, 0.384303, 0.592303, 0.353199,
                    0.838951, 0.214338, 0.301968, 0.927907, 0.642671, 0.198247,
                    0.599741, 0.541151, 0.616950, 0.954921, 0.882512, 0.967537,
                    0.166232, 0.121946, 0.207378, 0.259110, 0.229552, 0.392845]
        case .festive:
            return [0.884920, 0.566349, 0.370305, 0.514994, 0.317237, 0.218358,
                    0.295107, 0.586335, 0.977701, 0.173312, 0.625984, 0.102009,
                    1.000000, 0.053082, 0.079603, 1.000000, 0.754444, 0.000000,
                    0.520000, 0.520000, 0.520000, 1.000000, 1.000000, 1.000000,
                    0.000000, 0.000000, 0.000000, 0.072526, 0.100807, 0.219910]
        case .retro:
            return [0.792749, 0.581898, 0.442720, 0.433731, 0.310436, 0.244046,
                    0.352015, 0.578983, 0.679343, 0.249898, 0.570012, 0.337637,
                    0.778619, 0.208296, 0.238679, 0.927334, 0.689594, 0.294883,
                    0.506976, 0.533367, 0.498181, 0.976907, 0.970668, 0.810059,
                    0.034202, 0.055982, 0.192341, 0.096317, 0.152512, 0.302233]
        case .none, .vivid, .bright, .warm, .cool, .vintage, .sepia, .mono, .noir, .fade, .chrome:
            return []
        }
    }

    // MARK: - Every look, through the renderer

    /// The twelve tables are worked out on first use and kept behind a lock. Asked for from many
    /// threads at once (the compositor and the Look panel do that), every grade still gives a picture.
    func testAllGradesAtOnceFromManyThreads() throws {
        let frame: CGRect = CGRect(x: 0, y: 0, width: width, height: height)
        let picture: CIImage = try samplePicture(width: width, height: height)
        let kinds: [FilterKind] = LookGrades.kinds
        guard !kinds.isEmpty else {
            XCTFail("there are no grades")
            return
        }
        // Nothing captured is changed inside the loop: what goes wrong is noted in a locked list.
        let misses = Misses()
        DispatchQueue.concurrentPerform(iterations: 48) { (index: Int) -> Void in
            let kind: FilterKind = kinds[index % kinds.count]
            let made: CIImage = LookGrades.apply(kind, to: picture)
            if made.extent != frame {
                misses.add(kind.rawValue)
            }
        }
        let wrong: [String] = misses.all
        XCTAssertTrue(wrong.isEmpty, "asked for from many threads, these grades gave a wrong picture: \(wrong)")

        let plain: [UInt8] = pixels(of: picture, in: frame)
        for kind in kinds {
            let data: [UInt8] = pixels(of: LookGrades.apply(kind, to: picture), in: frame)
            XCTAssertGreaterThan(meanDifference(plain, data), clearlyDifferent,
                                 "\(kind.rawValue) does not change the picture after the rush")
        }
    }

    /// Every look at full strength: the same extent, a picture that can be drawn, still opaque.
    /// This walks through every Core Image filter name the renderer uses.
    func testEveryLookKeepsTheExtentAndDrawsAnOpaquePicture() throws {
        let frame: CGRect = CGRect(x: 0, y: 0, width: width, height: height)
        let picture: CIImage = try samplePicture(width: width, height: height)
        XCTAssertEqual(picture.extent, frame, "the test picture is not exactly its frame")
        // The same picture somewhere else: a look must not care where a picture lies.
        let moved: CIImage = picture.transformed(by: CGAffineTransform(translationX: 40, y: 24))

        for kind in FilterKind.allCases {
            let name: String = kind.rawValue
            let made: CIImage = look(kind, on: picture)
            XCTAssertEqual(made.extent, picture.extent, "\(name): the extent changed")
            let data: [UInt8] = pixels(of: made, in: frame)
            XCTAssertGreaterThanOrEqual(lowestAlpha(data), 254, "\(name): the picture is not opaque any more")
            XCTAssertGreaterThan(brightestValue(data), 60, "\(name): the picture came out black")

            let madeMoved: CIImage = look(kind, on: moved)
            XCTAssertEqual(madeMoved.extent, moved.extent, "\(name): the extent of a moved picture changed")
            let halfMoved: CIImage = look(kind, strength: 0.5, on: moved)
            XCTAssertEqual(halfMoved.extent, moved.extent, "\(name) at half strength: the extent changed")
        }
    }

    /// Each grade changes the picture, and no two grades give the same picture.
    func testEachGradeChangesThePictureAndIsUnlikeEveryOther() throws {
        let frame: CGRect = CGRect(x: 0, y: 0, width: width, height: height)
        let picture: CIImage = try samplePicture(width: width, height: height)
        let plain: [UInt8] = pixels(of: picture, in: frame)
        let kinds: [FilterKind] = LookGrades.kinds
        XCTAssertEqual(kinds.count, 12, "there are twelve grades")

        var drawn: [[UInt8]] = []
        for kind in kinds {
            let data: [UInt8] = pixels(of: look(kind, on: picture), in: frame)
            drawn.append(data)
            let change: Double = meanDifference(plain, data)
            print("SAJILO-TEST: look \(kind.rawValue) moves the test photo by \(oneDecimal(change)) of 255")
            XCTAssertGreaterThan(change, clearlyDifferent, "\(kind.rawValue) hardly changes the picture")
        }

        var closest: Double = 255
        var closestPair: String = ""
        for first in 0..<kinds.count {
            for second in (first + 1)..<kinds.count {
                let pair: String = "\(kinds[first].rawValue) and \(kinds[second].rawValue)"
                let gap: Double = meanDifference(drawn[first], drawn[second])
                if gap < closest {
                    closest = gap
                    closestPair = pair
                }
                XCTAssertGreaterThan(gap, clearlyDifferent, "\(pair) give nearly the same picture")
            }
        }
        print("SAJILO-TEST: the two closest grades are \(closestPair), \(oneDecimal(closest)) of 255 apart")
    }

    /// Strength 0 gives the untouched picture back, and half strength lies between that and the look.
    func testStrengthZeroGivesThePictureBackAndHalfLiesBetween() throws {
        let frame: CGRect = CGRect(x: 0, y: 0, width: width, height: height)
        let picture: CIImage = try samplePicture(width: width, height: height)
        let plain: [UInt8] = pixels(of: picture, in: frame)
        var measured: Int = 0

        for kind in FilterKind.allCases where kind != FilterKind.none {
            let name: String = kind.rawValue
            let zero: [UInt8] = pixels(of: look(kind, strength: 0, on: picture), in: frame)
            XCTAssertEqual(largestDifference(plain, zero), 0, "\(name) at strength 0 is not the untouched picture")

            let half: [UInt8] = pixels(of: look(kind, strength: 0.5, on: picture), in: frame)
            let full: [UInt8] = pixels(of: look(kind, strength: 1, on: picture), in: frame)
            // Value by value: red, green, blue and alpha of every pixel. 2 levels are allowed for rounding.
            XCTAssertLessThanOrEqual(farthestOutside(half, between: plain, and: full), 2,
                                     "\(name) at half strength leaves the range between the picture and the look")

            let whole: Double = meanDifference(plain, full)
            let firstPart: Double = meanDifference(plain, half)
            let secondPart: Double = meanDifference(half, full)
            if whole > 4 {
                measured += 1
                XCTAssertGreaterThan(firstPart, whole * 0.15, "\(name) at half strength is still the untouched picture")
                XCTAssertGreaterThan(secondPart, whole * 0.15, "\(name) at half strength is already the whole look")
                XCTAssertLessThan(firstPart, whole, "\(name) at half strength is farther from the picture than the look is")
                XCTAssertLessThan(secondPart, whole, "\(name) at half strength is farther from the look than the picture is")
            } else {
                // A look that hardly moves this photo cannot be measured this way.
                print("SAJILO-TEST: look \(name) moves the test photo by only \(oneDecimal(whole)) of 255, half strength not measured")
            }
        }
        XCTAssertGreaterThanOrEqual(measured, 12, "the twelve grades at least move the photo enough to be measured")
    }

    /// A half see-through picture (a green-screen clip after its cut-out) keeps its alpha in every look.
    func testHalfSeeThroughPictureKeepsItsAlpha() {
        let patch: CGRect = CGRect(x: 0, y: 0, width: 8, height: 8)
        let glass: CIImage = CIImage(color: CIColor(red: 0.6, green: 0.4, blue: 0.3, alpha: 0.5)).cropped(to: patch)
        let before: [UInt8] = pixels(of: glass, in: patch)
        let alphaBefore: Int = Int(before[3])
        XCTAssertTrue(alphaBefore > 100 && alphaBefore < 156,
                      "the test picture is not half see-through: alpha \(alphaBefore) of 255")

        // The first pixel, one in the middle and the last one.
        let spots: [Int] = [0, (4 * 8 + 4) * 4, 63 * 4]
        let strengths: [Double] = [1.0, 0.5]
        for kind in FilterKind.allCases {
            for strength in strengths {
                let name: String = "\(kind.rawValue) at strength \(strength)"
                let made: CIImage = look(kind, strength: strength, on: glass)
                XCTAssertEqual(made.extent, patch, "\(name): the extent changed")
                let after: [UInt8] = pixels(of: made, in: patch)
                for spot in spots {
                    let alpha: Int = Int(after[spot + 3])
                    XCTAssertLessThanOrEqual(abs(alpha - alphaBefore), 3,
                                             "\(name): alpha was \(alphaBefore) and is now \(alpha)")
                }
            }
        }
    }

    /// The look `none` is the untouched picture at any strength, and it is not a grade.
    func testNoneGivesThePictureBack() throws {
        let frame: CGRect = CGRect(x: 0, y: 0, width: width, height: height)
        let picture: CIImage = try samplePicture(width: width, height: height)
        let plain: [UInt8] = pixels(of: picture, in: frame)

        let strengths: [Double] = [0.0, 0.5, 1.0]
        for strength in strengths {
            let made: CIImage = look(FilterKind.none, strength: strength, on: picture)
            XCTAssertEqual(made.extent, picture.extent, "none at strength \(strength): the extent changed")
            XCTAssertEqual(largestDifference(plain, pixels(of: made, in: frame)), 0,
                           "none at strength \(strength) changed the picture")
        }

        let throughGrades: CIImage = LookGrades.apply(FilterKind.none, to: picture)
        XCTAssertEqual(largestDifference(plain, pixels(of: throughGrades, in: frame)), 0,
                       "LookGrades changed a picture for the look none")
        XCTAssertNil(LookGrades.color(FilterKind.none, red: 0.5, green: 0.4, blue: 0.3), "none is not a grade")
    }

    /// The looks of the first versions are still the stock filters with the same settings.
    func testTheOldLooksAreStillTheStockFilters() throws {
        let frame: CGRect = CGRect(x: 0, y: 0, width: width, height: height)
        let picture: CIImage = try samplePicture(width: width, height: height)
        assertStock(FilterKind.bright, "CIExposureAdjust", [kCIInputEVKey: 0.4], picture: picture, frame: frame)
        assertStock(FilterKind.vintage, "CIPhotoEffectInstant", [:], picture: picture, frame: frame)
        assertStock(FilterKind.sepia, "CISepiaTone", [kCIInputIntensityKey: 0.8], picture: picture, frame: frame)
        assertStock(FilterKind.mono, "CIPhotoEffectMono", [:], picture: picture, frame: frame)
        assertStock(FilterKind.noir, "CIPhotoEffectNoir", [:], picture: picture, frame: frame)
        assertStock(FilterKind.fade, "CIPhotoEffectFade", [:], picture: picture, frame: frame)
        assertStock(FilterKind.chrome, "CIPhotoEffectChrome", [:], picture: picture, frame: frame)
    }

    /// A clip's own strength is used, the four adjustments are not part of the mix, and a call
    /// without a strength (the callers of the first versions) gives the whole look.
    func testTheClipsStrengthIsUsedAndTheAdjustmentsComeAfterTheMix() throws {
        let frame: CGRect = CGRect(x: 0, y: 0, width: width, height: height)
        let picture: CIImage = try samplePicture(width: width, height: height)
        let plain: [UInt8] = pixels(of: picture, in: frame)
        let full: [UInt8] = pixels(of: look(FilterKind.cinema, strength: 1, on: picture), in: frame)

        var clip = Clip(kind: ClipKind.photo, fileName: "look.jpg", sourceDuration: 0,
                        displayWidth: Double(width), displayHeight: Double(height), hasAudio: false)
        clip.filter = FilterKind.cinema
        clip.filterStrength = 0.5
        let byClip: [UInt8] = pixels(of: LookRenderer.apply(clip: clip, to: picture), in: frame)
        let byHand: [UInt8] = pixels(of: look(FilterKind.cinema, strength: 0.5, on: picture), in: frame)
        XCTAssertEqual(largestDifference(byClip, byHand), 0, "the clip's own strength is not the one that is used")
        XCTAssertGreaterThan(meanDifference(byClip, full), 1.0, "a clip at half strength shows the whole look")
        XCTAssertGreaterThan(meanDifference(byClip, plain), 1.0, "a clip at half strength shows no look")

        clip.filterStrength = 0
        let offClip: [UInt8] = pixels(of: LookRenderer.apply(clip: clip, to: picture), in: frame)
        XCTAssertEqual(largestDifference(offClip, plain), 0, "a clip at strength 0 is not the untouched picture")

        // A look at strength 0 with an adjustment is the adjustment alone.
        let lighterLook: CIImage = LookRenderer.apply(filter: FilterKind.cinema, brightness: 0.5, contrast: 0,
                                                      saturation: 0, warmth: 0, strength: 0, to: picture)
        let lighterOnly: CIImage = LookRenderer.apply(filter: FilterKind.none, brightness: 0.5, contrast: 0,
                                                      saturation: 0, warmth: 0, to: picture)
        let lighterLookData: [UInt8] = pixels(of: lighterLook, in: frame)
        let lighterOnlyData: [UInt8] = pixels(of: lighterOnly, in: frame)
        XCTAssertEqual(largestDifference(lighterLookData, lighterOnlyData), 0,
                       "at strength 0 the adjustments are not what they are without a look")
        XCTAssertGreaterThan(meanDifference(lighterOnlyData, plain), 2.0, "the light adjustment does nothing")

        // No strength given: the whole look.
        let asBefore: CIImage = LookRenderer.apply(filter: FilterKind.cinema, brightness: 0, contrast: 0,
                                                   saturation: 0, warmth: 0, to: picture)
        XCTAssertEqual(largestDifference(pixels(of: asBefore, in: frame), full), 0,
                       "a call without a strength does not give the whole look")
    }

    // MARK: - The grades as numbers

    /// The list of grades and the two questions "is it a grade" agree for every look.
    func testTheListOfGradesIsComplete() {
        let grades: [FilterKind] = LookGrades.kinds
        XCTAssertEqual(grades.count, 12, "there are twelve grades")
        XCTAssertEqual(Set(grades.map { $0.rawValue }).count, grades.count, "a grade is listed twice")
        for kind in FilterKind.allCases {
            let listed: Bool = grades.contains(kind)
            XCTAssertEqual(LookGrades.isGrade(kind), listed, "\(kind.rawValue): isGrade and the list disagree")
            let made = LookGrades.color(kind, red: 0.5, green: 0.4, blue: 0.3)
            XCTAssertEqual(made != nil, listed, "\(kind.rawValue): a colour comes back only for a grade")
            XCTAssertEqual(tunedColours(for: kind).count, listed ? probes.count : 0,
                           "\(kind.rawValue): the tuned colours of this test are not complete")
        }
        XCTAssertFalse(LookGrades.isGrade(FilterKind.none), "none is not a grade")
        XCTAssertNil(LookGrades.color(FilterKind.cinema, red: Double.nan, green: 0.5, blue: 0.5),
                     "a value that is not a number gives no colour")
    }

    /// Every grade turns the ten probe colours into exactly the colours it was tuned to. The numbers
    /// come from the script the looks were designed with, so a changed digit in a grade shows here.
    func testEveryGradeGivesTheColoursItWasTunedTo() {
        let names: [String] = ["skin in the sun", "skin in the shade", "sky", "leaf", "tika red",
                               "marigold", "grey", "white", "black", "night blue"]
        for kind in LookGrades.kinds {
            let wanted: [Double] = tunedColours(for: kind)
            guard wanted.count == probes.count else {
                XCTFail("\(kind.rawValue): \(wanted.count) tuned values for \(probes.count) probe values")
                continue
            }
            var index: Int = 0
            while index + 2 < probes.count {
                let probe: String = index / 3 < names.count ? names[index / 3] : "probe \(index / 3)"
                let made = LookGrades.color(kind, red: probes[index], green: probes[index + 1], blue: probes[index + 2])
                guard let colour = made else {
                    XCTFail("\(kind.rawValue): no colour came back for \(probe)")
                    break
                }
                XCTAssertEqual(colour.red, wanted[index], accuracy: 0.0005, "\(kind.rawValue), \(probe): red")
                XCTAssertEqual(colour.green, wanted[index + 1], accuracy: 0.0005, "\(kind.rawValue), \(probe): green")
                XCTAssertEqual(colour.blue, wanted[index + 2], accuracy: 0.0005, "\(kind.rawValue), \(probe): blue")
                index += 3
            }
        }
    }

    /// What no grade may do: leave the range of a colour, turn brown skin grey or green, tint white
    /// heavily or make it dark, lift black into grey, or put a step into a smooth grey ramp.
    func testNoGradeRuinsSkinWhiteBlackOrASmoothRamp() {
        // From a light face to a dark one.
        let skins: [[Double]] = [[0.90, 0.72, 0.60], [0.78, 0.52, 0.36], [0.66, 0.44, 0.30],
                                 [0.55, 0.36, 0.25], [0.45, 0.29, 0.21], [0.36, 0.22, 0.16]]
        for kind in LookGrades.kinds {
            let name: String = kind.rawValue

            // Every colour stays a colour.
            var outside: Int = 0
            for redStep in 0...8 {
                for greenStep in 0...8 {
                    for blueStep in 0...8 {
                        let made = LookGrades.color(kind, red: Double(redStep) / 8.0, green: Double(greenStep) / 8.0,
                                                    blue: Double(blueStep) / 8.0)
                        guard let colour = made else {
                            outside += 1
                            continue
                        }
                        let lowest: Double = min(colour.red, min(colour.green, colour.blue))
                        let highest: Double = max(colour.red, max(colour.green, colour.blue))
                        if !(lowest >= 0.0 && highest <= 1.0) {
                            outside += 1
                        }
                    }
                }
            }
            XCTAssertEqual(outside, 0, "\(name): \(outside) colours leave the range 0 to 1")

            // Skin stays warm: red above green above blue, as in a healthy face.
            for skin in skins {
                guard let colour = LookGrades.color(kind, red: skin[0], green: skin[1], blue: skin[2]) else {
                    XCTFail("\(name): no colour came back for skin")
                    continue
                }
                XCTAssertGreaterThan(colour.red, colour.green + 0.03, "\(name): skin \(skin) turns grey or green")
                XCTAssertGreaterThan(colour.green, colour.blue + 0.005, "\(name): skin \(skin) turns pink or blue")
            }

            // White stays light and close to white, black stays dark.
            if let white = LookGrades.color(kind, red: 1, green: 1, blue: 1) {
                let lowest: Double = min(white.red, min(white.green, white.blue))
                let highest: Double = max(white.red, max(white.green, white.blue))
                XCTAssertGreaterThan(lowest, 0.75, "\(name): white becomes dark or a strong colour")
                XCTAssertLessThan(highest - lowest, 0.22, "\(name): white becomes a strong colour")
            } else {
                XCTFail("\(name): no colour came back for white")
            }
            if let black = LookGrades.color(kind, red: 0, green: 0, blue: 0) {
                let highest: Double = max(black.red, max(black.green, black.blue))
                XCTAssertLessThan(highest, 0.28, "\(name): black becomes grey")
            } else {
                XCTFail("\(name): no colour came back for black")
            }

            // A grey ramp from black to white only ever gets lighter.
            var last: Double = -1
            var falls: Int = 0
            for step in 0...64 {
                let grey: Double = Double(step) / 64.0
                guard let colour = LookGrades.color(kind, red: grey, green: grey, blue: grey) else {
                    falls += 1
                    continue
                }
                let light: Double = 0.299 * colour.red + 0.587 * colour.green + 0.114 * colour.blue
                if light <= last {
                    falls += 1
                }
                last = light
            }
            XCTAssertEqual(falls, 0, "\(name): a grey ramp does not get lighter at \(falls) of its 64 steps")
        }
    }

    /// The table Core Image reads is the grade: a flat picture of one colour comes out as the colour
    /// the maths gives. This fails when the table is filled in the wrong order or read in the wrong
    /// colour space. The colours are colours of the table itself (thirty-firsts), where nothing is
    /// read between two entries: skin, sky, a leaf and grey.
    func testTheTableGivesTheColoursOfTheMaths() {
        let patch: CGRect = CGRect(x: 0, y: 0, width: 8, height: 8)
        let middle: Int = (4 * 8 + 4) * 4
        let steps: [[Int]] = [[24, 16, 11], [11, 17, 26], [8, 17, 6], [15, 15, 15]]
        for step in steps {
            let asked: CIColor = CIColor(red: CGFloat(step[0]) / 31.0, green: CGFloat(step[1]) / 31.0,
                                         blue: CGFloat(step[2]) / 31.0)
            let flat: CIImage = CIImage(color: asked).cropped(to: patch)
            // The colour is measured the way the result is measured, so both sides speak of the same colour.
            let before: [UInt8] = pixels(of: flat, in: patch)
            let red: Double = Double(before[middle]) / 255.0
            let green: Double = Double(before[middle + 1]) / 255.0
            let blue: Double = Double(before[middle + 2]) / 255.0

            for kind in LookGrades.kinds {
                let name: String = "\(kind.rawValue) on \(step)"
                guard let wanted = LookGrades.color(kind, red: red, green: green, blue: blue) else {
                    XCTFail("\(name): no colour came back")
                    continue
                }
                let after: [UInt8] = pixels(of: LookGrades.apply(kind, to: flat), in: patch)
                XCTAssertEqual(Double(after[middle]) / 255.0, wanted.red, accuracy: 0.03, "\(name): red")
                XCTAssertEqual(Double(after[middle + 1]) / 255.0, wanted.green, accuracy: 0.03, "\(name): green")
                XCTAssertEqual(Double(after[middle + 2]) / 255.0, wanted.blue, accuracy: 0.03, "\(name): blue")
                XCTAssertGreaterThanOrEqual(Int(after[middle + 3]), 254, "\(name): the picture is not opaque any more")
            }
        }
    }

    // MARK: - Things a person can look at after the run

    /// With SHOTS_DIR set, every look is written there on the app's test photo: gallery-look-<name>.jpg.
    func testGalleryOfEveryLook() throws {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty else { return }
        let directory: URL = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let sheet: CGRect = CGRect(x: 0, y: 0, width: 600, height: 450)
        let picture: CIImage = try samplePicture(width: 600, height: 450)
        for kind in FilterKind.allCases {
            let made: CIImage = look(kind, on: picture)
            guard let image = LookRenderer.context.createCGImage(made, from: sheet) else {
                XCTFail("\(kind.rawValue): the gallery picture could not be drawn")
                continue
            }
            guard let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.88) else {
                XCTFail("\(kind.rawValue): the gallery picture could not be packed as a JPEG")
                continue
            }
            try? data.write(to: directory.appendingPathComponent("gallery-look-\(kind.rawValue).jpg"))
        }
    }
}
