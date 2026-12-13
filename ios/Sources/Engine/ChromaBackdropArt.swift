import CoreGraphics
import CoreImage
import Foundation

/// What stands behind a green-screen clip when no photo or video was chosen for it: one of four plain
/// colours, or one of five ready-made pictures drawn here with Core Image gradients (a sky, a sunset, a
/// photo studio, a stage, a garden). Every size in a picture is a share of its width and height, so a
/// picture looks the same on every canvas. A picture is drawn once, kept, and enlarged to the canvas.
enum ChromaBackdropArt {

    // MARK: - Public API

    /// The plain colour or ready-made picture behind a green-screen clip: opaque, exactly `canvasRect`.
    /// `.blur` is drawn by the compositor from the clip's own picture; here it gives black.
    static func image(for color: ChromaBackdropColor, canvasRect: CGRect) -> CIImage {
        let black = CIImage(color: CIColor(red: 0, green: 0, blue: 0))
        guard !canvasRect.isInfinite, !canvasRect.isNull,
              canvasRect.width.isFinite, canvasRect.height.isFinite,
              canvasRect.width >= 1, canvasRect.height >= 1,
              canvasRect.width <= 20000, canvasRect.height <= 20000 else {
            return black.cropped(to: canvasRect)
        }
        if let plain = plainColor(color) {
            return CIImage(color: plain).cropped(to: canvasRect)
        }
        guard let drawn = keptPicture(for: color, canvasWidth: canvasRect.width, canvasHeight: canvasRect.height) else {
            return black.cropped(to: canvasRect)
        }
        let drawnExtent = drawn.extent
        guard !drawnExtent.isInfinite, !drawnExtent.isNull,
              drawnExtent.width >= 1, drawnExtent.height >= 1 else {
            return black.cropped(to: canvasRect)
        }
        // Enlarged to the canvas. Its edge pixels are repeated first, so the border stays opaque.
        let place = CGAffineTransform(translationX: -drawnExtent.minX, y: -drawnExtent.minY)
            .concatenating(CGAffineTransform(scaleX: canvasRect.width / drawnExtent.width,
                                             y: canvasRect.height / drawnExtent.height))
            .concatenating(CGAffineTransform(translationX: canvasRect.minX, y: canvasRect.minY))
        return drawn
            .clampedToExtent()
            .transformed(by: place)
            .cropped(to: canvasRect)
            .composited(over: black.cropped(to: canvasRect))
    }

    /// A small picture of a ready-made backdrop for its button, `pixelSize` pixels large. nil for a
    /// plain colour and for `blur`. Drawn once and kept: the first call belongs on a background thread.
    static func swatch(for color: ChromaBackdropColor, pixelSize: CGSize) -> CGImage? {
        guard pixelSize.width.isFinite, pixelSize.height.isFinite else { return nil }
        let width = min(max(pixelSize.width.rounded(), 8), 1024)
        let height = min(max(pixelSize.height.rounded(), 8), 1024)
        let key = "\(color.rawValue)|\(Int(width))x\(Int(height))"

        lock.lock()
        defer { lock.unlock() }
        if let hit = swatches[key] {
            return hit
        }
        guard let drawing = art(for: color, width: width, height: height) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        guard let made = LookRenderer.context.createCGImage(drawing.cropped(to: rect), from: rect) else {
            return nil
        }
        if swatches.count >= swatchLimit {
            swatches.removeAll()
        }
        swatches[key] = made
        return made
    }

    /// A small picture blurred the way "My own room, blurred" looks, for the button of that choice.
    /// nil when it cannot be made.
    static func blurredSwatch(of picture: CGImage) -> CGImage? {
        let input = CIImage(cgImage: picture)
        let extent = input.extent
        guard !extent.isInfinite, !extent.isNull, extent.width >= 2, extent.height >= 2 else { return nil }
        let radius = Double(min(extent.width, extent.height)) * 0.05
        let soft = input
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            .cropped(to: extent)
        return LookRenderer.context.createCGImage(soft, from: extent)
    }

    // MARK: - Plain colours

    /// The four plain colours, exactly as they have been since the first version, and black for `blur`.
    /// nil for a ready-made picture.
    private static func plainColor(_ color: ChromaBackdropColor) -> CIColor? {
        switch color {
        case .black, .blur:
            return CIColor(red: 0, green: 0, blue: 0)
        case .white:
            return CIColor(red: 1, green: 1, blue: 1)
        case .blue:
            return CIColor(red: 0.16, green: 0.45, blue: 0.9)
        case .pink:
            return CIColor(red: 1.0, green: 0.6, blue: 0.75)
        case .sky, .sunset, .studio, .stage, .garden:
            return nil
        }
    }

    // MARK: - Kept pictures

