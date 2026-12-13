import CoreImage
import CoreGraphics
import Foundation

/// The look of a clip as Core Image work. Shared by the compositor and the thumbnailer.
enum LookRenderer {

    /// One shared CIContext for the whole engine.
    static let context: CIContext = CIContext(options: [CIContextOption.cacheIntermediates: false])

    /// The look first, then the four adjustments. Returns an image with the same extent as the input.
    /// `strength` 0...1 says how much of the look shows: 1 is the look itself, under 1 it is mixed with
    /// the untouched picture, and at 0 (or with the look `none`) no look work is done at all. The four
    /// adjustments come after the mix and are not part of it.
    static func apply(filter: FilterKind, brightness: Double, contrast: Double, saturation: Double, warmth: Double,
                      strength: Double = 1, to image: CIImage) -> CIImage {
        let extent = image.extent
        let hasFrame = !(extent.isInfinite || extent.isEmpty || extent.isNull)
        var result = image
        var changed = false

        let amount = share(of: strength)
        if filter != FilterKind.none && amount > 0 {
            let looked = look(filter, on: image)
            if amount < 1 {
                // Part of the look: a plain mix of the untouched picture and the picture with the look.
                let target = hasFrame ? looked.cropped(to: extent) : looked
                result = image.applyingFilter("CIDissolveTransition", parameters: [
                    "inputTargetImage": target,
                    "inputTime": amount
                ])
            } else {
                result = looked
            }
            changed = true
        }

        let b = unit(brightness)
        let c = unit(contrast)
        let s = unit(saturation)
        let w = unit(warmth)

        if b != 0 || c != 0 || s != 0 {
            result = result.applyingFilter("CIColorControls", parameters: [
                kCIInputBrightnessKey: b * 0.3,
                kCIInputContrastKey: 1.0 + c * 0.5,
                kCIInputSaturationKey: 1.0 + s
            ])
            changed = true
        }
        if w != 0 {
            result = temperature(result, amount: w)
            changed = true
        }

        if !changed { return image }
        if !hasFrame { return result }
        return result.cropped(to: extent)
    }

    /// Convenience: the clip's own values.
    static func apply(clip: Clip, to image: CIImage) -> CIImage {
        if clip.filter == FilterKind.none && !clip.hasAdjustments { return image }
        return apply(filter: clip.filter, brightness: clip.brightness, contrast: clip.contrast,
                     saturation: clip.saturation, warmth: clip.warmth, strength: clip.filterStrength, to: image)
    }

    // MARK: - The looks

    /// The picture in one look at full strength, every pixel with its own alpha.
    ///
    /// A look changes colours only. It is worked out on the colours of the picture as if the picture
    /// were opaque, and then every pixel gets its own alpha back (source-in with the untouched
    /// picture). So a see-through picture (a green-screen clip after its cut-out) stays exactly as
    /// see-through as it was, whatever a filter or a colour table would do with alpha, and an opaque
    /// picture (every other clip) comes out exactly as the plain filter gives it: dividing by an alpha
    /// of 1 and multiplying by it again changes nothing.
    private static func look(_ filter: FilterKind, on image: CIImage) -> CIImage {
        if filter == FilterKind.none { return image }
        let extent = image.extent
        if extent.isInfinite || extent.isEmpty || extent.isNull {
            return colours(filter, on: image)
        }
        let solid = image.unpremultiplyingAlpha().settingAlphaOne(in: extent)
        let looked = colours(filter, on: solid)
        return looked.applyingFilter("CISourceInCompositing", parameters: [
            kCIInputBackgroundImageKey: image
        ])
    }

    /// The colours of one look at full strength. The eleven looks of the first versions are stock
    /// Core Image filters, the twelve grades of 1.6 are worked out in `LookGrades`.
    private static func colours(_ filter: FilterKind, on image: CIImage) -> CIImage {
        switch filter {
        case .none:
            return image
        case .vivid:
            let vibrant = image.applyingFilter("CIVibrance", parameters: ["inputAmount": 0.7])
            return vibrant.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.12,
                kCIInputBrightnessKey: 0.0,
                kCIInputContrastKey: 1.08
            ])
        case .bright:
            return image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 0.4])
        case .warm:
            return temperature(image, amount: 0.6)
        case .cool:
            return temperature(image, amount: -0.6)
        case .vintage:
            return image.applyingFilter("CIPhotoEffectInstant", parameters: [:])
        case .sepia:
            return image.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.8])
        case .mono:
            return image.applyingFilter("CIPhotoEffectMono", parameters: [:])
        case .noir:
            return image.applyingFilter("CIPhotoEffectNoir", parameters: [:])
        case .fade:
            return image.applyingFilter("CIPhotoEffectFade", parameters: [:])
        case .chrome:
            return image.applyingFilter("CIPhotoEffectChrome", parameters: [:])
        case .cinema, .golden, .sunset, .rose, .pastel, .forest, .moonlight, .film, .drama, .dream, .festive, .retro:
            return LookGrades.apply(filter, to: image)
        }
    }

    // MARK: - Helpers

    private static func unit(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, -1), 1)
    }

    /// How much of a look shows, 0...1. A value that is not a number counts as the whole look.
    private static func share(of strength: Double) -> Double {
        guard strength.isFinite else { return 1 }
        return min(max(strength, 0), 1)
    }

    /// amount 1 = clearly warmer, -1 = clearly cooler. The shift is made in mired so both directions feel alike.
    private static func temperature(_ image: CIImage, amount: Double) -> CIImage {
        let baseMired = 1_000_000.0 / 6500.0
        let targetMired = baseMired + amount * 50.0 * warmDirection
        let kelvin = min(max(1_000_000.0 / targetMired, 2500.0), 15000.0)
        return image.applyingFilter("CITemperatureAndTint", parameters: [
            "inputNeutral": CIVector(x: 6500, y: 0),
            "inputTargetNeutral": CIVector(x: CGFloat(kelvin), y: 0)
        ])
    }

    /// Which way CITemperatureAndTint moves a picture is easy to get backwards, so it is measured once:
    /// 1 when a lower target temperature makes grey warmer (more red than blue), -1 when it is the other way.
    private static let warmDirection: Double = {
        let unitRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        let grey = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: unitRect)
        let shifted = grey.applyingFilter("CITemperatureAndTint", parameters: [
            "inputNeutral": CIVector(x: 6500, y: 0),
            "inputTargetNeutral": CIVector(x: 4500, y: 0)
        ])
        var pixel = [UInt8](repeating: 0, count: 4)
        LookRenderer.context.render(shifted, toBitmap: &pixel, rowBytes: 4, bounds: unitRect,
                                    format: CIFormat.RGBA8, colorSpace: nil)
        if pixel[0] < pixel[2] { return -1.0 }
        return 1.0
    }()
}
