import CoreGraphics
import CoreImage
import Foundation

/// The twelve colour grades of 1.6: looks worked out in code, each with a character of its own.
///
/// A grade is a plain function from a colour to a colour (red, green and blue as sRGB values, 0...1).
/// It is worked out once for a table of 32 x 32 x 32 colours, and Core Image reads that table for
/// every pixel, so a grade costs no more than a stock filter.
///
/// What every grade keeps: brown skin stays healthy (never grey, green or orange plastic), white does
/// not clip into a colour, and smooth areas stay smooth. `keepSkin`, the limit inside `saturate` and
/// the gentle curves are there for that.
enum LookGrades {

    // MARK: - Public API

    /// The grades, in the order the Look panel shows them.
    static let kinds: [FilterKind] = [
        .cinema, .golden, .sunset, .rose, .pastel, .forest,
        .moonlight, .film, .drama, .dream, .festive, .retro
    ]

    /// True for a look that is one of the grades of this file.
    static func isGrade(_ kind: FilterKind) -> Bool {
        switch kind {
        case .cinema, .golden, .sunset, .rose, .pastel, .forest, .moonlight, .film, .drama, .dream, .festive, .retro:
            return true
        case .none, .vivid, .bright, .warm, .cool, .vintage, .sepia, .mono, .noir, .fade, .chrome:
            return false
        }
    }

    /// The picture in one of the grades, at full strength, with the same extent as the input. The
    /// table's alpha is 1 everywhere; `LookRenderer` hands a grade the colours of a picture as if it
    /// were opaque and then gives every pixel its own alpha back, so a see-through picture stays
    /// see-through. A look that is not a grade gives the picture back untouched, and so does a failure.
    static func apply(_ kind: FilterKind, to image: CIImage) -> CIImage {
        guard let data = cubeData(for: kind) else { return image }
        guard let filter = CIFilter(name: "CIColorCubeWithColorSpace") else { return image }

        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(NSNumber(value: cubeDimension), forKey: "inputCubeDimension")
        filter.setValue(data, forKey: "inputCubeData")
        filter.setValue(cubeColorSpace, forKey: "inputColorSpace")

        guard let output = filter.outputImage else { return image }
        let extent = image.extent
        if extent.isInfinite || extent.isEmpty || extent.isNull { return output }
        return output.cropped(to: extent)
    }

    /// The grade as plain numbers: what one colour becomes. Red, green and blue are sRGB values, 0...1.
    /// nil for a look that is not a grade, and for a value that is not a number.
    static func color(_ kind: FilterKind, red: Double, green: Double, blue: Double)
        -> (red: Double, green: Double, blue: Double)? {
        guard red.isFinite, green.isFinite, blue.isFinite else { return nil }
        let o: Triple = (red: clamp01(red), green: clamp01(green), blue: clamp01(blue))
        switch kind {
        case .cinema: return cinema(o)
        case .golden: return golden(o)
        case .sunset: return sunset(o)
        case .rose: return rose(o)
        case .pastel: return pastel(o)
        case .forest: return forest(o)
        case .moonlight: return moonlight(o)
        case .film: return film(o)
        case .drama: return drama(o)
        case .dream: return dream(o)
        case .festive: return festive(o)
        case .retro: return retro(o)
        case .none, .vivid, .bright, .warm, .cool, .vintage, .sepia, .mono, .noir, .fade, .chrome:
            return nil
        }
    }

    // MARK: - Cube

    private static let cubeDimension: Int = 32
    private static let cubeColorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let cacheLock = NSLock()
    private static var cubeCache: [FilterKind: Data] = [:]

    /// The table of one grade, worked out once and then kept. Called from the compositor's background
    /// queue for every frame and from the Look panel at the same time, so the cache is guarded by a lock.
    private static func cubeData(for kind: FilterKind) -> Data? {
        guard isGrade(kind) else { return nil }
        cacheLock.lock()
        defer { cacheLock.unlock() }

        if let cached = cubeCache[kind] {
            return cached
        }
        guard let data = makeCubeData(kind) else { return nil }
        cubeCache[kind] = data
        return data
    }