    /// Shorter side, in pixels, of the picture that is drawn and kept. The pictures are soft, so a
    /// larger canvas shows the same picture enlarged, and the preview and the saved video of one shape
    /// share one drawing.
    private static let rasterShortSide: CGFloat = 540
    private static let keptLimit = 6
    private static let swatchLimit = 24

    private static let lock = NSLock()
    /// The pictures drawn last, the newest at the end. Guarded by `lock`: the compositor asks from its
    /// own queue for every frame, for the preview and for the export.
    private static var kept: [(key: String, picture: CIImage)] = []
    private static var swatches: [String: CGImage] = [:]

    /// The ready-made picture for a canvas of this size, its origin at zero. Drawn once for each colour
    /// and shape, then kept. nil for a plain colour.
    private static func keptPicture(for color: ChromaBackdropColor, canvasWidth: CGFloat, canvasHeight: CGFloat) -> CIImage? {
        let shortSide = min(canvasWidth, canvasHeight)
        let factor = min(1, rasterShortSide / shortSide)
        let width = max(1, (canvasWidth * factor).rounded())
        let height = max(1, (canvasHeight * factor).rounded())
        let key = "\(color.rawValue)|\(Int(width))x\(Int(height))"

        lock.lock()
        defer { lock.unlock() }
        if let index = kept.firstIndex(where: { $0.key == key }) {
            let entry = kept.remove(at: index)
            kept.append(entry)
            return entry.picture
        }
        guard let drawing = art(for: color, width: width, height: height) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let cut = drawing.cropped(to: rect)
        guard let made = LookRenderer.context.createCGImage(cut, from: rect) else {
            // Not kept: the drawing itself, worked out again for every frame.
            return cut
        }
        let picture = CIImage(cgImage: made)
        kept.append((key: key, picture: picture))
        if kept.count > keptLimit {
            kept.removeFirst(kept.count - keptLimit)
        }
        return picture
    }

    // MARK: - The pictures

    /// The drawing for `width` x `height` pixels, origin at zero, as large as Core Image likes (the
    /// caller cuts it). nil for a plain colour and for `blur`.
    private static func art(for color: ChromaBackdropColor, width: CGFloat, height: CGFloat) -> CIImage? {
        switch color {
        case .black, .white, .blue, .pink, .blur:
            return nil
        case .sky:
            return sky(width, height)
        case .sunset:
            return sunset(width, height)
        case .studio:
            return studio(width, height)
        case .stage:
            return stage(width, height)
        case .garden:
            return garden(width, height)
        }
    }

    /// A day sky: light blue at the bottom, deeper blue at the top, a few soft white clouds.
    private static func sky(_ w: CGFloat, _ h: CGFloat) -> CIImage {
        let u = min(w, h)
        var picture = rise(tone(0.78, 0.90, 0.99), 0, tone(0.13, 0.42, 0.86), h)
        // A soft brightness low in the sky.
        picture = glow(w * 0.5, 0, radius: max(w, h) * 0.75, core: 0, tone(1, 1, 1, 0.30), squashY: 0.55)
            .composited(over: picture)

        // Four clouds, each made of four flat ovals of white.
        let clouds: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [
            (x: 0.24, y: 0.74, size: 0.30),
            (x: 0.80, y: 0.60, size: 0.22),
            (x: 0.58, y: 0.90, size: 0.17),
            (x: 0.10, y: 0.44, size: 0.15)
        ]
        let white = tone(1, 1, 1, 0.92)
        var puffs: [CIImage] = []
        for cloud in clouds {
            let cx = w * cloud.x
            let cy = h * cloud.y
            let s = u * cloud.size
            puffs.append(glow(cx, cy, radius: s, core: s * 0.35, white, squashY: 0.36))
            puffs.append(glow(cx - s * 0.36, cy + s * 0.12, radius: s * 0.46, core: s * 0.16, white, squashY: 0.72))
            puffs.append(glow(cx + s * 0.10, cy + s * 0.20, radius: s * 0.56, core: s * 0.20, white, squashY: 0.74))
            puffs.append(glow(cx + s * 0.50, cy + s * 0.08, radius: s * 0.38, core: s * 0.12, white, squashY: 0.70))
        }
        let soft = blurred(stack(puffs), radius: u * 0.012)
        return soft.composited(over: picture)
    }

