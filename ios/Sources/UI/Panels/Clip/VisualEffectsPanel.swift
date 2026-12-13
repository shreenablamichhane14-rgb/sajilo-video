import SwiftUI
import UIKit
import CoreImage

// "Effects": things that move over one clip (sparkles, hearts, snow ...) and pictures that move by
// themselves (old film, a slow step closer ...). A grid of small pictures of the clip, one per effect.
// Tap one: the clip gets it and plays once, so she sees it move.

struct VisualEffectsPanel: View {
    @ObservedObject var vm: EditorViewModel

    /// Which clip, and which still of it, the pictures below were made for (`key(for:)`).
    @State private var artKey: String = ""
    /// The plain picture of that clip. nil while it is fetched, and when its file cannot be read.
    @State private var still: UIImage? = nil
    /// That picture with each effect on it. A tile shows the plain picture until its own is ready.
    @State private var tiles: [EffectKind: UIImage] = [:]
    /// True after "Use for all clips", until another effect or another clip is chosen.
    @State private var saidAll: Bool = false

    init(vm: EditorViewModel) {
        self.vm = vm
    }

    /// Three tiles in a row.
    private static let perRow: Int = 3

    /// "No effect" first, then every effect in the order of the model.
    private static let kinds: [EffectKind] = {
        var list: [EffectKind] = [EffectKind.none]
        for kind in EffectKind.allCases where kind != EffectKind.none {
            list.append(kind)
        }
        return list
    }()

