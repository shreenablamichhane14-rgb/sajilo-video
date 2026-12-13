import CoreGraphics
import CoreImage
import CoreText
import Foundation

// Sajilo Video: the moving things of an effect. Paper falls, hearts rise, fireworks go off.
//
// One moment of an effect is drawn with Core Graphics into a see-through bitmap and handed on as a
// CIImage. `EffectRenderer` lays it over the picture. The compositor asks for every frame, on its own
// queue, for the preview and for the saved video alike. So everything in here is a pure function of the
// effect, the canvas size and the time: every thing gets its numbers from a small integer hash, never
// from a random source or a clock, and nothing is remembered from one frame to the next. The one thing
// that is kept is a shelf of ready-made pictures (emoji, soft discs, the soap bubble), behind a lock.
// There is no UIKit in this file.
//
// Coordinates are those of Core Image and of a plain bitmap: the origin is the bottom left corner and
// y grows upwards. Sizes are fractions of the canvas's shorter side, so an effect looks the same at
// every resolution.
//
// Core Image lays this layer over the picture in linear light. There a faint light thing counts for
// far more than its opacity says: white at 20 percent lifts a black picture half the way to white.
// So the soft glows and the slow fades in here work with the opacity squared (see `eased`).

enum EffectParticles {

    // MARK: - What the other parts call

    /// The moving things of `effect` at `time` as a see-through picture (premultiplied alpha) whose
    /// extent is exactly `canvasRect`, or nil when this effect has none (`hasParticles == false`).
    /// Also nil, and never a crash, for a canvas under 2 pixels and for a time that is not a number or
    /// lies before zero. The effect runs for ever: any later time gives a picture.
    static func layer(for effect: EffectKind, canvasRect: CGRect, time: Double) -> CIImage? {
        guard effect.hasParticles, let clock = usableTime(time) else { return nil }
        guard !canvasRect.isNull, !canvasRect.isInfinite else { return nil }
        let canvas: CGRect = canvasRect.standardized
        let canvasW: CGFloat = canvas.width
        let canvasH: CGFloat = canvas.height
        guard canvas.minX.isFinite, canvas.minY.isFinite, canvasW.isFinite, canvasH.isFinite,
              canvasW >= 2, canvasH >= 2 else { return nil }

        // A large canvas is drawn at half the size and enlarged afterwards: soft things survive that,
        // and it is a quarter of the pixels to fill.
        var shrink: CGFloat = 1
        let longer: CGFloat = max(canvasW, canvasH)
        while longer * shrink > largestDrawnSide {
            shrink *= 0.5
        }
        let pixelW: Int = max(1, Int((canvasW * shrink).rounded(.up)))
        let pixelH: Int = max(1, Int((canvasH * shrink).rounded(.up)))
        guard let context = bitmap(width: pixelW, height: pixelH) else { return nil }
        context.interpolationQuality = CGInterpolationQuality.medium

        let stage = Stage(context: context, width: Double(pixelW), height: Double(pixelH),
                          side: Double(min(pixelW, pixelH)), time: clock)
        draw(effect, on: stage)

        guard let drawn = context.makeImage() else { return nil }
        var picture = CIImage(cgImage: drawn)
        let scaleX: CGFloat = canvasW / CGFloat(pixelW)
        let scaleY: CGFloat = canvasH / CGFloat(pixelH)
        if scaleX != 1 || scaleY != 1 {
            // Clamped first, so the enlarged picture reaches every edge of the canvas.
            picture = picture.clampedToExtent()
                .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        }
        picture = picture.cropped(to: CGRect(x: 0, y: 0, width: canvasW, height: canvasH))
        if canvas.minX != 0 || canvas.minY != 0 {
            picture = picture.transformed(by: CGAffineTransform(translationX: canvas.minX, y: canvas.minY))
        }
        return picture
    }

    /// A moment at which the effect looks typical and full, for the still on its button. For the
    /// fireworks it is a burst in full bloom. 0 for an effect that has no moving things.
    static func posterTime(for effect: EffectKind) -> Double {
        switch effect {
        case .sparkles:
            return 1.5
        case .hearts:
            return 4.25
        case .confetti:
            return 2.0
        case .petals:
            return 2.0
        case .snow:
            return 1.5
        case .bokeh:
            return 2.0
        case .balloons:
            return 1.0
        case .fireworks:
            // Half a second after a burst goes off it has opened and is still at its brightest.
            return fireworkStart(posterBurst) + 0.5
        case .bubbles:
            return 1.75
        case .butterflies:
            return 3.0
        case .none, .lightLeak, .glow, .oldFilm, .vhs, .pulse, .slowZoom, .comic, .cinemaBars:
            return 0
        }
    }

    // MARK: - One frame

    /// The bitmap one moment is drawn into, and the numbers every kind of thing needs.
    private struct Stage {
        let context: CGContext
        /// Size of the bitmap in pixels: the canvas, or half of it when the canvas is large.
        let width: Double
        let height: Double
        /// The shorter side of the bitmap. Every size is a fraction of it.
        let side: Double
        /// Seconds since the effect began.
        let time: Double
    }

    /// A canvas whose longer side has more pixels than this is drawn at half the size.
    private static let largestDrawnSide: CGFloat = 1300

    /// Later moments than this (eleven days) are drawn like this one, so no number grows without end.
    private static let longestTime: Double = 1_000_000

    /// The moment an effect is drawn for, or nil when there is none: not a number, or before zero.
    private static func usableTime(_ time: Double) -> Double? {
        guard time.isFinite, time >= 0 else { return nil }
        return min(time, longestTime)
    }

