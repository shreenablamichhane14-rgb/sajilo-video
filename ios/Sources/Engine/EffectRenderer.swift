import CoreGraphics
import CoreImage
import Foundation

// The moving effect of one clip (`Clip.effect`) as Core Image work. The compositor calls `apply` for
// every frame of a clip that has an effect, for the preview and for the saved video alike.
//
// Every function here is a pure function of its arguments: no clock, no random numbers, nothing kept
// from one frame to the next. What looks like chance (grain, scratches, a band that slips) comes from a
// small hash of the frame number. Sizes are shares of the canvas, so the 540 pixel preview and the 1080
// pixel video show the same picture.
//
// Core Image works in linear light. The numbers inside a colour matrix below are linear values, not the
// 0 to 255 values of a picture file: a middle grey is about 0.18 there.

enum EffectRenderer {

    // MARK: - The two calls of the contract

    /// `picture` is one clip already drawn onto the whole canvas: opaque, its extent is `canvasRect`
    /// (origin zero). Returns that picture with the effect, same rectangle. `time` is the second of the
    /// finished video; the clip shows from `clipStart` for `clipDuration` seconds. Never fails: a problem
    /// gives the picture back unchanged.
    ///
    /// Everything but the slow zoom follows the time of the whole video, not of the clip: when two clips
    /// in a row have the same effect, its light, grain or falling things go on across the cut.
    static func apply(_ effect: EffectKind, to picture: CIImage, canvasRect: CGRect, time: Double,
                      clipStart: Double, clipDuration: Double) -> CIImage {
        if effect == EffectKind.none { return picture }
        guard let area = Area(canvasRect) else { return picture }
        let seconds: Double = time.isFinite ? min(max(time, -longestTime), longestTime) : 0

        let made: CIImage?
        switch effect {
        case .none:
            made = nil
        case .sparkles, .hearts, .confetti, .petals, .snow, .bokeh, .balloons, .fireworks, .bubbles, .butterflies:
            made = movingThings(effect, over: picture, area: area, time: seconds)
        case .lightLeak:
            made = lightLeak(picture, area: area, time: seconds)
        case .glow:
            made = glow(picture, area: area, time: seconds)
        case .oldFilm:
            made = oldFilm(picture, area: area, time: seconds)
        case .vhs:
            made = vhs(picture, area: area, time: seconds)
        case .pulse:
            made = pulse(picture, area: area, time: seconds)
        case .slowZoom:
            made = slowZoom(picture, area: area, time: seconds, clipStart: clipStart, clipDuration: clipDuration)
        case .comic:
            made = comic(picture, area: area)
        case .cinemaBars:
            made = cinemaBars(picture, area: area)
        }
        guard let result = made else { return picture }
        // Between two beats, and at the very start of a slow zoom, the picture is the one that came in.
        if result === picture { return picture }
        return finished(result, over: picture, area: area)
    }

    /// A moment at which the effect looks typical, for the still on its button.
    static func posterTime(for effect: EffectKind) -> Double {
        switch effect {
        case .none:
            return 0
        case .sparkles, .hearts, .confetti, .petals, .snow, .bokeh, .balloons, .fireworks, .bubbles, .butterflies:
            let moment: Double = EffectParticles.posterTime(for: effect)
            return moment.isFinite ? moment : 0
        case .lightLeak:
            // All three lights stand well inside the picture.
            return 2.0
        case .glow:
            // The bloom at its fullest.
            return 1.125
        case .oldFilm:
            // Three scratches, away from the middle, and no jump.
            return 1.0
        case .vhs:
            // Inside the tenth of a second in which a band has slipped.
            return 2.35
        case .pulse:
            // Just after a beat: the picture is close.
            return 1.02
        case .slowZoom:
            // Three quarters through a clip of four seconds, which is how the buttons draw it.
            return 3.0
        case .comic:
            return 1.0
        case .cinemaBars:
            return 1.0
        }
    }

    // MARK: - The canvas

    /// The canvas and the measures every effect works with.
    private struct Area {
        let rect: CGRect
        let width: CGFloat
        let height: CGFloat
        /// The shorter side. Sizes that must look alike on an upright and on a wide canvas hang on it.
        let shortSide: CGFloat
        let midX: CGFloat
        let midY: CGFloat

