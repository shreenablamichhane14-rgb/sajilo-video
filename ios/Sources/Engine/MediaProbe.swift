import AVFoundation
import CoreGraphics
import Foundation
import ImageIO

// Sajilo Video: reading the facts of a media file (length, upright size, sound).

enum MediaProbe {
    /// Describes a video file that is already in the media folder: duration, upright size
    /// (naturalSize with preferredTransform applied), hasAudio. Throws when it has no video track.
    static func videoClip(fileName: String, mediaFolder: URL) async throws -> Clip {
        let url = mediaFolder.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw EngineError.missingMedia(fileName)
        }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = videoTracks.first else {
            throw EngineError.missingMedia(fileName)
        }
        let (naturalSize, transform) = try await track.load(.naturalSize, .preferredTransform)
        let assetDuration = try await asset.load(.duration)
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []

        // The picture cannot be longer than its own track, even when the sound runs on.
        var seconds = assetDuration.seconds
        if !seconds.isFinite || seconds < 0 { seconds = 0 }
        if let range = try? await track.load(.timeRange) {
            let trackEnd = range.end.seconds
            if trackEnd.isFinite && trackEnd > 0 && (seconds <= 0 || trackEnd < seconds) {
                seconds = trackEnd
            }
        }

        let upright = naturalSize.applying(transform)
        var width = abs(upright.width).rounded()
        var height = abs(upright.height).rounded()
        if width < 1 || height < 1 {
            width = abs(naturalSize.width).rounded()
            height = abs(naturalSize.height).rounded()
        }
        guard width >= 1, height >= 1 else {
            throw EngineError.missingMedia(fileName)
        }

        return Clip(kind: .video, fileName: fileName, sourceDuration: seconds,
                    displayWidth: Double(width), displayHeight: Double(height),
                    hasAudio: !audioTracks.isEmpty)
    }

    /// Describes a photo file (JPEG, HEIC, PNG) that is already in the media folder (upright size, EXIF applied).
    static func photoClip(fileName: String, mediaFolder: URL) throws -> Clip {
        let url = mediaFolder.appendingPathComponent(fileName)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw EngineError.missingMedia(fileName)
        }

        var width = 0.0
        var height = 0.0
        var orientation = 1
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            if let number = properties[kCGImagePropertyPixelWidth] as? NSNumber { width = number.doubleValue }
            if let number = properties[kCGImagePropertyPixelHeight] as? NSNumber { height = number.doubleValue }
            if let number = properties[kCGImagePropertyOrientation] as? NSNumber { orientation = number.intValue }
        }
        if width < 1 || height < 1 {
            // The header did not say: decode the picture and ask it.
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw EngineError.missingMedia(fileName)
            }
            width = Double(image.width)
            height = Double(image.height)
        }
        guard width >= 1, height >= 1 else {
            throw EngineError.missingMedia(fileName)
        }
        // EXIF orientations 5 to 8 are the quarter turns: the upright picture has width and height swapped.
        if orientation >= 5 && orientation <= 8 {
            let swap = width
            width = height
            height = swap
        }

        return Clip(kind: .photo, fileName: fileName, sourceDuration: 0,
                    displayWidth: width.rounded(), displayHeight: height.rounded(), hasAudio: false)
    }

    /// Seconds of any audio or video file. 0 when it cannot be read.
    static func duration(of url: URL) async -> Double {
        guard FileManager.default.fileExists(atPath: url.path) else { return 0 }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let time = try? await asset.load(.duration) else { return 0 }
        let seconds = time.seconds
        return seconds.isFinite && seconds > 0 ? seconds : 0
    }

    /// Writes the sound of a video (or audio) file into an .m4a at `outputURL`. Throws when there is no sound.
    static func extractAudio(from sourceURL: URL, to outputURL: URL) async throws {
        let asset = AVURLAsset(url: sourceURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        guard let track = audioTracks.first else {
            throw EngineError.exportFailed("This video has no sound.")
        }
        let range = try await track.load(.timeRange)
        let length = range.duration.seconds
        guard length.isFinite, length > 0 else {
            throw EngineError.exportFailed("This video has no sound.")
        }

        // A composition with the sound only, so the picture never gets in the way of the audio export.
        let composition = AVMutableComposition()
        guard let target = composition.addMutableTrack(withMediaType: .audio,
                                                       preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw EngineError.exportFailed("The sound could not be read.")
        }
        do {
            try target.insertTimeRange(range, of: track, at: .zero)
        } catch {
            throw EngineError.exportFailed(error.localizedDescription)
        }

        try SajiloExportRunner.prepareOutput(at: outputURL)

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw EngineError.exportFailed("The sound could not be prepared for saving.")
        }
        session.outputURL = outputURL
        session.outputFileType = .m4a

        do {
            try await SajiloExportRunner.run(session, failureText: "The sound could not be saved.")
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }
}
