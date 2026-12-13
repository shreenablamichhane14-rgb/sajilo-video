import CoreGraphics
import CoreImage
import UIKit
import XCTest
@testable import Sajilo

// The moving effects of a clip (`EffectRenderer`): sunlight, glow, old film, old television, the beat,
// the slow zoom, the cartoon, the cinema bars, and the things that move over the picture.
// Every kind must give an opaque picture of exactly the canvas at any moment and in any shape, change
// the picture at its poster moment, and give the same pixels for the same arguments, because the preview
// and the saved video are drawn by the same code and have to agree. The pixels are read from a bitmap
// drawn by the engine's own Core Image context, the way the compositor draws a frame.
// With SHOTS_DIR set, two moments of every kind are written there for a person to look at.

final class EffectTests: XCTestCase {

    private let tall = CGRect(x: 0, y: 0, width: 360, height: 640)
    private let wide = CGRect(x: 0, y: 0, width: 640, height: 360)
    private let moments: [Double] = [0, 0.37, 1.9, 7.3]

    /// The effects that change the picture itself. The others lay moving things over it.
    private var pictureKinds: [EffectKind] {
        return EffectKind.allCases.filter { $0 != EffectKind.none && !$0.hasParticles }
    }

    // MARK: - Helpers

    /// The app's test photo, scaled to cover the canvas and drawn once into plain pixels: opaque and
    /// exactly the canvas, the way the compositor hands a clip to an effect.
    private func samplePicture(on canvas: CGRect) throws -> CIImage {
        let url: URL = try XCTUnwrap(Bundle.main.url(forResource: "sample_photo", withExtension: "jpg"),
                                     "sample_photo.jpg is not in the app bundle")
        let photo: CIImage = try XCTUnwrap(CIImage(contentsOf: url), "sample_photo.jpg cannot be read")
        let size: CGRect = photo.extent
        let scale: CGFloat = max(canvas.width / max(size.width, 1), canvas.height / max(size.height, 1))
        let placing: CGAffineTransform = CGAffineTransform(translationX: -size.midX, y: -size.midY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: canvas.midX, y: canvas.midY))
        let black: CIImage = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: canvas)
        let placed: CIImage = photo.transformed(by: placing).cropped(to: canvas).composited(over: black)
        let drawn: CGImage = try XCTUnwrap(LookRenderer.context.createCGImage(placed, from: canvas),
                                           "the test photo cannot be drawn")
        let picture = CIImage(cgImage: drawn)
        // The drawn picture starts at zero. A canvas that starts elsewhere gets it moved there.
        if canvas.minX != 0 || canvas.minY != 0 {
            return picture.transformed(by: CGAffineTransform(translationX: canvas.minX, y: canvas.minY))
        }
        return picture
    }

    /// One call of the renderer, for a clip that shows from second 0 to second 4.
    private func effect(_ kind: EffectKind, on picture: CIImage, canvas: CGRect, at moment: Double) -> CIImage {
        return EffectRenderer.apply(kind, to: picture, canvasRect: canvas, time: moment,
                                    clipStart: 0, clipDuration: 4)
    }

    /// The picture as RGBA bytes (sRGB, four a pixel), drawn by the engine's own Core Image context.
    private func pixels(of image: CIImage, on canvas: CGRect) -> [UInt8] {
        let width: Int = Int(canvas.width)
        let height: Int = Int(canvas.height)
        let rowBytes: Int = width * 4
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        data.withUnsafeMutableBytes { buffer in
            if let base = buffer.baseAddress {
                LookRenderer.context.render(image, toBitmap: base, rowBytes: rowBytes, bounds: canvas,
                                            format: CIFormat.RGBA8, colorSpace: space)
            }
        }
        return data
    }

    /// The lowest alpha among the four corner pixels and the middle one. 255 is fully opaque.
    private func lowestAlpha(_ data: [UInt8], width: Int, height: Int) -> Int {
        guard width > 0, height > 0, data.count >= width * height * 4 else { return 0 }
        let spots: [Int] = [0, width - 1, (height - 1) * width, height * width - 1,
                            (height / 2) * width + width / 2]
        var lowest: Int = 255
        for spot in spots {
            lowest = min(lowest, Int(data[spot * 4 + 3]))
        }
        return lowest
    }

    /// How many of the pixels looked at differ by more than `gap` levels in red, green or blue.
    /// Every third pixel of every third row is looked at: 25,680 of them on the two test canvases.
    private func changedPixels(_ first: [UInt8], _ second: [UInt8], width: Int, height: Int, gap: Int) -> Int {
        guard width > 0, height > 0, first.count == second.count, first.count >= width * height * 4 else {
            return max(width * height, 1)
        }
        var changed: Int = 0
        var y: Int = 0
        while y < height {
            var x: Int = 0
            while x < width {
                let offset: Int = (y * width + x) * 4
                let red: Int = abs(Int(first[offset]) - Int(second[offset]))
                let green: Int = abs(Int(first[offset + 1]) - Int(second[offset + 1]))
                let blue: Int = abs(Int(first[offset + 2]) - Int(second[offset + 2]))
                if red > gap || green > gap || blue > gap {
                    changed += 1
                }
                x += 3
            }
            y += 3
        }
        return changed
    }

    /// The largest difference between two pictures in any one value of any pixel, every pixel looked at.
    /// 0 when the two are the same, 255 when they do not even have the same size.
    private func largestGap(_ first: [UInt8], _ second: [UInt8]) -> Int {
        guard first.count == second.count else { return 255 }
        if first == second { return 0 }
        var largest: Int = 0
        var index: Int = 0
        while index < first.count {
            let gap: Int = abs(Int(first[index]) - Int(second[index]))
            if gap > largest {
                largest = gap
            }
            index += 1
        }
        return largest
    }

    /// The same arguments must give the same pixels. One level of 255 is let through, which no eye can
    /// see and which a graphics chip may round differently; the line in the log says when that happened.
    private func assertSamePixels(_ first: [UInt8], _ again: [UInt8], _ what: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let worst: Int = largestGap(first, again)
        if worst > 0 {
            print("SAJILO-TEST: effects: \(what): two pictures for the same arguments differ by up to \(worst) of 255")
        }
        XCTAssertLessThanOrEqual(worst, 1, "\(what): the same arguments gave two different pictures",
                                 file: file, line: line)
    }

    /// The brightest of red, green and blue at one pixel.
    private func brightest(_ data: [UInt8], x: Int, y: Int, width: Int) -> Int {
        let offset: Int = (y * width + x) * 4
        guard offset >= 0, offset + 2 < data.count else { return 0 }
        return max(Int(data[offset]), max(Int(data[offset + 1]), Int(data[offset + 2])))
    }

    /// The cinema bars on one canvas: a row `inside` pixels from the top and from the bottom lies in a
    /// black bar, a row `outside` pixels from either edge shows the picture.
    private func assertBars(on canvas: CGRect, inside: Int, outside: Int,
                            file: StaticString = #filePath, line: UInt = #line) throws {
        let picture: CIImage = try samplePicture(on: canvas)
        let width: Int = Int(canvas.width)
        let height: Int = Int(canvas.height)
        let name: String = "cinema bars on \(width) x \(height)"
        let made: CIImage = effect(EffectKind.cinemaBars, on: picture, canvas: canvas, at: 1)
        let data: [UInt8] = pixels(of: made, on: canvas)
        let columns: [Int] = [width / 4, width / 2, (width * 3) / 4]
        let barRows: [Int] = [inside, height - 1 - inside]
        for row in barRows {
            for column in columns {
                let light: Int = brightest(data, x: column, y: row, width: width)
                XCTAssertLessThanOrEqual(light, 4, "\(name): row \(row) is not black, it lies in a bar",
                                         file: file, line: line)
            }
        }
        let pictureRows: [Int] = [outside, height - 1 - outside]
        for row in pictureRows {
            var light: Int = 0
            for column in columns {
                light = max(light, brightest(data, x: column, y: row, width: width))
            }
            XCTAssertGreaterThan(light, 30, "\(name): row \(row) is black, the bar is too tall",
                                 file: file, line: line)
        }
    }

    /// Draws one moment of a kind and writes it into the folder for a person to look at.
    private func writeShot(_ kind: EffectKind, on picture: CIImage, canvas: CGRect, at moment: Double,
                           name: String, into directory: URL) {
        let made: CIImage = effect(kind, on: picture, canvas: canvas, at: moment)
        guard let image = LookRenderer.context.createCGImage(made, from: canvas) else {
            XCTFail("\(name): the picture could not be drawn")
            return
        }
        guard let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.88) else {
            XCTFail("\(name): the picture could not be packed as a JPEG")
            return
        }
        try? data.write(to: directory.appendingPathComponent("\(name).jpg"))
    }

    // MARK: - Tests

    /// Every kind, at four moments, upright and wide: exactly the canvas, drawable, opaque.
    func testEveryKindGivesAnOpaquePictureOfExactlyTheCanvas() throws {
        let started = Date()
        var drawn: Int = 0
        let canvases: [CGRect] = [tall, wide]
        for canvas in canvases {
            let picture: CIImage = try samplePicture(on: canvas)
            XCTAssertEqual(picture.extent, canvas, "the test picture is not exactly the canvas")
            let width: Int = Int(canvas.width)
            let height: Int = Int(canvas.height)
            for kind in EffectKind.allCases {
                for moment in moments {
                    let name: String = "\(kind.rawValue) at \(moment) s on \(width) x \(height)"
                    let made: CIImage = effect(kind, on: picture, canvas: canvas, at: moment)
                    XCTAssertEqual(made.extent, canvas, "\(name): the result is not exactly the canvas")
                    let data: [UInt8] = pixels(of: made, on: canvas)
                    drawn += 1
                    let alpha: Int = lowestAlpha(data, width: width, height: height)
                    XCTAssertGreaterThanOrEqual(alpha, 254,
                                                "\(name): a corner or the middle is see-through (alpha \(alpha))")
                }
            }
        }
        let took: String = String(format: "%.2f", Date().timeIntervalSince(started))
        print("SAJILO-TEST: effects: \(drawn) pictures drawn in \(took) s")
    }

    /// At its poster moment every kind but "none" shows another picture than the one that went in.
    func testEveryKindChangesThePictureAtItsPosterMoment() throws {
        let canvases: [CGRect] = [tall, wide]
        for canvas in canvases {
            let picture: CIImage = try samplePicture(on: canvas)
            let width: Int = Int(canvas.width)
            let height: Int = Int(canvas.height)
            let before: [UInt8] = pixels(of: picture, on: canvas)
            for kind in EffectKind.allCases where kind != EffectKind.none {
                let moment: Double = EffectRenderer.posterTime(for: kind)
                let name: String = "\(kind.rawValue) on \(width) x \(height)"
                XCTAssertTrue(moment.isFinite && moment >= 0, "\(name): \(moment) is no moment for a still")
                let made: CIImage = effect(kind, on: picture, canvas: canvas, at: moment)
                let after: [UInt8] = pixels(of: made, on: canvas)
                let changed: Int = changedPixels(before, after, width: width, height: height, gap: 10)
                print("SAJILO-TEST: effects: \(name) at \(moment) s changes \(changed) of 25680 pixels looked at")
                XCTAssertGreaterThan(changed, 12,
                                     "\(name): at its poster moment the picture is the one that went in")
            }
        }
    }

    /// No effect gives the very picture back, at any moment.
    func testNoEffectGivesThePictureBack() throws {
        let picture: CIImage = try samplePicture(on: tall)
        for moment in moments {
            let made: CIImage = effect(EffectKind.none, on: picture, canvas: tall, at: moment)
            XCTAssertTrue(made === picture, "no effect at \(moment) s did not give the picture back")
        }
        XCTAssertEqual(EffectRenderer.posterTime(for: EffectKind.none), 0)
    }

    /// The same arguments twice give the same pixels. A moving kind shows another picture 1.3 seconds
    /// later; the cartoon and the cinema bars stand still.
    func testSameArgumentsSamePixelsAndMovingKindsMove() throws {
        let picture: CIImage = try samplePicture(on: tall)
        let width: Int = Int(tall.width)
        let height: Int = Int(tall.height)
        let standing: [EffectKind] = [EffectKind.none, EffectKind.comic, EffectKind.cinemaBars]
        for kind in EffectKind.allCases {
            let moment: Double = EffectRenderer.posterTime(for: kind)
            let first: [UInt8] = pixels(of: effect(kind, on: picture, canvas: tall, at: moment), on: tall)
            let again: [UInt8] = pixels(of: effect(kind, on: picture, canvas: tall, at: moment), on: tall)
            assertSamePixels(first, again, "\(kind.rawValue) at \(moment) s")
            let later: [UInt8] = pixels(of: effect(kind, on: picture, canvas: tall, at: moment + 1.3), on: tall)
            let moved: Int = changedPixels(first, later, width: width, height: height, gap: 3)
            print("SAJILO-TEST: effects: \(kind.rawValue): \(moved) of 25680 pixels looked at changed in 1.3 s")
            if standing.contains(kind) {
                XCTAssertEqual(moved, 0, "\(kind.rawValue) must stand still, \(moved) pixels changed in 1.3 s")
            } else {
                XCTAssertGreaterThan(moved, 12, "\(kind.rawValue): hardly anything moved in 1.3 s")
            }
        }
        // The kinds that draw from chance (grain, scratches, a slipping band) once more, at another moment.
        let byChance: [EffectKind] = [EffectKind.oldFilm, EffectKind.vhs, EffectKind.lightLeak]
        for kind in byChance {
            let first: [UInt8] = pixels(of: effect(kind, on: picture, canvas: tall, at: 7.3), on: tall)
            let again: [UInt8] = pixels(of: effect(kind, on: picture, canvas: tall, at: 7.3), on: tall)
            assertSamePixels(first, again, "\(kind.rawValue) at 7.3 s")
        }
    }

    /// Black bars at the top and bottom: each about 11 percent of an upright canvas (70 of 640 pixels);
    /// on a wide canvas what stays visible is about 2.35 to 1 (bars of 44 of 360 pixels).
    func testCinemaBarsAreBlackAtTopAndBottom() throws {
        try assertBars(on: tall, inside: 60, outside: 80)
        try assertBars(on: wide, inside: 36, outside: 52)
    }

    /// The slow zoom starts at the picture as it came and comes closer and closer over its clip.
    func testSlowZoomStartsAtThePictureAndComesCloser() throws {
        let picture: CIImage = try samplePicture(on: tall)
        let width: Int = Int(tall.width)
        let height: Int = Int(tall.height)
        let before: [UInt8] = pixels(of: picture, on: tall)
        // A clip that shows from second 5 to second 9.
        let atStart: CIImage = EffectRenderer.apply(EffectKind.slowZoom, to: picture, canvasRect: tall, time: 5,
                                                    clipStart: 5, clipDuration: 4)
        let halfWay: CIImage = EffectRenderer.apply(EffectKind.slowZoom, to: picture, canvasRect: tall, time: 7,
                                                    clipStart: 5, clipDuration: 4)
        let atEnd: CIImage = EffectRenderer.apply(EffectKind.slowZoom, to: picture, canvasRect: tall, time: 9,
                                                  clipStart: 5, clipDuration: 4)
        let changedAtStart: Int = changedPixels(before, pixels(of: atStart, on: tall),
                                                width: width, height: height, gap: 2)
        let changedHalfWay: Int = changedPixels(before, pixels(of: halfWay, on: tall),
                                                width: width, height: height, gap: 10)
        let changedAtEnd: Int = changedPixels(before, pixels(of: atEnd, on: tall),
                                              width: width, height: height, gap: 10)
        print("SAJILO-TEST: effects: slow zoom changes \(changedAtStart), \(changedHalfWay), \(changedAtEnd) "
              + "pixels at the start, half way and at the end")
        XCTAssertEqual(changedAtStart, 0, "at the start of its clip the picture must be as it came")
        XCTAssertGreaterThan(changedHalfWay, 12, "half way through its clip the picture has not come closer")
        XCTAssertGreaterThan(changedAtEnd, changedHalfWay, "the picture must go on coming closer to the end")
    }

    /// The beat jumps closer every half second and is back at rest just before the next one.
    func testBeatJumpsCloserAndFallsBack() throws {
        let picture: CIImage = try samplePicture(on: tall)
        let width: Int = Int(tall.width)
        let height: Int = Int(tall.height)
        let before: [UInt8] = pixels(of: picture, on: tall)
        let onTheBeat: [UInt8] = pixels(of: effect(EffectKind.pulse, on: picture, canvas: tall, at: 1.0), on: tall)
        let atRest: [UInt8] = pixels(of: effect(EffectKind.pulse, on: picture, canvas: tall, at: 1.45), on: tall)
        let nextBeat: [UInt8] = pixels(of: effect(EffectKind.pulse, on: picture, canvas: tall, at: 1.5), on: tall)
        XCTAssertGreaterThan(changedPixels(before, onTheBeat, width: width, height: height, gap: 10), 12,
                             "on the beat the picture has not jumped closer")
        XCTAssertEqual(changedPixels(before, atRest, width: width, height: height, gap: 2), 0,
                       "just before the next beat the picture must be back at rest")
        XCTAssertEqual(changedPixels(onTheBeat, nextBeat, width: width, height: height, gap: 2), 0,
                       "every beat must look like the one before")
    }

    /// Forty pictures of old film in a row, one for each of its 18 pictures a second, and a slip of the
    /// old television: the grain, the scratches, the jump and the slipping band all come by, every
    /// picture is opaque and exactly the canvas, and the film never stands still.
    func testOldFilmAndOldTelevisionFrameByFrame() throws {
        let small = CGRect(x: 0, y: 0, width: 72, height: 128)
        let picture: CIImage = try samplePicture(on: small)
        let width: Int = Int(small.width)
        let height: Int = Int(small.height)

        var last: [UInt8] = []
        var standing: Int = 0
        for number in 0..<40 {
            let moment: Double = Double(number) / 18.0 + 0.01
            let made: CIImage = effect(EffectKind.oldFilm, on: picture, canvas: small, at: moment)
            XCTAssertEqual(made.extent, small, "old film, picture \(number): not exactly the canvas")
            let data: [UInt8] = pixels(of: made, on: small)
            XCTAssertGreaterThanOrEqual(lowestAlpha(data, width: width, height: height), 254,
                                        "old film, picture \(number): a corner or the middle is see-through")
            if !last.isEmpty, changedPixels(last, data, width: width, height: height, gap: 3) <= 12 {
                standing += 1
            }
            last = data
        }
        XCTAssertEqual(standing, 0, "old film stood still between \(standing) of its pictures")

        // Three seconds of the old television, ten pictures a second: slips at 0 and at 2.3 seconds.
        for number in 0..<30 {
            let moment: Double = Double(number) / 10.0 + 0.01
            let made: CIImage = effect(EffectKind.vhs, on: picture, canvas: small, at: moment)
            XCTAssertEqual(made.extent, small, "old television at \(moment) s: not exactly the canvas")
            let data: [UInt8] = pixels(of: made, on: small)
            XCTAssertGreaterThanOrEqual(lowestAlpha(data, width: width, height: height), 254,
                                        "old television at \(moment) s: a corner or the middle is see-through")
        }
    }

    /// Moments, clip times and canvases that make no sense never crash, and never give less than an
    /// opaque picture of the canvas.
    func testOddInputsNeverCrash() throws {
        let small = CGRect(x: 0, y: 0, width: 72, height: 128)
        let picture: CIImage = try samplePicture(on: small)
        let width: Int = Int(small.width)
        let height: Int = Int(small.height)

        let oddMoments: [Double] = [-3.25, Double.nan, Double.infinity, -Double.infinity, 1.0e12]
        for kind in EffectKind.allCases {
            for moment in oddMoments {
                let name: String = "\(kind.rawValue) at \(moment) s"
                let made: CIImage = effect(kind, on: picture, canvas: small, at: moment)
                XCTAssertEqual(made.extent, small, "\(name): the result is not exactly the canvas")
                let alpha: Int = lowestAlpha(pixels(of: made, on: small), width: width, height: height)
                XCTAssertGreaterThanOrEqual(alpha, 254, "\(name): a corner or the middle is see-through")
            }
        }

        // A clip without a usable time.
        let oddStarts: [Double] = [0, Double.nan, -Double.infinity]
        let oddDurations: [Double] = [0, -2, Double.nan, Double.infinity]
        for start in oddStarts {
            for duration in oddDurations {
                let name: String = "slow zoom for a clip from \(start) s for \(duration) s"
                let made: CIImage = EffectRenderer.apply(EffectKind.slowZoom, to: picture, canvasRect: small,
                                                         time: 1, clipStart: start, clipDuration: duration)
                XCTAssertEqual(made.extent, small, "\(name): the result is not exactly the canvas")
                let alpha: Int = lowestAlpha(pixels(of: made, on: small), width: width, height: height)
                XCTAssertGreaterThanOrEqual(alpha, 254, "\(name): a corner or the middle is see-through")
            }
        }

        // A canvas nothing can be drawn on: the picture comes back as it is.
        let noCanvases: [CGRect] = [
            CGRect.zero,
            CGRect.null,
            CGRect.infinite,
            CGRect(x: 0, y: 0, width: 0.4, height: 300),
            CGRect(x: 0, y: 0, width: CGFloat.nan, height: 100),
            CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 100)
        ]
        for kind in EffectKind.allCases {
            for canvas in noCanvases {
                let made: CIImage = effect(kind, on: picture, canvas: canvas, at: 1)
                XCTAssertTrue(made === picture, "\(kind.rawValue) on \(canvas): the picture did not come back")
            }
        }

        // A canvas that does not start at zero.
        let moved = CGRect(x: 12, y: 30, width: 72, height: 128)
        let movedPicture: CIImage = try samplePicture(on: moved)
        XCTAssertEqual(movedPicture.extent, moved, "the moved test picture is not exactly its canvas")
        for kind in pictureKinds {
            let name: String = "\(kind.rawValue) on a canvas that starts at 12, 30"
            let moment: Double = EffectRenderer.posterTime(for: kind)
            let made: CIImage = effect(kind, on: movedPicture, canvas: moved, at: moment)
            XCTAssertEqual(made.extent, moved, "\(name): the result is not exactly the canvas")
            let alpha: Int = lowestAlpha(pixels(of: made, on: moved), width: width, height: height)
            XCTAssertGreaterThanOrEqual(alpha, 254, "\(name): a corner or the middle is see-through")
        }
    }

    /// With SHOTS_DIR set, every kind is written there twice: at its poster moment (a) and 1.3 seconds
    /// later (b), on the app's test photo. The kinds that change the picture itself are also written on
    /// a wide canvas, where the cinema bars follow another rule.
    func testGalleryOfEveryKind() throws {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let upright = CGRect(x: 0, y: 0, width: 540, height: 960)
        let picture: CIImage = try samplePicture(on: upright)
        for kind in EffectKind.allCases {
            let moment: Double = EffectRenderer.posterTime(for: kind)
            writeShot(kind, on: picture, canvas: upright, at: moment,
                      name: "gallery-effect-\(kind.rawValue)-a", into: directory)
            writeShot(kind, on: picture, canvas: upright, at: moment + 1.3,
                      name: "gallery-effect-\(kind.rawValue)-b", into: directory)
        }

        let across = CGRect(x: 0, y: 0, width: 960, height: 540)
        let widePicture: CIImage = try samplePicture(on: across)
        for kind in pictureKinds {
            let moment: Double = EffectRenderer.posterTime(for: kind)
            writeShot(kind, on: widePicture, canvas: across, at: moment,
                      name: "gallery-effect-\(kind.rawValue)-wide", into: directory)
        }
    }
}