    /// An evening sky over water: yellow at the horizon, then orange and magenta, deep purple at the
    /// top, a glowing sun. The sun stands to the right, so a person in the middle does not hide it.
    private static func sunset(_ w: CGFloat, _ h: CGFloat) -> CIImage {
        let u = min(w, h)
        let horizon = h * 0.34
        let skyHeight = h - horizon
        let firstTurn = horizon + skyHeight * 0.24
        let secondTurn = horizon + skyHeight * 0.58
        let yellow = tone(1.0, 0.86, 0.42)
        let orange = tone(0.98, 0.52, 0.22)
        let magenta = tone(0.74, 0.20, 0.46)
        let purple = tone(0.17, 0.07, 0.36)

        var picture = rise(yellow, horizon, orange, firstTurn)
        picture = band(rise(orange, firstTurn, magenta, secondTurn), from: firstTurn, to: h + 2, width: w)
            .composited(over: picture)
        picture = band(rise(magenta, secondTurn, purple, h), from: secondTurn, to: h + 2, width: w)
            .composited(over: picture)

        // The sun and its light.
        let sunX = w * 0.72
        let sunY = horizon + u * 0.11
        picture = softGlow(sunX, sunY, radius: u * 0.80, tone(1.0, 0.82, 0.46, 0.85))
            .composited(over: picture)
        picture = glow(sunX, sunY, radius: u * 0.100, core: u * 0.082, tone(1.0, 0.97, 0.84))
            .composited(over: picture)

        // The water under the horizon, darker, with the light of the sun lying on it.
        let water = band(rise(tone(0.13, 0.05, 0.17), 0, tone(0.46, 0.18, 0.28), horizon),
                         from: -2, to: horizon, width: w)
        picture = water.composited(over: picture)
        let path = band(softGlow(sunX, horizon, radius: u * 0.60, tone(1.0, 0.74, 0.40, 0.80), squashX: 0.30),
                        from: -2, to: horizon, width: w)
        return path.composited(over: picture)
    }

    /// The grey paper wall of a photo studio: lighter in the middle, darker towards the corners.
    private static func studio(_ w: CGFloat, _ h: CGFloat) -> CIImage {
        let u = min(w, h)
        let halfDiagonal = (w * w + h * h).squareRoot() * 0.5
        let wall = CIImage(color: tone(0.16, 0.16, 0.18))
        return glow(w * 0.5, h * 0.56, radius: halfDiagonal * 1.05, core: u * 0.06, tone(0.80, 0.80, 0.82))
            .composited(over: wall)
    }

    /// A dark stage: a warm lamp from above, its beam, and a pool of light on the floor.
    private static func stage(_ w: CGFloat, _ h: CGFloat) -> CIImage {
        let u = min(w, h)
        let floorTop = h * 0.20
        var picture = CIImage(color: tone(0.03, 0.03, 0.05))
        // A faint colour on the back wall, so that the dark is not dead.
        picture = glow(w * 0.5, h * 0.62, radius: max(w, h) * 0.7, core: 0, tone(0.25, 0.16, 0.30, 0.35))
            .composited(over: picture)
        // The beam of the lamp, widest at the floor.
        picture = glow(w * 0.5, h * 1.02, radius: h * 0.95, core: 0, tone(1.0, 0.86, 0.62, 0.42),
                       squashX: 0.672 * u / h)
            .composited(over: picture)
        // The lamp itself, at the top.
        picture = glow(w * 0.5, h, radius: u * 0.30, core: 0, tone(1.0, 0.92, 0.75, 0.85))
            .composited(over: picture)
        // The floor, and the pool of light on it.
        let boards = band(rise(tone(0.05, 0.04, 0.05), 0, tone(0.10, 0.08, 0.09), floorTop),
                          from: -2, to: floorTop, width: w)
        picture = boards.composited(over: picture)
        return glow(w * 0.5, floorTop * 0.55, radius: u * 0.52, core: u * 0.05, tone(1.0, 0.84, 0.58, 0.80),
                    squashY: 0.24)
            .composited(over: picture)
    }

    /// A garden far out of focus: soft patches of light and dark green, and discs of light between
    /// the leaves.
    private static func garden(_ w: CGFloat, _ h: CGFloat) -> CIImage {
        let u = min(w, h)
        var picture = rise(tone(0.07, 0.24, 0.12), 0, tone(0.47, 0.68, 0.30), h)

        let patches: [(x: CGFloat, y: CGFloat, size: CGFloat, color: CIColor)] = [
            (x: 0.18, y: 0.80, size: 0.42, color: tone(0.72, 0.86, 0.42, 0.60)),
            (x: 0.84, y: 0.70, size: 0.38, color: tone(0.20, 0.50, 0.20, 0.65)),
            (x: 0.55, y: 0.52, size: 0.46, color: tone(0.34, 0.62, 0.26, 0.55)),
            (x: 0.10, y: 0.30, size: 0.40, color: tone(0.06, 0.26, 0.14, 0.70)),
            (x: 0.90, y: 0.22, size: 0.44, color: tone(0.12, 0.36, 0.16, 0.65)),
            (x: 0.48, y: 0.96, size: 0.36, color: tone(0.86, 0.93, 0.56, 0.55))
        ]
        for patch in patches {
            picture = glow(w * patch.x, h * patch.y, radius: u * patch.size, core: 0, patch.color)
                .composited(over: picture)
        }

        let discs: [(x: CGFloat, y: CGFloat, size: CGFloat, light: CGFloat)] = [
            (x: 0.20, y: 0.86, size: 0.075, light: 0.34),
            (x: 0.36, y: 0.70, size: 0.050, light: 0.26),
            (x: 0.70, y: 0.88, size: 0.090, light: 0.30),
            (x: 0.86, y: 0.64, size: 0.060, light: 0.28),
            (x: 0.56, y: 0.78, size: 0.040, light: 0.24),
            (x: 0.10, y: 0.60, size: 0.055, light: 0.22),
            (x: 0.78, y: 0.44, size: 0.045, light: 0.18),
            (x: 0.30, y: 0.48, size: 0.035, light: 0.16)
        ]
        var lights: [CIImage] = []
        for disc in discs {
            let radius = u * disc.size
            lights.append(glow(w * disc.x, h * disc.y, radius: radius, core: radius * 0.82,
                               tone(1.0, 0.98, 0.80, disc.light)))
        }
        let soft = blurred(stack(lights), radius: u * 0.004)
        return soft.composited(over: picture)
    }

