import SwiftUI

// "Cut": at the place of the slider, cut the clip in two, or throw away what comes before or after.

private enum SplitPanelResult {
    case nothing, done, tooClose, removedBefore, removedAfter
}

/// Shows where the cut will be. Its own view because it follows the live playhead.
private struct SplitPanelPlace: View {
    @ObservedObject var clock: PlaybackClock

    init(clock: PlaybackClock) {
        self.clock = clock
    }

    var body: some View {
        Text(T("The slider is at ", "भिडियो अहिले यहाँ छ: ") + TimeText.clock(clock.time))
            .font(Theme.bodyFont.monospacedDigit())
            .foregroundColor(Theme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SplitPanel: View {
    @ObservedObject var vm: EditorViewModel
    @State private var result: SplitPanelResult = .nothing
    /// When the last cut or removal worked.
    @State private var doneAt: Date = Date.distantPast

    init(vm: EditorViewModel) {
        self.vm = vm
    }

    /// True for 1.5 seconds after a cut or removal that worked. A second touch of the same finger then
    /// does nothing, so the green line stays and nothing more is cut off.
    private var justDone: Bool {
        let worked = result == .done || result == .removedBefore || result == .removedAfter
        return worked && Date().timeIntervalSince(doneAt) < 1.5
    }

    var body: some View {
        PanelScaffold(title: T("Cut", "काट्ने"),
                      hint: T("Move the slider to the place. Press a button.",
                              "माथिको सेतो डल्लो काट्ने ठाउँमा सार्नुहोस्। अनि तलको एउटा बटन थिच्नुहोस्।"),
                      onDone: { vm.closeTool() }) {
            if vm.currentClip == nil {
                ClipPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"))
            } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        SplitPanelPlace(clock: vm.clock)
                        message
                        BigButton(T("Remove everything before here", "यहाँभन्दा अघिको भाग हटाउनुहोस्"),
                                  icon: "arrow.left.to.line", kind: .primary, id: "split.removeBefore") {
                            remove(before: true)
                        }
                        BigButton(T("Remove everything after here", "यहाँभन्दा पछिको भाग हटाउनुहोस्"),
                                  icon: "arrow.right.to.line", kind: .primary, id: "split.removeAfter") {
                            remove(before: false)
                        }
                        BigButton(T("Only cut in two here", "यहाँ काटेर दुई टुक्रा पार्नुहोस्"),
                                  icon: "scissors", kind: .secondary, id: "split.cut") {
                            cut()
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
    }

    @ViewBuilder private var message: some View {
        switch result {
        case .nothing:
            EmptyView()
        case .done:
            ClipPanelNote(T("Now there are two pieces. To remove one, choose it and press Delete.",
                            "अब दुई टुक्रा भए। एउटा मेट्न, त्यसलाई छानेर \"मेट्ने\" बटन थिच्नुहोस्।"),
                          color: Theme.good)
                .accessibilityIdentifier("split.done")
        case .removedBefore:
            ClipPanelNote(T("The part before is gone. Undo at the top brings it back.",
                            "अघिको भाग हट्यो। माथिको \"फिर्ता\" थिचे फर्केर आउँछ।"),
                          color: Theme.good)
                .accessibilityIdentifier("split.removed")
        case .removedAfter:
            ClipPanelNote(T("The part after is gone. Undo at the top brings it back.",
                            "पछिको भाग हट्यो। माथिको \"फिर्ता\" थिचे फर्केर आउँछ।"),
                          color: Theme.good)
                .accessibilityIdentifier("split.removed")
        case .tooClose:
            ClipPanelNote(T("This place is too close to the edge. Move the slider a little and press again.",
                            "यो ठाउँ छेउको धेरै नजिक छ। सेतो डल्लो अलि सारेर फेरि थिच्नुहोस्।"),
                          color: Theme.accent)
                .accessibilityIdentifier("split.tooClose")
        }
    }

    private func cut() {
        if justDone { return }
        vm.pause()
        if vm.splitAtPlayhead() {
            result = .done
            doneAt = Date()
            Haptics.success()
        } else {
            result = .tooClose
            Haptics.warning()
        }
    }

    private func remove(before: Bool) {
        if justDone { return }
        vm.pause()
        if vm.removePartOfCurrentClip(beforePlayhead: before) {
            result = before ? .removedBefore : .removedAfter
            doneAt = Date()
            Haptics.success()
        } else {
            result = .tooClose
            Haptics.warning()
        }
    }
}
