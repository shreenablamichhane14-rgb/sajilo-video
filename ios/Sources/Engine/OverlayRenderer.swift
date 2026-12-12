import UIKit
import CoreImage

/// One overlay, drawn once at build time and already placed on the canvas.
struct RenderOverlay {
    /// Transparent picture in canvas coordinates (Core Image: origin at the bottom left).
    let image: CIImage
    /// Seconds of the finished video.
    let start: Double
    let end: Double
    let fadesIn: Bool
    let fadesOut: Bool
    /// True for the opening and closing words of a style: while they show, the compositor dims the
    /// picture behind them (see `veil`). False for her own texts and for every sticker.
    let dims: Bool

    /// 0 = hidden, 1 = fully shown.
    func opacity(at time: Double) -> Double {
        if time < start - 0.0001 || time >= end + 0.0001 { return 0 }
        var alpha = 1.0
        if fadesIn { alpha = min(alpha, (time - start) / OverlayRenderer.fadeSeconds) }
        if fadesOut { alpha = min(alpha, (end - time) / OverlayRenderer.fadeSeconds) }
        return min(max(alpha, 0), 1)
    }

    /// The soft dark veil behind a style's words: 0 = no veil, 1 = the whole veil. It comes and goes
    /// over 0.8 s, slower than the words themselves, so the picture does not seem to flicker.
    func veil(at time: Double) -> Double {
        if !dims { return 0 }
        if time < start - 0.0001 || time >= end + 0.0001 { return 0 }
        let seconds: Double = 0.8
        var alpha = 1.0
        if fadesIn { alpha = min(alpha, (time - start) / seconds) }
        if fadesOut { alpha = min(alpha, (end - time) / seconds) }
        return min(max(alpha, 0), 1)
    }
}

/// How one text style is drawn.
fileprivate struct OverlayLook {
    var font: UIFont
    var textColor: UIColor = UIColor.white
    var strokeColor: UIColor? = nil
    /// Outline thickness in percent of the font size.
    var strokePercent: CGFloat = 0
    var shadow: NSShadow? = nil
    var boxColor: UIColor? = nil
    var cornerRadius: CGFloat = 0
    /// Room around the letters inside the drawn block.
    var padX: CGFloat
    var padY: CGFloat
}

/// A text or sticker as it was drawn: the transparent picture with its corner at zero, not yet moved to
/// its place on the canvas, and the size of the block in pixels.
fileprivate struct OverlayBlock {
    let image: CIImage
    let width: CGFloat
    let height: CGFloat
}

/// Drawn texts and stickers, kept between builds: every change to the video builds it again, and a text
/// that did not change is not drawn again. The key holds everything the drawing reads (see
/// `OverlayRenderer.block`), and not the place of the text, which is not part of the drawn picture.
fileprivate enum OverlayShelf {
    private static let lock = NSLock()
    private static var blocks: [String: OverlayBlock] = [:]
    private static let limit = 40

    static func block(for key: String) -> OverlayBlock? {
        lock.lock()
        defer { lock.unlock() }
        return blocks[key]
    }

    static func keep(_ block: OverlayBlock, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        if blocks.count >= limit { blocks.removeAll() }
        blocks[key] = block
    }

    static func clear() {
        lock.lock()
        blocks.removeAll()
        lock.unlock()
    }
}

/// Turns a TextOverlay into a transparent CIImage at render resolution.
enum OverlayRenderer {

    static let fadeSeconds = 0.2
    /// The veil behind a style's words is for a title card. Words that show for longer than this (she
    /// chose "Whole video" for them in the Text panel) get none: a caption must never darken a whole video.
    static let veilLongestSeconds: Double = 6.0

    /// Lets go of the drawn texts and stickers that are kept between builds.
    static func forgetDrawn() {
        OverlayShelf.clear()
    }

