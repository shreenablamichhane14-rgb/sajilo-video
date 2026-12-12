import SwiftUI
import UIKit

// "Look": a row of small pictures of the clip, one per look. Tap one to use it.

struct FilterPanel: View {
    @ObservedObject var vm: EditorViewModel
    /// The small pictures for the clip under the playhead, made once per clip.
    @State private var tiles: [FilterKind: UIImage] = [:]
    @State private var saidAll = false

    init(vm: EditorViewModel) {
        self.vm = vm
    }

    var body: some View {
        PanelScaffold(title: T("Look", "रङ"),
                      hint: T("Tap the picture you like.", "मन परेको तस्बिर थिच्नुहोस्।"),
                      onDone: { vm.closeTool() }) {
            if let clip = vm.currentClip {
                content(for: clip)
                    .task(id: clip.id) {
                        await makeTiles(for: clip)
                    }
            } else {
                ClipPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"))
            }
        }
    }

    private func content(for clip: Clip) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(FilterKind.allCases) { kind in
                        tile(kind, clip: clip)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
            }
            if saidAll {
                ClipPanelNote(T("All clips now have this look.", "अब सबै टुक्रामा यही रङ लाग्यो।"), color: Theme.good)
            }
            BigButton(T("Use for all clips", "सबै टुक्रामा लगाउनुहोस्"), icon: "square.on.square",
                      kind: .secondary, id: "filter.all") {
                let look = clip.filter
                vm.updateAllClips { $0.filter = look }
                saidAll = true
            }
        }
    }

    private func tile(_ kind: FilterKind, clip: Clip) -> some View {
        let chosen = clip.filter == kind
        return Button(action: {
            Haptics.tap()
            saidAll = false
            vm.updateClip(clip.id) { $0.filter = kind }
        }) {
            VStack(spacing: 4) {
                ZStack {
                    Theme.cardHi
                    if let picture = tiles[kind] {
                        Image(uiImage: picture)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 96, height: 74)
                            .clipped()
                    } else {
                        ProgressView().tint(Theme.accent)
                    }
                }
                .frame(width: 96, height: 74)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(name(of: kind))
                    .font(Theme.toolFont)
                    .foregroundColor(chosen ? Theme.accent : Theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(width: 96, height: 40)
            }
            .padding(5)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(chosen ? Theme.accent : Color.clear, lineWidth: 4)
            )
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier("filter." + kind.rawValue)
    }

    private func name(of kind: FilterKind) -> String {
        switch kind {
        case .none: return T("Normal", "सामान्य")
        case .vivid: return T("Bright colours", "चम्किलो रङ")
        case .bright: return T("Lighter", "उज्यालो")
        case .warm: return T("Warm", "न्यानो")
        case .cool: return T("Cool", "शीतल")
        case .vintage: return T("Old film", "पुरानो फिल्म")
        case .sepia: return T("Old photo", "पुरानो फोटो")
        case .mono: return T("Black and white", "कालो सेतो")
        case .noir: return T("Dark black and white", "गाढा कालो सेतो")
        case .fade: return T("Soft", "हल्का")
        case .chrome: return T("Shiny", "टल्किने")
        }
    }

    private func makeTiles(for clip: Clip) async {
        tiles = [:]
        saidAll = false
        let folder = vm.mediaFolder
        // 320 pixels: the very still the film strip holds in memory, so nothing is decoded again.
        guard let still = await Thumbnailer.image(for: clip, mediaFolder: folder, sourceTime: nil, maxPixel: 320) else {
            return
        }
        if Task.isCancelled { return }
        let made: [FilterKind: UIImage] = await Task.detached(priority: .userInitiated) { () -> [FilterKind: UIImage] in
            var out: [FilterKind: UIImage] = [:]
            for kind in FilterKind.allCases {
                out[kind] = Thumbnailer.apply(filter: kind, to: still)
            }
            return out
        }.value
        if Task.isCancelled { return }
        tiles = made
    }
}
