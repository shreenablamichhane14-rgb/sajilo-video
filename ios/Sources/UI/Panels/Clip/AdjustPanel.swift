import SwiftUI

// "Light and colour": four sliders for the clip under the playhead.

private enum AdjustPanelField {
    case brightness, contrast, saturation, warmth
}

struct AdjustPanel: View {
    @ObservedObject var vm: EditorViewModel

    init(vm: EditorViewModel) {
        self.vm = vm
    }

    var body: some View {
        PanelScaffold(title: T("Light and colour", "उज्यालो र रङ"),
                      hint: T("Move a slider, or press - and +.", "स्लाइडर सार्नुहोस्, वा - र + थिच्नुहोस्।"),
                      onDone: { vm.closeTool() }) {
            if let clip = vm.currentClip {
                sliders(for: clip)
            } else {
                ClipPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"))
            }
        }
    }

    private func sliders(for clip: Clip) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                StepSlider(T("Light", "उज्यालो"),
                           value: binding(.brightness, clipID: clip.id),
                           range: -1...1, step: 0.1,
                           valueText: valueText(clip.brightness),
                           id: "adjust.brightness")
                StepSlider(T("Light and dark", "गाढापन"),
                           value: binding(.contrast, clipID: clip.id),
                           range: -1...1, step: 0.1,
                           valueText: valueText(clip.contrast),
                           id: "adjust.contrast")
                StepSlider(T("Colour", "रङ"),
                           value: binding(.saturation, clipID: clip.id),
                           range: -1...1, step: 0.1,
                           valueText: valueText(clip.saturation),
                           id: "adjust.saturation")
                StepSlider(T("Warm / cool", "न्यानो / शीतल"),
                           value: binding(.warmth, clipID: clip.id),
                           range: -1...1, step: 0.1,
                           valueText: valueText(clip.warmth),
                           id: "adjust.warmth")
                BigButton(T("Back to normal", "पहिले जस्तै बनाउनुहोस्"), icon: "arrow.uturn.backward",
                          kind: .secondary, id: "adjust.reset") {
                    vm.updateClip(clip.id) { c in
                        c.brightness = 0
                        c.contrast = 0
                        c.saturation = 0
                        c.warmth = 0
                    }
                }
            }
            .padding(.bottom, 4)
        }
        .frame(maxHeight: 230)
    }

    /// 0.2 -> "+20", -0.5 -> "-50", 0 -> "0"
    private func valueText(_ value: Double) -> String {
        let n = Int((value * 100).rounded())
        return n > 0 ? "+\(n)" : "\(n)"
    }

    private func read(_ field: AdjustPanelField, from clip: Clip) -> Double {
        switch field {
        case .brightness: return clip.brightness
        case .contrast: return clip.contrast
        case .saturation: return clip.saturation
        case .warmth: return clip.warmth
        }
    }

    private func key(_ field: AdjustPanelField) -> String {
        switch field {
        case .brightness: return "adjust.brightness"
        case .contrast: return "adjust.contrast"
        case .saturation: return "adjust.saturation"
        case .warmth: return "adjust.warmth"
        }
    }

    private func write(_ field: AdjustPanelField, value: Double, clipID: UUID) {
        let v = min(max((value * 100).rounded() / 100, -1), 1)
        vm.updateClip(clipID, coalesce: key(field)) { c in
            switch field {
            case .brightness: c.brightness = v
            case .contrast: c.contrast = v
            case .saturation: c.saturation = v
            case .warmth: c.warmth = v
            }
        }
    }

    private func binding(_ field: AdjustPanelField, clipID: UUID) -> Binding<Double> {
        Binding<Double>(
            get: {
                guard let clip = vm.project.clip(id: clipID) else { return 0 }
                return read(field, from: clip)
            },
            set: { newValue in
                write(field, value: newValue, clipID: clipID)
            }
        )
    }
}