    /// All overlays of a project. A text or sticker is drawn once and then kept, so a later build only
    /// draws what changed. `total` is the length of the finished video in seconds.
    @MainActor
    static func renderAll(_ overlays: [TextOverlay], canvas: CGSize, total: Double) -> [RenderOverlay] {
        var result: [RenderOverlay] = []
        for overlay in overlays {
            let start = max(overlay.start, 0)
            let end = overlay.end(total: total)
            if start >= total || end - start < 0.001 { continue }
            guard let picture = OverlayRenderer.image(for: overlay, canvas: canvas) else { continue }
            // Only the words a style put there dim the picture, and only while they are a title card
            // (see `veilLongestSeconds`). Decided from fields that exist, so a saved video needs nothing new.
            let isStyleWords: Bool = overlay.fromTemplate && overlay.kind == OverlayKind.text
            let shownSeconds: Double = end - start
            let dims: Bool = isStyleWords && shownSeconds <= OverlayRenderer.veilLongestSeconds
            result.append(RenderOverlay(image: picture,
                                        start: overlay.start,
                                        end: end,
                                        fadesIn: overlay.start > 0.05,
                                        fadesOut: end < total - 0.05,
                                        dims: dims))
        }
        return result
    }

    /// The overlay as a transparent picture, already moved to its place on a canvas of `canvas` pixels.
    /// nil when there is nothing to draw.
    @MainActor
    static func image(for overlay: TextOverlay, canvas: CGSize) -> CIImage? {
        let canvasW = floor(canvas.width)
        let canvasH = floor(canvas.height)
        guard let block = OverlayRenderer.block(for: overlay, canvasW: canvasW, canvasH: canvasH) else { return nil }
        let blockW = block.width
        let blockH = block.height

        // Block centre at (x, y) of the canvas, y measured from the TOP, nudged to stay inside.
        let xFraction = CGFloat(RenderMath.clamp(overlay.x, 0, 1, fallback: 0.5))
        let yFraction = CGFloat(RenderMath.clamp(overlay.y, 0, 1, fallback: 0.5))
        var left = (xFraction * canvasW - blockW / 2).rounded()
        var top = (yFraction * canvasH - blockH / 2).rounded()
        left = min(max(left, 0), canvasW - blockW)
        top = min(max(top, 0), canvasH - blockH)
        // Core Image counts y from the bottom.
        let originY = canvasH - top - blockH

        return block.image.transformed(by: CGAffineTransform(translationX: left, y: originY))
    }

    /// The drawn block of an overlay on a canvas of `canvasW` x `canvasH` whole pixels, from what is kept
    /// or drawn now. nil when there is nothing to draw. Where the block sits (x, y) and when it shows
    /// are not part of it.
    @MainActor
    private static func block(for overlay: TextOverlay, canvasW: CGFloat, canvasH: CGFloat) -> OverlayBlock? {
        let text = overlay.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, canvasW >= 8, canvasH >= 8 else { return nil }

        // Everything the drawing below reads: the kind and the style (font, colours, outline, box,
        // room around the letters), the size (font size), the canvas (font size, where lines wrap, the
        // largest block), whether the phone draws its letters bold, and the letters themselves, last,
        // because they may hold any character.
        let boldLetters: Bool = UIAccessibility.isBoldTextEnabled
        let key = "\(overlay.kind.rawValue)|\(overlay.style.rawValue)|\(overlay.size)|\(canvasW)x\(canvasH)"
            + "|\(boldLetters)|\(text)"
        if let kept = OverlayShelf.block(for: key) { return kept }

        let shortSide = min(canvasW, canvasH)
        let fraction = CGFloat(RenderMath.clamp(overlay.size, 0.01, 1.0, fallback: 0.07))
        let fontSize = max(fraction * shortSide, 6)
        let look = OverlayRenderer.look(for: overlay, fontSize: fontSize)

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping

        var fillAttributes: [NSAttributedString.Key: Any] = [
            .font: look.font,
            .foregroundColor: look.textColor,
            .paragraphStyle: paragraph
        ]
        if let shadow = look.shadow {
            fillAttributes[.shadow] = shadow
        }
        let fillText = NSAttributedString(string: text, attributes: fillAttributes)

        // Text wraps at 88 percent of the canvas width.
        let wrapWidth = max(canvasW * 0.88 - 2 * look.padX, fontSize)
        let drawOptions: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let measured = fillText.boundingRect(with: CGSize(width: wrapWidth, height: CGFloat.greatestFiniteMagnitude),
                                             options: drawOptions, context: nil)
        let textW = max(ceil(measured.width) + 2, 2)
        let textH = max(ceil(measured.height) + 1, 2)

        let blockW = min(ceil(textW + 2 * look.padX), canvasW)
        let blockH = min(ceil(textH + 2 * look.padY), canvasH)
        let textRect = CGRect(x: (blockW - textW) / 2, y: (blockH - textH) / 2, width: textW, height: textH)
        let blockRect = CGRect(x: 0, y: 0, width: blockW, height: blockH)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: blockRect.size, format: format)
        let picture = renderer.image { rendererContext in
            if let box = look.boxColor {
                box.setFill()
                if look.cornerRadius > 0 {
                    UIBezierPath(roundedRect: blockRect, cornerRadius: look.cornerRadius).fill()
                } else {
                    UIBezierPath(rect: blockRect).fill()
                }
            }
            if let strokeColor = look.strokeColor, look.strokePercent > 0 {
                // First pass: only the thick outline. The letters are drawn over it afterwards,
                // so the outline never eats into them.
                rendererContext.cgContext.setLineJoin(.round)
                let strokeAttributes: [NSAttributedString.Key: Any] = [
                    .font: look.font,
                    .foregroundColor: strokeColor,
                    .strokeColor: strokeColor,
                    .strokeWidth: look.strokePercent,
                    .paragraphStyle: paragraph
                ]
                let strokeText = NSAttributedString(string: text, attributes: strokeAttributes)
                strokeText.draw(with: textRect, options: drawOptions, context: nil)
            }
            fillText.draw(with: textRect, options: drawOptions, context: nil)
        }
        guard let cgImage = picture.cgImage else { return nil }

