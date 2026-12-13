import CoreImage
import SwiftUI
import UIKit

// The "Ready-made styles" panel: one tap dresses the whole video (a look, a moving effect, music, words
// at the beginning and at the end, two small stickers, a sound). Every tile shows her own first clip
// dressed in that style, so she sees what it does before she taps. The tile of one style and its
// pictures are also used by the "What is this video for?" question (StartOfferView).

// MARK: - One style as a tile

/// A ready-made style as a big tile: her own picture in that style with the style's emoji in its corner
/// (the emoji alone, large, until the picture is made), its name and one line. The one in use has an
/// orange border.
struct TemplateTile: View {
    let symbol: String
    let title: String
    let line: String
    let isOn: Bool
    let id: String
    /// Her first clip dressed in this style (`TemplateTileArt`). nil while it is made, and when there is
    /// no picture to show: then the emoji stands alone in its place.
    let picture: UIImage?
    let action: () -> Void

    /// How tall the picture is. The emoji alone takes the same room, so a tile keeps its size when its
    /// picture arrives.
    static let pictureHeight: CGFloat = 96

    init(symbol: String, title: String, line: String, isOn: Bool, id: String, picture: UIImage? = nil,
         action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.line = line
        self.isOn = isOn
        self.id = id
        self.picture = picture
        self.action = action
    }

    var body: some View {
        Button(action: {
            Haptics.tap()
            action()
        }) {
            VStack(spacing: 6) {
                face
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
            .padding(.top, 8)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, minHeight: 136, maxHeight: .infinity, alignment: .top)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .strokeBorder(isOn ? Theme.accent : Color.clear, lineWidth: 4)
            )
            // The whole tile takes the touch, and nothing outside it.
            .contentShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }

    /// The picture with the emoji in its corner, or the emoji alone in the middle while there is no
    /// picture. Always as wide as the tile and `pictureHeight` tall.
    private var face: some View {
        Theme.bg
            .frame(maxWidth: .infinity)
            .frame(height: TemplateTile.pictureHeight)
            .overlay(alignment: .center) {
                pictureLayer
            }
            .overlay(alignment: .topLeading) {
                cornerSymbol
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var pictureLayer: some View {
        if let shown = picture {
            Image(uiImage: shown)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                // A picture of another shape hangs over the edge before it is cut off: it must not take
                // a touch that is meant for the tile above or below.
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            Text(symbol)
                .font(.system(size: 40))
        }
    }

    @ViewBuilder
    private var cornerSymbol: some View {
        if picture != nil {
            Text(symbol)
                .font(.system(size: 24))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.bg.opacity(0.7)))
                .padding(6)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - The pictures of the tiles

/// The pictures on the style tiles: her first clip in each style's look with the style's moving effect
/// on it, as it looks at a typical moment. Plain Core Image work on one small still: no project is built
/// for it. The pictures are kept in memory, so the panel shows at once what the first question made.
enum TemplateTileArt {
    /// The pixels of a tile picture: wider than tall, like its place on the tile.
    static let canvasRect: CGRect = CGRect(x: 0, y: 0, width: 320, height: 192)
    /// The still that is asked for: the size the film strip already holds in memory, so nothing is
    /// read or decoded a second time.
    static let stillPixels: CGFloat = 320
    /// The name under which the plain picture of "No style" is kept beside the pictures of the styles.
    static let plainKey: String = "-plain"

    /// Pictures made before, by `key` and the style's id: those of about two first clips (each picture
    /// takes about a quarter of a megabyte).
    private static let shelf: NSCache<NSString, UIImage> = {
        let store = NSCache<NSString, UIImage>()
        store.countLimit = 30
        return store
    }()

    /// Changes when the tiles need other pictures: another first clip, another file, or a new beginning
    /// after shortening. Empty when the video has no clip.
    static func key(for project: Project) -> String {
        guard let first = project.clips.first else { return "" }
        let start: Double = first.trimStart.isFinite ? min(max(first.trimStart, 0), 100_000) : 0
        let tenths: Int = Int((start * 10).rounded())
        return "\(first.id.uuidString)|\(first.fileName)|\(tenths)"
    }

    /// The pictures already made for `key`, by the style's id (and `plainKey`). Nothing is read or drawn,
    /// so a screen can ask while it is being created and come up with its pictures in it.
    static func keptPictures(for key: String) -> [String: UIImage] {
        var found: [String: UIImage] = [:]
        if key.isEmpty { return found }
        var names: [String] = [TemplateTileArt.plainKey]
        for template in TemplateLibrary.all {
            names.append(template.id)
        }
        for name in names {
            if let picture = shelf.object(forKey: TemplateTileArt.shelfName(key, name)) {
                found[name] = picture
            }
        }
        return found
    }

    /// Makes the pictures that are not kept yet for the first clip of `project`, one after another off
    /// the main thread, keeps each one and hands it to `show` as soon as it is ready. With `withPlain`
    /// the plain picture of "No style" comes first. Stops early when the task is cancelled (another clip
    /// became the first, or the screen went away). Makes nothing when the video has no clip or its first
    /// file cannot be read: the tiles keep their emoji.
    @MainActor
    static func makeMissing(for project: Project, mediaFolder: URL, withPlain: Bool,
                            show: (String, UIImage) -> Void) async {
        let key: String = TemplateTileArt.key(for: project)
        if key.isEmpty { return }
        var wanted: [String] = []
        if withPlain {
            wanted.append(TemplateTileArt.plainKey)
        }
        for template in TemplateLibrary.all {
            wanted.append(template.id)
        }
        let kept: [String: UIImage] = TemplateTileArt.keptPictures(for: key)
        let missing: [String] = wanted.filter { kept[$0] == nil }
        if missing.isEmpty { return }
        guard let still = await TemplateTileArt.still(for: project, mediaFolder: mediaFolder) else { return }
        for name in missing {
            if Task.isCancelled { return }
            // nil for `plainKey`: the plain picture.
            let style: VideoTemplate? = TemplateLibrary.template(id: name)
            let made: UIImage? = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                if let chosen = style {
                    return TemplateTileArt.picture(for: chosen, on: still)
                }
                return TemplateTileArt.plainPicture(on: still)
            }.value
            if Task.isCancelled { return }
            if let picture = made {
                shelf.setObject(picture, forKey: TemplateTileArt.shelfName(key, name))
                show(name, picture)
            }
        }
    }

    /// The still of the first clip. nil when the video has no clip or its file cannot be read.
    static func still(for project: Project, mediaFolder: URL) async -> UIImage? {
        guard let first = project.clips.first else { return nil }
        return await Thumbnailer.image(for: first, mediaFolder: mediaFolder, sourceTime: nil,
                                       maxPixel: TemplateTileArt.stillPixels)
    }

    /// The still cut to the shape of a tile, in the style's look, with the style's moving effect on it
    /// at a moment at which the effect looks typical. nil when it cannot be made. Keeps nothing and
    /// touches no screen: safe off the main thread.
    static func picture(for template: VideoTemplate, on still: UIImage) -> UIImage? {
        return TemplateTileArt.dressed(still, filter: template.filter, effect: template.effect)
    }

    /// The still cut to the shape of a tile with nothing on it: the picture of "No style".
    static func plainPicture(on still: UIImage) -> UIImage? {
        return TemplateTileArt.dressed(still, filter: FilterKind.none, effect: EffectKind.none)
    }

    // MARK: Drawing

    private static func shelfName(_ key: String, _ name: String) -> NSString {
        return (key + "#" + name) as NSString
    }

    private static func dressed(_ still: UIImage, filter: FilterKind, effect: EffectKind) -> UIImage? {
        // The look first, on the whole still, the way the Look panel draws its tiles.
        let looked: UIImage = Thumbnailer.apply(filter: filter, to: still)
        guard let source = TemplateTileArt.upright(looked) else { return nil }
        let rect: CGRect = TemplateTileArt.canvasRect
        let input: CIImage = CIImage(cgImage: source)
        let extent: CGRect = input.extent
        guard !extent.isInfinite, !extent.isNull, extent.width >= 1, extent.height >= 1 else { return nil }

        // Scaled to cover the tile and centred. Clamped first, so the edge pixels are repeated and no
        // dark hairline shows at an edge; laid on an opaque ground, so the effect gets the opaque
        // picture of exactly `rect` that it expects.
        let scale: CGFloat = max(rect.width / extent.width, rect.height / extent.height)
        let offsetX: CGFloat = (rect.width - extent.width * scale) / 2 - extent.minX * scale
        let offsetY: CGFloat = (rect.height - extent.height * scale) / 2 - extent.minY * scale
        let move: CGAffineTransform = CGAffineTransform(scaleX: scale, y: scale)
            .concatenating(CGAffineTransform(translationX: offsetX, y: offsetY))
        // The numbers of Theme.bg.
        let ground: CIImage = CIImage(color: CIColor(red: 0.07, green: 0.075, blue: 0.09)).cropped(to: rect)
        let base: CIImage = input
            .clampedToExtent()
            .transformed(by: move)
            .cropped(to: rect)
            .composited(over: ground)

        var finished: CIImage = base
        if effect != EffectKind.none {
            let moment: Double = EffectRenderer.posterTime(for: effect)
            let made: CIImage = EffectRenderer.apply(effect, to: base, canvasRect: rect, time: moment,
                                                     clipStart: 0, clipDuration: 4)
            // Whatever the effect did, the tile gets an opaque picture of exactly its own size.
            finished = made.cropped(to: rect).composited(over: base)
        }
        guard let rendered = LookRenderer.context.createCGImage(finished, from: rect) else { return nil }
        return UIImage(cgImage: rendered)
    }

    /// The pixels of a UIImage the way it is shown (its orientation flag already applied).
    private static func upright(_ image: UIImage) -> CGImage? {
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

// MARK: - The panel

struct TemplatePanel: View {
    @ObservedObject private var vm: EditorViewModel
    /// Which first clip the pictures below were made for (`TemplateTileArt.key`).
    @State private var artKey: String
    /// Her first clip dressed in each style, by the style's id, and plain for "No style"
    /// (`TemplateTileArt.plainKey`). A tile shows its emoji until its picture is here.
    @State private var pictures: [String: UIImage]

    @MainActor
    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
        // Pictures made before, here or on the first question, are there from the first moment.
        let key: String = TemplateTileArt.key(for: vm.project)
        _artKey = State(initialValue: key)
        _pictures = State(initialValue: TemplateTileArt.keptPictures(for: key))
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

    /// The pictures that belong to the clip that is first now. Pictures made for another clip are
    /// never shown, not even for one frame.
    private var shownPictures: [String: UIImage] {
        if artKey == TemplateTileArt.key(for: vm.project) {
            return pictures
        }
        return [:]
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
            .task(id: TemplateTileArt.key(for: vm.project)) {
                await makePictures()
            }
        }
    }

    /// Two columns. The two tiles of a row are equally tall.
    private var grid: some View {
        let rows = tileRows
        let shown = shownPictures
        return VStack(spacing: 10) {
            ForEach(0..<rows.count, id: \.self) { rowIndex in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(0..<rows[rowIndex].count, id: \.self) { column in
                        tile(for: rows[rowIndex][column], shown: shown)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func tile(for template: VideoTemplate?, shown: [String: UIImage]) -> some View {
        if let style = template {
            TemplateTile(symbol: style.symbol,
                         title: T(style.titleEN, style.titleNE),
                         line: T(style.blurbEN, style.blurbNE),
                         isOn: vm.project.templateID == style.id,
                         id: "template." + style.id,
                         picture: shown[style.id],
                         action: { choose(style) })
        } else {
            TemplateTile(symbol: "🚫",
                         title: T("No style", "सजावट नराख्ने"),
                         line: T("Takes the ready-made style away", "तयारी सजावट हटाउँछ"),
                         isOn: vm.project.templateID == nil,
                         id: "template.none",
                         picture: shown[TemplateTileArt.plainKey],
                         action: { chooseNone() })
        }
    }

    // MARK: Pictures

    /// Makes the pictures still missing for the clip that is first now, one after another off the main
    /// thread; each tile shows its own as soon as it is ready. Starts again when another clip becomes
    /// the first.
    @MainActor
    private func makePictures() async {
        let source: Project = vm.project
        let key: String = TemplateTileArt.key(for: source)
        // What is kept already shows at once, also what the other screen made in the meantime.
        var known: [String: UIImage] = key == artKey ? pictures : [:]
        for (name, picture) in TemplateTileArt.keptPictures(for: key) {
            known[name] = picture
        }
        artKey = key
        pictures = known
        await TemplateTileArt.makeMissing(for: source, mediaFolder: vm.mediaFolder, withPlain: true) { name, made in
            // Only while these pictures are still the ones wanted.
            if artKey == key {
                pictures[name] = made
            }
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