    /// The tiles as rows of three. Plain stacks, not a lazy grid: every tile is in the scroll view from
    /// the start, so the automated walk-through finds each one by its identifier.
    private static let rows: [[EffectKind]] = {
        var out: [[EffectKind]] = []
        var row: [EffectKind] = []
        for kind in VisualEffectsPanel.kinds {
            row.append(kind)
            if row.count == VisualEffectsPanel.perRow {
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
        PanelScaffold(title: T("Effects", "इफेक्ट"),
                      hint: T("Tap one and see it move on this clip.", "एउटा थिच्नुहोस्, यो टुक्रामा चलेको देखिन्छ।"),
                      onDone: { vm.closeTool() }) {
            if let clip = vm.currentClip {
                content(for: clip)
                    .task(id: VisualEffectsPanel.key(for: clip)) {
                        await makePictures(for: clip)
                    }
            } else {
                ClipPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"))
            }
        }
    }

    // MARK: The grid

    private func content(for clip: Clip) -> some View {
        // Pictures made for another clip are never shown on this one, not even for one frame.
        let fresh: Bool = artKey == VisualEffectsPanel.key(for: clip)
        let known: UIImage? = fresh ? still : nil
        // The film strip holds this very still in memory, so the tiles come up with their picture in them.
        let plain: UIImage? = known ?? Thumbnailer.cached(for: clip, mediaFolder: vm.mediaFolder, maxPixel: 320)
        let made: [EffectKind: UIImage] = fresh ? tiles : [:]
        let effect: EffectKind = clip.effect
        let onlyOne: Bool = vm.project.clips.count < 2
        // The line under the grid is shown only for as long as it is true (Undo can take the change back).
        let allSame: Bool = vm.project.clips.allSatisfy { $0.effect == effect }
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 10) {
                    ForEach(VisualEffectsPanel.rows, id: \.self) { row in
                        tileRow(row, effect: effect, plain: plain, made: made)
                    }
                }
                if saidAll && allSame {
                    ClipPanelNote(VisualEffectsPanel.allSaidLine(for: effect), color: Theme.good)
                }
                BigButton(T("Use for all clips", "सबै टुक्रामा लगाउनुहोस्"), icon: "square.on.square",
                          kind: .secondary, id: "visual.all") {
                    useForAll()
                }
                .disabled(onlyOne)
                .opacity(onlyOne ? 0.5 : 1)
                if onlyOne {
                    ClipPanelNote(T("This video has only one clip.", "यो भिडियोमा एउटा मात्र टुक्रा छ।"))
                }
            }
            // Room under the last button, so it stands clear of the soft lower edge of the panel.
            .padding(.bottom, 16)
        }
    }

    private func tileRow(_ row: [EffectKind], effect: EffectKind, plain: UIImage?,
                         made: [EffectKind: UIImage]) -> some View {
        let empty: Int = max(VisualEffectsPanel.perRow - row.count, 0)
        return HStack(alignment: .top, spacing: 10) {
            ForEach(row) { kind in
                tile(kind, isChosen: effect == kind, picture: made[kind] ?? plain)
            }
            // The last row is not full: empty places keep its tiles as wide as all the others.
            ForEach(0..<empty, id: \.self) { _ in
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 1)
            }
        }
    }

    /// One effect: the clip's picture with the effect on it and its name. The one in use has an orange
    /// border and an orange name, as in the Look panel.
    private func tile(_ kind: EffectKind, isChosen: Bool, picture: UIImage?) -> some View {
        let traits: AccessibilityTraits = isChosen ? AccessibilityTraits.isSelected : AccessibilityTraits()
        return Button(action: {
            Haptics.tap()
            choose(kind)
        }) {
            VStack(spacing: 4) {
                VisualEffectsTilePicture(picture: picture)
                Text(VisualEffectsPanel.name(of: kind))
                    .font(Theme.toolFont)
                    .foregroundColor(isChosen ? Theme.accent : Theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
            .padding(5)
            .frame(maxWidth: .infinity)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isChosen ? Theme.accent : Color.clear, lineWidth: 4)
            )
            // The whole tile takes the touch, and nothing outside it.
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(traits)
        .accessibilityIdentifier("visual." + kind.rawValue)
    }

    // MARK: Words

    private static func name(of kind: EffectKind) -> String {
        switch kind {
        case .none: return T("No effect", "इफेक्ट छैन")
        case .sparkles: return T("Sparkles", "झिलिमिली")
        case .hearts: return T("Hearts", "माया")
        case .confetti: return T("Falling paper", "रङ्गीन कागज")
        case .petals: return T("Flowers", "फूल वर्षा")
        case .snow: return T("Snow", "हिउँ")
        case .bokeh: return T("Soft lights", "मधुरो बत्ती")
        case .balloons: return T("Balloons", "बेलुन")
        case .fireworks: return T("Fireworks", "आतिशबाजी")
        case .bubbles: return T("Bubbles", "फोका")
        case .butterflies: return T("Butterflies", "पुतली")
        case .lightLeak: return T("Sunlight", "घामको किरण")
        case .glow: return T("Glow", "चम्किलो")
        case .oldFilm: return T("Old film", "पुरानो फिल्म")
        case .vhs: return T("Old TV", "पुरानो टिभी")
        case .pulse: return T("Beat", "ताल")
        case .slowZoom: return T("Slowly closer", "बिस्तारै नजिक")
        case .comic: return T("Cartoon", "कार्टुन")
        case .cinemaBars: return T("Cinema bars", "सिनेमा पट्टी")
        }
    }

    /// What is said after "Use for all clips".
    private static func allSaidLine(for effect: EffectKind) -> String {
        if effect == EffectKind.none {
            return T("No clip has an effect now.", "अब कुनै टुक्रामा इफेक्ट छैन।")
        }
        return T("All clips now have this effect.", "अब सबै टुक्रामा यही इफेक्ट लाग्यो।")
    }

    // MARK: Actions

    /// Puts the effect on the clip under the playhead and shows it moving. "No effect" just stops the
    /// video: there is nothing to watch then.
    private func choose(_ kind: EffectKind) {
        saidAll = false
        vm.updateCurrentClip { clip in clip.effect = kind }
        if kind == EffectKind.none {
            vm.pause()
        } else {
            showMoving(kind)
        }
    }

    /// Plays the clip under the playhead once from its start, so she sees the effect move. The play
    /// waits until the preview shows the change (a moment, a few seconds at most): played at once, the
    /// clip would run for a blink without the effect. When she has gone on to something else by then
    /// (another effect, another clip, the Play button, Done), nothing is played.
    private func showMoving(_ kind: EffectKind) {
        guard let clipID = vm.currentClipID, let first = playRange() else { return }
        vm.pause()
        vm.seek(to: first.from)
        Task { @MainActor in
            var tries = 0
            while vm.isBuilding && tries < 60 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                tries += 1
            }
            guard !vm.isPlaying, vm.activeTool == EditorTool.visual, vm.currentClipID == clipID,
                  vm.currentClip?.effect == kind, let range = playRange() else { return }
            vm.play(from: range.from, to: range.to)
        }
    }

    /// The stretch of the finished video that is played to show an effect: the part in which the clip
    /// under the playhead shows alone, after the blend that brings it in and before the blend that
    /// takes it out, so the video starts and rests on a clean picture of this clip.
    /// The playhead never leaves the clip while this plays, so the panel stays on the clip she is
    /// changing. (Played from the very start to the very end of its time, the clip before or after it
    /// would become the one under the playhead, and her next tap would change that one.)
    private func playRange() -> (from: Double, to: Double)? {
        guard let segment = vm.currentSegment else { return nil }
        var from: Double = segment.start + segment.transitionIn + 0.01
        var to: Double = segment.end - segment.transitionOut - 0.05
        if to - from < 1.0 {
            // A short clip: the halves of the two blends in which it already is, or still is, the clip
            // under the playhead are played too (the stretch "Play this part" of Shorten plays).
            from = segment.start + segment.transitionIn / 2 + 0.01
            to = segment.end - segment.transitionOut / 2 - 0.05
        }
        return (from: from, to: max(to, from + 0.1))
    }

    /// Every clip gets the effect of the clip under the playhead. One change, so one Undo takes it back.
    private func useForAll() {
        guard let clip = vm.currentClip else { return }
        let effect: EffectKind = clip.effect
        vm.updateAllClips { item in item.effect = effect }
        saidAll = true
    }

    // MARK: The tile pictures

    /// Changes when another still is needed: another clip, another file, or a new beginning after
    /// shortening. The same rule as the film strip's cards.
    private static func key(for clip: Clip) -> String {
        let start: Double = clip.trimStart.isFinite ? min(max(clip.trimStart, 0), 100_000) : 0
        let tenths: Int = Int((start * 10).rounded())
        return "\(clip.id.uuidString)|\(clip.fileName)|\(tenths)"
    }

    /// Makes the pictures for one clip: its still first, then one effect after another off the main
    /// thread, each shown as soon as it is ready. Ends early when another clip comes under the playhead.
    @MainActor
    private func makePictures(for clip: Clip) async {
        artKey = VisualEffectsPanel.key(for: clip)
        still = nil
        tiles = [:]
        saidAll = false
        let folder: URL = vm.mediaFolder
        // 320 pixels: the very still the film strip holds in memory, so nothing is decoded again.
        let picture: UIImage? = await Thumbnailer.image(for: clip, mediaFolder: folder, sourceTime: nil, maxPixel: 320)
        if Task.isCancelled { return }
        still = picture
        // "No effect" is drawn the same way as the others, so all the tiles have the same colours and
        // the same sharpness. Without a still (its file cannot be read) the tiles are drawn on plain
        // grey, so that none of them waits for ever.
        for kind in VisualEffectsPanel.kinds {
            let made: UIImage? = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                return VisualEffectsTileArt.picture(of: kind, on: picture)
            }.value
            if Task.isCancelled { return }
            if let made {
                tiles[kind] = made
            }
        }
    }
}