    // MARK: - Building blocks

    /// A colour from sRGB numbers.
    private static func tone(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CIColor {
        return CIColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    /// A run of colour from the bottom up: `bottom` at the height `y0` and under it, `top` at `y1` and
    /// over it. Without an edge: it fills every place.
    private static func rise(_ bottom: CIColor, _ y0: CGFloat, _ top: CIColor, _ y1: CGFloat) -> CIImage {
        guard let filter = CIFilter(name: "CILinearGradient") else { return CIImage(color: bottom) }
        filter.setValue(CIVector(x: 0, y: y0), forKey: "inputPoint0")
        filter.setValue(CIVector(x: 0, y: y1), forKey: "inputPoint1")
        filter.setValue(bottom, forKey: "inputColor0")
        filter.setValue(top, forKey: "inputColor1")
        return filter.outputImage ?? CIImage(color: bottom)
    }

    /// A round light: `color` within `core` of its middle, fading evenly to nothing at `radius`.
    /// `squashX` and `squashY` make an oval of it, about its middle.
    private static func glow(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, core: CGFloat, _ color: CIColor,
                             squashX: CGFloat = 1, squashY: CGFloat = 1) -> CIImage {
        guard let filter = CIFilter(name: "CIRadialGradient") else { return CIImage.empty() }
        let nothing = CIColor(red: color.red, green: color.green, blue: color.blue, alpha: 0)
        filter.setValue(CIVector(x: x, y: y), forKey: "inputCenter")
        filter.setValue(NSNumber(value: Double(max(core, 0))), forKey: "inputRadius0")
        filter.setValue(NSNumber(value: Double(max(radius, core + 0.01))), forKey: "inputRadius1")
        filter.setValue(color, forKey: "inputColor0")
        filter.setValue(nothing, forKey: "inputColor1")
        guard let made = filter.outputImage else { return CIImage.empty() }
        if squashX == 1 && squashY == 1 {
            return made
        }
        let squash = CGAffineTransform(translationX: -x, y: -y)
            .concatenating(CGAffineTransform(scaleX: squashX, y: squashY))
            .concatenating(CGAffineTransform(translationX: x, y: y))
        return made.transformed(by: squash)
    }

    /// A light that gathers towards its middle: three round lights of one colour, one inside the other.
    /// Its rim fades in slowly, where one round light alone would show as a disc.
    private static func softGlow(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, _ color: CIColor,
                                 squashX: CGFloat = 1, squashY: CGFloat = 1) -> CIImage {
        let rings: [(scale: CGFloat, share: CGFloat)] = [
            (scale: 1.0, share: 0.34),
            (scale: 0.62, share: 0.42),
            (scale: 0.30, share: 0.55)
        ]
        var layers: [CIImage] = []
        for ring in rings {
            let part = CIColor(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha * ring.share)
            layers.append(glow(x, y, radius: radius * ring.scale, core: 0, part, squashX: squashX, squashY: squashY))
        }
        return stack(layers)
    }

    /// The layers one over the other, the first one at the bottom.
    private static func stack(_ layers: [CIImage]) -> CIImage {
        guard var result = layers.first else { return CIImage.empty() }
        for layer in layers.dropFirst() {
            result = layer.composited(over: result)
        }
        return result
    }

    /// The part of a layer between two heights, `width` wide from the left edge.
    private static func band(_ layer: CIImage, from y0: CGFloat, to y1: CGFloat, width: CGFloat) -> CIImage {
        return layer.cropped(to: CGRect(x: -2, y: y0, width: width + 4, height: max(y1 - y0, 0)))
    }

    private static func blurred(_ layer: CIImage, radius: CGFloat) -> CIImage {
        if radius <= 0 { return layer }
        return layer.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: Double(radius)])
    }
}
