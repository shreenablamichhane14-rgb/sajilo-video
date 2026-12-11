import SwiftUI

// The "Magic" panel: one press that makes the whole video nicer.

private enum MagicPanelResult {
    case idle, changed, nothingToDo
}

struct MagicPanel: View {
    @ObservedObject private var vm: EditorViewModel
    @State private var result: MagicPanelResult = .idle

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    var body: some View {
        PanelScaffold(
            title: T("Magic", "जादु"),
            hint: T("One press makes the whole video nicer.", "एकपटक थिच्दा पूरै भिडियो राम्रो हुन्छ।"),
            onDone: {
                vm.closeTool()
            }
        ) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    Button(action: {
                        Haptics.tap()
                        makeBeautiful()
                    }) {
                        HStack(spacing: 14) {
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 36, weight: .bold))
                            Text(T("Make it beautiful", "राम्रो बनाउनुहोस्"))
                                .font(Theme.titleFont)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.6)
                        }
                        .foregroundColor(Theme.onAccent)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, minHeight: 104)
                        .background(Theme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityIdentifier("magic.apply")

                    resultLine

                    VStack(alignment: .leading, spacing: 12) {
                        MagicPanelLine(icon: "camera.filters",
                                       text: T("Brighter, richer colours", "रङ अझ उज्यालो र राम्रो"))
                        MagicPanelLine(icon: "square.on.square",
                                       text: T("A soft change from one clip to the next", "एउटा टुक्राबाट अर्कोमा बिस्तारै जाने"))
                        MagicPanelLine(icon: "music.note",
                                       text: T("Gentle music behind it", "पछाडि मीठो संगीत"))
                    }
                }
                .padding(.bottom, 16)
            }
        }
    }

    @ViewBuilder
    private var resultLine: some View {
        switch result {
        case .idle:
            EmptyView()
        case .changed:
            Text(T("Done. Press Undo at the top if you do not like it.",
                   "भयो। मन परेन भने माथिको \"फिर्ता\" थिच्नुहोस्।"))
                .font(Theme.bodyFont)
                .foregroundColor(Theme.good)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("magic.done")
        case .nothingToDo:
            Text(T("It is already beautiful. There was nothing to change.",
                   "यो पहिल्यै राम्रो छ। फेर्नुपर्ने केही थिएन।"))
                .font(Theme.bodyFont)
                .foregroundColor(Theme.good)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("magic.done")
        }
    }

    private func makeBeautiful() {
        let before = vm.project
        let firstTune = BuiltInMusic.all.first
        let tuneTitle = firstTune.map { T($0.titleEN, $0.titleNE) } ?? ""
        vm.apply { project in
            for index in project.clips.indices where project.clips[index].filter == .none {
                project.clips[index].filter = .vivid
            }
            if project.transition == .none {
                project.transition = .dissolve
            }
            if project.music == nil, let tune = firstTune {
                // Quiet under people talking, fuller under photos.
                let level = VideoTemplate.musicLevel(0.35, for: project)
                project.music = MusicTrack(builtInID: tune.id, title: tuneTitle, volume: level)
            }
        }
        if vm.project != before {
            result = .changed
            Haptics.success()
        } else {
            result = .nothingToDo
        }
    }
}

private struct MagicPanelLine: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .semibold))
                .foregroundColor(Theme.accent)
                .frame(width: 36)
            Text(text)
                .font(Theme.bodyFont)
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
