import SwiftUI
import UIKit

// "Look": the looks as a grid of small pictures of the clip, one per look, three in a row.
// Tap one to use it. Under the grid: how strong the look is, and "Use for all clips".
// Everything sits in one list that moves up and down, so nothing is cut off when the panel is low.

struct FilterPanel: View {
    @ObservedObject var vm: EditorViewModel
    /// The small pictures of the clip under the playhead, one per look. They come in row by row.
    @State private var tiles: [FilterKind: UIImage] = [:]
    /// Which clip, and which still of it, the pictures were made for (`key(for:)`).
    @State private var tilesKey: String = ""
    /// True when the still of that clip cannot be read: the tiles then stay plain and do not wait.
    @State private var noStill: Bool = false
    /// True after "Use for all clips", until another look or another clip is chosen.
    @State private var saidAll: Bool = false

    init(vm: EditorViewModel) {
        self.vm = vm
    }

    /// Three tiles in a row.
    private static let perRow: Int = 3

    /// "Normal" first, then the twelve grades of 1.6, then the older looks.
    private static let kinds: [FilterKind] = {
        var list: [FilterKind] = [FilterKind.none]
        list.append(contentsOf: LookGrades.kinds)
        for kind in FilterKind.allCases where !list.contains(kind) {
            list.append(kind)
        }
        return list
    }()

    /// The tiles as rows of three. Plain stacks, not a lazy grid: every tile is in the list from the
    /// start, so the automated walk-through finds each one by its identifier.
    private static let rows: [[FilterKind]] = {
        var out: [[FilterKind]] = []
        var row: [FilterKind] = []
        for kind in FilterPanel.kinds {
            row.append(kind)
            if row.count == FilterPanel.perRow {
                out.append(row)
                row = []
            }
        }
        if !row.isEmpty {
            out.append(row)
        }
        return out
    }()

    var body: some View {
        PanelScaffold(title: T("Look", "रङ"),
                      hint: T("Tap the picture you like.", "मन परेको तस्बिर थिच्नुहोस्।"),
                      onDone: { vm.closeTool() }) {
            if let clip = vm.currentClip {
                content(for: clip)
                    .task(id: FilterPanel.key(for: clip)) {
                        await makeTiles(for: clip)
                    }
            } else {
                ClipPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"))
            }
        }
    }

    // MARK: The grid, the strength and "all clips"

