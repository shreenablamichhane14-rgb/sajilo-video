import SwiftUI

/// The editor: a top bar, the preview, the play row and under it either the film strip with the
/// tools or the open tool's panel.
struct EditorScreen: View {
    @StateObject private var vm: EditorViewModel
    @EnvironmentObject private var router: AppRouter
    @Environment(\.scenePhase) private var scenePhase

    @State private var showAdd: Bool = false
    @State private var showExport: Bool = false
    @State private var askDelete: Bool = false
    /// "Finished" was pressed on the saved page: when that page is gone, go to Home.
    @State private var goHomeAfterExport: Bool = false
    /// True for a moment after a panel opened or closed: the second touch of a shaky finger
    /// must not press whatever has just appeared under it.
    @State private var settling: Bool = false

    init(project: Project) {
        _vm = StateObject(wrappedValue: EditorViewModel(project: project))
    }

    /// The editor ignores touches for 0.4 s. Not in the UI test, which taps on purpose.
    private func settle() {
        guard !SampleSeeder.isUITest else { return }
        settling = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            settling = false
        }
    }

    // Heights of the fixed rows, used to work out how tall a panel may be.
    private static let topBarHeight: CGFloat = 68
    private static let transportHeight: CGFloat = 124
    /// The film strip: a card of 76 points with 8 points of air above and below.
    private static let stripHeight: CGFloat = 92
    /// The film strip stays above an open clip tool only on a screen at least this tall.
    private static let stripWithPanelMinHeight: CGFloat = 760
    /// The tools that change one clip: with one of them open she must see which clip it is.
    private static let clipTools: [EditorTool] = [
        .trim, .split, .speed, .filter, .visual, .volume, .adjust, .rotate, .greenScreen, .arrange
    ]
    /// The tools where she judges the picture itself. Their panels scroll, so they can give room to a tall video.
    private static let pictureTools: [EditorTool] = [.adjust, .rotate, .greenScreen, .filter, .visual]

    var body: some View {
        ZStack {
            GeometryReader { geo in
                screen(size: geo.size)
            }
            .allowsHitTesting(!settling)
            if askDelete {
                deleteQuestion
            }
            // A new video first gets the one question that lets the phone do the work.
            if !vm.project.startOfferDone && !vm.project.clips.isEmpty {
                StartOfferView(vm: vm)
            }
            // On the way to Home after "Finished": the tools must not show again while the saved page slides away.
            if goHomeAfterExport {
                Theme.bg.ignoresSafeArea()
            }
        }
        .sheet(isPresented: $showAdd) {
            AddMediaSheet(projectID: vm.project.id, onDone: { clips in
                showAdd = false
                // The camera can leave the sound set up for recording: the preview would play quietly.
                vm.configureAudioSession()
                vm.appendClips(clips)
            })
        }
        .fullScreenCover(isPresented: $showExport, onDismiss: {
            // "Finished" means she is done with this video: Home, with the video first under "My videos".
            if goHomeAfterExport {
                vm.shutdown()
                router.closeEditor()
            }
        }) {
            ExportFlowView(vm: vm, onClose: {
                showExport = false
            }, onFinished: {
                goHomeAfterExport = true
                showExport = false
            })
        }
        .alert(T("Sorry", "माफ गर्नुहोस्"), isPresented: errorShown) {
            Button(T("OK", "हुन्छ")) {
                vm.errorMessage = nil
            }
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                vm.pause()
                vm.saveNow()
            }
        }
        .onChange(of: vm.project.clips.isEmpty) { empty in
            if empty {
                askDelete = false
                vm.closeTool()
            }
        }
        .onChange(of: vm.activeTool) { _ in
            settle()
        }
        .onChange(of: vm.project.startOfferDone) { done in
            if done { settle() }
        }
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { vm.errorMessage != nil },
                set: { shown in
                    if !shown { vm.errorMessage = nil }
                })
    }

    // MARK: Layout

    private func screen(size: CGSize) -> some View {
        // The keyboard is open when the screen is this short: the play row makes room for the panel.
        let compact = size.height < 470
        return VStack(spacing: 0) {
            topBar
            if vm.project.clips.isEmpty {
                emptyState
            } else {
                EditorPreviewArea(vm: vm)
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: compact ? 80 : 150, maxHeight: .infinity)
                if !compact {
                    EditorTransport(vm: vm)
                }
                lowerPart(total: size.height, compact: compact)
            }
        }
        .frame(width: max(size.width, 0), height: max(size.height, 0), alignment: .top)
    }

    @ViewBuilder
    private func lowerPart(total: CGFloat, compact: Bool) -> some View {
        if let tool = vm.activeTool {
            let strip = showsStrip(above: tool, total: total, compact: compact)
            VStack(spacing: 0) {
                // The orange border shows which clip the panel is changing, and a tap on another
                // card moves the open panel to that clip.
                if strip {
                    FilmstripView(vm: vm, onAdd: {
                        vm.pause()
                        showAdd = true
                    })
                }
                ToolPanelHost(vm: vm, tool: tool)
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: panelLimit(total: total, compact: compact, strip: strip, tool: tool), alignment: .top)
                    .clipped()
                    .background(Theme.card.ignoresSafeArea(.container, edges: .bottom))
            }
            .layoutPriority(1)
        } else {
            VStack(spacing: 0) {
                FilmstripView(vm: vm, onAdd: {
                    vm.pause()
                    showAdd = true
                })
                EditorToolbar(vm: vm, onDelete: {
                    guard vm.currentClipID != nil else { return }
                    vm.pause()
                    askDelete = true
                })
            }
        }
    }

    /// The film strip stays above the open panel for the clip tools, when there is more than one
    /// clip to tell apart and the screen is tall enough for strip, panel and preview together.
    private func showsStrip(above tool: EditorTool, total: CGFloat, compact: Bool) -> Bool {
        guard !compact, total >= EditorScreen.stripWithPanelMinHeight else { return false }
        guard vm.project.clips.count > 1 else { return false }
        return EditorScreen.clipTools.contains(tool)
    }

    /// About half the screen, and never so much that the preview drops under its smallest height.
    private func panelLimit(total: CGFloat, compact: Bool, strip: Bool, tool: EditorTool) -> CGFloat {
        var fixed: CGFloat = compact
            ? EditorScreen.topBarHeight
            : EditorScreen.topBarHeight + EditorScreen.transportHeight
        if strip { fixed += EditorScreen.stripHeight }
        let tall = vm.renderSize.height > vm.renderSize.width * 1.2
        let roomy = tall && EditorScreen.pictureTools.contains(tool)
        let smallestPreview: CGFloat = compact ? 80 : (roomy ? 210 : 150)
        let room: CGFloat = total - fixed - smallestPreview
        let half: CGFloat = total * 0.5
        let wanted: CGFloat = min(half, room, 400)
        return max(180, wanted)
    }

    // MARK: Top bar

    private var canSave: Bool {
        !vm.project.clips.isEmpty && vm.duration > 0
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            EditorBarButton(title: T("Home", "घर"), icon: "house.fill", enabled: true, id: "editor.back", action: {
                vm.shutdown()
                router.closeEditor()
            })
            EditorBarButton(title: T("Undo", "फिर्ता"), icon: "arrow.uturn.backward", enabled: vm.canUndo,
                            id: "editor.undo", action: {
                vm.undo()
            })
            EditorBarButton(title: T("Redo", "फेरि"), icon: "arrow.uturn.forward", enabled: vm.canRedo,
                            id: "editor.redo", action: {
                vm.redo()
            })
            saveButton
        }
        .padding(.horizontal, 10)
        .frame(height: EditorScreen.topBarHeight)
    }

    private var saveButton: some View {
        Button(action: {
            Haptics.tap()
            // A voice recording that is still running is ended and kept first, so the saved video has it.
            vm.beforeLeaving?()
            vm.pause()
            showExport = true
        }) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 22, weight: .bold))
                Text(T("Save video", "सेभ गर्नुहोस्"))
                    .font(Theme.buttonFont)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.55)
            }
            .foregroundColor(Theme.onAccent)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .background(Theme.good)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!canSave)
        .opacity(canSave ? 1 : 0.5)
        .accessibilityIdentifier("editor.save")
    }

    // MARK: Empty project

    private var emptyState: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 8)
            Image(systemName: "video.fill")
                .font(.system(size: 56, weight: .bold))
                .foregroundColor(Theme.textDim)
            Text(T("There is nothing in this video yet.", "यो भिडियोमा अहिले केही छैन।"))
                .font(Theme.headFont)
                .foregroundColor(Theme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(T("Press the button below to put in a video or photos.",
                   "भिडियो वा फोटो राख्न तलको बटन थिच्नुहोस्।"))
                .font(Theme.bodyFont)
                .foregroundColor(Theme.textDim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            BigButton(T("Add a video", "भिडियो थप्नुहोस्"), icon: "plus", id: "editor.addFirst") {
                showAdd = true
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Asking before a clip is deleted

    private var deleteQuestion: some View {
        ZStack {
            Color.black.opacity(0.74)
                .ignoresSafeArea()
                .onTapGesture { }
            VStack(spacing: 16) {
                Image(systemName: "trash")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundColor(Theme.danger)
                Text(T("Delete this piece of the video?", "भिडियोको यो टुक्रा मेट्ने हो?"))
                    .font(Theme.headFont)
                    .foregroundColor(Theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(T("The Undo button at the top brings it back.", "माथिको \"फिर्ता\" थिचे यो फर्केर आउँछ।"))
                    .font(Theme.bodyFont)
                    .foregroundColor(Theme.textDim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                BigButton(T("Yes, delete", "हो, मेट्नुहोस्"), icon: "trash", kind: .danger, id: "tool.delete.yes") {
                    if let id = vm.currentClipID {
                        vm.deleteClip(id)
                    }
                    askDelete = false
                }
                BigButton(T("No, keep it", "होइन, राख्नुहोस्"), icon: "xmark", kind: .secondary, id: "tool.delete.no") {
                    askDelete = false
                }
            }
            .padding(24)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(24)
        }
    }
}

/// A button of the top bar: an icon with its word under it.
private struct EditorBarButton: View {
    let title: String
    let icon: String
    let enabled: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: {
            Haptics.tap()
            action()
        }) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .bold))
                    .frame(height: 26)
                Text(title)
                    .font(Theme.toolFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(Theme.text)
            .padding(.horizontal, 4)
            .frame(width: 64, height: 60)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityIdentifier(id)
    }
}

/// Play or stop, the time, and the time slider with a small step button at each end.
private struct EditorTransport: View {
    @ObservedObject var vm: EditorViewModel

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                playButton
                Spacer(minLength: 8)
                EditorTimeLabel(clock: vm.clock, duration: vm.duration)
            }
            EditorScrubber(vm: vm, clock: vm.clock, duration: vm.duration)
        }
        .padding(.horizontal, 12)
        .frame(height: 124)
    }

    private var playButton: some View {
        Button(action: {
            Haptics.tap()
            vm.togglePlay()
        }) {
            HStack(spacing: 8) {
                Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 24, weight: .bold))
                    .frame(width: 26)
                Text(vm.isPlaying ? T("Stop", "रोक्नुहोस्") : T("Play", "चलाउनुहोस्"))
                    .font(Theme.buttonFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(Theme.onAccent)
            .padding(.horizontal, 14)
            .frame(width: 166, height: 60)
            .background(Theme.accent)
            .clipShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier("editor.play")
    }
}

