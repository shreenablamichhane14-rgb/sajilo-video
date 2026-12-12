import SwiftUI

// "Sound": how loud the clip under the playhead is.

struct VolumePanel: View {
    @ObservedObject var vm: EditorViewModel
    @State private var saidAll = false

    init(vm: EditorViewModel) {
        self.vm = vm
    }

    var body: some View {
        PanelScaffold(title: T("Sound", "आवाज"),
                      hint: T("Make this clip louder or quieter.", "यो टुक्राको आवाज ठूलो वा सानो बनाउनुहोस्।"),
                      onDone: { vm.closeTool() }) {
            if let clip = vm.currentClip {
                if clip.kind == .photo {
                    ClipPanelNote(T("A photo has no sound. You can add music with the Music button.",
                                    "फोटोमा आवाज हुँदैन। \"गीत\" बटनबाट गीत राख्न सक्नुहुन्छ।"))
                } else if !clip.hasAudio {
                    ClipPanelNote(T("This video has no sound of its own. You can add music with the Music button.",
                                    "यो भिडियोमा आफ्नै आवाज छैन। \"गीत\" बटनबाट गीत राख्न सक्नुहुन्छ।"))
                } else {
                    controls(for: clip)
                }
            } else {
                ClipPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"))
            }
        }
        .onChange(of: vm.currentClipID) { _ in
            // The green line spoke about the clip she was on.
            saidAll = false
        }
    }

    private func controls(for clip: Clip) -> some View {
        let muted = clip.volume <= 0.001
        let percent = Int((clip.volume * 100).rounded())
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 10) {
                if saidAll {
                    ClipPanelNote(T("All clips now have this loudness.", "अब सबै टुक्राको आवाज यस्तै भयो।"),
                                  color: Theme.good)
                }
                StepSlider(T("Loudness", "आवाज कति ठूलो"),
                           value: percentBinding(clipID: clip.id),
                           range: 0...200,
                           step: 10,
                           valueText: "\(percent)%",
                           id: "volume.slider")
                if muted {
                    BigButton(T("Turn the sound back on", "आवाज फेरि खोल्नुहोस्"), icon: "speaker.wave.2.fill",
                              kind: .primary, id: "volume.mute") {
                        saidAll = false
                        vm.updateClip(clip.id) { $0.volume = 1 }
                    }
                } else {
                    BigButton(T("No sound", "आवाज बन्द"), icon: "speaker.slash.fill",
                              kind: .secondary, id: "volume.mute") {
                        saidAll = false
                        vm.updateClip(clip.id) { $0.volume = 0 }
                    }
                }
                BigButton(T("Same for all clips", "सबै टुक्रामा यस्तै"), icon: "square.on.square",
                          kind: .secondary, id: "volume.all") {
                    let level = clip.volume
                    vm.updateAllClips { $0.volume = level }
                    saidAll = true
                }
            }
            .padding(.bottom, 4)
        }
    }

    private func percentBinding(clipID: UUID) -> Binding<Double> {
        Binding<Double>(
            get: {
                let volume = vm.project.clip(id: clipID)?.volume ?? 1
                return (volume * 100).rounded()
            },
            set: { newValue in
                let volume = min(max(newValue, 0), 200) / 100
                if saidAll { saidAll = false }
                vm.updateClip(clipID, coalesce: "clip.volume") { $0.volume = volume }
            }
        )
    }
}
