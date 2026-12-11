import AVFoundation
import CoreImage
import ImageIO
import UIKit

// Sajilo Video: small still pictures of clips and of the finished project.

enum Thumbnailer {
    private static let cache: NSCache<NSString, UIImage> = {
        let store = NSCache<NSString, UIImage>()
        store.countLimit = 400
        return store
    }()

    // MARK: - Public

    /// Upright still picture of a clip. Video: at `sourceTime` seconds of the file (nil = its trimStart).
    /// Photo: the photo. Longest side at most `maxPixel`. Memory cached. nil when unreadable.
    static func image(for clip: Clip, mediaFolder: URL, sourceTime: Double? = nil, maxPixel: CGFloat = 320) async -> UIImage? {
        let url = mediaFolder.appendingPathComponent(clip.fileName)
        let pixel = max(16, maxPixel.rounded())

        switch clip.kind {
        case .photo:
            let key = cacheKey(url: url, time: -1, pixel: pixel)
            if let hit = cache.object(forKey: key) { return hit }
            guard let picture = photoThumbnail(url: url, maxPixel: pixel) else { return nil }
            cache.setObject(picture, forKey: key)
            return picture

        case .video:
            let seconds = clampedTime(sourceTime ?? clip.trimStart, duration: clip.sourceDuration)
            let key = cacheKey(url: url, time: seconds, pixel: pixel)
            if let hit = cache.object(forKey: key) { return hit }
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            let generator = makeGenerator(url: url, maxPixel: pixel, tolerance: 0.1)
            guard let still = await grabFrame(from: generator, at: seconds) else { return nil }
            let picture = UIImage(cgImage: still)
            cache.setObject(picture, forKey: key)
            return picture
        }
    }

    /// `count` stills spread evenly over the WHOLE video file (for the trim strip). A photo: the same picture `count` times.
    static func strip(for clip: Clip, mediaFolder: URL, count: Int, maxPixel: CGFloat = 160) async -> [UIImage] {
        guard count > 0 else { return [] }
        let url = mediaFolder.appendingPathComponent(clip.fileName)
        let pixel = max(16, maxPixel.rounded())

        switch clip.kind {
        case .photo:
            guard let picture = await Thumbnailer.image(for: clip, mediaFolder: mediaFolder,
                                                        sourceTime: nil, maxPixel: pixel) else { return [] }
            return Array(repeating: picture, count: count)

        case .video:
            guard FileManager.default.fileExists(atPath: url.path) else { return [] }
            var duration = clip.sourceDuration
            if duration <= 0 {
                duration = await MediaProbe.duration(of: url)
            }
            let step = duration > 0 ? duration / Double(count) : 0
            let generator = makeGenerator(url: url, maxPixel: pixel, tolerance: min(0.5, max(step / 2, 0.05)))

            var frames: [UIImage?] = []
            for index in 0..<count {
                if Task.isCancelled { break }
                let seconds = clampedTime((Double(index) + 0.5) * step, duration: duration)
                let key = cacheKey(url: url, time: seconds, pixel: pixel)
                if let hit = cache.object(forKey: key) {
                    frames.append(hit)
                    continue
                }
                if let still = await grabFrame(from: generator, at: seconds) {
                    let picture = UIImage(cgImage: still)
                    cache.setObject(picture, forKey: key)
                    frames.append(picture)
                } else {
                    frames.append(nil)
                }
            }

            // A frame that could not be read is replaced by its neighbour, so the strip has no holes.
            var last: UIImage? = frames.compactMap { $0 }.first
            guard last != nil else { return [] }
            var result: [UIImage] = []
            for entry in frames {
                if let entry = entry { last = entry }
                if let current = last { result.append(current) }
            }
            return result
        }
    }

    /// The picture with a filter applied, for the filter chooser tiles. Returns the input when it fails.
    static func apply(filter: FilterKind, to image: UIImage) -> UIImage {
        if filter == .none { return image }
        guard let upright = uprightCGImage(of: image) else { return image }
        let input = CIImage(cgImage: upright)
        let output = LookRenderer.apply(filter: filter, brightness: 0, contrast: 0, saturation: 0, warmth: 0, to: input)
        guard let rendered = LookRenderer.context.createCGImage(output, from: input.extent) else { return image }
        return UIImage(cgImage: rendered, scale: image.scale, orientation: .up)
    }

    /// One finished frame of the whole project (all effects) at a time of the result. For project covers.
    static func projectFrame(project: Project, mediaFolder: URL, at time: Double, shortSide: CGFloat = 360) async -> UIImage? {
        guard let built = try? await CompositionBuilder.build(project: project, mediaFolder: mediaFolder,
                                                              options: RenderOptions(shortSide: shortSide, fps: 30)) else {
            return nil
        }
        let generator = AVAssetImageGenerator(asset: built.composition)
        generator.videoComposition = built.videoComposition
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        // Stay a little inside the video: the very last instant has no frame.
        let latest = max(built.duration - 0.05, 0)
        let seconds = min(max(time, 0), latest)
        let stamp = CMTime(value: Int64((seconds * 600).rounded()), timescale: 600)
        guard let result = try? await generator.image(at: stamp) else { return nil }
        return UIImage(cgImage: result.image)
    }

    // MARK: - Helpers

    private static func cacheKey(url: URL, time: Double, pixel: CGFloat) -> NSString {
        let hundredths = Int((time * 100).rounded())
        return "\(url.path)|\(hundredths)|\(Int(pixel))" as NSString
    }

    /// A time the generator can really deliver: not negative and not at the very end of the file.
    private static func clampedTime(_ seconds: Double, duration: Double) -> Double {
        let low = max(0, seconds.isFinite ? seconds : 0)
        guard duration > 0.1 else { return low }
        return min(low, duration - 0.05)
    }

    private static func makeGenerator(url: URL, maxPixel: CGFloat, tolerance: Double) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        let slack = CMTime(seconds: tolerance, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = slack
        generator.requestedTimeToleranceAfter = slack
        return generator
    }

    /// One frame. When the exact time fails, any nearby frame is accepted.
    private static func grabFrame(from generator: AVAssetImageGenerator, at seconds: Double) async -> CGImage? {
        let stamp = CMTime(seconds: seconds, preferredTimescale: 600)
        if let result = try? await generator.image(at: stamp) {
            return result.image
        }
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity
        if let result = try? await generator.image(at: stamp) {
            return result.image
        }
        return nil
    }

    private static func photoThumbnail(url: URL, maxPixel: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixel),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: thumbnail)
    }

    /// The pixels of a UIImage the way it is shown (its orientation flag already applied).
    private static func uprightCGImage(of image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let direct = image.cgImage {
            return direct
        }
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let redrawn = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        return redrawn.cgImage
    }
}
