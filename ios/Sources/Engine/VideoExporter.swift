import AVFoundation
import Foundation

// Sajilo Video: saving the finished video as an .mp4 file.

/// Runs an export session that is already configured and waits for its end.
/// Shared by the video export, the sound extraction and the tests.
enum SajiloExportRunner {
    /// Throws `EngineError.cancelled` when the task is cancelled and `EngineError.exportFailed` on any failure.
    static func run(_ session: AVAssetExportSession, failureText: String) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: EngineError.cancelled)
                    return
                }
                session.exportAsynchronously {
                    switch session.status {
                    case .completed:
                        continuation.resume()
                    case .cancelled:
                        continuation.resume(throwing: EngineError.cancelled)
                    default:
                        let text = session.error?.localizedDescription ?? failureText
                        continuation.resume(throwing: EngineError.exportFailed(text))
                    }
                }
            }
        } onCancel: {
            session.cancelExport()
        }
    }

    /// Removes a file that is in the way and makes sure the folder for `url` exists.
    static func prepareOutput(at url: URL) throws {
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if manager.fileExists(atPath: url.path) {
                try manager.removeItem(at: url)
            }
        } catch {
            throw EngineError.exportFailed(error.localizedDescription)
        }
    }
}

enum VideoExporter {
    /// Renders the project into an .mp4 at `outputURL` (an existing file is replaced).
    /// `progress` gets 0...1. Honours Task cancellation (the export session is cancelled, `EngineError.cancelled` is thrown).
    static func export(project: Project, mediaFolder: URL, quality: ExportQuality, to outputURL: URL,
                       progress: @escaping @MainActor (Double) -> Void) async throws {
        if Task.isCancelled { throw EngineError.cancelled }
        await progress(0)

        let built: BuiltComposition
        do {
            built = try await CompositionBuilder.build(project: project, mediaFolder: mediaFolder,
                                                       options: RenderOptions.export(quality))
        } catch {
            // Whatever a cancelled build throws, the caller hears "cancelled".
            if Task.isCancelled || error is CancellationError {
                throw EngineError.cancelled
            }
            throw error
        }
        if Task.isCancelled { throw EngineError.cancelled }

        try SajiloExportRunner.prepareOutput(at: outputURL)

        // The video itself is written as well as the phone can. The smaller copy is for sending:
        // the 1280 x 720 preset keeps the picture size and writes far fewer bytes for each second.
        let preset: String = quality == .small ? AVAssetExportPreset1280x720 : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: built.composition, presetName: preset) else {
            throw EngineError.exportFailed("The video could not be prepared for saving.")
        }
        session.videoComposition = built.videoComposition
        session.audioMix = built.audioMix
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.audioTimePitchAlgorithm = .spectral

        try await runToEnd(session, to: outputURL, failureText: "The video could not be saved.", progress: progress)
    }

    /// Makes the smaller copy for sending from a finished video file at `source`, into an .mp4 at
    /// `outputURL` (an existing file is replaced). Nothing of the project is read or drawn again.
    /// The picture keeps its shape and gets a shorter side of 720 pixels; a file that is that small
    /// already keeps its size. `progress`, cancelling and errors work as in `export`.
    /// Throws `EngineError.missingMedia` with the file's name when the finished file cannot be read.
    static func shrink(fileAt source: URL, to outputURL: URL,
                       progress: @escaping @MainActor (Double) -> Void) async throws {
        if Task.isCancelled { throw EngineError.cancelled }
        await progress(0)

        let name = source.lastPathComponent
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw EngineError.missingMedia(name)
        }
        // Writing over the file that is being read would destroy it.
        if source.standardizedFileURL.path == outputURL.standardizedFileURL.path {
            throw EngineError.exportFailed("The smaller copy needs a place of its own.")
        }

        let asset = AVURLAsset(url: source, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        var foundTrack: AVAssetTrack?
        var natural = CGSize.zero
        var preferred = CGAffineTransform.identity
        var length = CMTime.zero
        do {
            let tracks = try await asset.loadTracks(withMediaType: .video)
            if let first = tracks.first {
                let (size, transform) = try await first.load(.naturalSize, .preferredTransform)
                natural = size
                preferred = transform
                length = try await asset.load(.duration)
                foundTrack = first
            }
        } catch {
            if Task.isCancelled || error is CancellationError {
                throw EngineError.cancelled
            }
            throw EngineError.missingMedia(name)
        }
        if Task.isCancelled { throw EngineError.cancelled }

        // The picture as it is shown. A finished video of this app holds upright pixels and no turn,
        // so `upright` is simply its size; a file with a turn written into it is made upright here.
        let upright = CGRect(origin: .zero, size: natural).applying(preferred)
        let width = upright.width
        let height = upright.height
        let seconds = length.seconds
        guard let track = foundTrack, width >= 2, height >= 2, seconds.isFinite, seconds > 0 else {
            throw EngineError.missingMedia(name)
        }

        // The preset alone is not trusted with the picture size: without a video composition it may
        // fit an upright 1080 x 1920 picture into 1280 x 720 as 405 x 720. So the size is said here:
        // the shorter side becomes 720, both sides are even, and nothing is ever made larger.
        let shorter = min(width, height)
        let factor: CGFloat = shorter > 720 ? 720 / shorter : 1
        let renderSize = CGSize(width: evenSide(width * factor, limit: width),
                                height: evenSide(height * factor, limit: height))
        let place = preferred
            .concatenating(CGAffineTransform(translationX: -upright.minX, y: -upright.minY))
            .concatenating(CGAffineTransform(scaleX: renderSize.width / width, y: renderSize.height / height))

        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(place, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: length)
        instruction.layerInstructions = [layer]
        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: 30)
        videoComposition.instructions = [instruction]
        videoComposition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        videoComposition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        videoComposition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2

        try SajiloExportRunner.prepareOutput(at: outputURL)

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else {
            throw EngineError.exportFailed("The smaller copy could not be prepared.")
        }
        session.videoComposition = videoComposition
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true

        try await runToEnd(session, to: outputURL, failureText: "The smaller copy could not be made.", progress: progress)
    }

    /// The even number of pixels nearest to `wanted`, never above `limit` (the source's own side).
    private static func evenSide(_ wanted: CGFloat, limit: CGFloat) -> CGFloat {
        var side = (wanted / 2).rounded() * 2
        if side > limit { side -= 2 }
        return max(side, 2)
    }

    /// Runs a session that is already configured to its end and reports its progress on the way.
    /// When it fails or the task is cancelled, the half-made file is removed and the error is thrown on.
    private static func runToEnd(_ session: AVAssetExportSession, to outputURL: URL, failureText: String,
                                 progress: @escaping @MainActor (Double) -> Void) async throws {
        // About five progress reports a second while the session works.
        let ticker = Task {
            while !Task.isCancelled {
                let value = Double(session.progress)
                await progress(min(max(value, 0), 0.99))
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }

        var failure: Error?
        do {
            try await SajiloExportRunner.run(session, failureText: failureText)
        } catch {
            failure = error
        }

        // Stop the ticker and wait for it, so no late value arrives after the final 1.0.
        ticker.cancel()
        await ticker.value

        if failure == nil && Task.isCancelled {
            failure = EngineError.cancelled
        }
        if let failure = failure {
            try? FileManager.default.removeItem(at: outputURL)
            throw failure
        }
        await progress(1.0)
    }
}