    /// Float32 RGBA, red varying fastest (the order Core Image expects). Alpha is 1 everywhere.
    private static func makeCubeData(_ kind: FilterKind) -> Data? {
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
                    guard let made = color(kind, red: red, green: green, blue: blue) else { return nil }
                    cube[index] = Float(made.red)
                    cube[index + 1] = Float(made.green)
                    cube[index + 2] = Float(made.blue)
                    cube[index + 3] = 1
                    index += 4
                }
            }
        }
        let data: Data = cube.withUnsafeBufferPointer { Data(buffer: $0) }
        return data
    }

    // MARK: - The twelve grades
    //
    // Each grade reads like a recipe: the tones, a colour cast by brightness, how much colour, then
    // the skin. The numbers were tuned by eye on photos of faces, sky and greenery and they are the
    // look itself. LookTests holds what a few colours become, so a slip of one digit is caught.

    private typealias Triple = (red: Double, green: Double, blue: Double)

    /// Cinema: teal in the shadows, warm skin and highlights, a gentle S-curve. The film look.
    private static func cinema(_ o: Triple) -> Triple {
        var c: Triple = toneAll(o, 0.45, 1.30)
        c = (red: mids(c.red, -0.14), green: mids(c.green, 0.01), blue: mids(c.blue, 0.10))
        c = shiftHues(c, 0.34, 0.17, 0.05, -0.25, -0.04)
        c = shiftHues(c, 0.66, 0.16, -0.045, -0.10, -0.04)
        c = splitTone(c, 0.0, 0.04, 0.09, 0.0, -0.03, -0.11)
        c = saturate(c, 1.06, 0.7)
        c = keepSkin(o, c, 0.0, 1.10, 0.0)
        return finish(c)
    }

    /// Golden sun: the golden hour. Warm glowing highlights, lifted warm shadows, a touch more colour.
    private static func golden(_ o: Triple) -> Triple {
        var c: Triple = toneAll(o, 0.5, 1.06)
        c = (red: mids(c.red, 0.30), green: mids(c.green, 0.16), blue: mids(c.blue, -0.20))
        c = splitTone(c, 0.06, 0.03, 0.0, 0.0, -0.03, -0.14)
        c = saturate(c, 1.14, 0.85)
        c = keepSkin(o, c, 5.0, 1.06, 0.03)
        return finish(c)
    }

    /// Sunset: deeper and redder than golden. Orange and magenta highlights, purple in the shadows.
    private static func sunset(_ o: Triple) -> Triple {
        var c: Triple = toneAll(o, 0.5, 1.20)
        c = (red: mids(c.red, 0.08), green: mids(c.green, -0.18), blue: mids(c.blue, -0.10))
        c = splitTone(c, 0.06, 0.0, 0.12, 0.0, -0.07, -0.17)
        c = saturate(c, 1.14, 0.85)
        c = keepSkin(o, c, -4.0, 1.08, 0.0)
        return finish(c)
    }

    /// Rose: a soft pink cast and gentle contrast. Kind to faces, good for weddings.
    private static func rose(_ o: Triple) -> Triple {
        var c: Triple = (red: mix(0.5, o.red, 0.92), green: mix(0.5, o.green, 0.92), blue: mix(0.5, o.blue, 0.92))
        c = (red: mids(c.red, 0.24), green: mids(c.green, -0.04), blue: mids(c.blue, 0.14))
        c = splitTone(c, 0.05, 0.015, 0.04, 0.0, -0.065, -0.025)
        c = saturate(c, 0.96, 0.0)
        c = keepSkin(o, c, -6.0, 0.92, 0.0)
        return finish(c)
    }

    /// Pastel: airy. Lifted blacks, lower contrast, a little less colour, bright.
    private static func pastel(_ o: Triple) -> Triple {
        var c: Triple = (red: mix(0.8, o.red, 0.76), green: mix(0.8, o.green, 0.76), blue: mix(0.8, o.blue, 0.76))
        c = (red: mids(c.red, 0.06), green: mids(c.green, 0.12), blue: mids(c.blue, 0.14))
        c = splitTone(c, 0.0, 0.012, 0.02, 0.0, 0.0, 0.0)
        c = saturate(c, 0.70, 0.0)
        c = keepSkin(o, c, 0.0, 0.66, 0.0)
        return finish(c)
    }

    /// Forest: rich deep greens, slightly cool shadows, skin kept warm.
    private static func forest(_ o: Triple) -> Triple {
        var c: Triple = toneAll(o, 0.45, 1.14)
        c = (red: mids(c.red, -0.20), green: mids(c.green, 0.06), blue: mids(c.blue, -0.24))
        c = shiftHues(c, 0.33, 0.18, 0.03, 0.35, -0.12)
        c = splitTone(c, 0.0, 0.035, 0.03, -0.03, 0.0, -0.03)
        c = saturate(c, 1.04, 0.7)
        c = keepSkin(o, c, 3.0, 0.98, 0.0)
        return finish(c)
    }

    /// Moonlight: night blue. Cool, darker, less colour, and faces can still be read.
    private static func moonlight(_ o: Triple) -> Triple {
        var c: Triple = toneAll(o, 0.45, 1.10)
        c = (red: mids(c.red, -0.44), green: mids(c.green, -0.24), blue: mids(c.blue, -0.06))
        c = (red: levels(c.red, 0.0, 0.86), green: levels(c.green, 0.0, 0.95), blue: c.blue)
        c = saturate(c, 0.50, 0.0)
        c = splitTone(c, 0.0, 0.015, 0.06, 0.0, 0.0, 0.0)
        c = keepSkin(o, c, -4.0, 0.62, 0.0)
        return finish(c)
    }

    /// Film: an analogue print. Faded blacks, soft highlights, warm middle tones, slightly green shadows.
    private static func film(_ o: Triple) -> Triple {
        var c: Triple = toneAll(o, 0.5, 1.10)
        c = (red: levels(c.red, 0.10, 0.93), green: levels(c.green, 0.10, 0.93), blue: levels(c.blue, 0.10, 0.93))
        c = (red: mids(c.red, 0.06), green: mids(c.green, 0.03), blue: mids(c.blue, -0.14))
        c = splitTone(c, 0.0, 0.038, 0.005, 0.0, -0.005, -0.045)
        c = saturate(c, 0.74, 0.0)
        c = keepSkin(o, c, 4.0, 0.82, 0.0)
        return finish(c)
    }

    /// Drama: strong contrast, deep blacks, less colour (the bleach bypass of the cinema).
    private static func drama(_ o: Triple) -> Triple {
        var c: Triple = toneAll(o, 0.42, 1.6)
        c = (red: mids(c.red, -0.05), green: mids(c.green, -0.05), blue: mids(c.blue, -0.05))
        c = saturate(c, 0.50, 0.0)
        c = splitTone(c, 0.0, 0.006, 0.016, 0.0, 0.0, 0.0)
        c = keepSkin(o, c, 0.0, 0.72, 0.0)
        return finish(c)
    }

    /// Dream: bright and soft, low contrast, a lilac pink tint in the highlights.
    private static func dream(_ o: Triple) -> Triple {
        var c: Triple = (red: mix(0.7, o.red, 0.84), green: mix(0.7, o.green, 0.84), blue: mix(0.7, o.blue, 0.84))
        c = (red: mids(c.red, 0.28), green: mids(c.green, 0.10), blue: mids(c.blue, 0.34))
        c = splitTone(c, 0.03, 0.0, 0.07, -0.01, -0.075, 0.0)
        c = keepSkin(o, c, -7.0, 0.85, 0.0)
        return finish(c)
    }

    /// Festive: rich and full of colour. Reds, yellows and oranges glow (marigolds, tika red, saris),
    /// and white stays clean.
    private static func festive(_ o: Triple) -> Triple {
        var c: Triple = toneAll(o, 0.5, 1.16)
        c = (red: mids(c.red, 0.08), green: mids(c.green, 0.08), blue: mids(c.blue, 0.08))
        let p = hsv(c.red, c.green, c.blue)
        let glow = hueBand(p.h, 0.07, 0.17) * smoothstep(0.80, 0.95, p.s)
        c = saturate(c, 1.50, 0.85)
        let lift = 1.0 + 0.10 * glow
        c = (red: c.red * lift, green: c.green * lift, blue: c.blue * lift)
        c = keepSkin(o, c, 0.0, 1.08, 0.0)
        return finish(c)
    }

    /// Retro: the cross-processed prints of the seventies. Yellow highlights, bluish shadows, faded.
    private static func retro(_ o: Triple) -> Triple {
        var c: Triple = (red: contrast(o.red, 0.5, 1.30), green: contrast(o.green, 0.5, 1.14), blue: o.blue)
        c = (red: levels(c.red, 0.03, 0.98), green: levels(c.green, 0.05, 0.97), blue: levels(c.blue, 0.22, 0.80))
        c = (red: c.red, green: mids(c.green, 0.10), blue: mids(c.blue, -0.06))
        c = saturate(c, 0.88, 0.0)
        c = keepSkin(o, c, 1.0, 0.82, 0.0)
        return finish(c)
    }

    // MARK: - Tools of the grades

    /// An S-curve on each of the three colours. `amount` 1 changes nothing, more is stronger.
    private static func toneAll(_ c: Triple, _ pivot: Double, _ amount: Double) -> Triple {
        return (red: contrast(c.red, pivot, amount), green: contrast(c.green, pivot, amount), blue: contrast(c.blue, pivot, amount))
    }

    /// Adds one tint to the dark parts (`sr`, `sg`, `sb`) and another to the light parts (`hr`, `hg`,
    /// `hb`), by brightness. A tint of the light parts is never above zero, so white cannot clip.
    private static func splitTone(_ c: Triple, _ sr: Double, _ sg: Double, _ sb: Double, _ hr: Double, _ hg: Double, _ hb: Double) -> Triple {
        let l = luma(c.red, c.green, c.blue)
        let ws = 1.0 - smoothstep(0.0, 0.6, l)
        let wh = smoothstep(0.4, 1.0, l)
        return (red: c.red + sr * ws + hr * wh, green: c.green + sg * ws + hg * wh, blue: c.blue + sb * ws + hb * wh)
    }

    /// More or less colour. `amount` 1 changes nothing. `protect` 0...1 holds back colours that are
    /// already strong. More colour never pushes the strongest of the three past white, so bright
    /// colours do not clip.
    private static func saturate(_ c: Triple, _ amount: Double, _ protect: Double) -> Triple {
        let l = luma(c.red, c.green, c.blue)
        let high = max(c.red, max(c.green, c.blue))
        let low = min(c.red, min(c.green, c.blue))
        var k = 1.0 + (amount - 1.0) * (1.0 - protect * (high - low))
        if k > 1.0 && high > l {
            var limit = (1.0 - l) / (high - l)
            if limit < 1.0 { limit = 1.0 }
            if k > limit { k = limit }
        }
        return (red: l + (c.red - l) * k, green: l + (c.green - l) * k, blue: l + (c.blue - l) * k)
    }

    /// Changes only the colours around the hue `centre`: turns the hue by `turn`, and makes the colour
    /// stronger (`satGain`) and lighter (`valGain`). `turn` stays under a third of `width`, so two
    /// hues never swap places.
    private static func shiftHues(_ c: Triple, _ centre: Double, _ width: Double, _ turn: Double, _ satGain: Double, _ valGain: Double) -> Triple {
        let p = hsv(clamp01(c.red), clamp01(c.green), clamp01(c.blue))
        let w = hueBand(p.h, centre, width) * smoothstep(0.08, 0.30, p.s)
        if w <= 0.0 { return c }
        return rgb(p.h + turn * w, clamp01(p.s * (1.0 + satGain * w)), clamp01(p.v * (1.0 + valGain * w)))
    }

    /// Keeps faces healthy. A colour that was skin (`o`) keeps its own hue, turned by `turn` degrees,
    /// and its own strength times `scale` plus `add`. Only its brightness comes from the graded colour
    /// `c`. A colour that is half skin gets half of this.
    private static func keepSkin(_ o: Triple, _ c: Triple, _ turn: Double, _ scale: Double, _ add: Double) -> Triple {
        let w = skinAmount(o.red, o.green, o.blue)
        if w <= 0.0 { return c }
        let p = hsv(o.red, o.green, o.blue)
        let v = max(clamp01(c.red), max(clamp01(c.green), clamp01(c.blue)))
        let skin = rgb(p.h + turn / 360.0, clamp01(p.s * scale + add), v)
        return (red: mix(c.red, skin.red, w), green: mix(c.green, skin.green, w), blue: mix(c.blue, skin.blue, w))
    }

    private static func finish(_ c: Triple) -> Triple {
        return (red: clamp01(c.red), green: clamp01(c.green), blue: clamp01(c.blue))
    }

    // MARK: - Maths

    private static func clamp01(_ x: Double) -> Double {
        if x < 0.0 { return 0.0 }
        if x > 1.0 { return 1.0 }
        return x
    }

    private static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double {
        return a + (b - a) * t
    }

    private static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = clamp01((x - edge0) / (edge1 - edge0))
        return t * t * (3.0 - 2.0 * t)
    }

    private static func luma(_ r: Double, _ g: Double, _ b: Double) -> Double {
        return 0.299 * r + 0.587 * g + 0.114 * b
    }

    /// An S-curve that leaves `pivot` where it is. `amount` 1 changes nothing, more is stronger.
    private static func contrast(_ value: Double, _ pivot: Double, _ amount: Double) -> Double {
        let x = clamp01(value)
        if x < pivot {
            let lower = pow(x / pivot, amount)
            return pivot * lower
        }
        let upper = pow((1.0 - x) / (1.0 - pivot), amount)
        return 1.0 - (1.0 - pivot) * upper
    }

    /// Lifts (`amount` above 0) or lowers the middle tones. Black and white stay.
    private static func mids(_ value: Double, _ amount: Double) -> Double {
        let x = clamp01(value)
        return x + amount * x * (1.0 - x)
    }

    /// Moves black to `black` and white to `white`.
    private static func levels(_ x: Double, _ black: Double, _ white: Double) -> Double {
        return black + (white - black) * x
    }

    /// Hue, saturation and value, each 0...1. A grey has hue 0 and saturation 0.
    private static func hsv(_ r: Double, _ g: Double, _ b: Double) -> (h: Double, s: Double, v: Double) {
        let high = max(r, max(g, b))
        let low = min(r, min(g, b))
        let delta = high - low
        var h = 0.0
        if delta > 0.0 {
            if high == r {
                h = (g - b) / delta
            } else if high == g {
                h = 2.0 + (b - r) / delta
            } else {
                h = 4.0 + (r - g) / delta
            }
            h = h / 6.0
            if h < 0.0 { h = h + 1.0 }
            if h >= 1.0 { h = h - 1.0 }
        }
        var s = 0.0
        if high > 0.0 { s = delta / high }
        return (h: h, s: s, v: high)
    }

    /// The colour of a hue, a saturation and a value. The hue goes round: 1.2 is the same as 0.2.
    private static func rgb(_ hue: Double, _ s: Double, _ v: Double) -> Triple {
        guard hue.isFinite else { return (red: v, green: v, blue: v) }
        var h = hue - hue.rounded(.towardZero)
        if h < 0.0 { h = h + 1.0 }
        let x = h * 6.0
        var sector = Int(x)
        if sector > 5 { sector = 5 }
        let f = x - Double(sector)
        let p = v * (1.0 - s)
        let q = v * (1.0 - s * f)
        let t = v * (1.0 - s * (1.0 - f))
        if sector == 0 { return (red: v, green: t, blue: p) }
        if sector == 1 { return (red: q, green: v, blue: p) }
        if sector == 2 { return (red: p, green: v, blue: t) }
        if sector == 3 { return (red: p, green: q, blue: v) }
        if sector == 4 { return (red: t, green: p, blue: v) }
        return (red: v, green: p, blue: q)
    }

    /// 1 at the hue `centre`, falling to 0 at `width` away from it. Hues are 0...1 and go round.
    private static func hueBand(_ h: Double, _ centre: Double, _ width: Double) -> Double {
        var d = abs(h - centre)
        if d > 0.5 { d = 1.0 - d }
        return 1.0 - smoothstep(width * 0.5, width, d)
    }

    /// How much a colour looks like skin, 0...1: a red-orange hue that is neither grey nor pure, and
    /// not too dark. Brown skin in sunlight is a strong orange, so the range is wide on purpose.
    private static func skinAmount(_ r: Double, _ g: Double, _ b: Double) -> Double {
        let p = hsv(r, g, b)
        let byHue = hueBand(p.h, 0.04, 0.075)
        let notGrey = smoothstep(0.06, 0.26, p.s)
        let notPure = 1.0 - smoothstep(0.85, 0.97, p.s)
        let notDark = smoothstep(0.12, 0.30, p.v)
        return byHue * notGrey * notPure * notDark
    }
}