        /// nil for a canvas nothing can be drawn on.
        init?(_ canvasRect: CGRect) {
            if canvasRect.isNull || canvasRect.isInfinite { return nil }
            let standard: CGRect = canvasRect.standardized
            guard standard.minX.isFinite, standard.minY.isFinite,
                  standard.width.isFinite, standard.height.isFinite,
                  standard.width >= 1, standard.height >= 1 else { return nil }
            rect = standard
            width = standard.width
            height = standard.height
            shortSide = min(standard.width, standard.height)
            midX = standard.midX
            midY = standard.midY
        }
    }

    /// No video is longer than this many seconds. Times are held inside it so no number runs away.
    private static let longestTime: Double = 1_000_000

    /// Cut to the canvas, with the untouched picture under it: whatever a filter did at its edges, the
    /// result is opaque and exactly the canvas.
    private static func finished(_ image: CIImage, over picture: CIImage, area: Area) -> CIImage {
        let extent: CGRect = image.extent
        if extent.isNull || extent.isEmpty { return picture }
        return image.cropped(to: area.rect).composited(over: picture.cropped(to: area.rect))
    }

    // MARK: - Things that move over the picture

    /// Sparkles, hearts, snow and the like are drawn by `EffectParticles` as a see-through layer. It is
    /// laid over the picture (source over, which is what `composited(over:)` does). No layer: no change.
    private static func movingThings(_ effect: EffectKind, over picture: CIImage, area: Area,
                                     time: Double) -> CIImage? {
        guard let layer = EffectParticles.layer(for: effect, canvasRect: area.rect, time: time) else { return nil }
        let extent: CGRect = layer.extent
        if extent.isNull || extent.isEmpty { return nil }
        return layer.cropped(to: area.rect).composited(over: picture)
    }

    // MARK: - Light leak

    /// One soft light that wanders along an edge of the picture.
    private struct Leak {
        /// The colour of the light, in linear light.
        let red: Double
        let green: Double
        let blue: Double
        /// How far the light reaches, as a share of the canvas's shorter side.
        let reach: Double
        /// Where its middle wanders, as shares of the canvas width (x) and height (y, from the bottom):
        /// a resting place, how far it swings to either side, the seconds of one swing there and back,
        /// and where in the swing it starts.
        let xBase: Double
        let xSwing: Double
        let xPeriod: Double
        let xPhase: Double
        let yBase: Double
        let ySwing: Double
        let yPeriod: Double
        let yPhase: Double
        /// How strong it is at its strongest, the seconds of one breath and where in the breath it starts.
        let strength: Double
        let breathPeriod: Double
        let breathPhase: Double
    }

    private static let leaks: [Leak] = [
        // Orange, from the left edge, in the upper half.
        Leak(red: 1.00, green: 0.30, blue: 0.03, reach: 0.95,
             xBase: -0.04, xSwing: 0.10, xPeriod: 7.0, xPhase: 0.4,
             yBase: 0.74, ySwing: 0.18, yPeriod: 9.0, yPhase: 1.3,
             strength: 0.78, breathPeriod: 6.5, breathPhase: 0.0),
        // Rose pink, from the right edge, in the lower half.
        Leak(red: 1.00, green: 0.12, blue: 0.22, reach: 0.85,
             xBase: 1.04, xSwing: 0.10, xPeriod: 8.0, xPhase: 2.0,
             yBase: 0.26, ySwing: 0.18, yPeriod: 6.0, yPhase: 0.5,
             strength: 0.50, breathPeriod: 8.5, breathPhase: 2.0),
        // Yellow, along the top edge.
        Leak(red: 1.00, green: 0.72, blue: 0.12, reach: 0.70,
             xBase: 0.55, xSwing: 0.30, xPeriod: 5.5, xPhase: 4.0,
             yBase: 1.03, ySwing: 0.05, yPeriod: 7.5, yPhase: 0.0,
             strength: 0.50, breathPeriod: 5.0, breathPhase: 1.0)
    ]