// MARK: - The picture of one tile

/// The picture area of a tile: four to three whatever the shape of the clip, the picture cut to fill it.
private struct VisualEffectsTilePicture: View {
    let picture: UIImage?

    private static let shape: CGFloat = 4.0 / 3.0

    var body: some View {
        Theme.bg
            .aspectRatio(VisualEffectsTilePicture.shape, contentMode: .fit)
            .overlay(face)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var face: some View {
        if let shown = picture {
            Image(uiImage: shown)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                // A picture of another shape hangs over the edge before it is cut off: it must not
                // take a touch that is meant for the tile above or below.
                .allowsHitTesting(false)
        } else {
            ProgressView()
                .tint(Theme.accent)
        }
    }
}

// MARK: - Drawing the tile pictures

/// Draws the small pictures of the tiles. Plain Core Image work that keeps nothing: it runs off the
/// main thread.
private enum VisualEffectsTileArt {
    /// The pixels of every tile picture: four to three like the tile, and small, so that all the
    /// effects together are drawn in a moment.
    static let canvasRect: CGRect = CGRect(x: 0, y: 0, width: 240, height: 180)

    /// The clip's still, cut to the shape of a tile, with `kind` drawn on it at a moment at which the
    /// effect looks typical. nil when the picture cannot be made (the tile then keeps the plain still).
    static func picture(of kind: EffectKind, on still: UIImage?) -> UIImage? {
        let rect: CGRect = canvasRect
        let base: CIImage = basePicture(from: still, rect: rect)
        var finished: CIImage = base
        if kind != EffectKind.none {
            let moment: Double = EffectRenderer.posterTime(for: kind)
            let made: CIImage = EffectRenderer.apply(kind, to: base, canvasRect: rect, time: moment,
                                                     clipStart: 0, clipDuration: 4)
            // Whatever the effect did, the tile gets an opaque picture of exactly its own size.
            finished = made.cropped(to: rect).composited(over: base)
        }
        guard let rendered = LookRenderer.context.createCGImage(finished, from: rect) else { return nil }
        return UIImage(cgImage: rendered)
    }

    /// The still scaled to cover `rect` and centred, the way the tile itself cuts a picture: opaque,
    /// its extent exactly `rect`. Without a still (the clip's file cannot be read) a plain dark grey,
    /// on which the effect still shows.
    private static func basePicture(from still: UIImage?, rect: CGRect) -> CIImage {
        // The numbers of Theme.cardHi.
        let flat: CIImage = CIImage(color: CIColor(red: 0.2, green: 0.21, blue: 0.245)).cropped(to: rect)
        guard let still, let source = uprightCGImage(of: still) else { return flat }
        let input: CIImage = CIImage(cgImage: source)
        let extent: CGRect = input.extent
        guard !extent.isInfinite, !extent.isNull, extent.width >= 1, extent.height >= 1 else { return flat }
        let scale: CGFloat = max(rect.width / extent.width, rect.height / extent.height)
        let offsetX: CGFloat = (rect.width - extent.width * scale) / 2 - extent.minX * scale
        let offsetY: CGFloat = (rect.height - extent.height * scale) / 2 - extent.minY * scale
        let move: CGAffineTransform = CGAffineTransform(scaleX: scale, y: scale)
            .concatenating(CGAffineTransform(translationX: offsetX, y: offsetY))
        // Clamped first, so the edge pixels are repeated and no dark hairline shows at an edge.
        return input
            .clampedToExtent()
            .transformed(by: move)
            .cropped(to: rect)
            .composited(over: flat)
    }

    /// The pixels of a UIImage the way it is shown (its orientation flag already applied).
    private static func uprightCGImage(of image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let direct = image.cgImage {
            return direct
        }
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let redrawn = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        return redrawn.cgImage
    }
}