    private func content(for clip: Clip) -> some View {
        // Pictures made for another clip are never shown on this one, not even for one frame.
        let fresh: Bool = tilesKey == FilterPanel.key(for: clip)
        let made: [FilterKind: UIImage] = fresh ? tiles : [:]
        // The film strip holds this very still in memory, so a tile shows the clip at once and its
        // own look a moment later.
        let plain: UIImage? = Thumbnailer.cached(for: clip, mediaFolder: vm.mediaFolder, maxPixel: 320)
        let waits: Bool = !(fresh && noStill)
        let look: FilterKind = clip.filter
        let strength: Double = FilterPanel.snapped(clip.filterStrength)
        // The line under the grid is shown only for as long as it is true (Undo can take the change back).
        let allSame: Bool = vm.project.clips.allSatisfy { other in
            other.filter == look && abs(other.filterStrength - clip.filterStrength) < 0.001
        }
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 10) {
                    ForEach(FilterPanel.rows, id: \.self) { row in
                        tileRow(row, look: look, clipID: clip.id, plain: plain, made: made, waits: waits)
                    }
                }
                if look != FilterKind.none {
                    StepSlider(T("How strong", "रङ कति लगाउने"),
                               value: strengthBinding(),
                               range: 0...1, step: 0.05,
                               valueText: FilterPanel.percent(strength),
                               id: "filter.strength")
                }
                if saidAll && allSame {
                    ClipPanelNote(T("All clips now have this look.", "अब सबै टुक्रामा यही रङ लाग्यो।"), color: Theme.good)
                }
                BigButton(T("Use for all clips", "सबै टुक्रामा लगाउनुहोस्"), icon: "square.on.square",
                          kind: .secondary, id: "filter.all") {
                    useForAll()
                }
            }
            // Room under the last button, so it stands clear of the soft lower edge of the panel.
            .padding(.bottom, 8)
        }
    }

    private func tileRow(_ row: [FilterKind], look: FilterKind, clipID: UUID, plain: UIImage?,
                         made: [FilterKind: UIImage], waits: Bool) -> some View {
        let empty: Int = max(FilterPanel.perRow - row.count, 0)
        return HStack(alignment: .top, spacing: 10) {
            ForEach(row) { kind in
                tile(kind, isChosen: look == kind, clipID: clipID, picture: made[kind] ?? plain, waits: waits)
            }
            // The last row is not full: empty places keep its tiles as wide as all the others.
            ForEach(0..<empty, id: \.self) { _ in
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 1)
            }
        }
    }

    /// One look: the clip's picture in that look and its name. The look in use has an orange border,
    /// an orange name and a tick on its picture.
    private func tile(_ kind: FilterKind, isChosen: Bool, clipID: UUID, picture: UIImage?, waits: Bool) -> some View {
        let traits: AccessibilityTraits = isChosen ? AccessibilityTraits.isSelected : AccessibilityTraits()
        return Button(action: {
            Haptics.tap()
            choose(kind, clipID: clipID)
        }) {
            VStack(spacing: 4) {
                FilterPanelTilePicture(picture: picture, waits: waits, isChosen: isChosen)
                Text(FilterPanel.name(of: kind))
                    .font(Theme.toolFont)
                    .foregroundColor(isChosen ? Theme.accent : Theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
            .padding(5)
            .frame(maxWidth: .infinity)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isChosen ? Theme.accent : Color.clear, lineWidth: 4)
            )
            // The whole tile takes the touch, and nothing outside it.
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(traits)
        .accessibilityIdentifier("filter." + kind.rawValue)
    }

    // MARK: Words

    private static func name(of kind: FilterKind) -> String {
        switch kind {
        case .none: return T("Normal", "सामान्य")
        case .cinema: return T("Cinema", "सिनेमा")
        case .golden: return T("Golden sun", "सुनौलो घाम")
        case .sunset: return T("Sunset", "साँझको रङ")
        case .rose: return T("Rose", "गुलाबी")
        case .pastel: return T("Gentle", "कोमल")
        case .forest: return T("Green hills", "हरियाली")
        case .moonlight: return T("Moonlight", "जुनेली रात")
        case .film: return T("Film", "फिल्म")
        case .drama: return T("Strong", "गाढा")
        case .dream: return T("Dream", "सपना")
        case .festive: return T("Festival", "चाडपर्व")
        case .retro: return T("Old days", "पुरानो जमाना")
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

    /// 0.8 -> "80%"
    private static func percent(_ value: Double) -> String {
        let whole: Int = Int((value * 100).rounded())
        return "\(whole)%"
    }

    // MARK: Actions

    /// Puts a look on the clip. Another look starts at full strength, so the picture on the screen is
    /// the picture on the tile. A touch on the look already in use changes nothing.
    private func choose(_ kind: FilterKind, clipID: UUID) {
        saidAll = false
        vm.updateClip(clipID) { clip in
            if clip.filter != kind {
                clip.filter = kind
                clip.filterStrength = 1
            }
        }
    }

    /// Every clip gets the look of the clip under the playhead and its strength. One change, so one
    /// Undo takes it back.
    private func useForAll() {
        guard let clip = vm.currentClip else { return }
        let look: FilterKind = clip.filter
        let strength: Double = clip.filterStrength
        vm.updateAllClips { item in
            item.filter = look
            item.filterStrength = strength
        }
        saidAll = true
    }

    /// 0...1 in steps of 0.05: the slider, its two buttons and the number beside it all move in steps
    /// of 5 percent.
    private static func snapped(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(max((value * 20).rounded() / 20, 0), 1)
    }

    private func strengthBinding() -> Binding<Double> {
        Binding<Double>(
            get: {
                guard let clip = vm.currentClip else { return 1 }
                return FilterPanel.snapped(clip.filterStrength)
            },
            set: { newValue in
                let value: Double = FilterPanel.snapped(newValue)
                vm.updateCurrentClip(coalesce: "filter.strength") { clip in
                    clip.filterStrength = value
                }
            }
        )
    }

    // MARK: The tile pictures

    /// Changes when another still is needed: another clip, another file, or a new beginning after
    /// shortening. The same rule as the film strip's cards.
    private static func key(for clip: Clip) -> String {
        let start: Double = clip.trimStart.isFinite ? min(max(clip.trimStart, 0), 100_000) : 0
        let tenths: Int = Int((start * 10).rounded())
        return "\(clip.id.uuidString)|\(clip.fileName)|\(tenths)"
    }

    /// Makes the pictures for one clip: its still first, then the looks row by row off the main
    /// thread, each row shown as soon as it is ready. Ends early when another clip comes under the
    /// playhead.
    @MainActor
    private func makeTiles(for clip: Clip) async {
        tilesKey = FilterPanel.key(for: clip)
        tiles = [:]
        noStill = false
        saidAll = false
        let folder: URL = vm.mediaFolder
        // 320 pixels: the very still the film strip holds in memory, so nothing is decoded again.
        let found: UIImage? = await Thumbnailer.image(for: clip, mediaFolder: folder, sourceTime: nil, maxPixel: 320)
        if Task.isCancelled { return }
        guard let still = found else {
            noStill = true
            return
        }
        let rows: [[FilterKind]] = FilterPanel.rows
        for row in rows {
            let made: [FilterKind: UIImage] = await Task.detached(priority: .userInitiated) { () -> [FilterKind: UIImage] in
                var out: [FilterKind: UIImage] = [:]
                for kind in row {
                    out[kind] = Thumbnailer.apply(filter: kind, to: still)
                }
                return out
            }.value
            if Task.isCancelled { return }
            var next: [FilterKind: UIImage] = tiles
            for (kind, picture) in made {
                next[kind] = picture
            }
            tiles = next
        }
    }
}

// MARK: - The picture of one tile

/// The picture area of a tile: as wide as the tile and 64 points tall whatever the shape of the clip,
/// the picture cut to fill it. The look in use carries a tick in its corner.
private struct FilterPanelTilePicture: View {
    let picture: UIImage?
    /// True while a picture is still to come: a wheel turns in its place.
    let waits: Bool
    let isChosen: Bool

    var body: some View {
        Theme.bg
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .overlay(face)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(mark, alignment: .topTrailing)
    }

    @ViewBuilder
    private var face: some View {
        if let shown = picture {
            Image(uiImage: shown)
                .resizable()
                .scaledToFill()
                // A picture of another shape hangs over the edge before it is cut off: it must not
                // take a touch that is meant for the tile above or below.
                .allowsHitTesting(false)
        } else if waits {
            ProgressView()
                .tint(Theme.accent)
        }
    }

    @ViewBuilder
    private var mark: some View {
        if isChosen {
            Image(systemName: "checkmark")
                .font(.system(size: 16, weight: .heavy))
                .foregroundColor(Theme.onAccent)
                .frame(width: 28, height: 28)
                .background(Theme.accent)
                .clipShape(Circle())
                .padding(4)
                .accessibilityHidden(true)
        }
    }
}
