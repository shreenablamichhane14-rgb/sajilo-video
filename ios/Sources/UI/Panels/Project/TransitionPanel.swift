import SwiftUI

// The "Blend" panel: how one clip changes into the next.

struct TransitionPanel: View {
    @ObservedObject private var vm: EditorViewModel

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    private var hasJoin: Bool { vm.project.clips.count >= 2 }

    var body: some View {
        PanelScaffold(
            title: T("Blend", "मिसाउने"),
            hint: T("Choose how one clip changes into the next.", "एउटा टुक्राबाट अर्कोमा कसरी जाने, छान्नुहोस्।"),
            onDone: {
                vm.closeTool()
            }
        ) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 12) {
                    if !hasJoin {
                        Text(T("This needs two clips. Press Done, then Add to put in one more video or photo.",
                               "यसका लागि दुईवटा टुक्रा चाहिन्छ। \"भयो\" थिच्नुहोस्, अनि \"थप्नुहोस्\" थिचेर अर्को भिडियो वा फोटो राख्नुहोस्।"))
                            .font(Theme.bodyFont)
                            .foregroundColor(Theme.accent)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("transition.needsTwo")
                    }

                    ForEach(TransitionStyle.allCases) { style in
                        TransitionPanelCard(
                            title: title(for: style),
                            detail: detail(for: style),
                            icon: icon(for: style),
                            isSelected: vm.project.transition == style,
                            id: "transition.\(style.rawValue)"
                        ) {
                            choose(style)
                        }
                    }

                    if hasJoin {
                        BigButton(T("Show me", "देखाउनुहोस्"), icon: "play.fill", id: "transition.play") {
                            showMe()
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.bottom, 16)
            }
        }
    }

    private func title(for style: TransitionStyle) -> String {
        switch style {
        case .none: return T("Straight", "सिधै")
        case .dissolve: return T("Soft fade", "बिस्तारै मिसिने")
        case .fadeBlack: return T("Through black", "कालो हुँदै")
        case .slide: return T("Slide", "सर्दै आउने")
        case .flash: return T("Flash of light", "उज्यालो झिल्को")
        case .zoom: return T("Coming closer", "नजिक आउँदै")
        }
    }

    private func detail(for style: TransitionStyle) -> String {
        switch style {
        case .none: return T("The next clip starts at once", "अर्को टुक्रा तुरुन्तै सुरु हुन्छ")
        case .dissolve: return T("One melts gently into the next", "एउटा बिस्तारै अर्कोमा मिसिन्छ")
        case .fadeBlack: return T("Goes dark for a moment in between", "बीचमा एकछिन अँध्यारो हुन्छ")
        case .slide: return T("The next clip pushes in from the side", "अर्को टुक्रा छेउबाट आउँछ")
        case .flash: return T("A flash of white light in between, like a camera", "बीचमा क्यामेराको जस्तो सेतो उज्यालो झिलिक्क हुन्छ")
        case .zoom: return T("The picture comes closer and the next clip appears", "तस्बिर नजिक आउँछ र अर्को टुक्रा देखिन्छ")
        }
    }

    private func icon(for style: TransitionStyle) -> String {
        switch style {
        case .none: return "arrow.right"
        case .dissolve: return "circle.lefthalf.filled"
        case .fadeBlack: return "circle.fill"
        case .slide: return "arrow.left"
        case .flash: return "sun.max.fill"
        case .zoom: return "plus.magnifyingglass"
        }
    }

    private func choose(_ style: TransitionStyle) {
        vm.apply { project in
            project.transition = style
        }
        if hasJoin {
            showMe()
        }
    }

    /// Plays a few seconds across the first place where two clips meet.
    private func showMe() {
        let segments = vm.layout.segments
        guard segments.count >= 2 else { return }
        let join = segments.first(where: { $0.index > 0 && $0.transitionIn > 0 }) ?? segments[1]
        let from = max(join.start - 1.5, 0)
        let to = min(join.start + join.transitionIn + 1.5, vm.duration)
        guard to > from else { return }
        vm.play(from: from, to: to)
    }
}

private struct TransitionPanelCard: View {
    let title: String
    let detail: String
    let icon: String
    let isSelected: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: {
            Haptics.tap()
            action()
        }) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(isSelected ? Theme.onAccent : Theme.text)
                    .frame(width: 44, height: 44)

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
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .background(isSelected ? Theme.accent : Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}