/// "0:04 / 0:32". Its own view: it redraws many times a second while the video plays.
private struct EditorTimeLabel: View {
    @ObservedObject var clock: PlaybackClock
    let duration: Double

    var body: some View {
        Text(TimeText.clock(clock.time) + " / " + TimeText.clock(duration))
            .font(Theme.headFont.monospacedDigit())
            .foregroundColor(Theme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityIdentifier("editor.time")
    }
}

/// The time slider. The two round buttons move half a second, for people who find dragging hard.
private struct EditorScrubber: View {
    let vm: EditorViewModel
    @ObservedObject var clock: PlaybackClock
    let duration: Double

    private var position: Binding<Double> {
        Binding(get: { clock.time },
                set: { vm.scrub(to: $0) })
    }

    var body: some View {
        HStack(spacing: 10) {
            RoundIconButton(icon: "chevron.left", label: T("Back a little", "अलि अघि"), size: 60,
                            id: "editor.scrubber.minus") {
                vm.pause()
                vm.seek(to: clock.time - 0.5)
            }
            Slider(value: position, in: 0...max(duration, 0.1), onEditingChanged: { editing in
                if editing {
                    vm.beginScrub()
                } else {
                    vm.endScrub()
                }
            })
            .tint(Theme.accent)
            .frame(minHeight: 44)
            .accessibilityIdentifier("editor.scrubber")
            RoundIconButton(icon: "chevron.right", label: T("Forward a little", "अलि पछि"), size: 60,
                            id: "editor.scrubber.plus") {
                vm.pause()
                vm.seek(to: clock.time + 0.5)
            }
        }
    }
}
