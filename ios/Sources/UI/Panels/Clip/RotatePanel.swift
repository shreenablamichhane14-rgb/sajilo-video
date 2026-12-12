import SwiftUI

// "Turn": quarter turns, mirror, and whether the picture is shown whole or fills the screen.

struct RotatePanel: View {
    @ObservedObject var vm: EditorViewModel

    init(vm: EditorViewModel) {
        self.vm = vm
    }

    var body: some View {
        PanelScaffold(title: T("Turn", "घुमाउने"),
                      hint: T("Turn the picture if it lies on its side.", "तस्बिर ढल्केको छ भने घुमाउनुहोस्।"),
                      onDone: { vm.closeTool() }) {
            if let clip = vm.currentClip {
                controls(for: clip)
            } else {
                ClipPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"))
            }
        }
    }

    private func controls(for clip: Clip) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    BigButton(T("Turn", "घुमाउनुहोस्"), icon: "rotate.right", kind: .primary, id: "rotate.turn") {
                        vm.updateClip(clip.id) { $0.rotation = ($0.rotation + 1) % 4 }
                    }
                    BigButton(T("Mirror", "ऐना जस्तै"), icon: "arrow.left.arrow.right",
                              kind: clip.mirrored ? .primary : .secondary, id: "rotate.mirror") {
                        vm.updateClip(clip.id) { $0.mirrored.toggle() }
                    }
                }
                Text(T("How it sits on the screen", "तस्बिर कसरी देखाउने"))
                    .font(Theme.bodyFont)
                    .foregroundColor(Theme.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 10) {
                    ClipPanelTile(T("Show all of it", "पूरै देखाउनुहोस्"), icon: "aspectratio",
                                  isSelected: !clip.fill, id: "rotate.fit") {
                        vm.updateClip(clip.id) { $0.fill = false }
                    }
                    ClipPanelTile(T("Fill the screen", "पूरै ठाउँ भर्नुहोस्"), icon: "crop",
                                  isSelected: clip.fill, id: "rotate.fill") {
                        vm.updateClip(clip.id) { $0.fill = true }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 4)
        }
    }
}
