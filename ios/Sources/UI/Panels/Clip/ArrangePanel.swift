import SwiftUI

// "Order": move the clip under the playhead earlier or later, copy it, or delete it.

struct ArrangePanel: View {
    @ObservedObject var vm: EditorViewModel
    /// True while the panel asks "really delete?".
    @State private var asking = false

    init(vm: EditorViewModel) {
        self.vm = vm
    }

    var body: some View {
        PanelScaffold(title: T("Order", "अघि पछि"),
                      hint: T("Move this clip earlier or later.", "यो टुक्रा अघि वा पछि सार्नुहोस्।"),
                      onDone: { vm.closeTool() }) {
            if let clip = vm.currentClip, let index = vm.currentClipIndex {
                if asking {
                    question(for: clip)
                } else {
                    controls(for: clip, index: index)
                }
            } else {
                ClipPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"))
            }
        }
        .onChange(of: vm.currentClipID) { _ in
            asking = false
        }
    }

    private func controls(for clip: Clip, index: Int) -> some View {
        let count = vm.project.clips.count
        let isFirst = index <= 0
        let isLast = index >= count - 1
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                Text(T("Clip \(index + 1) of \(count)", "\(count) मध्ये टुक्रा \(index + 1)"))
                    .font(Theme.headFont.monospacedDigit())
                    .foregroundColor(Theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("arrange.position")
                HStack(spacing: 10) {
                    BigButton(T("Move earlier", "अघि सार्नुहोस्"), icon: "arrow.left", kind: .secondary, id: "arrange.earlier") {
                        vm.moveClip(clip.id, by: -1)
                    }
                    .disabled(isFirst)
                    .opacity(isFirst ? 0.5 : 1)
                    BigButton(T("Move later", "पछि सार्नुहोस्"), icon: "arrow.right", kind: .secondary, id: "arrange.later") {
                        vm.moveClip(clip.id, by: 1)
                    }
                    .disabled(isLast)
                    .opacity(isLast ? 0.5 : 1)
                }
                HStack(spacing: 10) {
                    BigButton(T("Make a copy", "अर्को उस्तै बनाउनुहोस्"), icon: "square.on.square", kind: .secondary, id: "arrange.copy") {
                        vm.duplicateClip(clip.id)
                    }
                    QuietDangerButton(T("Delete this clip", "यो टुक्रा मेट्नुहोस्"), icon: "trash", id: "arrange.delete") {
                        vm.pause()
                        asking = true
                    }
                }
            }
            .padding(.bottom, 4)
        }
    }

    private func question(for clip: Clip) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ClipPanelNote(T("Do you want to take this clip out of the video?", "यो टुक्रा मेट्ने हो?"),
                          color: Theme.text)
            HStack(spacing: 10) {
                BigButton(T("No, keep it", "होइन, राख्नुहोस्"), icon: "xmark", kind: .secondary, id: "arrange.delete.no") {
                    asking = false
                }
                BigButton(T("Yes, delete", "हो, मेट्नुहोस्"), icon: "trash", kind: .danger, id: "arrange.delete.yes") {
                    asking = false
                    vm.deleteClip(clip.id)
                }
            }
            ClipPanelNote(T("You can get it back with Undo at the top.", "माथिको \"फिर्ता\" थिचे यो फर्केर आउँछ।"))
        }
    }
}
