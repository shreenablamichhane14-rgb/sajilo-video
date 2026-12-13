import SwiftUI
import UIKit

// The first thing she sees in a new video: "What is this video for?". One tap and the phone makes the
// whole video: look, music, words, soft changes between the clips, light and colour. The editor lays
// this view over itself until the question is answered or skipped. Everything stays changeable afterwards.
//
// The list of styles scrolls. The two buttons under it ("Just make it nice", "I will do it myself")
// stay where they are, so they are on screen on every phone without looking for them. Every style tile
// shows her own first clip dressed in that style (`TemplateTileArt`), so she sees what each one does.

struct StartOfferView: View {
    @ObservedObject private var vm: EditorViewModel
    /// True while the phone makes the video.
    @State private var isWorking = false
    /// The style used last time, nil when none. Read once when the question appears, so the tiles
    /// keep their places while the phone makes the video.
    @State private var lastID: String?
    /// Which first clip the pictures were made for (`TemplateTileArt.key`).
    @State private var artKey: String
    /// Her first clip dressed in each style, by the style's id. A tile shows its emoji until its
    /// picture is here.
    @State private var pictures: [String: UIImage]

    /// UserDefaults: the id of the style chosen last on this page. Not part of any saved video.
    private static let lastKey = "offer.lastTemplate"

    @MainActor
    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
        _lastID = State(initialValue: StartOfferView.storedLastID())
        let key: String = TemplateTileArt.key(for: vm.project)
        _artKey = State(initialValue: key)
        _pictures = State(initialValue: TemplateTileArt.keptPictures(for: key))
    }

    /// The style used last time. The automated test neither reads nor writes it: the test also runs
    /// on the real phone and must see the fixed order and leave no choice of its own behind.
    private static func storedLastID() -> String? {
        if SampleSeeder.isUITest { return nil }
        return UserDefaults.standard.string(forKey: StartOfferView.lastKey)
    }

    /// The styles two by two. The style used last time comes first.
    private var templateRows: [[VideoTemplate]] {
        var all = TemplateLibrary.all
        if let last = lastID, let found = all.firstIndex(where: { $0.id == last }), found > 0 {
            let favourite = all.remove(at: found)
            all.insert(favourite, at: 0)
        }
        var rows: [[VideoTemplate]] = []
        var index = 0
        while index < all.count {
            let end = min(index + 2, all.count)
            rows.append(Array(all[index..<end]))
            index = end
        }
        return rows
    }

    var body: some View {
        ZStack {
            // Opaque, and nothing under it can be touched.
            Theme.bg
                .ignoresSafeArea()
                .onTapGesture { }
            VStack(spacing: 0) {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        grid
                    }
                    .padding(.horizontal, Theme.pad)
                    .padding(.top, 18)
                    .padding(.bottom, 20)
                }
                .task(id: TemplateTileArt.key(for: vm.project)) {
                    await makePictures()
                }
                bottomButtons
            }
            .allowsHitTesting(!isWorking)
            if isWorking {
                LoadingOverlay(T("Making your video ...", "तपाईंको भिडियो बनाउँदैछु ..."))
            }
        }
    }

    // MARK: Pieces of the screen

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(T("What is this video for?", "यो भिडियो केको लागि हो?"))
                .font(Theme.titleFont)
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("offer.title")
            Text(T("I will make it for you. You can change anything afterwards.",
                   "म बनाइदिन्छु। पछि जे पनि फेर्न सकिन्छ।"))
                .font(Theme.bodyFont)
                .foregroundColor(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Two columns. The two tiles of a row are equally tall. A last tile alone takes the whole width.
    /// The style used last time is the first tile, with the orange border and its own line.
    private var grid: some View {
        let rows = templateRows
        let last = lastID
        // Pictures made for another clip are never shown, not even for one frame.
        let shown: [String: UIImage] = artKey == TemplateTileArt.key(for: vm.project) ? pictures : [:]
        return VStack(spacing: 10) {
            ForEach(0..<rows.count, id: \.self) { rowIndex in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(rows[rowIndex]) { template in
                        TemplateTile(symbol: template.symbol,
                                     title: T(template.titleEN, template.titleNE),
                                     line: template.id == last
                                         ? T("The same as last time", "अघिल्लो पटक जस्तै")
                                         : T(template.blurbEN, template.blurbNE),
                                     isOn: template.id == last,
                                     id: "offer.template." + template.id,
                                     picture: shown[template.id],
                                     action: { make(with: template) })
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var bottomButtons: some View {
        VStack(spacing: 10) {
            Text(T("Push the list up to see more.", "अरू हेर्न औँलाले माथि सार्नुहोस्।"))
                .font(Theme.smallFont)
                .foregroundColor(Theme.textDim)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)

            Button(action: {
                Haptics.tap()
                make(with: nil)
            }) {
                HStack(spacing: 14) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 32, weight: .bold))
                    Text(T("Just make it nice", "आफैँ राम्रो बनाइदिनुहोस्"))
                        .font(Theme.headFont)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                }
                .foregroundColor(Theme.onAccent)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 84)
                .background(Theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityIdentifier("offer.auto")

            BigButton(T("I will do it myself", "म आफैँ गर्छु"), kind: .secondary, id: "offer.skip") {
                skip()
            }
        }
        .padding(.horizontal, Theme.pad)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background(Theme.card.ignoresSafeArea(.container, edges: .bottom))
    }

    // MARK: Pictures

    /// Makes the pictures of the style tiles from her first clip, one after another off the main thread;
    /// each tile shows its own as soon as it is ready. They are kept, so the Styles panel shows them at once.
    @MainActor
    private func makePictures() async {
        let source: Project = vm.project
        let key: String = TemplateTileArt.key(for: source)
        var known: [String: UIImage] = key == artKey ? pictures : [:]
        for (name, picture) in TemplateTileArt.keptPictures(for: key) {
            known[name] = picture
        }
        artKey = key
        pictures = known
        await TemplateTileArt.makeMissing(for: source, mediaFolder: vm.mediaFolder, withPlain: false) { name, made in
            // Only while these pictures are still the ones wanted.
            if artKey == key {
                pictures[name] = made
            }
        }
    }

    // MARK: Actions

    /// Makes the whole video with a ready-made style (nil: the plain nice look), then plays it from the beginning.
    private func make(with template: VideoTemplate?) {
        guard !isWorking else { return }
        // Remembered for the next new video. "Just make it nice" stores nothing, and neither does the test.
        if let chosen = template, !SampleSeeder.isUITest {
            UserDefaults.standard.set(chosen.id, forKey: StartOfferView.lastKey)
        }
        isWorking = true
        vm.pause()
        let source = vm.project
        let folder = vm.mediaFolder
        let started = Date()
        Task { @MainActor in
            let made = await AutoDirector.makeBeautiful(source, template: template, mediaFolder: folder)
            // A short video is ready in an instant: the words stay long enough to be read.
            let left = 0.7 - Date().timeIntervalSince(started)
            if left > 0 {
                try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000))
            }
            // `made` already says that the question is answered, so the editor takes this view away.
            vm.apply { p in p = made }
            isWorking = false
            Haptics.success()
            // vm.seek(to: 0) and vm.play(), as soon as the preview shows the new video.
            TemplatePreview.playFromStart(vm)
        }
    }

    /// "I will do it myself": the video stays as it is and the editor opens.
    private func skip() {
        guard !isWorking else { return }
        vm.apply { p in p.startOfferDone = true }
    }
}
