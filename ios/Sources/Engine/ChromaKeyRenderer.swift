import CoreGraphics
import CoreImage
import Foundation
import UIKit

/// Green screen: makes one key colour of a picture see-through, takes the cast of that colour out of
/// what stays, cleans the outline, and finds the key colour of a picture. A clip without a cloth is
/// handed to `PersonCutout`.
enum ChromaKeyRenderer {

    // MARK: - Public API

    /// What the compositor calls for a green-screen clip. `.color`: the key colour becomes see-through
    /// (`removeColor` with the key's hue, strength and edge). `.person`: everything but the people does
    /// (`PersonCutout`). The result has the same extent as the input and premultiplied alpha.
    static func cutOut(_ image: CIImage, key: ChromaKey) -> CIImage {
        switch key.mode {
        case .color:
            return removeColor(from: image, hue: key.hue, strength: key.strength, edge: key.edge)
        case .person:
            return PersonCutout.cutOut(image, edge: key.edge)
        }
    }

    /// Makes the key colour see-through (premultiplied alpha). What stays loses the cast of the key colour
    /// (the green rim on skin, hair and white clothes), and with `edge` above 0 its outline is pulled in a
    /// little and softened. Greys, white, black and skin tones stay. The result has the same extent as the
    /// input. `hue` 0...1, `strength` 0...1, `edge` 0...1 (0 = the outline as the colour alone gives it).
    static func removeColor(from image: CIImage, hue: Double, strength: Double,
                            edge: Double = ChromaKey.defaultEdge) -> CIImage {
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
        let keyed = output.cropped(to: image.extent)
        return cleanEdge(of: keyed, edge: edge)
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
    /// Each entry says how see-through a colour becomes and what colour the part that stays gets.
    private static func makeCubeData(keyHue: Double, strength: Double) -> Data {
        let size = cubeDimension
        let inner = 0.035 + 0.11 * strength
        let outer = inner + 0.05
        let step = 1.0 / Double(size - 1)
        let sixth = 1.0 / 6.0

        var cube = [Float](repeating: 0, count: size * size * size * 4)
        var index = 0
        for blueIndex in 0..<size {
            let blue = Double(blueIndex) * step
            for greenIndex in 0..<size {
                let green = Double(greenIndex) * step
                for redIndex in 0..<size {
                    let red = Double(redIndex) * step
                    let color = hsv(red: red, green: green, blue: blue)

                    // How far the hue lies from the key, the short way round the circle. Negative: under it.
                    var offset = color.h - keyHue
                    if offset > 0.5 { offset -= 1.0 }
                    if offset < -0.5 { offset += 1.0 }
                    let distance = abs(offset)

                    let amount = (1.0 - smoothstep(inner, outer, distance))
                        * smoothstep(0.12, 0.30, color.s)
                        * smoothstep(0.08, 0.20, color.v)
                    let alpha = 1.0 - amount

                    var outRed = red
                    var outGreen = green
                    var outBlue = blue
                    if alpha > 0.0 && color.s > 0.0 && distance < sixth {
                        // Spill: a pixel that stays but leans towards the key colour (skin, hair or a white
                        // shirt lit by the green cloth) loses that cast. With the key turned onto pure
                        // green this is "green may not be more than the larger of red and blue": the key's
                        // own share goes, the two other channels stay. The share is largest at the key hue
                        // and nothing a sixth of the circle away, so colours far from the key are untouched.
                        let closeness = 1.0 - distance * 6.0
                        let value = color.v * (1.0 - color.s * closeness)
                        var saturation = 0.0
                        if value > 0.0 {
                            saturation = color.v * color.s * (1.0 - closeness) / value
                        }
                        let borderHue = offset < 0.0 ? keyHue - sixth : keyHue + sixth
                        let clean = rgb(hue: borderHue, saturation: saturation, value: value)
                        outRed = clean.r
                        outGreen = clean.g
                        outBlue = clean.b
                    }

                    cube[index] = Float(outRed * alpha)
                    cube[index + 1] = Float(outGreen * alpha)
                    cube[index + 2] = Float(outBlue * alpha)
                    cube[index + 3] = Float(alpha)
                    index += 4
                }
            }
        }
        return cube.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    // MARK: - Edge

    /// Shorter side, in pixels, of the reduced picture the outline is worked out on. The outline of a
    /// larger picture (4K) comes from this size, which looks the same and costs far less.
    private static let matteShortSide = 720.0

    /// Pulls the outline of what stays in a little and softens it, so that no thin rim of the key colour
    /// is left around a person. `keyed` comes from the cube: premultiplied alpha, the cast already taken
    /// out. With `edge` 0 (or a picture too small for an outline) `keyed` comes back untouched.
    private static func cleanEdge(of keyed: CIImage, edge: Double) -> CIImage {
        guard edge.isFinite, edge > 0.0 else { return keyed }
        let extent = keyed.extent
        guard !extent.isInfinite, !extent.isNull else { return keyed }
        let shortSide = Double(min(extent.width, extent.height))
        guard shortSide.isFinite, shortSide >= 8.0 else { return keyed }

        // 1. How much of each pixel stays, as an opaque grey picture: white stays, black goes. Its edge
        // pixels are repeated outwards, so nothing is pulled in along the border of the picture.
        let alphaOnly = CIVector(x: 0, y: 0, z: 0, w: 1)
        var matte = keyed
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": alphaOnly,
                "inputGVector": alphaOnly,
                "inputBVector": alphaOnly,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": alphaOnly
            ])
            .cropped(to: extent)
            .clampedToExtent()

        // 2. Worked out small when the picture is large.
        let scale = min(1.0, matteShortSide / shortSide)
        if scale < 1.0 {
            matte = matte.transformed(by: CGAffineTransform(scaleX: CGFloat(scale), y: CGFloat(scale)))
        }

        // 3. Pulled in by whole pixels, then softened. Pinholes inside the person (a hair, a grain of
        // noise) are closed first: pulling in would make each of them larger.
        let amount = min(edge, 1.0)
        let reach = amount * 0.006 * shortSide * scale
        let shrink = reach.rounded()
        if shrink >= 1.0 {
            matte = matte
                .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 1.0])
                .applyingFilter("CIMorphologyMinimum", parameters: [kCIInputRadiusKey: shrink + 1.0])
        }
        let softness = max(0.5, reach * 0.5 + 0.25)
        matte = matte.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: softness])

        if scale < 1.0 {
            let back = CGFloat(1.0 / scale)
            matte = matte.transformed(by: CGAffineTransform(scaleX: back, y: back))
        }

        // 4. The matte thins the keyed picture: a pixel the colour already took away can never come
        // back as a dark rim, and where the matte is white the picture is exactly what the cube gave.
        let clear = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: extent)
        return keyed
            .applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: clear,
                kCIInputMaskImageKey: matte.cropped(to: extent)
            ])
            .cropped(to: extent)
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

    /// The colour of a hue, a saturation and a value. The hue goes round: 1.2 is the same as 0.2.
    private static func rgb(hue: Double, saturation: Double, value: Double) -> (r: Double, g: Double, b: Double) {
        let s = min(max(saturation, 0.0), 1.0)
        let v = min(max(value, 0.0), 1.0)
        let wrapped = hue - hue.rounded(.down)
        let scaled = wrapped * 6.0
        let whole = scaled.rounded(.down)
        let sector = Int(whole) % 6
        let fraction = scaled - whole
        let p = v * (1.0 - s)
        let q = v * (1.0 - s * fraction)
        let t = v * (1.0 - s * (1.0 - fraction))
        switch sector {
        case 0: return (r: v, g: t, b: p)
        case 1: return (r: q, g: v, b: p)
        case 2: return (r: p, g: v, b: t)
        case 3: return (r: p, g: q, b: v)
        case 4: return (r: t, g: p, b: v)
        default: return (r: v, g: p, b: q)
        }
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
