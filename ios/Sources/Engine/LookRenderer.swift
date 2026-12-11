import CoreImage
import CoreGraphics
import Foundation

/// The look of a clip as Core Image work. Shared by the compositor and the thumbnailer.
enum LookRenderer {

    /// One shared CIContext for the whole engine.
    static let context: CIContext = CIContext(options: [CIContextOption.cacheIntermediates: false])

    /// Filter first, then the four adjustments. Returns an image with the same extent as the input.
    static func apply(filter: FilterKind, brightness: Double, contrast: Double, saturation: Double, warmth: Double,
                      to image: CIImage) -> CIImage {
        let extent = image.extent
        var result = image
        var changed = false

        switch filter {
        case .none:
            break
        case .vivid:
            result = result.applyingFilter("CIVibrance", parameters: ["inputAmount": 0.7])
            result = result.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.12,
                kCIInputBrightnessKey: 0.0,
                kCIInputContrastKey: 1.08
            ])
            changed = true
        case .bright:
            result = result.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 0.4])
            changed = true
        case .warm:
            result = temperature(result, amount: 0.6)
            changed = true
        case .cool:
            result = temperature(result, amount: -0.6)
            changed = true
        case .vintage:
            result = result.applyingFilter("CIPhotoEffectInstant", parameters: [:])
            changed = true
        case .sepia:
            result = result.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.8])
            changed = true
        case .mono:
            result = result.applyingFilter("CIPhotoEffectMono", parameters: [:])
            changed = true
        case .noir:
            result = result.applyingFilter("CIPhotoEffectNoir", parameters: [:])
            changed = true
        case .fade:
            result = result.applyingFilter("CIPhotoEffectFade", parameters: [:])
            changed = true
        case .chrome:
            result = result.applyingFilter("CIPhotoEffectChrome", parameters: [:])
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
        if extent.isInfinite || extent.isEmpty || extent.isNull { return result }
        return result.cropped(to: extent)
    }

    /// Convenience: the clip's own values.
    static func apply(clip: Clip, to image: CIImage) -> CIImage {
        if clip.filter == .none && !clip.hasAdjustments { return image }
        return apply(filter: clip.filter, brightness: clip.brightness, contrast: clip.contrast,
                     saturation: clip.saturation, warmth: clip.warmth, to: image)
    }

    // MARK: - Helpers

    private static func unit(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, -1), 1)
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