    /// A see-through bitmap to draw into: sRGB, 8 bit, premultiplied alpha, cleared.
    private static func bitmap(width: Int, height: Int) -> CGContext? {
        guard width >= 1, height >= 1, width <= 8192, height <= 8192 else { return nil }
        let space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        context.clear(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        return context
    }

    private static func draw(_ effect: EffectKind, on stage: Stage) {
        switch effect {
        case .sparkles:
            drawSparkles(stage)
        case .hearts:
            drawHearts(stage)
        case .confetti:
            drawConfetti(stage)
        case .petals:
            drawPetals(stage)
        case .snow:
            drawSnow(stage)
        case .bokeh:
            drawBokeh(stage)
        case .balloons:
            drawBalloons(stage)
        case .fireworks:
            drawFireworks(stage)
        case .bubbles:
            drawBubbles(stage)
        case .butterflies:
            drawButterflies(stage)
        case .none, .lightLeak, .glow, .oldFilm, .vhs, .pulse, .slowZoom, .comic, .cinemaBars:
            break
        }
    }

    // MARK: - Numbers

    private static let tau: Double = 2.0 * Double.pi

    /// A repeatable number from 0 up to 1 (never 1 itself) for thing `index` and `salt`: an integer
    /// hash, so the preview and the saved video get the same numbers. No clock and no random source.
    private static func chance(_ index: Int, _ salt: Int) -> Double {
        var mixed: UInt32 = UInt32(truncatingIfNeeded: index) &* 0x9E37_79B1
        mixed = mixed &+ (UInt32(truncatingIfNeeded: salt) &* 0x85EB_CA6B)
        mixed ^= mixed >> 16
        mixed = mixed &* 0x7FEB_352D
        mixed ^= mixed >> 15
        mixed = mixed &* 0x846C_A68B
        mixed ^= mixed >> 16
        return Double(mixed) / 4_294_967_296.0
    }

    /// `value` rounded down to a whole number, safe for any input.
    private static func wholeNumber(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        let floored: Double = value.rounded(.down)
        if floored >= 2_000_000_000 { return 2_000_000_000 }
        if floored <= -2_000_000_000 { return -2_000_000_000 }
        return Int(floored)
    }

    /// The part of `value` after the point: from 0 up to 1, also for a negative value.
    private static func fraction(_ value: Double) -> Double {
        let part: Double = value - value.rounded(.down)
        if part >= 0 && part < 1 { return part }
        return 0
    }

    /// Where a thing stands in its own endless cycle: `lap` counts the cycles it has finished and
    /// `phase` runs from 0 up to 1 within the present one.
    private static func cycle(time: Double, period: Double, offset: Double) -> (lap: Int, phase: Double) {
        let position: Double = time / max(period, 0.05) + offset
        return (lap: wholeNumber(position), phase: fraction(position))
    }

    /// One number for a thing in one lap of its cycle. With it the thing gets new numbers (a new
    /// place, a new size) every time it starts again.
    private static func seed(_ thing: Int, _ lap: Int) -> Int {
        return thing &+ (lap &* 8191)
    }

    /// Where in its cycle a thing begins: spread evenly over the things of one kind and moved a little
    /// by the hash, so that the picture is evenly full from the first moment on.
    private static func startPhase(_ thing: Int, _ salt: Int) -> Double {
        return fraction(Double(thing) * 0.6180339887 + 0.12 * chance(thing, salt))
    }

    /// A place across the picture, from 0 to 1, for thing `thing` of `count`. Each thing keeps to a
    /// strip of its own and `spread` (0 to 1) moves it about inside it, so the things never bunch up
    /// on one side and never leave the other side empty.
    private static func lane(_ thing: Int, of count: Int, spread: Double) -> Double {
        return (Double(thing) + spread) / Double(max(count, 1))
    }

    /// 0 below `low`, 1 above `high`, a soft S in between.
    private static func smooth(_ low: Double, _ high: Double, _ value: Double) -> Double {
        if !(high > low) { return value >= high ? 1 : 0 }
        let along: Double = min(max((value - low) / (high - low), 0), 1)
        return along * along * (3.0 - 2.0 * along)
    }

    /// 0 at the very start and the very end of a thing's cycle and 1 in between: it comes and goes
    /// softly and never pops. `rise` and `fall` are the parts of the cycle the two ends take.
    private static func ends(_ phase: Double, rise: Double, fall: Double) -> Double {
        let coming: Double = smooth(0, rise, phase)
        let going: Double = 1.0 - smooth(1.0 - fall, 1, phase)
        return coming * going
    }

    /// A swing between -1 and 1 that goes to and fro `rate` times a second and begins `start`
    /// (0 to 1) of the way through.
    private static func swing(_ time: Double, rate: Double, start: Double) -> Double {
        return sin(tau * (time * rate + start))
    }

    // MARK: - Colours

    /// One colour, each part from 0 to 1 (sRGB).
    private struct Tint {
        let red: Double
        let green: Double
        let blue: Double
    }

    /// One step of a round blend from the middle (0) to the edge (1) of a soft disc.
    private struct Stop {
        let at: Double
        let tint: Tint
        let alpha: Double
    }

    private static let white: Tint = Tint(red: 1.0, green: 1.0, blue: 1.0)

    /// Red and pink.
    private static let heartTints: [Tint] = [
        Tint(red: 0.93, green: 0.11, blue: 0.22),
        Tint(red: 1.00, green: 0.30, blue: 0.45),
        Tint(red: 1.00, green: 0.47, blue: 0.66),
        Tint(red: 0.98, green: 0.20, blue: 0.38)
    ]

    /// Eight bright colours of paper: red, orange, yellow, green, turquoise, blue, purple, pink.
    private static let confettiTints: [Tint] = [
        Tint(red: 0.96, green: 0.22, blue: 0.26),
        Tint(red: 1.00, green: 0.58, blue: 0.12),
        Tint(red: 1.00, green: 0.84, blue: 0.16),
        Tint(red: 0.24, green: 0.80, blue: 0.36),
        Tint(red: 0.14, green: 0.76, blue: 0.84),
        Tint(red: 0.22, green: 0.48, blue: 0.96),
        Tint(red: 0.62, green: 0.36, blue: 0.92),
        Tint(red: 1.00, green: 0.40, blue: 0.70)
    ]

    /// Warm white, gold, pink.
    private static let bokehTints: [Tint] = [
        Tint(red: 1.00, green: 0.96, blue: 0.86),
        Tint(red: 1.00, green: 0.80, blue: 0.40),
        Tint(red: 1.00, green: 0.62, blue: 0.78)
    ]

    /// Gold, red, green, blue, pink, white.
    private static let fireworkTints: [Tint] = [
        Tint(red: 1.00, green: 0.78, blue: 0.25),
        Tint(red: 1.00, green: 0.22, blue: 0.20),
        Tint(red: 0.30, green: 1.00, blue: 0.42),
        Tint(red: 0.30, green: 0.58, blue: 1.00),
        Tint(red: 1.00, green: 0.42, blue: 0.74),
        Tint(red: 1.00, green: 0.96, blue: 0.88)
    ]

    private static func setFill(_ tint: Tint, alpha: Double, in context: CGContext) {
        context.setFillColor(red: CGFloat(tint.red), green: CGFloat(tint.green), blue: CGFloat(tint.blue),
                             alpha: CGFloat(min(max(alpha, 0), 1)))
    }

    private static func setStroke(_ tint: Tint, alpha: Double, in context: CGContext) {
        context.setStrokeColor(red: CGFloat(tint.red), green: CGFloat(tint.green), blue: CGFloat(tint.blue),
                               alpha: CGFloat(min(max(alpha, 0), 1)))
    }

    // MARK: - Pictures that are made once and kept

    /// Ready-made pictures: each emoji at a few sizes, the soft discs, the soap bubble. A picture is
    /// drawn the first time it is asked for and kept for good. They are small and there are at most a
    /// few dozen of them. The lock is held while a picture is made, so it is made once only, also when
    /// the preview and a save ask for it at the same moment.
    private enum Shelf {
        private static let lock = NSLock()
        private static var kept: [String: CGImage] = [:]

        /// The picture kept under `key`, made now by `make` when there is none yet. nil when it cannot
        /// be made. A failure is not remembered: the next frame tries again.
        static func picture(for key: String, make: () -> CGImage?) -> CGImage? {
            lock.lock()
            defer { lock.unlock() }
            if let found = kept[key] { return found }
            guard let made = make() else { return nil }
            if kept.count >= 96 { kept.removeAll() }
            kept[key] = made
            return made
        }
    }

    /// A round blend of colours for `drawRadialGradient`, from the middle to the edge.
    private static func gradient(_ stops: [Stop]) -> CGGradient? {
        guard stops.count >= 2 else { return nil }
        let space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var parts: [CGFloat] = []
        var places: [CGFloat] = []
        for stop in stops {
            parts.append(CGFloat(stop.tint.red))
            parts.append(CGFloat(stop.tint.green))
            parts.append(CGFloat(stop.tint.blue))
            parts.append(CGFloat(stop.alpha))
            places.append(CGFloat(stop.at))
        }
        return CGGradient(colorSpace: space, colorComponents: parts, locations: places, count: places.count)
    }

    /// The blend `stops` taken at 17 places from the middle to the edge, with every opacity raised to
    /// `power`. Core Image lays the layer over the picture in linear light, and there a faint light
    /// glow looks far stronger than its opacity says. With a power of 2 a glow falls off the way the
    /// eye expects. A power of 1 gives the stops back as they are.
    private static func eased(_ stops: [Stop], power: Double) -> [Stop] {
        guard stops.count >= 2, power.isFinite, power > 0, power != 1 else { return stops }
        let steps: Int = 16
        var result: [Stop] = []
        for step in 0...steps {
            let place: Double = Double(step) / Double(steps)
            // The two given stops this place lies between.
            var lower: Stop = stops[0]
            var upper: Stop = stops[stops.count - 1]
            for index in 0..<(stops.count - 1) {
                if stops[index].at <= place && place <= stops[index + 1].at {
                    lower = stops[index]
                    upper = stops[index + 1]
                    break
                }
            }
            let span: Double = upper.at - lower.at
            let along: Double = span > 0 ? min(max((place - lower.at) / span, 0), 1) : 0
            let tint = Tint(red: lower.tint.red + (upper.tint.red - lower.tint.red) * along,
                            green: lower.tint.green + (upper.tint.green - lower.tint.green) * along,
                            blue: lower.tint.blue + (upper.tint.blue - lower.tint.blue) * along)
            let alpha: Double = lower.alpha + (upper.alpha - lower.alpha) * along
            result.append(Stop(at: place, tint: tint, alpha: pow(max(alpha, 0), power)))
        }
        return result
    }

    /// A soft round picture, `pixels` across, kept under `name`. `stops` describe it from the middle
    /// to the edge and `power` eases its opacity (see `eased`). Both must always be the same for one
    /// name.
    private static func softDisc(_ name: String, pixels: Int, power: Double, stops: [Stop]) -> CGImage? {
        return Shelf.picture(for: "disc|\(name)|\(pixels)") { () -> CGImage? in
            guard let context = EffectParticles.bitmap(width: pixels, height: pixels),
                  let blend = EffectParticles.gradient(EffectParticles.eased(stops, power: power)) else {
                return nil
            }
            let half: CGFloat = CGFloat(pixels) / 2
            let middle = CGPoint(x: half, y: half)
            context.drawRadialGradient(blend, startCenter: middle, startRadius: 0,
                                       endCenter: middle, endRadius: half, options: [])
            return context.makeImage()
        }
    }

    /// The soap bubble: a faint fill, a brighter rim with a touch of colour, and a small highlight.
    private static func bubblePicture() -> CGImage? {
        return Shelf.picture(for: "bubble") { () -> CGImage? in
            let pixels: Int = 160
            guard let context = EffectParticles.bitmap(width: pixels, height: pixels) else { return nil }
            let size: CGFloat = CGFloat(pixels)
            let middle = CGPoint(x: size / 2, y: size / 2)
            let radius: CGFloat = size / 2 - 4
            let circle = CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2)

            // The fill is faint in the middle and a little stronger towards the edge.
            let skin = Tint(red: 0.86, green: 0.95, blue: 1.0)
            let fill: CGGradient? = EffectParticles.gradient([
                Stop(at: 0.0, tint: skin, alpha: 0.05),
                Stop(at: 0.70, tint: skin, alpha: 0.10),
                Stop(at: 1.0, tint: Tint(red: 0.90, green: 0.96, blue: 1.0), alpha: 0.30)
            ])
            if let blend = fill {
                context.saveGState()
                context.addEllipse(in: circle)
                context.clip()
                context.drawRadialGradient(blend, startCenter: middle, startRadius: 0,
                                           endCenter: middle, endRadius: radius, options: [])
                context.restoreGState()
            }

            // The brighter rim.
            let rimWidth: CGFloat = size * 0.028
            context.setStrokeColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.78)
            context.setLineWidth(rimWidth)
            context.strokeEllipse(in: circle.insetBy(dx: rimWidth / 2, dy: rimWidth / 2))

            // A touch of pink and of light blue just inside the rim, like the colours on soap.
            context.setLineCap(CGLineCap.round)
            context.setLineWidth(size * 0.02)
            context.setStrokeColor(red: 1.0, green: 0.62, blue: 0.86, alpha: 0.55)
            context.addArc(center: middle, radius: radius * 0.86, startAngle: 3.5, endAngle: 4.6, clockwise: false)
            context.strokePath()
            context.setStrokeColor(red: 0.55, green: 0.92, blue: 1.0, alpha: 0.55)
            context.addArc(center: middle, radius: radius * 0.86, startAngle: 0.35, endAngle: 1.45, clockwise: false)
            context.strokePath()

            // The small highlight at the upper left, and a smaller one at the lower right.
            context.saveGState()
            context.translateBy(x: middle.x - radius * 0.42, y: middle.y + radius * 0.42)
            context.rotate(by: 0.75)
            context.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.92)
            context.fillEllipse(in: CGRect(x: -radius * 0.2, y: -radius * 0.1, width: radius * 0.4, height: radius * 0.2))
            context.restoreGState()
            let spot: CGFloat = radius * 0.07
            context.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.5)
            context.fillEllipse(in: CGRect(x: middle.x + radius * 0.40 - spot, y: middle.y - radius * 0.46 - spot,
                                           width: spot * 2, height: spot * 2))
            return context.makeImage()
        }
    }

    // MARK: - Emoji pictures (Core Text only)

    /// The pixel sizes emoji pictures are kept at. A kind of thing takes the first that is large enough
    /// for its largest thing, so only a few pictures are ever made.
    private static let emojiSteps: [Int] = [24, 32, 48, 64, 96, 128, 192, 256]

    /// One emoji from its Unicode number, so that this file holds no emoji itself.
    private static func glyph(_ number: UInt32) -> String {
        guard let scalar = Unicode.Scalar(number) else { return "" }
        return String(Character(scalar))
    }

    /// The kept picture of an emoji, large enough to be drawn `size` pixels tall or wide. nil when it
    /// cannot be made: the things that would show it are then left out.
    private static func emojiPicture(_ emoji: String, size: Double) -> CGImage? {
        guard !emoji.isEmpty, size.isFinite else { return nil }
        let wanted: Double = size * 1.1
        var step: Int = emojiSteps[emojiSteps.count - 1]
        for candidate in emojiSteps {
            if Double(candidate) >= wanted {
                step = candidate
                break
            }
        }
        let pixels: Int = step
        return Shelf.picture(for: "emoji|\(pixels)|\(emoji)") { () -> CGImage? in
            return EffectParticles.drawEmoji(emoji, pixels: pixels)
        }
    }

    /// One emoji drawn with Core Text at a letter size of `pixels` into a bitmap with room to spare,
    /// then cut down to what was really drawn. nil when nothing was drawn.
    private static func drawEmoji(_ emoji: String, pixels: Int) -> CGImage? {
        guard !emoji.isEmpty, pixels >= 8, pixels <= 512 else { return nil }
        let side: Int = pixels * 2
        guard let context = bitmap(width: side, height: side) else { return nil }

        let font: CTFont = CTFontCreateWithName("AppleColorEmoji" as CFString, CGFloat(pixels), nil)
        let fontKey = NSAttributedString.Key(rawValue: kCTFontAttributeName as String)
        let attributes: [NSAttributedString.Key: Any] = [fontKey: font]
        let text = NSAttributedString(string: emoji, attributes: attributes)
        let line: CTLine = CTLineCreateWithAttributedString(text as CFAttributedString)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let lineWidth: Double = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        guard lineWidth.isFinite, ascent.isFinite, descent.isFinite else { return nil }

        // The line goes into the middle of the bitmap. Its base line lies `descent` above its lower edge.
        let middle: CGFloat = CGFloat(side) / 2
        context.textMatrix = CGAffineTransform.identity
        context.textPosition = CGPoint(x: middle - CGFloat(lineWidth) / 2, y: middle - (ascent - descent) / 2)
        CTLineDraw(line, context)

        // Find what was really drawn. The first row of the bitmap is the top of the picture.
        guard let data = context.data else { return nil }
        let rowBytes: Int = context.bytesPerRow
        let bytes: UnsafeMutablePointer<UInt8> = data.assumingMemoryBound(to: UInt8.self)
        var left: Int = side
        var right: Int = -1
        var top: Int = side
        var bottom: Int = -1
        for row in 0..<side {
            let rowStart: Int = row * rowBytes
            for column in 0..<side {
                let alpha: UInt8 = bytes[rowStart + column * 4 + 3]
                if alpha > 12 {
                    if column < left { left = column }
                    if column > right { right = column }
                    if row < top { top = row }
                    if row > bottom { bottom = row }
                }
            }
        }
        guard right >= left, bottom >= top, let full = context.makeImage() else { return nil }
        let inked = CGRect(x: CGFloat(left), y: CGFloat(top),
                           width: CGFloat(right - left + 1), height: CGFloat(bottom - top + 1))
        return full.cropping(to: inked)
    }

    // MARK: - Drawing a kept picture

    /// Draws a kept picture with its middle at (x, y), `width` by `height` pixels, turned by `angle`
    /// (radians, anticlockwise) about its middle, at `alpha`.
    private static func stamp(_ picture: CGImage, on stage: Stage, x: Double, y: Double,
                              width: Double, height: Double, angle: Double, alpha: Double) {
        guard x.isFinite, y.isFinite, width.isFinite, height.isFinite, angle.isFinite, alpha.isFinite else {
            return
        }
        if alpha < 0.004 || width < 0.2 || height < 0.2 { return }
        // Nothing of it is on the canvas: leave it out.
        let reach: Double = max(width, height)
        if x < -reach || x > stage.width + reach || y < -reach || y > stage.height + reach { return }

        let context: CGContext = stage.context
        context.saveGState()
        context.translateBy(x: CGFloat(x), y: CGFloat(y))
        if angle != 0 {
            context.rotate(by: CGFloat(angle))
        }
        context.setAlpha(CGFloat(min(alpha, 1.0)))
        context.draw(picture, in: CGRect(x: CGFloat(-width / 2), y: CGFloat(-height / 2),
                                         width: CGFloat(width), height: CGFloat(height)))
        context.restoreGState()
    }

    /// Draws an emoji picture so that its longer side is `size` pixels. `squeeze` (0 to 1) narrows it
    /// sideways, along its own width, before it is turned.
    private static func stampEmoji(_ picture: CGImage, on stage: Stage, x: Double, y: Double, size: Double,
                                   squeeze: Double, angle: Double, alpha: Double) {
        let pixelW: Double = Double(picture.width)
        let pixelH: Double = Double(picture.height)
        let longer: Double = max(pixelW, pixelH)
        guard longer >= 1 else { return }
        let scale: Double = size / longer
        stamp(picture, on: stage, x: x, y: y, width: pixelW * scale * squeeze, height: pixelH * scale,
              angle: angle, alpha: alpha)
    }

    // MARK: - Sparkles

    /// A four-pointed star with its points one unit from the middle and sides that curve inwards.
    private static func starPath() -> CGPath {
        let waist: CGFloat = 0.11
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 1, y: 0))
        path.addQuadCurve(to: CGPoint(x: 0, y: 1), control: CGPoint(x: waist, y: waist))
        path.addQuadCurve(to: CGPoint(x: -1, y: 0), control: CGPoint(x: -waist, y: waist))
        path.addQuadCurve(to: CGPoint(x: 0, y: -1), control: CGPoint(x: -waist, y: -waist))
        path.addQuadCurve(to: CGPoint(x: 1, y: 0), control: CGPoint(x: waist, y: -waist))
        path.closeSubpath()
        return path
    }

    /// About 26 four-pointed stars that twinkle in place: each swells and fades over 0.8 to 1.8
    /// seconds and then shows up somewhere else. White gold, with a soft glow behind.
    private static func drawSparkles(_ stage: Stage) {
        let gold = Tint(red: 1.0, green: 0.84, blue: 0.42)
        let glow: CGImage? = softDisc("sparkle", pixels: 96, power: 2.0, stops: [
            Stop(at: 0.0, tint: Tint(red: 1.0, green: 0.95, blue: 0.72), alpha: 0.80),
            Stop(at: 0.30, tint: gold, alpha: 0.36),
            Stop(at: 1.0, tint: gold, alpha: 0.0)
        ])
        let star: CGPath = starPath()
        let starTint = Tint(red: 1.0, green: 0.98, blue: 0.86)
        let context: CGContext = stage.context
        for thing in 0..<26 {
            let period: Double = 0.8 + 1.0 * chance(thing, 1)
            let life = cycle(time: stage.time, period: period, offset: chance(thing, 2))
            // 0 at both ends of its time and 1 in the middle: it swells and fades, it never pops.
            let swell: Double = sin(Double.pi * life.phase)
            // The opacity is squared, so that it comes and goes evenly in linear light (see `eased`).
            let shown: Double = min(1.0, swell * 1.3)
            let alpha: Double = shown * shown
            if alpha < 0.002 { continue }
            let born: Int = seed(thing, life.lap)
            let x: Double = stage.width * (0.05 + 0.90 * chance(born, 3))
            let y: Double = stage.height * (0.05 + 0.90 * chance(born, 4))
            let fullReach: Double = stage.side * (0.020 + 0.034 * chance(born, 5))
            let reach: Double = fullReach * (0.35 + 0.65 * swell)
            let turn: Double = (chance(born, 6) - 0.5) * 0.6 + 0.4 * (life.phase - 0.5)
            if let halo = glow {
                stamp(halo, on: stage, x: x, y: y, width: reach * 3.6, height: reach * 3.6, angle: 0, alpha: alpha)
            }
            context.saveGState()
            context.translateBy(x: CGFloat(x), y: CGFloat(y))
            context.rotate(by: CGFloat(turn))
            context.scaleBy(x: CGFloat(reach), y: CGFloat(reach))
            context.addPath(star)
            setFill(starTint, alpha: alpha, in: context)
            context.fillPath()
            context.restoreGState()
        }
    }

    // MARK: - Hearts

    /// A heart one unit wide with its middle at zero and its point at the bottom.
    private static func heartPath() -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0.0, y: -0.46))
        path.addCurve(to: CGPoint(x: -0.5, y: 0.16),
                      control1: CGPoint(x: -0.16, y: -0.30), control2: CGPoint(x: -0.5, y: -0.10))
        path.addCurve(to: CGPoint(x: 0.0, y: 0.26),
                      control1: CGPoint(x: -0.5, y: 0.52), control2: CGPoint(x: -0.07, y: 0.54))
        path.addCurve(to: CGPoint(x: 0.5, y: 0.16),
                      control1: CGPoint(x: 0.07, y: 0.54), control2: CGPoint(x: 0.5, y: 0.52))
        path.addCurve(to: CGPoint(x: 0.0, y: -0.46),
                      control1: CGPoint(x: 0.5, y: -0.10), control2: CGPoint(x: 0.16, y: -0.30))
        path.closeSubpath()
        return path
    }

    /// About 16 hearts that rise from the bottom, swaying, red and pink, 3 to 8 percent of the shorter
    /// side wide, and fade away near the top. They are drawn as a path, so they need no font.
    private static func drawHearts(_ stage: Stage) {
        let heart: CGPath = heartPath()
        let context: CGContext = stage.context
        let count: Int = 16
        for thing in 0..<count {
            let period: Double = 5.0 + 3.5 * chance(thing, 1)
            let life = cycle(time: stage.time, period: period, offset: startPhase(thing, 2))
            let born: Int = seed(thing, life.lap)
            let size: Double = stage.side * (0.03 + 0.05 * chance(born, 3))
            let swayRate: Double = 0.22 + 0.20 * chance(thing, 4)
            let swayAngle: Double = tau * (stage.time * swayRate + chance(thing, 5))
            let across: Double = 0.05 + 0.90 * lane(thing, of: count, spread: chance(born, 6))
            let x: Double = stage.width * across + stage.side * 0.035 * sin(swayAngle)
            let y: Double = -size + (stage.height + size) * life.phase
            // It comes up from under the edge and fades away near the top. That fade is squared, so
            // that it is even in linear light (see `eased`).
            let nearTop: Double = 1.0 - smooth(0.66, 0.97, y / stage.height)
            let alpha: Double = 0.96 * ends(life.phase, rise: 0.05, fall: 0.02) * nearTop * nearTop
            if alpha < 0.002 { continue }
            let pick: Int = min(Int(chance(thing, 7) * 4.0), 3)
            context.saveGState()
            context.translateBy(x: CGFloat(x), y: CGFloat(y))
            // It leans the way it sways.
            context.rotate(by: CGFloat(0.20 * cos(swayAngle)))
            context.scaleBy(x: CGFloat(size), y: CGFloat(size))
            context.addPath(heart)
            setFill(heartTints[pick], alpha: alpha, in: context)
            context.fillPath()
            // A small spot of light on its left side makes it look round.
            setFill(white, alpha: alpha * 0.30, in: context)
            context.fillEllipse(in: CGRect(x: -0.33, y: 0.12, width: 0.20, height: 0.16))
            context.restoreGState()
        }
    }

    // MARK: - Confetti

    /// About 60 small pieces of paper in eight bright colours. They fall and tumble: each one spins,
    /// and its width squeezes with a cosine so that it seems to flip over, and it sways as it falls.
    private static func drawConfetti(_ stage: Stage) {
        let context: CGContext = stage.context
        let count: Int = 60
        for thing in 0..<count {
            let period: Double = 3.4 + 2.6 * chance(thing, 1)
            let life = cycle(time: stage.time, period: period, offset: startPhase(thing, 2))
            let alpha: Double = ends(life.phase, rise: 0.04, fall: 0.04)
            if alpha < 0.002 { continue }
            let born: Int = seed(thing, life.lap)
            let longSide: Double = stage.side * (0.026 + 0.022 * chance(thing, 3))
            let shortSide: Double = longSide * (0.50 + 0.30 * chance(thing, 4))
            let sway: Double = swing(stage.time, rate: 0.25 + 0.35 * chance(thing, 5), start: chance(thing, 6))
            let across: Double = -0.03 + 1.06 * lane(thing, of: count, spread: chance(born, 7))
            let x: Double = stage.width * across + stage.side * 0.03 * sway
            // From just above the top edge to just below the bottom edge.
            let y: Double = stage.height + longSide - (stage.height + 2.0 * longSide) * life.phase
            let spinRate: Double = 0.25 + 0.75 * chance(thing, 8)
            let spinWay: Double = chance(thing, 9) < 0.5 ? -1.0 : 1.0
            let angle: Double = tau * (stage.time * spinRate * spinWay + chance(thing, 10))
            let flipRate: Double = 0.7 + 0.9 * chance(thing, 11)
            let flip: Double = cos(tau * (stage.time * flipRate + chance(thing, 12)))
            // Seen from the side a piece of paper is thin, but never quite nothing.
            let seenWidth: Double = shortSide * max(abs(flip), 0.12)
            let pick: Int = min(Int(chance(thing, 13) * 8.0), 7)
            var tint: Tint = confettiTints[pick]
            if flip < 0 {
                // The back of the paper is a little darker.
                tint = Tint(red: tint.red * 0.80, green: tint.green * 0.80, blue: tint.blue * 0.80)
            }
            context.saveGState()
            context.translateBy(x: CGFloat(x), y: CGFloat(y))
            context.rotate(by: CGFloat(angle))
            setFill(tint, alpha: alpha, in: context)
            context.fill(CGRect(x: CGFloat(-seenWidth / 2), y: CGFloat(-longSide / 2),
                                width: CGFloat(seenWidth), height: CGFloat(longSide)))
            context.restoreGState()
        }
    }

    // MARK: - Petals

    /// About 22 flowers that fall slowly, swaying and turning: three flower emoji.
    private static func drawPetals(_ stage: Stage) {
        // Cherry blossom, blossom, hibiscus.
        let numbers: [UInt32] = [0x1F338, 0x1F33C, 0x1F33A]
        var pictures: [CGImage?] = []
        for number in numbers {
            pictures.append(emojiPicture(glyph(number), size: stage.side * 0.09))
        }
        let count: Int = 22
        for thing in 0..<count {
            let pick: Int = min(Int(chance(thing, 10) * 3.0), 2)
            guard let picture = pictures[pick] else { continue }
            let period: Double = 6.5 + 4.5 * chance(thing, 1)
            let life = cycle(time: stage.time, period: period, offset: startPhase(thing, 2))
            let born: Int = seed(thing, life.lap)
            let size: Double = stage.side * (0.05 + 0.04 * chance(thing, 3))
            let sway: Double = swing(stage.time, rate: 0.12 + 0.14 * chance(thing, 4), start: chance(thing, 5))
            let across: Double = -0.02 + 1.04 * lane(thing, of: count, spread: chance(born, 6))
            let x: Double = stage.width * across + stage.side * 0.06 * sway
            let y: Double = stage.height + size - (stage.height + 2.0 * size) * life.phase
            let turnRate: Double = 0.06 + 0.16 * chance(thing, 7)
            let turnWay: Double = chance(thing, 8) < 0.5 ? -1.0 : 1.0
            let angle: Double = tau * (stage.time * turnRate * turnWay + chance(thing, 9)) + 0.35 * sway
            stampEmoji(picture, on: stage, x: x, y: y, size: size, squeeze: 1.0, angle: angle,
                       alpha: ends(life.phase, rise: 0.05, fall: 0.05))
        }
    }

    // MARK: - Snow

    /// About 70 soft white dots of different sizes. The near ones are larger and fall faster, and all
    /// of them sway gently.
    private static func drawSnow(_ stage: Stage) {
        let flake: CGImage? = softDisc("snow", pixels: 48, power: 2.0, stops: [
            Stop(at: 0.0, tint: white, alpha: 1.0),
            Stop(at: 0.45, tint: white, alpha: 0.85),
            Stop(at: 1.0, tint: white, alpha: 0.0)
        ])
        guard let dot = flake else { return }
        let count: Int = 70
        for thing in 0..<count {
            // 0 = far away, 1 = close to the camera.
            let near: Double = chance(thing, 1)
            let period: Double = 10.5 - 6.0 * near + 1.5 * chance(thing, 2)
            let life = cycle(time: stage.time, period: period, offset: startPhase(thing, 3))
            let born: Int = seed(thing, life.lap)
            let radius: Double = stage.side * (0.0045 + 0.0125 * near * near)
            let sway: Double = swing(stage.time, rate: 0.14 + 0.20 * chance(thing, 4), start: chance(thing, 5))
            let across: Double = -0.03 + 1.06 * lane(thing, of: count, spread: chance(born, 6))
            let x: Double = stage.width * across + stage.side * (0.012 + 0.022 * near) * sway
            let margin: Double = radius * 2.0
            let y: Double = stage.height + margin - (stage.height + 2.0 * margin) * life.phase
            let alpha: Double = (0.55 + 0.40 * near) * ends(life.phase, rise: 0.04, fall: 0.04)
            stamp(dot, on: stage, x: x, y: y, width: radius * 3.0, height: radius * 3.0, angle: 0, alpha: alpha)
        }
    }

    // MARK: - Bokeh

    /// About 16 large soft discs of light (warm white, gold, pink) at low opacity. They drift slowly
    /// and breathe, and each one comes and goes softly.
    private static func drawBokeh(_ stage: Stage) {
        var discs: [CGImage?] = []
        for index in 0..<bokehTints.count {
            let tint: Tint = bokehTints[index]
            discs.append(softDisc("bokeh\(index)", pixels: 192, power: 1.0, stops: [
                Stop(at: 0.0, tint: tint, alpha: 0.62),
                Stop(at: 0.72, tint: tint, alpha: 0.66),
                Stop(at: 0.90, tint: tint, alpha: 0.95),
                Stop(at: 1.0, tint: tint, alpha: 0.0)
            ]))
        }
        for thing in 0..<16 {
            let pick: Int = min(Int(chance(thing, 13) * 3.0), discs.count - 1)
            guard pick >= 0, let disc = discs[pick] else { continue }
            let period: Double = 7.0 + 6.0 * chance(thing, 1)
            let life = cycle(time: stage.time, period: period, offset: startPhase(thing, 2))
            let born: Int = seed(thing, life.lap)
            let radius: Double = stage.side * (0.07 + 0.11 * chance(born, 3))
            let breath: Double = 1.0 + 0.10 * swing(stage.time, rate: 0.14 + 0.12 * chance(thing, 4),
                                                   start: chance(thing, 5))
            let driftX: Double = swing(stage.time, rate: 0.03 + 0.03 * chance(thing, 6), start: chance(thing, 7))
            let driftY: Double = swing(stage.time, rate: 0.025 + 0.03 * chance(thing, 8), start: chance(thing, 9))
            // Four rows of four: each disc has a part of the picture of its own, so they fill it evenly.
            let across: Double = lane(thing % 4, of: 4, spread: chance(born, 10))
            let up: Double = lane(thing / 4, of: 4, spread: chance(born, 11))
            let x: Double = stage.width * across + stage.side * 0.07 * driftX
            let y: Double = stage.height * up + stage.side * 0.05 * driftY
            // Low, because light discs count for much in linear light, and squared while a disc comes
            // and goes, so that it does so evenly (see `eased`).
            let presence: Double = ends(life.phase, rise: 0.22, fall: 0.22)
            let alpha: Double = (0.10 + 0.11 * chance(born, 12)) * presence * presence
            let width: Double = radius * 2.0 * breath
            stamp(disc, on: stage, x: x, y: y, width: width, height: width, angle: 0, alpha: alpha)
        }
    }

    // MARK: - Balloons

    /// About 10 balloons (the emoji) that rise from the bottom and sway a little, 9 to 15 percent of
    /// the shorter side tall.
    private static func drawBalloons(_ stage: Stage) {
        guard let picture = emojiPicture(glyph(0x1F388), size: stage.side * 0.15) else { return }
        let count: Int = 10
        for thing in 0..<count {
            let period: Double = 5.5 + 4.0 * chance(thing, 1)
            let life = cycle(time: stage.time, period: period, offset: startPhase(thing, 2))
            let born: Int = seed(thing, life.lap)
            let size: Double = stage.side * (0.09 + 0.06 * chance(born, 3))
            let swayRate: Double = 0.18 + 0.16 * chance(thing, 4)
            let swayAngle: Double = tau * (stage.time * swayRate + chance(thing, 5))
            let across: Double = 0.06 + 0.88 * lane(thing, of: count, spread: chance(born, 6))
            let x: Double = stage.width * across + stage.side * 0.022 * sin(swayAngle)
            // From just under the bottom edge to just over the top edge.
            let y: Double = -size + (stage.height + 2.0 * size) * life.phase
            stampEmoji(picture, on: stage, x: x, y: y, size: size, squeeze: 1.0, angle: 0.09 * cos(swayAngle),
                       alpha: ends(life.phase, rise: 0.04, fall: 0.04))
        }
    }

    // MARK: - Fireworks

    /// A new burst goes off about this often, in seconds.
    private static let fireworkGap: Double = 1.1
    /// Seconds a burst is seen for.
    private static let fireworkLife: Double = 1.6
    /// The burst on the button's still: a gold one near the middle of the picture.
    private static let posterBurst: Int = 6

    /// The second at which burst number `burst` goes off: about every 1.1 seconds, never quite in step.
    private static func fireworkStart(_ burst: Int) -> Double {
        return Double(burst) * fireworkGap + 0.3 * chance(burst, 21)
    }

    /// Where a spark is `age` seconds after its burst: it flies out along (`dirX`, `dirY`), slows down,
    /// comes to `reach` pixels in the end, and sinks a little under gravity.
    private static func sparkSpot(age: Double, centreX: Double, centreY: Double, dirX: Double, dirY: Double,
                                  reach: Double, side: Double) -> CGPoint {
        let flown: Double = reach * (1.0 - exp(-3.0 * age))
        let sunk: Double = side * 0.05 * age * age
        return CGPoint(x: CGFloat(centreX + dirX * flown), y: CGFloat(centreY + dirY * flown - sunk))
    }

    /// Bursts of about 36 sparks, each burst in one colour, with a brief bright flash where it starts.
    private static func drawFireworks(_ stage: Stage) {
        // Only the newest burst and the one before it can still be seen. The third is there for safety.
        let newest: Int = wholeNumber(stage.time / fireworkGap)
        for burst in (newest - 2)...newest {
            drawBurst(burst, on: stage)
        }
    }

    private static func drawBurst(_ burst: Int, on stage: Stage) {
        let age: Double = stage.time - fireworkStart(burst)
        if age < 0 || age >= fireworkLife { return }

        // Its place: somewhere in the upper two thirds, far enough from the edges to open fully.
        // Bursts that follow each other land well apart.
        let reach: Double = stage.side * (0.27 + 0.11 * chance(burst, 24))
        let across: Double = fraction(Double(burst) * 0.7548776662 + 0.15 * chance(burst, 22))
        let up: Double = fraction(Double(burst) * 0.5698402910 + 0.15 * chance(burst, 23))
        let edge: Double = min(reach * 0.8, stage.width * 0.42)
        let low: Double = stage.height * 0.40
        let high: Double = max(stage.height - reach * 0.8, low)
        let centreX: Double = edge + (stage.width - 2.0 * edge) * across
        let centreY: Double = low + (high - low) * up

        // Five steps on through the six colours: every burst has another colour than the one before.
        let tintCount: Int = fireworkTints.count
        let pick: Int = (((burst &* 5) % tintCount) + tintCount) % tintCount
        let tint: Tint = fireworkTints[pick]
        // Bright while it opens, then it fades to nothing by the end of its time. The fade is squared,
        // so that it is even in linear light (see `eased`).
        let left: Double = 1.0 - smooth(0.30, 1.0, age / fireworkLife)
        let fade: Double = left * left

        // The brief bright flash where the burst starts.
        let flashSeconds: Double = 0.26
        if age < flashSeconds {
            let flash: CGImage? = softDisc("flash", pixels: 96, power: 2.0, stops: [
                Stop(at: 0.0, tint: white, alpha: 1.0),
                Stop(at: 0.25, tint: Tint(red: 1.0, green: 0.97, blue: 0.88), alpha: 0.75),
                Stop(at: 1.0, tint: Tint(red: 1.0, green: 0.94, blue: 0.80), alpha: 0.0)
            ])
            if let light = flash {
                let gone: Double = age / flashSeconds
                let flashWidth: Double = stage.side * (0.10 + 0.34 * gone)
                stamp(light, on: stage, x: centreX, y: centreY, width: flashWidth, height: flashWidth,
                      angle: 0, alpha: (1.0 - gone) * (1.0 - gone))
            }
        }
        if fade < 0.002 { return }

        // Every spark is a short streak from where it was a moment ago to where it is now: a soft light
        // in the colour of the burst, a thin bright core and a white point at the head. No Core Graphics
        // shadows: they are far too slow for a frame.
        let moment: Double = 0.16 + 0.10 * age
        let earlier: Double = max(age - moment, 0)
        let halfway: Double = max(age - moment * 0.45, 0)
        // The soft light is a round picture, pulled long and turned the way the spark flies.
        let soft: CGImage? = softDisc("spark\(pick)", pixels: 48, power: 2.0, stops: [
            Stop(at: 0.0, tint: tint, alpha: 0.90),
            Stop(at: 0.50, tint: tint, alpha: 0.45),
            Stop(at: 1.0, tint: tint, alpha: 0.0)
        ])
        let thick: Double = stage.side * 0.036
        let fronts = CGMutablePath()
        let heads = CGMutablePath()
        let headRadius: CGFloat = CGFloat(stage.side * 0.0050)
        for spark in 0..<36 {
            let piece: Int = (burst &* 64) &+ spark
            let angle: Double = tau * (Double(spark) + 0.9 * chance(piece, 25)) / 36.0
            // Some sparks fly all the way and some stay nearer the middle, so the burst is full.
            let farthest: Double = reach * (0.34 + 0.66 * chance(piece, 26).squareRoot())
            let dirX: Double = cos(angle)
            let dirY: Double = sin(angle)
            let now: CGPoint = sparkSpot(age: age, centreX: centreX, centreY: centreY, dirX: dirX, dirY: dirY,
                                         reach: farthest, side: stage.side)
            let mid: CGPoint = sparkSpot(age: halfway, centreX: centreX, centreY: centreY, dirX: dirX, dirY: dirY,
                                         reach: farthest, side: stage.side)
            let was: CGPoint = sparkSpot(age: earlier, centreX: centreX, centreY: centreY, dirX: dirX, dirY: dirY,
                                         reach: farthest, side: stage.side)
            if let light = soft {
                let alongX: Double = Double(now.x - was.x)
                let alongY: Double = Double(now.y - was.y)
                let length: Double = (alongX * alongX + alongY * alongY).squareRoot()
                let turn: Double = length > 0.01 ? atan2(alongY, alongX) : 0
                stamp(light, on: stage, x: Double(was.x + now.x) / 2, y: Double(was.y + now.y) / 2,
                      width: length + thick, height: thick, angle: turn, alpha: 0.70 * fade)
            }
            fronts.move(to: mid)
            fronts.addLine(to: now)
            heads.addEllipse(in: CGRect(x: now.x - headRadius, y: now.y - headRadius,
                                        width: headRadius * 2, height: headRadius * 2))
        }

        // The bright cores and the white heads go over the soft lights of all the sparks.
        let context: CGContext = stage.context
        context.saveGState()
        context.setLineCap(CGLineCap.round)
        let core = Tint(red: tint.red * 0.40 + 0.60, green: tint.green * 0.40 + 0.60, blue: tint.blue * 0.40 + 0.60)
        context.addPath(fronts)
        setStroke(core, alpha: fade, in: context)
        context.setLineWidth(CGFloat(stage.side * 0.0062))
        context.strokePath()
        context.addPath(heads)
        setFill(white, alpha: fade, in: context)
        context.fillPath()
        context.restoreGState()
    }

    // MARK: - Bubbles

    /// About 18 soap bubbles that rise slowly and wobble, 4 to 11 percent of the shorter side across.
    private static func drawBubbles(_ stage: Stage) {
        guard let bubble = bubblePicture() else { return }
        let count: Int = 18
        for thing in 0..<count {
            let period: Double = 7.5 + 5.5 * chance(thing, 1)
            let life = cycle(time: stage.time, period: period, offset: startPhase(thing, 2))
            let born: Int = seed(thing, life.lap)
            let size: Double = stage.side * (0.04 + 0.07 * chance(born, 3))
            // It wobbles: wider while it is flatter, and back.
            let wobble: Double = 0.06 * swing(stage.time, rate: 0.8 + 0.6 * chance(thing, 4), start: chance(thing, 5))
            let sway: Double = swing(stage.time, rate: 0.16 + 0.14 * chance(thing, 6), start: chance(thing, 7))
            let across: Double = 0.03 + 0.94 * lane(thing, of: count, spread: chance(born, 8))
            let x: Double = stage.width * across + stage.side * 0.03 * sway
            let y: Double = -size + (stage.height + 2.0 * size) * life.phase
            stamp(bubble, on: stage, x: x, y: y, width: size * (1.0 + wobble), height: size * (1.0 - wobble),
                  angle: 0, alpha: ends(life.phase, rise: 0.06, fall: 0.08))
        }
    }

    // MARK: - Butterflies

    /// Where butterfly `thing` is at `time`: two slow swings of different lengths in each direction
    /// make a smooth path that loops and does not soon repeat.
    private static func butterflySpot(_ thing: Int, at time: Double, on stage: Stage) -> (x: Double, y: Double) {
        let acrossRate: Double = 0.045 + 0.035 * chance(thing, 2)
        let upRate: Double = 0.060 + 0.045 * chance(thing, 3)
        let acrossStart: Double = chance(thing, 4)
        let upStart: Double = chance(thing, 5)
        let acrossWide: Double = 0.40 * swing(time, rate: acrossRate, start: acrossStart)
        let acrossSmall: Double = 0.06 * swing(time, rate: acrossRate * 2.7, start: upStart)
        let upWide: Double = 0.35 * swing(time, rate: upRate, start: upStart)
        let upSmall: Double = 0.06 * swing(time, rate: upRate * 3.1, start: acrossStart)
        return (x: stage.width * (0.5 + acrossWide + acrossSmall), y: stage.height * (0.5 + upWide + upSmall))
    }

    /// About 7 butterflies (the emoji) on smooth looping paths. Their wings beat: the picture squeezes
    /// sideways about seven times a second. Each one is turned a little the way it flies.
    private static func drawButterflies(_ stage: Stage) {
        guard let picture = emojiPicture(glyph(0x1F98B), size: stage.side * 0.115) else { return }
        for thing in 0..<7 {
            let size: Double = stage.side * (0.075 + 0.04 * chance(thing, 1))
            let here = butterflySpot(thing, at: stage.time, on: stage)
            let ahead = butterflySpot(thing, at: stage.time + 0.05, on: stage)
            // Flying to the right it leans to the right, flying to the left it leans to the left.
            let heading: Double = (ahead.x - here.x) / (stage.side * 0.012)
            let lean: Double = -0.40 * min(max(heading, -1.0), 1.0)
            // Three and a half full beats a second close the wings seven times a second.
            let beat: Double = tau * (stage.time * 3.5 + chance(thing, 6))
            let squeeze: Double = 0.30 + 0.70 * abs(cos(beat))
            let bob: Double = stage.side * 0.006 * sin(beat * 2.0)
            stampEmoji(picture, on: stage, x: here.x, y: here.y + bob, size: size, squeeze: squeeze,
                       angle: lean, alpha: 1.0)
        }
    }
}
