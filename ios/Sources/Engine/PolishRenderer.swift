import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UIKit

// Sajilo Video: the polish engine. It makes the picture she was given as good as it can be:
// a clip that came out dark is brightened, a hazy one gets its blacks back, dull colours get richer,
// and every frame is sharpened a little (a dark clip less, and cleaned of some noise instead).
//
// A clip is measured once, from a few small pictures of its file (`PolishAnalyser`). Every frame of the
// clip then gets the same correction, so nothing flickers and both halves of a cut clip look alike.
// The correction is a pure function of a colour, baked into a colour cube. The compositor uses it for
// the preview and for the saved video alike.
//
// The numbers were tuned on real photographs with a prototype that computes exactly what is written
// here; the unit tests hold a few of its results.

/// What one clip needs to look its best.
struct PolishTuning: Equatable, Hashable {
    /// The input level that becomes black, 0...0.15.
    var black: Double = 0
    /// The input level that becomes white, 0.8...1.
    var white: Double = 1
    /// Under 1 lifts the middle tones, over 1 lowers them.
    var gamma: Double = 1
    /// How strong the S-curve is, 0...0.25.
    var curve: Double = 0
    /// 1 leaves the colours alone, more makes dull colours richer.
    var vibrance: Double = 1
    /// 0 for a bright clip, up to 1 for a dark one: a dark clip is sharpened less and cleaned a little.
    var dim: Double = 0

    /// No change of colour, only the finishing: for a clip that has nothing to measure.
    static let plain = PolishTuning()

    /// True when the colours stay exactly as they are.
    var leavesColoursAlone: Bool {
        return black == 0 && white == 1 && gamma == 1 && curve == 0 && vibrance == 1
    }
}

/// Collects what a few small pictures of one clip look like: how bright and how colourful.
struct PolishMeter {
    /// How many pixels have each brightness, 0...255.
    private(set) var histogram: [Int] = [Int](repeating: 0, count: 256)
    private(set) var total: Int = 0
    /// The sum over all pixels of (largest channel - smallest channel), 0...255 each.
    private(set) var chromaSum: Int = 0

    /// The longest side a picture is measured at. More would only cost time.
    static let side: Int = 96

    /// One pixel, each channel 0...255 (sRGB as stored).
    mutating func add(red: Int, green: Int, blue: Int) {
        let r = min(max(red, 0), 255)
        let g = min(max(green, 0), 255)
        let b = min(max(blue, 0), 255)
        let luma = (54 * r + 183 * g + 19 * b) >> 8
        histogram[min(luma, 255)] += 1
        chromaSum += max(r, max(g, b)) - min(r, min(g, b))
        total += 1
    }

    /// Every pixel of a small copy of the picture. False when the picture cannot be read.
    @discardableResult
    mutating func add(_ image: CGImage) -> Bool {
        let fullWidth = image.width
        let fullHeight = image.height
        guard fullWidth > 0, fullHeight > 0 else { return false }
        let longest = Double(max(fullWidth, fullHeight))
        let scale = min(1.0, Double(PolishMeter.side) / longest)
        let width = max(1, Int((Double(fullWidth) * scale).rounded()))
        let height = max(1, Int((Double(fullHeight) * scale).rounded()))

        let space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: width * 4,
                                      space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let raw = context.data else { return false }
        let rowBytes = context.bytesPerRow
        let pixels = raw.bindMemory(to: UInt8.self, capacity: rowBytes * height)
        for row in 0..<height {
            for column in 0..<width {
                let offset = row * rowBytes + column * 4
                // A see-through pixel says nothing about the light.
                if pixels[offset + 3] < 250 { continue }
                add(red: Int(pixels[offset]), green: Int(pixels[offset + 1]), blue: Int(pixels[offset + 2]))
            }
        }
        return true
    }

    /// The brightness (0...1) under which `share` of the pixels lie.
    func level(under share: Double) -> Double {
        guard total > 0 else { return 0 }
        let target = share * Double(total)
        var run = 0
        for index in 0..<256 {
            run += histogram[index]
            if Double(run) >= target {
                return Double(index) / 255.0
            }
        }
        return 1.0
    }
}

enum PolishRenderer {

