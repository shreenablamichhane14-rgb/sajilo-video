import Foundation
import Photos

/// Puts a finished video file into the Photos app.
enum PhotoSaver {
    /// True when adding to Photos has been refused: the person said no, or a rule on the phone
    /// (Screen Time, a managed phone) forbids it. Asking again then shows no question at all:
    /// only the Settings app can change it. False when it is allowed or was never asked.
    static func isRefused() -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        return status == .denied || status == .restricted
    }

    /// Asks for permission to add to Photos when it was never asked, then adds the video.
    /// False when the person said no, when the file is missing or when Photos refused it.
    static func save(videoAt url: URL) async -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
            return true
        } catch {
            return false
        }
    }
}
