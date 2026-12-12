import SwiftUI
import UIKit
import AVFoundation

/// The UIKit view behind the preview: its backing layer is an AVPlayerLayer.
final class PlayerSurfaceView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
}

/// Shows the player's picture, whole and upright, on black.
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    init(player: AVPlayer) {
        self.player = player
    }

    func makeUIView(context: Context) -> PlayerSurfaceView {
        let view = PlayerSurfaceView()
        view.backgroundColor = UIColor.black
        view.isUserInteractionEnabled = false
        view.playerLayer?.videoGravity = .resizeAspect
        view.playerLayer?.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerSurfaceView, context: Context) {
        if uiView.playerLayer?.player !== player {
            uiView.playerLayer?.player = player
        }
    }
}

/// The preview of the editor: the video on black. A tap plays or stops it. While the text or the
/// sticker panel is open and one of them is chosen, moving a finger over the preview moves it.
struct EditorPreviewArea: View {
    @ObservedObject var vm: EditorViewModel

    /// Where the chosen text was when the finger landed (fractions of the picture).
    @State private var dragOrigin: CGPoint? = nil
    /// Where it is now, while the finger moves.
    @State private var dragPoint: CGPoint? = nil
    @State private var lastSent: Date = Date.distantPast
    /// The turning wheel. It means "wait", so it only shows when she really waits.
    @State private var showSpinner: Bool = false

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    /// The text or sticker that may be moved right now.
    private var movableID: UUID? {
        guard let tool = vm.activeTool else { return nil }
        guard tool == EditorTool.text || tool == EditorTool.sticker else { return nil }
        return vm.selectedOverlayID
    }

    /// The rectangle of the video picture inside the preview.
    private func pictureRect(in size: CGSize) -> CGRect {
        let bounds = CGRect(origin: .zero, size: size)
        let aspect = vm.renderSize
        guard size.width > 1, size.height > 1, aspect.width > 0, aspect.height > 0 else { return bounds }
        return AVMakeRect(aspectRatio: aspect, insideRect: bounds)
    }

    var body: some View {
        GeometryReader { geo in
            let picture = pictureRect(in: geo.size)
            ZStack {
                Color.black
                PlayerSurface(player: vm.player)
                    .allowsHitTesting(false)
                if let point = dragPoint {
                    moveMarker
                        .position(x: picture.minX + point.x * picture.width,
                                  y: picture.minY + point.y * picture.height)
                }
                touchLayer(picture: picture)
                if showSpinner {
                    spinner
                }
                if showsQuietLine {
                    quietLine
                }
            }
        }
        .clipped()
        .task(id: vm.isBuilding) {
            await watchBuilding()
        }
    }

    /// Runs again whenever `vm.isBuilding` changes. The wheel comes only after 0.4 s in which nothing
    /// new came onto the preview: a quick change simply changes the picture, and while a slider or a
    /// dragged text is followed picture by picture there is nothing to wait for.
    @MainActor private func watchBuilding() async {
        guard vm.isBuilding else {
            if showSpinner { showSpinner = false }
            return
        }
        var seen: Int = vm.previewsShown
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if Task.isCancelled { return }
            let now: Int = vm.previewsShown
            let waiting: Bool = now == seen
            seen = now
            if showSpinner != waiting { showSpinner = waiting }
        }
    }

    /// The phone's own volume is nearly off while she expects to hear something. Not while she
    /// records her voice: the player is muted on purpose then.
    private var showsQuietLine: Bool {
        guard vm.phoneIsQuiet, !vm.player.isMuted, !SampleSeeder.isUITest else { return false }
        return vm.isPlaying || vm.activeTool == EditorTool.music || vm.activeTool == EditorTool.effects
    }

    private var quietLine: some View {
        Text(T("The phone's sound is turned down. Press the volume button on its left side.",
               "फोनको आवाज सानो छ। फोनको देब्रे छेउको आवाज बढाउने बटन थिच्नुहोस्।"))
            .font(Theme.smallFont)
            .foregroundColor(Color.white)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Color.black.opacity(0.78))
            .frame(maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
    }

    /// A ring that follows the finger at once. The picture itself catches up a moment later.
    private var moveMarker: some View {
        Circle()
            .strokeBorder(Theme.accent, lineWidth: 4)
            .background(Circle().fill(Color.white.opacity(0.25)))
            .frame(width: 48, height: 48)
            .allowsHitTesting(false)
    }

    private var spinner: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .tint(Color.white)
            .padding(10)
            .background(Color.black.opacity(0.55))
            .clipShape(Circle())
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .allowsHitTesting(false)
    }

    private func touchLayer(picture: CGRect) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture {
                vm.togglePlay()
            }
            .gesture(moveGesture(picture: picture))
            .accessibilityElement()
            .accessibilityLabel(T("Video. Tap to play or stop.", "भिडियो। चलाउन वा रोक्न थिच्नुहोस्।"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default) {
                vm.togglePlay()
            }
            .accessibilityIdentifier("editor.preview")
    }

    private func moveGesture(picture: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                dragChanged(translation: value.translation, picture: picture)
            }
            .onEnded { _ in
                dragEnded()
            }
    }

    private func dragChanged(translation: CGSize, picture: CGRect) {
        guard let id = movableID, picture.width > 1, picture.height > 1 else { return }
        var origin = dragOrigin
        if origin == nil {
            guard let overlay = vm.project.overlays.first(where: { $0.id == id }) else { return }
            let start = CGPoint(x: CGFloat(overlay.x), y: CGFloat(overlay.y))
            origin = start
            dragOrigin = start
        }
        guard let start = origin else { return }
        let rawX: CGFloat = start.x + translation.width / picture.width
        let rawY: CGFloat = start.y + translation.height / picture.height
        let point = CGPoint(x: min(max(rawX, 0.03), 0.97), y: min(max(rawY, 0.03), 0.97))
        dragPoint = point
        // The ring follows every movement. The project gets the new place a few times a second,
        // so the picture can catch up while the finger is still down.
        let now = Date()
        if now.timeIntervalSince(lastSent) > 0.2 {
            lastSent = now
            send(point, to: id)
        }
    }

    private func dragEnded() {
        if let id = movableID, let point = dragPoint {
            send(point, to: id)
        }
        dragOrigin = nil
        dragPoint = nil
    }

    private func send(_ point: CGPoint, to id: UUID) {
        let newX = Double(point.x)
        let newY = Double(point.y)
        vm.updateOverlay(id, coalesce: "overlay.move") { overlay in
            overlay.x = newX
            overlay.y = newY
        }
    }
}
