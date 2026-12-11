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

        guard let session = AVAssetExportSession(asset: built.composition,
                                                 presetName: AVAssetExportPresetHighestQuality) else {
            throw EngineError.exportFailed("The video could not be prepared for saving.")
        }
        session.videoComposition = built.videoComposition
        session.audioMix = built.audioMix
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.audioTimePitchAlgorithm = .spectral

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
            try await SajiloExportRunner.run(session, failureText: "The video could not be saved.")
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
