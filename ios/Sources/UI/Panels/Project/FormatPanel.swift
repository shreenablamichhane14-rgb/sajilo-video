import SwiftUI

// The "Shape" panel: the shape of the finished video and what fills its empty edges.

struct FormatPanel: View {
    @ObservedObject private var vm: EditorViewModel

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    /// width / height the video has when it is left "as recorded".
    private var recordedAspect: CGFloat {
        var copy = vm.project
        copy.canvas = .original
        return copy.canvasAspect
    }

    var body: some View {
        PanelScaffold(
            title: T("Shape", "आकार"),
            hint: T("Choose the shape of the finished video.", "तयार भिडियोको आकार छान्नुहोस्।"),
            onDone: {
                vm.closeTool()
            }
        ) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(CanvasFormat.allCases) { format in
                        FormatPanelCard(
                            title: title(for: format),
                            detail: detail(for: format),
                            aspect: format.aspect ?? recordedAspect,
                            isSelected: vm.project.canvas == format,
                            id: "format.\(format.rawValue)"
                        ) {
                            choose(format)
                        }
                    }

                    ProjectPanelLabel(T("If the picture does not fill the shape, the empty edges are:",
                                        "तस्बिरले पूरै ठाउँ भरेन भने छेउमा के राख्ने:"))
                        .padding(.top, 6)
                    HStack(spacing: 10) {
                        ChoiceChip(T("Soft", "धमिलो"), isSelected: vm.project.background == .blur, id: "format.bg.blur") {
                            chooseBackground(.blur)
                        }
                        ChoiceChip(T("Black", "कालो"), isSelected: vm.project.background == .black, id: "format.bg.black") {
                            chooseBackground(.black)
                        }
                        ChoiceChip(T("White", "सेतो"), isSelected: vm.project.background == .white, id: "format.bg.white") {
                            chooseBackground(.white)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.bottom, 16)
            }
        }
    }

    private func title(for format: CanvasFormat) -> String {
        switch format {
        case .original: return T("As recorded", "जस्तो खिचेको त्यस्तै")
        case .vertical: return T("Tall (TikTok, Reels)", "अग्लो (TikTok, Reels)")
        case .square: return T("Square", "चारपाटे")
        case .wide: return T("Wide (TV, YouTube)", "फराकिलो (TV, YouTube)")
        case .portrait45: return T("Facebook, Instagram", "Facebook, Instagram")
        }
    }

    private func detail(for format: CanvasFormat) -> String {
        switch format {
        case .original: return T("The shape of your first video", "तपाईंको पहिलो भिडियोको आकार")
        case .vertical: return T("Fills a phone held upright", "ठाडो समातेको फोन भरिन्छ")
        case .square: return T("Same height and width", "उचाइ र चौडाइ बराबर")
        case .wide: return T("For a TV or a phone on its side", "टिभी वा तेर्सो फोनका लागि")
        case .portrait45: return T("A little taller than square", "चारपाटेभन्दा अलि अग्लो")
        }
    }

    private func choose(_ format: CanvasFormat) {
        vm.apply { project in
            project.canvas = format
        }
    }

    private func chooseBackground(_ background: CanvasBackground) {
        vm.apply { project in
            project.background = background
        }
    }
}

/// One shape: its outline drawn to proportion, its name and where it is used.
private struct FormatPanelCard: View {
    let title: String
    let detail: String
    let aspect: CGFloat
    let isSelected: Bool
    let id: String
    let action: () -> Void

    private var outline: CGSize {
        let box: CGFloat = 46
        let a = min(max(aspect, 0.4), 2.5)
        if a >= 1 {
            return CGSize(width: box, height: box / a)
        }
        return CGSize(width: box * a, height: box)
    }

    var body: some View {
        Button(action: {
            Haptics.tap()
            action()
        }) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(isSelected ? Theme.onAccent : Theme.text, lineWidth: 3)
                        .frame(width: outline.width, height: outline.height)
                }
                .frame(width: 56, height: 56)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.buttonFont)
                        .foregroundColor(isSelected ? Theme.onAccent : Theme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .minimumScaleFactor(0.7)
                    Text(detail)
                        .font(Theme.smallFont)
                        .foregroundColor(isSelected ? Theme.onAccent : Theme.textDim)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .minimumScaleFactor(0.7)
                }

                Spacer(minLength: 8)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(Theme.onAccent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(isSelected ? Theme.accent : Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}