    /// Warm light falling in from the edges, as when the sun shines into a camera: three soft lights
    /// that drift slowly and breathe, added to the picture the way light adds (screen).
    private static func lightLeak(_ picture: CIImage, area: Area, time: Double) -> CIImage? {
        let fullTurn: Double = 2 * Double.pi
        var result: CIImage = picture
        for leak in leaks {
            let x: Double = leak.xBase + leak.xSwing * sin(fullTurn * time / leak.xPeriod + leak.xPhase)
            let y: Double = leak.yBase + leak.ySwing * sin(fullTurn * time / leak.yPeriod + leak.yPhase)
            let breath: Double = 0.75 + 0.25 * sin(fullTurn * time / leak.breathPeriod + leak.breathPhase)
            let strength: Double = leak.strength * breath
            let centre = CIVector(x: area.rect.minX + area.width * CGFloat(x),
                                  y: area.rect.minY + area.height * CGFloat(y))
            let reach: Double = Double(area.shortSide) * leak.reach
            // White in the middle, falling evenly to black at `reach`: a cone of light.
            let coneParameters: [String: Any] = [
                "inputCenter": centre,
                "inputRadius0": 0.0,
                "inputRadius1": reach,
                "inputColor0": white,
                "inputColor1": black
            ]
            guard let cone = filtered("CIRadialGradient", image: nil, parameters: coneParameters) else { return nil }
            let spread: CIImage = cone.cropped(to: area.rect)
            // Multiplied by itself the cone ends softly, with no rim to be seen even on a dark picture.
            // Black adds nothing in a screen blend, so the light needs no see-through part at all.
            guard let soft = blended("CIMultiplyCompositing", spread, over: spread),
                  let light = recolored(soft,
                                        red: vector(leak.red * strength, 0, 0, 0),
                                        green: vector(0, leak.green * strength, 0, 0),
                                        blue: vector(0, 0, leak.blue * strength, 0),
                                        alpha: keepAlpha, bias: noBias),
                  let lit = blended("CIScreenBlendMode", light, over: result) else { return nil }
            result = lit
        }
        return result
    }

    // MARK: - Glow

