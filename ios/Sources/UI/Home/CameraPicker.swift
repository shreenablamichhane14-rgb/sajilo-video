import SwiftUI
import UIKit
import AVFoundation

/// The phone's own camera screen, set to record a video. Present it with `.fullScreenCover` and
/// `.ignoresSafeArea()`. `onFinish` gets the recorded file, or nil when the person pressed Cancel.
struct CameraPicker: UIViewControllerRepresentable {
    private let onFinish: (URL?) -> Void

    init(onFinish: @escaping (URL?) -> Void) {
        self.onFinish = onFinish
    }

    /// False on a device (or simulator) that cannot record video.
    static var isAvailable: Bool {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return false }
        let types = UIImagePickerController.availableMediaTypes(for: .camera) ?? []
        return types.contains("public.movie")
    }

    /// True when the person (or a restriction) has switched the camera off for this app in Settings.
    static var isBlocked: Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        return status == .denied || status == .restricted
    }

    /// Opens this app's page in the Settings app, where the camera can be switched on.
    static func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        if CameraPicker.isAvailable {
            picker.sourceType = .camera
            picker.mediaTypes = ["public.movie"]
            picker.cameraCaptureMode = .video
            picker.videoQuality = .typeHigh
        }
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onFinish: (URL?) -> Void
        private var hasReported = false

        init(onFinish: @escaping (URL?) -> Void) {
            self.onFinish = onFinish
            super.init()
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let url = info[.mediaURL] as? URL
            report(url)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            report(nil)
        }

        private func report(_ url: URL?) {
            guard !hasReported else { return }
            hasReported = true
            onFinish(url)
        }
    }
}
