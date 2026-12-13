import SwiftUI

// The "Sticker" panel: one big emoji placed on the video. Since 1.6 a sticker can move: the row
// "How it moves" (`OverlayMotionRow`, in TextPanel.swift) is the same as for a text. A new sticker
// stands still.

private enum StickerPanelCatalog {
    static let all: [String] = [
        "❤️", "💕", "😍", "🥰", "😊", "😂", "😘", "🤗",
        "🙏", "👍", "👏", "🎉", "🎂", "🎁", "🎈", "🌹",
        "🌸", "🌺", "🌻", "💐", "🪔", "⭐", "✨", "🌙",
        "☀️", "🌈", "🎵", "💃", "👶", "👨‍👩‍👧", "🏠", "☕",
        "🍰", "🕉️", "🔔", "🦋", "🐦", "😢", "😴", "👋"
    ]
}

struct StickerPanel: View {
    @ObservedObject private var vm: EditorViewModel
    @State private var askDelete = false

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    private var stickers: [TextOverlay] {
        vm.project.overlays.filter { $0.kind == .sticker }
    }

    private var selected: TextOverlay? {
        guard let id = vm.selectedOverlayID else { return nil }
        return vm.project.overlays.first(where: { $0.id == id && $0.kind == .sticker })
    }

    private let columns: [GridItem] = [GridItem(.adaptive(minimum: 64, maximum: 96), spacing: 10)]

    var body: some View {
        PanelScaffold(
            title: T("Sticker", "स्टिकर"),
            hint: T("Tap a picture to put it on the video.", "भिडियोमा राख्न एउटा चित्र थिच्नुहोस्।"),
            onDone: {
                vm.closeTool()
            }
        ) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    if let sticker = selected {
                        editor(for: sticker)
                    }
                    if !stickers.isEmpty {
                        placedRow
                    }
                    ProjectPanelLabel(selected == nil
                        ? T("Choose one", "एउटा छान्नुहोस्")
                        : T("Add one more", "अर्को थप्नुहोस्"))
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(Array(StickerPanelCatalog.all.enumerated()), id: \.offset) { pair in
                            stickerButton(index: pair.offset, emoji: pair.element)
                        }
                    }
                }
                .padding(.bottom, 16)
            }
        }
        .onChange(of: vm.selectedOverlayID) { _ in
            askDelete = false
        }
    }

    // MARK: The chosen sticker

    @ViewBuilder
    private func editor(for sticker: TextOverlay) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Text(sticker.text)
                    .font(.system(size: 40))
                ProjectPanelLabel(T("Drag it on the video to move it.", "सार्न भिडियोमा औँलाले तान्नुहोस्।"))
            }

            HStack(spacing: 12) {
                BigButton(T("Smaller", "सानो"), icon: "minus", kind: .secondary, id: "sticker.size.minus") {
                    changeSize(by: 1.0 / 1.2, for: sticker.id)
                }
                BigButton(T("Bigger", "ठूलो"), icon: "plus", kind: .secondary, id: "sticker.size.plus") {
                    changeSize(by: 1.2, for: sticker.id)
                }
            }

            OverlayMotionRow(vm: vm, overlayID: sticker.id, idPrefix: "sticker")

            OverlayWhenRow(vm: vm, overlayID: sticker.id, idPrefix: "sticker")

            if askDelete {
                VStack(alignment: .leading, spacing: 10) {
                    Text(T("Take this sticker off the video?", "यो स्टिकर भिडियोबाट हटाउने हो?"))
                        .font(Theme.bodyFont)
                        .foregroundColor(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        BigButton(T("Yes, delete", "हो, हटाउनुहोस्"), icon: "trash", kind: .danger,
                                  id: "sticker.delete.yes") {
                            deleteSticker(sticker.id)
                        }
                        BigButton(T("No, keep it", "होइन, राख्नुहोस्"), kind: .secondary, id: "sticker.delete.no") {
                            askDelete = false
                        }
                    }
                }
            } else {
                QuietDangerButton(T("Delete", "हटाउनुहोस्"), icon: "trash", id: "sticker.delete") {
                    askDelete = true
                }
            }
        }
    }

    // MARK: Stickers already on the video

    private var placedRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProjectPanelLabel(T("Stickers on this video. Tap one to change it.",
                                "यो भिडियोका स्टिकरहरू। फेर्न एउटा थिच्नुहोस्।"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(stickers.enumerated()), id: \.element.id) { pair in
                        placedButton(index: pair.offset, item: pair.element)
                    }
                }
                .padding(.vertical, 3)
                .padding(.horizontal, 2)
            }
        }
    }

    private func placedButton(index: Int, item: TextOverlay) -> some View {
        let isChosen = item.id == vm.selectedOverlayID
        return Button(action: {
            Haptics.tap()
            choose(item)
        }) {
            Text(item.text)
                .font(.system(size: 34))
                .frame(width: 68, height: 64)
                .background(Theme.cardHi)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(isChosen ? Theme.accent : Color.clear, lineWidth: 3)
                )
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier("sticker.item.\(index)")
    }

    // MARK: The grid

    private func stickerButton(index: Int, emoji: String) -> some View {
        Button(action: {
            Haptics.tap()
            addSticker(emoji)
        }) {
            Text(emoji)
                .font(.system(size: 38))
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, minHeight: 66)
                .background(Theme.cardHi)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier("sticker.\(index)")
    }

    // MARK: Actions

    // Nothing is chosen when the panel opens: she sees the stickers that are on the video and the grid.
    // The part with size, when and Delete shows only after she taps one of them or adds a new one.

    private func addSticker(_ emoji: String) {
        // A second touch of the same finger: the same sticker, still untouched in the middle, is not
        // added twice.
        if let current = selected, current.text == emoji,
           abs(current.x - 0.5) < 0.001, abs(current.y - 0.5) < 0.001, abs(current.size - 0.2) < 0.001 {
            return
        }
        let overlay = TextOverlay(kind: .sticker, text: emoji, style: .plain,
                                  size: 0.2, x: 0.5, y: 0.5, start: 0, duration: nil)
        vm.addOverlay(overlay)
        vm.selectedOverlayID = overlay.id
    }

    private func choose(_ item: TextOverlay) {
        vm.selectedOverlayID = item.id
        if !item.isVisible(at: vm.currentTime, total: vm.duration) {
            // Just after it appears (a sticker that comes in with a move: once it stands at its place).
            vm.seek(to: OverlayMotionPreview.showMoment(for: item, total: vm.duration))
        }
    }

    private func changeSize(by factor: Double, for id: UUID) {
        vm.updateOverlay(id, coalesce: "sticker.size") { overlay in
            overlay.size = min(max(overlay.size * factor, 0.08), 0.5)
        }
    }

    private func deleteSticker(_ id: UUID) {
        askDelete = false
        vm.deleteOverlay(id)
    }
}
