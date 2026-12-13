import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import Vision

/// Green screen without a cloth: the phone finds the people in a picture (Vision) and everything else
/// becomes see-through. Whenever that cannot be done the picture comes back unchanged, never empty.
enum PersonCutout {

    // MARK: - Public API

    /// Everything but the people becomes see-through (premultiplied alpha, the extent of the input).
    /// `edge` 0...1: how far the outline is pulled in and softened. The picture UNCHANGED when the
    /// phone cannot do it.
    static func cutOut(_ image: CIImage, edge: Double) -> CIImage {
        let extent = image.extent
        guard !extent.isInfinite, !extent.isNull, extent.width >= 1, extent.height >= 1 else { return image }
        guard let mask = personMask(of: image) else { return image }
        return cutOut(image, mask: mask, edge: edge)
    }

    /// The second half, without Vision: `mask` is a one-channel picture of any size (bright = a person,
    /// the first row is the top) that is stretched over the whole of `image`.
    static func cutOut(_ image: CIImage, mask buffer: CVPixelBuffer, edge: Double) -> CIImage {
        let extent = image.extent
        guard !extent.isInfinite, !extent.isNull, extent.width >= 1, extent.height >= 1 else { return image }

        // The numbers of the mask are used as they are: no colour space, no curve.
        var mask = CIImage(cvPixelBuffer: buffer, options: [CIImageOption.colorSpace: NSNull()])
        let maskExtent = mask.extent
        guard !maskExtent.isInfinite, !maskExtent.isNull, maskExtent.width >= 1, maskExtent.height >= 1 else {
            return image
        }
        if maskExtent.minX != 0 || maskExtent.minY != 0 {
            mask = mask.transformed(by: CGAffineTransform(translationX: -maskExtent.minX, y: -maskExtent.minY))
        }
        // Its edge pixels are repeated outwards: a person who reaches the border of the picture is not
        // faded out along that border.
        mask = mask.clampedToExtent()

        // The outline, at the mask's own small size: pulled in by whole pixels, then softened.
        let amount = edge.isFinite ? min(max(edge, 0.0), 1.0) : 0.0
        if amount > 0.0 {
            let shortSide = Double(min(maskExtent.width, maskExtent.height))
            let reach = amount * 0.006 * shortSide
            let shrink = reach.rounded()
            if shrink >= 1.0 {
                mask = mask.applyingFilter("CIMorphologyMinimum", parameters: [kCIInputRadiusKey: shrink])
            }
            let softness = max(0.5, reach * 0.5 + 0.25)
            mask = mask.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: softness])
        }

        // Stretched over the whole picture, across and up separately.
        let stretch = CGAffineTransform(scaleX: extent.width / maskExtent.width, y: extent.height / maskExtent.height)
            .concatenating(CGAffineTransform(translationX: extent.minX, y: extent.minY))
        let fullMask = mask.transformed(by: stretch).cropped(to: extent)

        let clear = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: extent)
        return image
            .applyingFilter("CIBlendWithRedMask", parameters: [
                kCIInputBackgroundImageKey: clear,
                kCIInputMaskImageKey: fullMask
            ])
            .cropped(to: extent)
    }

    // MARK: - Vision

    /// Longer side, in pixels, of the reduced copy Vision looks at.
    private static let lookSide: CGFloat = 640

    private static let lock = NSLock()

    /// One request for every picture, used by one thread at a time (`lock`).
    private static let request: VNGeneratePersonSegmentationRequest = {
        let made = VNGeneratePersonSegmentationRequest()
        made.qualityLevel = .balanced
        made.outputPixelFormat = kCVPixelFormatType_OneComponent8
        return made
    }()

    /// Where the people are: a one-channel picture, bright where a person is. nil when the phone could
    /// not look.
    private static func personMask(of image: CIImage) -> CVPixelBuffer? {
        let extent = image.extent
        let longSide = max(extent.width, extent.height)
        guard longSide.isFinite, longSide >= 1 else { return nil }

        // A reduced copy with its origin at zero and whole pixels. The picture's edge pixels are
        // repeated first, so the copy has no see-through line along its border.
        let factor = min(1, lookSide / longSide)
        let smallWidth = max(1, (extent.width * factor).rounded())
        let smallHeight = max(1, (extent.height * factor).rounded())
        let reduce = CGAffineTransform(translationX: -extent.minX, y: -extent.minY)
            .concatenating(CGAffineTransform(scaleX: smallWidth / extent.width, y: smallHeight / extent.height))
        let small = image
            .clampedToExtent()
            .transformed(by: reduce)
            .cropped(to: CGRect(x: 0, y: 0, width: smallWidth, height: smallHeight))

        let handler = VNImageRequestHandler(ciImage: small,
                                            orientation: CGImagePropertyOrientation.up,
                                            options: [VNImageOption.ciContext: LookRenderer.context])
        lock.lock()
        defer { lock.unlock() }
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let found = request.results?.first else { return nil }
        return found.pixelBuffer
    }
}