    // MARK: - From the measurement to the correction

    /// What a clip needs, from what was measured. A picture with nothing to measure (too small, or one
    /// flat colour such as a title card or a black frame) gets `PolishTuning.plain`.
    static func tuning(from meter: PolishMeter) -> PolishTuning {
        var tuning = PolishTuning()
        let total = meter.total
        guard total >= 16 else { return tuning }

        let black = meter.level(under: 0.005)
        let white = meter.level(under: 0.995)
        let median = meter.level(under: 0.5)
        guard white - black >= 0.08 else { return tuning }

        var sum = 0.0
        for index in 0..<256 {
            sum += Double(index) * Double(meter.histogram[index])
        }
        let mean = sum / Double(total)
        var squares = 0.0
        for index in 0..<256 {
            let off = Double(index) - mean
            squares += off * off * Double(meter.histogram[index])
        }
        let sigma = (squares / Double(total)).squareRoot() / 255.0
        let chroma = Double(meter.chromaSum) / (255.0 * Double(total))

        // 1. Levels. Haze lifts the blacks; a dark exposure leaves the whites low. Part of the way only,
        //    and never more than a quarter brighter: an evening must stay an evening.
        if black > 0.03 {
            tuning.black = min(black, 0.20) * 0.75
        }
        if white < 0.94 {
            tuning.white = max(1.0 - (1.0 - white) * 0.6, 0.80)
        }
        let span = tuning.white - tuning.black

        // 2. The middle tones. A picture that is dark on purpose (a street at night, a figure against
        //    the sunset) has much deep shadow and a wide spread for its middle: it is left dark.
        let deepLimit = tuning.black + 0.10 * span
        var deep = 0
        for index in 0..<256 {
            if Double(index) / 255.0 < deepLimit {
                deep += meter.histogram[index]
            }
        }
        let deepShare = Double(deep) / Double(total)
        let middle = clamp((median - tuning.black) / span, 0.02, 0.98)
        var target = middle
        if middle < 0.44 {
            let lowKey = clamp(1.5 - sigma / max(median, 0.02), 0.0, 1.0)
            let pull = 0.55 * clamp(1.0 - 1.6 * deepShare, 0.15, 1.0) * lowKey
            target = middle + (0.44 - middle) * pull
        } else if middle > 0.60 {
            target = middle + (0.60 - middle) * 0.35
        }
        tuning.gamma = clamp(log(target) / log(middle), 0.70, 1.15)

        // 3. A little more contrast, more when the picture is flat.
        let flat = clamp((0.19 - sigma / span) * 1.5, 0.0, 0.20)
        tuning.curve = 0.05 + flat

        // 4. Colour: a dull picture gets more, a rich one is left alone, and one that is nearly grey by
        //    nature (mist, night) gets little, or its faint tint would turn into a colour cast.
        if chroma > 0.36 {
            tuning.vibrance = 1.0
        } else {
            tuning.vibrance = 1.04 + clamp((0.20 - chroma) * 2.2, 0.0, 0.26) * clamp(chroma / 0.07, 0.3, 1.0)
        }

        // 5. A dark clip is noisy: it is sharpened less and cleaned a little.
        tuning.dim = clamp((0.30 - median) / 0.20, 0.0, 1.0)

        // Two decimals, so that clips of the same kind share one colour cube.
        tuning.black = hundredths(tuning.black)
        tuning.white = hundredths(tuning.white)
        tuning.gamma = hundredths(tuning.gamma)
        tuning.curve = hundredths(tuning.curve)
        tuning.vibrance = hundredths(tuning.vibrance)
        tuning.dim = hundredths(tuning.dim)
        return tuning
    }

    // MARK: - The correction of one colour

