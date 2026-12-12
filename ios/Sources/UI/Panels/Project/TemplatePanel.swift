import SwiftUI

// The "Ready-made styles" panel: one tap dresses the whole video (look, music, words at the beginning
// and at the end, two small stickers, a sound). The tile of one style is also used by the
// "What is this video for?" question (StartOfferView).

// MARK: - One style as a tile

/// A ready-made style as a big tile: its emoji, its name and one line. The one in use has an orange border.
struct TemplateTile: View {
    let symbol: String
    let title: String
    let line: String
    let isOn: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: {
            Haptics.tap()
            action()
        }) {
            VStack(spacing: 4) {
                Text(symbol)
                    .font(.system(size: 40))
                    .frame(height: 48)
                Text(title)
                    .font(Theme.buttonFont)
                    .foregroundColor(isOn ? Theme.accent : Theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text(line)
                    .font(Theme.smallFont)
                    .foregroundColor(Theme.textDim)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 136, maxHeight: .infinity)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .strokeBorder(isOn ? Theme.accent : Color.clear, lineWidth: 4)
            )
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}

// MARK: - The panel

struct TemplatePanel: View {
    @ObservedObject private var vm: EditorViewModel

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    /// The tiles two by two. nil stands for the "No style" tile, which comes last.
    private var tileRows: [[VideoTemplate?]] {
        var all: [VideoTemplate?] = []
        for template in TemplateLibrary.all {
            all.append(template)
        }
        all.append(nil)
        var rows: [[VideoTemplate?]] = []
        var index = 0
        while index < all.count {
            let end = min(index + 2, all.count)
            rows.append(Array(all[index..<end]))
            index = end
        }
        return rows
    }

    var body: some View {
        PanelScaffold(
            title: T("Ready-made styles", "तयारी सजावट"),
            hint: T("Tap one and I will dress up the whole video.", "एउटा थिच्नुहोस्, म पूरै भिडियो सजाइदिन्छु।"),
            onDone: {
                vm.closeTool()
            }
        ) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    grid
                    Text(T("If you do not like it, press Undo at the top. That takes it back.",
                           "मन परेन भने माथिको \"फिर्ता\" थिच्नुहोस्, पहिले जस्तै हुन्छ।"))
                        .font(Theme.bodyFont)
                        .foregroundColor(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("template.undoLine")
                }
                .padding(.bottom, 16)
            }
        }
    }

    /// Two columns. The two tiles of a row are equally tall.
    private var grid: some View {
        let rows = tileRows
        return VStack(spacing: 10) {
            ForEach(0..<rows.count, id: \.self) { rowIndex in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(0..<rows[rowIndex].count, id: \.self) { column in
                        tile(for: rows[rowIndex][column])
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func tile(for template: VideoTemplate?) -> some View {
        if let style = template {
            TemplateTile(symbol: style.symbol,
                         title: T(style.titleEN, style.titleNE),
                         line: T(style.blurbEN, style.blurbNE),
                         isOn: vm.project.templateID == style.id,
                         id: "template." + style.id,
                         action: { choose(style) })
        } else {
            TemplateTile(symbol: "🚫",
                         title: T("No style", "सजावट नराख्ने"),
                         line: T("Takes the ready-made style away", "तयारी सजावट हटाउँछ"),
                         isOn: vm.project.templateID == nil,
                         id: "template.none",
                         action: { chooseNone() })
        }
    }

    // MARK: Actions

    /// Puts the style on the video in one step and shows the result from the beginning.
    private func choose(_ template: VideoTemplate) {
        vm.apply { project in
            template.apply(to: &project)
        }
        TemplatePreview.playFromStart(vm)
    }

    /// Takes the style off again in one step and shows the result from the beginning.
    private func chooseNone() {
        vm.apply { project in
            VideoTemplate.removeTemplate(from: &project)
        }
        TemplatePreview.playFromStart(vm)
    }
}

// MARK: - Showing the result

/// After a change to the whole video: plays it from the beginning. Also used by StartOfferView.
enum TemplatePreview {
    /// `vm.seek(to: 0)` and `vm.play()`, but the play waits until the preview shows the change (a moment,
    /// a few seconds at most). Played at once, the old picture and the old music would run for a blink
    /// before the new video starts. When she has gone on to something else by then, nothing is played.
    @MainActor
    static func playFromStart(_ vm: EditorViewModel) {
        let toolWhenAsked: EditorTool? = vm.activeTool
        vm.pause()
        vm.seek(to: 0)
        Task { @MainActor in
            var tries = 0
            while vm.isBuilding && tries < 60 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                tries += 1
            }
            guard !vm.isPlaying, vm.activeTool == toolWhenAsked else { return }
            vm.seek(to: 0)
            vm.play()
        }
    }
}
