import SwiftUI

// "Speed": slow motion, normal, fast, very fast for the clip under the playhead.

struct SpeedPanel: View {
    @ObservedObject var vm: EditorViewModel

    init(vm: EditorViewModel) {
        self.vm = vm
    }

    var body: some View {
        PanelScaffold(title: T("Speed", "गति"),
                      hint: T("Choose how fast this clip plays.", "यो टुक्रा कति छिटो चल्ने, छान्नुहोस्।"),
                      onDone: { vm.closeTool() }) {
            if let clip = vm.currentClip {
                if clip.kind == .photo {
                    ClipPanelNote(T("A photo does not move, so it has no speed. To choose how long it stays, press Shorten.",
                                    "फोटो चल्दैन, त्यसैले यसको गति हुँदैन। कति बेर देखिने भनेर \"छोटो\" मा छान्नुहोस्।"))
                } else {
                    choices(for: clip)
                }
            } else {
                ClipPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"))
            }
        }
    }

    private func choices(for clip: Clip) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                tile(T("Slow", "बिस्तारै"), icon: "tortoise.fill", speed: 0.5, id: "speed.slow", clip: clip)
                tile(T("Normal", "सामान्य"), icon: "play.fill", speed: 1, id: "speed.normal", clip: clip)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                tile(T("Fast", "छिटो"), icon: "hare.fill", speed: 1.5, id: "speed.fast", clip: clip)
                tile(T("Very fast", "धेरै छिटो"), icon: "hare.fill", speed: 2, id: "speed.faster", clip: clip)
            }
            .fixedSize(horizontal: false, vertical: true)
            Text(T("Length now: ", "अहिलेको लम्बाइ: ") + TimeText.seconds(clip.playDuration))
                .font(Theme.bodyFont.monospacedDigit())
                .foregroundColor(Theme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func tile(_ title: String, icon: String, speed: Double, id: String, clip: Clip) -> some View {
        ClipPanelTile(title, icon: icon, isSelected: abs(clip.speed - speed) < 0.01, id: id) {
            choose(speed, clipID: clip.id)
        }
    }

    private func choose(_ speed: Double, clipID: UUID) {
        vm.updateClip(clipID) { $0.speed = speed }
        vm.selectClip(clipID)
    }
}