    /// One colour through the correction, every channel 0...1 (sRGB as stored). This function fills the
    /// colour cube, and the tests compare it with the prototype.
    static func corrected(red: Double, green: Double, blue: Double,
                          tuning: PolishTuning) -> (red: Double, green: Double, blue: Double) {
        let roll = shoulder(of: tuning)
        var r = shaped(red, tuning: tuning, roll: roll)
        var g = shaped(green, tuning: tuning, roll: roll)
        var b = shaped(blue, tuning: tuning, roll: roll)
        if tuning.vibrance != 1.0 {
            let top = max(r, max(g, b))
            let low = min(r, min(g, b))
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            // The less colour a pixel has, the more it gets: strong colours and skin are not pushed.
            let rest = 1.0 - (top - low)
            let factor = 1.0 + (tuning.vibrance - 1.0) * rest * rest.squareRoot()
            r = clamp(luma + (r - luma) * factor, 0.0, 1.0)
            g = clamp(luma + (g - luma) * factor, 0.0, 1.0)
            b = clamp(luma + (b - luma) * factor, 0.0, 1.0)
        }
        return (red: r, green: g, blue: b)
    }

    /// After the stretch the brightest input stands above 1. From `knee` up the picture rolls off along
    /// a parabola that leaves the straight line with its slope and lands exactly on 1, so nothing is cut
    /// off and white stays white. `bend` is 0 when there is nothing to roll off.
    private static func shoulder(of tuning: PolishTuning) -> (bend: Double, knee: Double) {
        let span = max(tuning.white - tuning.black, 0.2)
        let top = (1.0 - tuning.black) / span
        if top <= 1.0005 {
            return (bend: 0.0, knee: 1.0)
        }
        let knee = min(0.85, 1.95 - top)
        let reach = top - knee
        if reach <= 0.0 {
            return (bend: 0.0, knee: 1.0)
        }
        return (bend: (top - 1.0) / (reach * reach), knee: knee)
    }

    /// One channel: levels, the roll-off, the middle tones, the S-curve.
    private static func shaped(_ value: Double, tuning: PolishTuning, roll: (bend: Double, knee: Double)) -> Double {
        let span = max(tuning.white - tuning.black, 0.2)
        var x = (value - tuning.black) / span
        if x <= 0.0 {
            return 0.0
        }
        if roll.bend > 0.0 && x > roll.knee {
            let over = x - roll.knee
            x = x - roll.bend * over * over
        }
        if tuning.gamma != 1.0 && x > 0.0 {
            x = pow(x, tuning.gamma)
        }
        if tuning.curve > 0.0 {
            x = x - tuning.curve * sin(2.0 * Double.pi * x) / (2.0 * Double.pi)
        }
        return clamp(x, 0.0, 1.0)
    }

    // MARK: - The correction of a picture

    /// The picture with the clip's correction. Same extent, and a see-through picture keeps its alpha.
    /// Returns the picture itself when the tuning changes no colour.
    static func correct(_ image: CIImage, tuning: PolishTuning) -> CIImage {
        if tuning.leavesColoursAlone { return image }
        guard let filter = CIFilter(name: "CIColorCubeWithColorSpace") else { return image }
        let data = cubeData(for: tuning)
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(NSNumber(value: cubeDimension), forKey: "inputCubeDimension")
        filter.setValue(data, forKey: "inputCubeData")
        filter.setValue(cubeColorSpace, forKey: "inputColorSpace")
        guard let output = filter.outputImage else { return image }
        return output.cropped(to: image.extent)
    }

    /// Makes the cube of a tuning ahead of time, off the compositor's queue, so the first frame of the
    /// clip does not wait for it.
    static func warm(_ tuning: PolishTuning) {
        if tuning.leavesColoursAlone { return }
        _ = cubeData(for: tuning)
    }

    // MARK: - The finishing of a frame

