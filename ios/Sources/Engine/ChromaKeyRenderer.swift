import CoreGraphics
import CoreImage
import Foundation
import UIKit

/// Green screen: removes one key colour from a picture and finds the key colour of a picture.
/// Stands alone: it uses no other engine file.
enum ChromaKeyRenderer {

    // MARK: - Public API

    /// Makes the key colour see-through (premultiplied alpha), with a soft edge. Greys, white, black and skin
    /// tones stay. The result has the same extent as the input. `hue` 0...1, `strength` 0...1.
    static func removeColor(from image: CIImage, hue: Double, strength: Double) -> CIImage {
        guard hue.isFinite, strength.isFinite else { return image }
        guard let filter = CIFilter(name: "CIColorCubeWithColorSpace") else { return image }

        // Round to 0.01 so that one cube serves every frame of a clip.
        let wrappedHue = hue - hue.rounded(.down)
        let hueStep = Int((wrappedHue * 100.0).rounded()) % 100
        let clampedStrength = min(max(strength, 0.0), 1.0)
        let strengthStep = Int((clampedStrength * 100.0).rounded())

        let data = cubeData(hueStep: hueStep, strengthStep: strengthStep)

        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(NSNumber(value: cubeDimension), forKey: "inputCubeDimension")
        filter.setValue(data, forKey: "inputCubeData")
        filter.setValue(cubeColorSpace, forKey: "inputColorSpace")

        guard let output = filter.outputImage else { return image }
        return output.cropped(to: image.extent)
    }