        let drawn = OverlayBlock(image: CIImage(cgImage: cgImage), width: blockW, height: blockH)
        OverlayShelf.keep(drawn, for: key)
        return drawn
    }

    // MARK: - Styles

    private static func look(for overlay: TextOverlay, fontSize: CGFloat) -> OverlayLook {
        if overlay.kind == .sticker {
            // One emoji, drawn plain.
            let pad = ceil(fontSize * 0.08)
            return OverlayLook(font: UIFont.systemFont(ofSize: fontSize), padX: pad, padY: pad)
        }
        switch overlay.style {
        case .plain:
            let pad = ceil(fontSize * 0.3)
            var look = OverlayLook(font: UIFont.systemFont(ofSize: fontSize, weight: .semibold), padX: pad, padY: pad)
            look.shadow = softShadow(fontSize: fontSize)
            return look
        case .outline:
            let pad = ceil(fontSize * 0.22)
            var look = OverlayLook(font: UIFont.systemFont(ofSize: fontSize, weight: .bold), padX: pad, padY: pad)
            look.strokeColor = UIColor.black
            look.strokePercent = 14
            return look
        case .boxed:
            var look = OverlayLook(font: UIFont.systemFont(ofSize: fontSize, weight: .semibold),
                                   padX: ceil(fontSize * 0.45), padY: ceil(fontSize * 0.25))
            look.boxColor = UIColor(white: 0, alpha: 0.62)
            look.cornerRadius = fontSize * 0.3
            return look
        case .yellow:
            let pad = ceil(fontSize * 0.22)
            var look = OverlayLook(font: UIFont.systemFont(ofSize: fontSize, weight: .heavy), padX: pad, padY: pad)
            look.textColor = UIColor(red: 1.0, green: 0.86, blue: 0.1, alpha: 1.0)
            look.strokeColor = UIColor.black
            look.strokePercent = 14
            return look
        case .banner:
            var look = OverlayLook(font: UIFont.systemFont(ofSize: fontSize, weight: .bold),
                                   padX: ceil(fontSize * 0.7), padY: ceil(fontSize * 0.28))
            look.boxColor = UIColor(red: 0.80, green: 0.10, blue: 0.13, alpha: 1.0)
            look.cornerRadius = 0
            return look
        case .elegant:
            let pad = ceil(fontSize * 0.3)
            var look = OverlayLook(font: serifFont(size: fontSize), padX: pad, padY: pad)
            look.shadow = softShadow(fontSize: fontSize)
            return look
        }
    }

    /// The system serif design. Scripts it does not hold (Devanagari) fall back to the system's own font.
    private static func serifFont(size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .medium)
        if let descriptor = base.fontDescriptor.withDesign(.serif) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
    }

    private static func softShadow(fontSize: CGFloat) -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.65)
        shadow.shadowOffset = CGSize(width: 0, height: fontSize * 0.04)
        shadow.shadowBlurRadius = fontSize * 0.12
        return shadow
    }
}