    /// A dreamy bloom: the bright parts of the picture shine over their surroundings, and the shine
    /// breathes gently. The halo is worked out on a small copy, where a blur of a few pixels is a wide one.
    private static func glow(_ picture: CIImage, area: Area, time: Double) -> CIImage? {
        // One breath takes four and a half seconds.
        let breath: Double = 0.5 + 0.5 * sin(2 * Double.pi * time / 4.5)
        let amount: Double = 0.42 + 0.26 * breath
        let shrink: CGFloat = min(1, 270 / area.shortSide)
        let small: CIImage = picture.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: shrink, y: shrink))
        // Only what is brighter than a dark grey gives light, the brighter the more.
        let gain: Double = 1.4 * amount
        let cut: Double = -0.14 * amount
        guard let bright = recolored(small,
                                     red: vector(gain, 0, 0, 0),
                                     green: vector(0, gain, 0, 0),
                                     blue: vector(0, 0, gain, 0),
                                     alpha: keepAlpha, bias: vector(cut, cut, cut, 0)),
              let lights = held(bright, top: amount) else { return nil }
        // About 3 percent of the shorter side, counted in the pixels of the small copy.
        let radius: Double = Double(area.shortSide * shrink) * 0.028
        let blurParameters: [String: Any] = [kCIInputRadiusKey: radius]
        guard let blurred = filtered("CIGaussianBlur", image: lights, parameters: blurParameters) else { return nil }
        let halo: CIImage = blurred
            .transformed(by: CGAffineTransform(scaleX: 1 / shrink, y: 1 / shrink))
            .cropped(to: area.rect)
        return blended("CIScreenBlendMode", halo, over: picture)
    }

    // MARK: - Old film

    /// An old cine film: warm and faded, with grain, scratches, darker corners, a flicker of brightness
    /// and now and then a small jump. Old cameras ran at about 18 pictures a second, so everything that
    /// changes here changes 18 times a second and has that stutter.
    private static func oldFilm(_ picture: CIImage, area: Area, time: Double) -> CIImage? {
        let frame: Int = whole(time * 18)

        // 1. The colour: most of it gone, what is left turned warm, a little more contrast about a
        // middle grey, blacks that are not quite black any more, and the flicker of this frame.
        let flicker: Double = 1.0 + 0.07 * (chance(frame, 1) - 0.5)
        let contrast: Double = 1.10
        let keep: Double = 0.30
        let lift: Double = (0.18 * (1 - contrast) + 0.012) * flicker
        guard let toned = recolored(picture,
                                    red: fadedRow(channel: 0, keep: keep, gain: 1.15 * contrast * flicker),
                                    green: fadedRow(channel: 1, keep: keep, gain: 0.98 * contrast * flicker),
                                    blue: fadedRow(channel: 2, keep: keep, gain: 0.73 * contrast * flicker),
                                    alpha: keepAlpha, bias: vector(lift, lift, lift, 0)),
              var film = held(toned, top: 1) else { return nil }

        // 2. Now and then, about once a second, the film jumps a pixel or two up or down in its gate
        // for the length of one of its pictures.
        if chance(frame, 2) < 0.04 {
            let direction: CGFloat = chance(frame, 3) < 0.5 ? 1 : -1
            let step: CGFloat = max(1, (area.height * 0.0025).rounded())
            film = moved(film, by: CGAffineTransform(translationX: 0, y: direction * step), area: area)
        }

        // 3. Grain. The random generator gives four numbers a pixel, each from 0 to 1, and one of them
        // is its alpha. Laid over black the noise is opaque and its red is still what it was. That red
        // is turned into a grey around one half. Laid on with the overlay blend, one half changes
        // nothing, a little more brightens and a little less darkens. Another piece of the noise is
        // taken for every frame, and on a large canvas a grain is more than one pixel.
        guard let noise = filtered("CIRandomGenerator", image: nil, parameters: [:]) else { return nil }
        let cell: CGFloat = max(1, (area.shortSide / 540).rounded())
        let shiftX: CGFloat = CGFloat(whole(chance(frame, 4) * 256))
        let shiftY: CGFloat = CGFloat(whole(chance(frame, 5) * 256))
        let placing: CGAffineTransform = CGAffineTransform(translationX: -shiftX, y: -shiftY)
            .concatenating(CGAffineTransform(scaleX: cell, y: cell))
            .concatenating(CGAffineTransform(translationX: area.rect.minX, y: area.rect.minY))
        let specks: CIImage = noise.samplingNearest().transformed(by: placing)
            .composited(over: CIImage(color: black))
        let grainAmount: Double = 0.20
        let fromRed: CIVector = vector(grainAmount, 0, 0, 0)
        let middle: Double = 0.5 - grainAmount / 2
        guard let grey = recolored(specks,
                                   red: fromRed, green: fromRed, blue: fromRed,
                                   alpha: vector(0, 0, 0, 0), bias: vector(middle, middle, middle, 1)),
              let grainy = blended("CIOverlayBlendMode", grey.cropped(to: area.rect), over: film) else { return nil }

        // 4. One to three thin scratches from top to bottom. They jump to new places about four times a
        // second and tremble by a pixel in between.
        let epoch: Int = whole(Double(frame) / 4)
        let count: Int = 1 + min(max(whole(chance(epoch, 10) * 3), 0), 2)
        let lineWidth: CGFloat = max(1, (area.shortSide / 450).rounded())
        var scratched: CIImage = grainy
        for index in 0..<count {
            let place: Double = 0.04 + 0.92 * chance(epoch, 20 + index)
            let wobble: CGFloat = CGFloat(whole(chance(frame, 50 + index) * 3) - 1) * lineWidth
            let x: CGFloat = area.rect.minX + (area.width * CGFloat(place)).rounded() + wobble
            let isLight: Bool = chance(epoch, 30 + index) < 0.7
            let strength: CGFloat = CGFloat(0.22 + 0.30 * chance(epoch, 40 + index))
            let color: CIColor = isLight
                ? CIColor(red: 1.0, green: 0.97, blue: 0.9, alpha: strength)
                : CIColor(red: 0.05, green: 0.04, blue: 0.03, alpha: strength)
            let line: CIImage = CIImage(color: color)
                .cropped(to: CGRect(x: x, y: area.rect.minY, width: lineWidth, height: area.height))
            scratched = line.composited(over: scratched)
        }

        // 5. Darker corners. A cone from black in the middle to white in the corners, multiplied by itself
        // (so the darkening starts gently) and turned round: 1 in the middle, 0.55 in the corners.
        let halfDiagonal: Double = 0.5 * sqrt(Double(area.width * area.width + area.height * area.height))
        let coneParameters: [String: Any] = [
            "inputCenter": CIVector(x: area.midX, y: area.midY),
            "inputRadius0": 0.0,
            "inputRadius1": halfDiagonal,
            "inputColor0": black,
            "inputColor1": white
        ]
        guard let cone = filtered("CIRadialGradient", image: nil, parameters: coneParameters) else { return nil }
        let rise: CIImage = cone.cropped(to: area.rect)
        let darkening: Double = -0.45
        guard let curve = blended("CIMultiplyCompositing", rise, over: rise),
              let shade = recolored(curve,
                                    red: vector(darkening, 0, 0, 0),
                                    green: vector(0, darkening, 0, 0),
                                    blue: vector(0, 0, darkening, 0),
                                    alpha: keepAlpha, bias: vector(1, 1, 1, 0)) else { return nil }
        return blended("CIMultiplyBlendMode", shade.cropped(to: area.rect), over: scratched)
    }

    // MARK: - Old video tape

    /// An old video tape on an old television: the colours a little apart at every edge, fine dark lines
    /// that roll slowly, slightly pale colours, and every couple of seconds a band of the picture that
    /// slips sideways for a moment.
    private static func vhs(_ picture: CIImage, area: Area, time: Double) -> CIImage? {
        // 1. Three pictures that each hold one colour only (a little less colour, a little paler). The
        // red one moves left, the blue one right. Where a picture has no colour it is 0, so the largest
        // of the three, value by value, is all three together, and alpha stays 1.
        let keep: Double = 0.80
        let gain: Double = 1.04
        let lift: Double = 0.02
        let nothing: CIVector = vector(0, 0, 0, 0)
        let redRow: CIVector = fadedRow(channel: 0, keep: keep, gain: gain)
        let greenRow: CIVector = fadedRow(channel: 1, keep: keep, gain: gain)
        let blueRow: CIVector = fadedRow(channel: 2, keep: keep, gain: gain)
        let endless: CIImage = picture.clampedToExtent()
        guard let redOnly = recolored(endless, red: redRow, green: nothing, blue: nothing,
                                      alpha: keepAlpha, bias: vector(lift, 0, 0, 0)),
              let greenOnly = recolored(endless, red: nothing, green: greenRow, blue: nothing,
                                        alpha: keepAlpha, bias: vector(0, lift, 0, 0)),
              let blueOnly = recolored(endless, red: nothing, green: nothing, blue: blueRow,
                                       alpha: keepAlpha, bias: vector(0, 0, lift, 0)) else { return nil }
        // Half a percent of the shorter side, a little more and a little less in turn.
        let apart: CGFloat = area.shortSide * 0.005 * CGFloat(1 + 0.25 * sin(2 * Double.pi * time / 1.7))
        let redPart: CIImage = redOnly
            .transformed(by: CGAffineTransform(translationX: -apart, y: 0))
            .cropped(to: area.rect)
        let greenPart: CIImage = greenOnly.cropped(to: area.rect)
        let bluePart: CIImage = blueOnly
            .transformed(by: CGAffineTransform(translationX: apart, y: 0))
            .cropped(to: area.rect)
        guard let redAndGreen = blended("CIMaximumCompositing", redPart, over: greenPart),
              var tape = blended("CIMaximumCompositing", bluePart, over: redAndGreen) else { return nil }

        // 2. Every 2.3 seconds, for a good tenth of a second, one band of the picture slips sideways and
        // is a little paler, as on a worn tape. Which band and how far comes from the number of the slip.
        let slipEvery: Double = 2.3
        let slipNumber: Int = whole(time / slipEvery)
        let sinceSlip: Double = time - Double(slipNumber) * slipEvery
        if sinceSlip >= 0, sinceSlip < 0.12 {
            // The band is 5 to 12 percent of the height, somewhere between the lower and the upper
            // edge, and slips 2.5 to 6 percent of the width to the left or to the right.
            let heightShare: Double = 0.05 + 0.07 * chance(slipNumber, 51)
            let bottomShare: Double = 0.08 + 0.78 * chance(slipNumber, 52)
            let slipShare: Double = 0.025 + 0.035 * chance(slipNumber, 53)
            let bandHeight: CGFloat = max(2, (area.height * CGFloat(heightShare)).rounded())
            let bandY: CGFloat = area.rect.minY + (area.height * CGFloat(bottomShare)).rounded()
            let direction: CGFloat = chance(slipNumber, 54) < 0.5 ? 1 : -1
            let slip: CGFloat = direction * area.width * CGFloat(slipShare)
            let band = CGRect(x: area.rect.minX, y: bandY, width: area.width, height: bandHeight)
            let slipped: CIImage = tape.clampedToExtent()
                .transformed(by: CGAffineTransform(translationX: slip, y: 0))
                .cropped(to: band)
            guard let pale = recolored(slipped,
                                       red: vector(1.06, 0, 0, 0),
                                       green: vector(0, 1.06, 0, 0),
                                       blue: vector(0, 0, 1.06, 0),
                                       alpha: keepAlpha, bias: vector(0.02, 0.02, 0.02, 0)) else { return nil }
            tape = pale.composited(over: tape)
        }

        // 3. Scan lines: stripes of white and light grey, as wide as a whole number of pixels, turned a
        // quarter turn so they lie flat, multiplied onto the picture. They roll upwards by one and a half
        // lines a second. On a very small canvas (a still on a button) a line is one pixel, and a line
        // that rolls by a part of a pixel would fade in and out, so there the lines stand still.
        let lineWidth: CGFloat = max(1, (area.shortSide / 270).rounded())
        let pitch: Double = Double(lineWidth) * 2
        let roll: Double = lineWidth >= 2 ? (time * pitch * 1.5).truncatingRemainder(dividingBy: pitch) : 0
        let stripeParameters: [String: Any] = [
            "inputCenter": CIVector(x: CGFloat(roll), y: 0),
            "inputColor0": white,
            "inputColor1": scanLineGrey,
            "inputWidth": Double(lineWidth),
            "inputSharpness": 1.0
        ]
        guard let stripes = filtered("CIStripesGenerator", image: nil, parameters: stripeParameters) else { return nil }
        // A point (x, y) of the upright stripes goes to (-y, x): what changed along x now changes along y.
        let lines: CIImage = stripes
            .transformed(by: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0))
            .cropped(to: area.rect)
        guard let lined = blended("CIMultiplyBlendMode", lines, over: tape) else { return nil }
        return held(lined, top: 1)
    }

    // MARK: - Beat, slow zoom

    /// The picture beats: every half second it jumps about 4.5 percent closer and falls back.
    private static func pulse(_ picture: CIImage, area: Area, time: Double) -> CIImage? {
        let beats: Double = time / 0.5
        let phase: Double = beats - beats.rounded(.down)
        return enlarged(picture, scale: 1 + 0.045 * exp(-6 * phase), area: area)
    }

    /// The picture comes slowly closer over the time of its clip: from its own size at the start to 14
    /// percent closer at the end. Half of the way is even and half is eased, so it never stands still
    /// and never starts with a jerk.
    private static func slowZoom(_ picture: CIImage, area: Area, time: Double,
                                 clipStart: Double, clipDuration: Double) -> CIImage? {
        // A clip without a usable time (a still for a button, drawn without a clip): half way.
        var progress: Double = 0.5
        if clipStart.isFinite, clipDuration.isFinite, clipDuration > 0.001 {
            progress = min(max((time - clipStart) / clipDuration, 0), 1)
        }
        let eased: Double = 0.5 * progress + 0.5 * progress * progress * (3 - 2 * progress)
        return enlarged(picture, scale: 1 + 0.14 * eased, area: area)
    }

    // MARK: - Cartoon, cinema bars

    /// A drawn cartoon look. CIComicEffect draws its lines and dots a fixed number of pixels wide, so
    /// the drawing is made at the size of the preview (540 pixels on the shorter side) and then brought
    /// to the canvas: the saved video shows the drawing she saw, only larger.
    private static func comic(_ picture: CIImage, area: Area) -> CIImage? {
        let toWork: CGFloat = 540 / area.shortSide
        let resize: Bool = abs(toWork - 1) > 0.01
        var source: CIImage = picture.clampedToExtent()
        var workRect: CGRect = area.rect
        if resize {
            let scale = CGAffineTransform(scaleX: toWork, y: toWork)
            source = source.transformed(by: scale)
            workRect = area.rect.applying(scale)
        }
        // A margin of repeated edge pixels, so the drawing gets no line along the edge of the picture.
        let padded: CIImage = source.cropped(to: workRect.insetBy(dx: -24, dy: -24))
        guard var drawn = filtered("CIComicEffect", image: padded, parameters: [:]) else { return nil }
        if resize {
            drawn = drawn.transformed(by: CGAffineTransform(scaleX: 1 / toWork, y: 1 / toWork))
        }
        return drawn.cropped(to: area.rect)
    }

    /// Black bars at the top and bottom like a cinema screen, and a slightly stronger contrast.
    /// They stand still. On a wide canvas what stays visible is as wide as a cinema picture, 2.35 to 1
    /// (bars of an eighth of the height at most, a twentieth at least); on an upright or square canvas
    /// each bar is 11 percent of the height.
    private static func cinemaBars(_ picture: CIImage, area: Area) -> CIImage? {
        // The contrast turns about a middle grey, 0.18 in linear light.
        let contrast: Double = 1.12
        let lift: Double = 0.18 * (1 - contrast)
        guard let stronger = recolored(picture,
                                       red: vector(contrast, 0, 0, 0),
                                       green: vector(0, contrast, 0, 0),
                                       blue: vector(0, 0, contrast, 0),
                                       alpha: keepAlpha, bias: vector(lift, lift, lift, 0)),
              let graded = held(stronger, top: 1) else { return nil }
        let shape: CGFloat = area.width / area.height
        var share: CGFloat = 0.11
        if shape > 1.02 {
            share = min(max((1 - shape / 2.35) / 2, 0.05), 0.125)
        }
        let bar: CGFloat = max(1, (area.height * share).rounded())
        let dark: CIImage = CIImage(color: black)
        let lower: CIImage = dark.cropped(to: CGRect(x: area.rect.minX, y: area.rect.minY,
                                                     width: area.width, height: bar))
        let upper: CIImage = dark.cropped(to: CGRect(x: area.rect.minX, y: area.rect.maxY - bar,
                                                     width: area.width, height: bar))
        return upper.composited(over: lower.composited(over: graded))
    }

    // MARK: - Moving and enlarging

    /// The picture moved and cut back to the canvas. Its edge pixels are repeated first, so no edge of
    /// nothing can show.
    private static func moved(_ picture: CIImage, by transform: CGAffineTransform, area: Area) -> CIImage {
        return picture.clampedToExtent().transformed(by: transform).cropped(to: area.rect)
    }

    /// The picture enlarged about the middle of the canvas. A scale of 1 or less gives the picture itself.
    private static func enlarged(_ picture: CIImage, scale: Double, area: Area) -> CIImage {
        guard scale.isFinite, scale > 1.0005 else { return picture }
        let factor: CGFloat = CGFloat(min(scale, 4))
        let transform: CGAffineTransform = CGAffineTransform(translationX: -area.midX, y: -area.midY)
            .concatenating(CGAffineTransform(scaleX: factor, y: factor))
            .concatenating(CGAffineTransform(translationX: area.midX, y: area.midY))
        return moved(picture, by: transform, area: area)
    }

    // MARK: - Numbers

    /// The largest whole number not above `value`, safe for any Double.
    private static func whole(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        let floored: Double = value.rounded(.down)
        if floored >= 1_000_000_000 { return 1_000_000_000 }
        if floored <= -1_000_000_000 { return -1_000_000_000 }
        return Int(floored)
    }

    /// A number from 0 up to, but not including, 1, worked out from two whole numbers (a frame and what
    /// the number is for). The same two in give the same number out, on every phone, in the preview and
    /// in the saved video. A small integer hash, nothing more.
    private static func chance(_ frame: Int, _ index: Int) -> Double {
        var hash: UInt32 = UInt32(truncatingIfNeeded: frame) &* 0x9E37_79B1
        hash ^= UInt32(truncatingIfNeeded: index) &* 0x85EB_CA77
        hash ^= hash >> 15
        hash = hash &* 0x2C1B_3C6D
        hash ^= hash >> 12
        hash = hash &* 0x297A_2D39
        hash ^= hash >> 15
        return Double(hash & 0x00FF_FFFF) / 16_777_216.0
    }

    // MARK: - Colour

    private static let white: CIColor = CIColor(red: 1, green: 1, blue: 1)
    private static let black: CIColor = CIColor(red: 0, green: 0, blue: 0)
    /// The grey of a scan line. It leaves about three quarters of the light of the line through.
    private static let scanLineGrey: CIColor = CIColor(red: 0.876, green: 0.876, blue: 0.876)

    private static let keepAlpha: CIVector = CIVector(x: 0, y: 0, z: 0, w: 1)
    private static let noBias: CIVector = CIVector(x: 0, y: 0, z: 0, w: 0)

    private static func vector(_ x: Double, _ y: Double, _ z: Double, _ w: Double) -> CIVector {
        return CIVector(x: CGFloat(x), y: CGFloat(y), z: CGFloat(z), w: CGFloat(w))
    }

    /// One row of a colour matrix that keeps `keep` of the colour (1 = all of it, 0 = grey) and makes
    /// the result `gain` times as bright. `channel` is 0 for the red row, 1 for green, 2 for blue.
    private static func fadedRow(channel: Int, keep: Double, gain: Double) -> CIVector {
        let lose: Double = 1 - keep
        // How bright the eye finds red, green and blue.
        var red: Double = 0.2126 * lose
        var green: Double = 0.7152 * lose
        var blue: Double = 0.0722 * lose
        if channel == 0 {
            red += keep
        } else if channel == 1 {
            green += keep
        } else {
            blue += keep
        }
        return vector(red * gain, green * gain, blue * gain, 0)
    }

    /// CIColorMatrix. Each row says how much of the input's red, green, blue and alpha goes into one
    /// channel of the result; `bias` is added afterwards.
    private static func recolored(_ image: CIImage, red: CIVector, green: CIVector, blue: CIVector,
                                  alpha: CIVector, bias: CIVector) -> CIImage? {
        let parameters: [String: Any] = [
            "inputRVector": red,
            "inputGVector": green,
            "inputBVector": blue,
            "inputAVector": alpha,
            "inputBiasVector": bias
        ]
        return filtered("CIColorMatrix", image: image, parameters: parameters)
    }

    /// Every colour value held between 0 and `top`, alpha between 0 and 1: a matrix can push values out
    /// of that range, and what is blended next expects them inside it.
    private static func held(_ image: CIImage, top: Double) -> CIImage? {
        let parameters: [String: Any] = [
            "inputMinComponents": vector(0, 0, 0, 0),
            "inputMaxComponents": vector(top, top, top, 1)
        ]
        return filtered("CIColorClamp", image: image, parameters: parameters)
    }

    /// A filter that takes two pictures (a blend mode or a compositing filter): `top` on `bottom`.
    private static func blended(_ name: String, _ top: CIImage, over bottom: CIImage) -> CIImage? {
        let parameters: [String: Any] = [kCIInputBackgroundImageKey: bottom]
        return filtered(name, image: top, parameters: parameters)
    }

    // MARK: - Core Image filters by name, made safe

    /// The filters this file uses, each with the input keys this system knows for it. Asked once.
    private static let knownKeys: [String: Set<String>] = {
        let names: [String] = [
            "CIColorMatrix", "CIColorClamp", "CIRadialGradient", "CIMultiplyCompositing",
            "CIScreenBlendMode", "CIGaussianBlur", "CIRandomGenerator", "CIOverlayBlendMode",
            "CIMultiplyBlendMode", "CIMaximumCompositing", "CIStripesGenerator", "CIComicEffect"
        ]
        var table: [String: Set<String>] = [:]
        for name in names {
            if let filter = CIFilter(name: name) {
                table[name] = Set<String>(filter.inputKeys)
            }
        }
        return table
    }()

    /// One built-in filter. Core Image raises an exception, which closes the app, when it is handed an
    /// input key a filter does not have. Here a filter name or a key this system does not know gives
    /// nil instead, and the effect then leaves the picture as it is.
    private static func filtered(_ name: String, image: CIImage?, parameters: [String: Any]) -> CIImage? {
        guard let filter = CIFilter(name: name) else { return nil }
        let known: Set<String> = knownKeys[name] ?? Set<String>(filter.inputKeys)
        if let input = image {
            guard known.contains(kCIInputImageKey) else { return nil }
            filter.setValue(input, forKey: kCIInputImageKey)
        }
        for (key, value) in parameters {
            guard known.contains(key) else { return nil }
            filter.setValue(value, forKey: key)
        }
        return filter.outputImage
    }
}