    /// Finds the plain background colour of a picture from its border area: a hue 0...1, or nil when the border
    /// is not mostly one strong colour.
    static func detectHue(in image: UIImage) -> Double? {
        guard let cgImage = makeCGImage(from: image) else { return nil }

        let side = 64
        guard let context = CGContext(data: nil,
                                      width: side,
                                      height: side,
                                      bitsPerComponent: 8,
                                      bytesPerRow: side * 4,
                                      space: cubeColorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        // The picture is squeezed into the square. The border ring is the same whatever the orientation is.
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        guard let raw = context.data else { return nil }
        let rowBytes = context.bytesPerRow
        let pixels = raw.bindMemory(to: UInt8.self, capacity: rowBytes * side)

        let border = max(1, Int((Double(side) * 0.12).rounded()))
        let binCount = 36
        var counts = [Int](repeating: 0, count: binCount)
        var hueSums = [Double](repeating: 0.0, count: binCount)
        var ringTotal = 0

        for y in 0..<side {
            for x in 0..<side {
                let inRing = x < border || x >= side - border || y < border || y >= side - border
                if !inRing { continue }
                ringTotal += 1

                let offset = y * rowBytes + x * 4
                let alpha = Double(pixels[offset + 3]) / 255.0
                if alpha < 0.05 { continue }
                let red = min(1.0, Double(pixels[offset]) / 255.0 / alpha)
                let green = min(1.0, Double(pixels[offset + 1]) / 255.0 / alpha)
                let blue = min(1.0, Double(pixels[offset + 2]) / 255.0 / alpha)

                let color = hsv(red: red, green: green, blue: blue)
                if color.s > 0.35 && color.v > 0.25 {
                    let bin = min(binCount - 1, max(0, Int(color.h * Double(binCount))))
                    counts[bin] += 1
                    hueSums[bin] += color.h
                }
            }
        }

        guard ringTotal > 0 else { return nil }

        var best = 0
        for bin in 1..<binCount where counts[bin] > counts[best] {
            best = bin
        }
        guard counts[best] > 0 else { return nil }

        let below = (best + binCount - 1) % binCount
        let above = (best + 1) % binCount
        let groupCount = counts[below] + counts[best] + counts[above]
        guard Double(groupCount) >= 0.55 * Double(ringTotal) else { return nil }

        // Mean hue of the three bins. A neighbour on the other side of the 0 / 1 seam is moved next to the
        // fullest bin before the mean is taken.
        var total = hueSums[best]
        total += hueSums[below] - (below > best ? Double(counts[below]) : 0.0)
        total += hueSums[above] + (above < best ? Double(counts[above]) : 0.0)

        var mean = total / Double(groupCount)
        if mean < 0.0 { mean += 1.0 }
        if mean >= 1.0 { mean -= 1.0 }
        return mean
    }

    // MARK: - Cube

    private static let cubeDimension = 64
    private static let cacheLimit = 6
    private static let cubeColorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let cacheLock = NSLock()
    private static var cubeCache: [Int: Data] = [:]

    /// The cube for a key hue and strength, both in steps of 0.01. Called from the compositor's background
    /// queue for every frame, so the cache is guarded by a lock.
    private static func cubeData(hueStep: Int, strengthStep: Int) -> Data {
        let key = hueStep * 1000 + strengthStep
        cacheLock.lock()
        defer { cacheLock.unlock() }

        if let cached = cubeCache[key] {
            return cached
        }
        let data = makeCubeData(keyHue: Double(hueStep) / 100.0, strength: Double(strengthStep) / 100.0)
        if cubeCache.count >= cacheLimit {
            cubeCache.removeAll()
        }
        cubeCache[key] = data
        return data
    }

    /// Float32 RGBA, premultiplied alpha, red varying fastest (the order Core Image expects).
    private static func makeCubeData(keyHue: Double, strength: Double) -> Data {
        let size = cubeDimension
        let inner = 0.035 + 0.11 * strength
        let outer = inner + 0.05
        let step = 1.0 / Double(size - 1)

        var cube = [Float](repeating: 0, count: size * size * size * 4)
        var index = 0
        for blueIndex in 0..<size {
            let blue = Double(blueIndex) * step
            for greenIndex in 0..<size {
                let green = Double(greenIndex) * step
                for redIndex in 0..<size {
                    let red = Double(redIndex) * step
                    let color = hsv(red: red, green: green, blue: blue)

                    var distance = abs(color.h - keyHue)
                    if distance > 0.5 { distance = 1.0 - distance }

                    let amount = (1.0 - smoothstep(inner, outer, distance))
                        * smoothstep(0.12, 0.30, color.s)
                        * smoothstep(0.08, 0.20, color.v)
                    let alpha = 1.0 - amount

                    cube[index] = Float(red * alpha)
                    cube[index + 1] = Float(green * alpha)
                    cube[index + 2] = Float(blue * alpha)
                    cube[index + 3] = Float(alpha)
                    index += 4
                }
            }
        }
        return cube.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    // MARK: - Maths

    private static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        if edge1 <= edge0 { return x < edge0 ? 0.0 : 1.0 }
        let t = min(max((x - edge0) / (edge1 - edge0), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    /// Hue, saturation and value, each 0...1. A grey has hue 0 and saturation 0.
    private static func hsv(red: Double, green: Double, blue: Double) -> (h: Double, s: Double, v: Double) {
        let maxValue = max(red, max(green, blue))
        let minValue = min(red, min(green, blue))
        let delta = maxValue - minValue

        var hue = 0.0
        if delta > 0.0 {
            if maxValue == red {
                hue = (green - blue) / delta
            } else if maxValue == green {
                hue = 2.0 + (blue - red) / delta
            } else {
                hue = 4.0 + (red - green) / delta
            }
            hue /= 6.0
            if hue < 0.0 { hue += 1.0 }
            if hue >= 1.0 { hue -= 1.0 }
        }
        let saturation = maxValue > 0.0 ? delta / maxValue : 0.0
        return (h: hue, s: saturation, v: maxValue)
    }

    // MARK: - Picture access

    private static func makeCGImage(from image: UIImage) -> CGImage? {
        if let cgImage = image.cgImage {
            return cgImage
        }
        if let ciImage = image.ciImage {
            let extent = ciImage.extent
            if extent.isInfinite || extent.isEmpty { return nil }
            return CIContext().createCGImage(ciImage, from: extent)
        }
        return nil
    }
}