    /// The picture of one clip, finished: a dark clip is cleaned of some noise, then every clip is
    /// sharpened a little. `picture` is the clip at the size it is shown (it may be smaller than the
    /// canvas, with free room beside it); it comes back with the same extent. The strength follows the
    /// size of the canvas, so the small preview and the large saved video look alike.
    static func finish(_ picture: CIImage, canvasRect: CGRect, tuning: PolishTuning) -> CIImage {
        let shortSide = Double(min(canvasRect.width, canvasRect.height))
        guard shortSide >= 64, shortSide.isFinite else { return picture }
        let extent = picture.extent
        guard !extent.isInfinite, !extent.isNull else { return picture }
        // Whole pixels only: a border that lies between two pixels is half see-through, and repeated
        // outwards it would become a dark rim for the sharpening to pull in. The border itself stays
        // as it is, under the finished inside.
        let within = extent.intersection(canvasRect)
        let left = within.minX.rounded(.up)
        let bottom = within.minY.rounded(.up)
        let inner = CGRect(x: left, y: bottom,
                           width: within.maxX.rounded(.down) - left,
                           height: within.maxY.rounded(.down) - bottom)
        guard inner.width >= 8, inner.height >= 8 else { return picture }
        let dim = clamp(tuning.dim, 0.0, 1.0)
        // The edge pixels are repeated outwards, so the filters find no dark rim to pull in.
        var result = picture.cropped(to: inner).clampedToExtent()

        if dim > 0.05 {
            let clean = CIFilter.noiseReduction()
            clean.inputImage = result
            clean.noiseLevel = Float(0.008 + 0.016 * dim)
            clean.sharpness = 0.4
            if let cleaned = clean.outputImage {
                result = cleaned
            }
        }

        let sharpen = CIFilter.sharpenLuminance()
        sharpen.inputImage = result
        sharpen.sharpness = Float(0.42 * (1.0 - 0.6 * dim))
        sharpen.radius = Float(max(1.6 * shortSide / 1080.0, 0.6))
        if let sharpened = sharpen.outputImage {
            result = sharpened
        }
        // Putting one picture over another rounds the outline to whole pixels (seen in the tests: a border
        // at 218.75 came back at 218). The last cut gives the picture its own outline back.
        return result.cropped(to: inner).composited(over: picture).cropped(to: extent)
    }

    // MARK: - Cube

    private static let cubeDimension = 32
    private static let cacheLimit = 40
    private static let cubeColorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let cacheLock = NSLock()
    private static var cubeCache: [PolishTuning: Data] = [:]

    /// The cube of a tuning. Called from the compositor's queue for every frame, and from the preview
    /// and an export at the same time, so the cache is guarded by a lock.
    private static func cubeData(for tuning: PolishTuning) -> Data {
        // The finishing value is no part of the colours.
        var key = tuning
        key.dim = 0
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cached = cubeCache[key] {
            return cached
        }
        let data = makeCubeData(for: key)
        if cubeCache.count >= cacheLimit {
            cubeCache.removeAll()
        }
        cubeCache[key] = data
        return data
    }

    /// Float32 RGBA with alpha 1, red varying fastest (the order Core Image expects).
    private static func makeCubeData(for tuning: PolishTuning) -> Data {
        let size = cubeDimension
        let step = 1.0 / Double(size - 1)
        var cube = [Float](repeating: 0, count: size * size * size * 4)
        var index = 0
        for blueIndex in 0..<size {
            let blue = Double(blueIndex) * step
            for greenIndex in 0..<size {
                let green = Double(greenIndex) * step
                for redIndex in 0..<size {
                    let red = Double(redIndex) * step
                    let color = corrected(red: red, green: green, blue: blue, tuning: tuning)
                    cube[index] = Float(color.red)
                    cube[index + 1] = Float(color.green)
                    cube[index + 2] = Float(color.blue)
                    cube[index + 3] = 1.0
                    index += 4
                }
            }
        }
        return cube.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    // MARK: - Small maths

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        if value.isNaN { return low }
        return min(max(value, low), high)
    }

    private static func hundredths(_ value: Double) -> Double {
        return (value * 100.0 + 0.5).rounded(.down) / 100.0
    }
}

/// Measures the clips of a project. A file is measured once and remembered for as long as the app runs.
enum PolishAnalyser {
    private static let lock = NSLock()
    private static var kept: [String: PolishTuning] = [:]
    private static let keepLimit = 400
    /// How often no picture could be read from a file. After two tries it is not asked again while the
    /// app runs: a video that cannot be read would cost every preview build a wait.
    private static var failures: [String: Int] = [:]
    private static let triesAllowed = 2

    /// The tuning of every clip that could be measured, by the clip's file name. Files that were measured
    /// before come from memory; the others are read four at a time. A file that gave no picture twice is
    /// left out without another try.
    static func tunings(for clips: [Clip], mediaFolder: URL) async -> [String: PolishTuning] {
        var result: [String: PolishTuning] = [:]
        var waiting: [Clip] = []
        var keys: [String: String] = [:]
        var seen = Set<String>()
        for clip in clips {
            let name = clip.fileName
            if name.isEmpty || seen.contains(name) { continue }
            seen.insert(name)
            let key = fileKey(name, mediaFolder: mediaFolder)
            keys[name] = key
            if let known = remembered(key) {
                result[name] = known
            } else if !gaveUp(on: key) {
                waiting.append(clip)
            }
        }

        var index = 0
        while index < waiting.count {
            let upper = min(index + 4, waiting.count)
            let group: [Clip] = Array(waiting[index..<upper])
            let found: [PolishFinding] = await withTaskGroup(of: PolishFinding.self) { tasks -> [PolishFinding] in
                for clip in group {
                    tasks.addTask {
                        let tuning = await PolishAnalyser.measure(clip, mediaFolder: mediaFolder)
                        return PolishFinding(fileName: clip.fileName, tuning: tuning)
                    }
                }
                var collected: [PolishFinding] = []
                for await finding in tasks {
                    collected.append(finding)
                }
                return collected
            }
            for finding in found {
                let key: String? = keys[finding.fileName]
                guard let tuning = finding.tuning else {
                    if let key { noteFailure(of: key) }
                    continue
                }
                result[finding.fileName] = tuning
                if let key { remember(tuning, for: key) }
                PolishRenderer.warm(tuning)
            }
            index = upper
        }
        return result
    }

    /// One clip: a photo itself, or three moments of the whole video file (not only of the part in use,
    /// so trimming or cutting a clip never changes how it looks). nil when no picture could be read.
    static func measure(_ clip: Clip, mediaFolder: URL) async -> PolishTuning? {
        var meter = PolishMeter()
        switch clip.kind {
        case .photo:
            if let picture = await Thumbnailer.image(for: clip, mediaFolder: mediaFolder, sourceTime: nil, maxPixel: 128),
               let pixels = picture.cgImage {
                meter.add(pixels)
            }
        case .video:
            var length = clip.sourceDuration
            if !(length > 0) {
                length = await MediaProbe.duration(of: mediaFolder.appendingPathComponent(clip.fileName))
            }
            if !(length > 0) || !length.isFinite {
                length = 0
            }
            let shares: [Double] = length > 2 ? [0.15, 0.5, 0.85] : [0.5]
            for share in shares {
                let moment = length * share
                // Any frame within a second tells the light just as well and is quicker to read.
                if let picture = await Thumbnailer.image(for: clip, mediaFolder: mediaFolder, sourceTime: moment,
                                                         maxPixel: 128, tolerance: 1.0),
                   let pixels = picture.cgImage {
                    meter.add(pixels)
                }
            }
        }
        guard meter.total > 0 else { return nil }
        return PolishRenderer.tuning(from: meter)
    }

    /// The file by its place, size and date: a file that was written again is measured again.
    private static func fileKey(_ fileName: String, mediaFolder: URL) -> String {
        let url = mediaFolder.appendingPathComponent(fileName)
        var size: Int64 = 0
        var stamp: Double = 0
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) {
            if let number = attributes[.size] as? NSNumber {
                size = number.int64Value
            }
            if let date = attributes[.modificationDate] as? Date {
                stamp = date.timeIntervalSince1970
            }
        }
        return "\(url.path)|\(size)|\(Int64(stamp))"
    }

    private static func remembered(_ key: String) -> PolishTuning? {
        lock.lock()
        defer { lock.unlock() }
        return kept[key]
    }

    private static func remember(_ tuning: PolishTuning, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        if kept.count >= keepLimit {
            kept.removeAll()
        }
        kept[key] = tuning
        failures[key] = nil
    }

    private static func gaveUp(on key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return (failures[key] ?? 0) >= triesAllowed
    }

    private static func noteFailure(of key: String) {
        lock.lock()
        defer { lock.unlock() }
        if failures.count >= keepLimit {
            failures.removeAll()
        }
        failures[key] = (failures[key] ?? 0) + 1
    }
}

/// What measuring one file gave.
private struct PolishFinding {
    let fileName: String
    let tuning: PolishTuning?
}
