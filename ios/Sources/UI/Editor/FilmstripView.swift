import SwiftUI
import UIKit

/// The row of clip cards under the preview. The clip under the playhead has an orange border and the
/// row keeps it in view. Tapping a card moves the playhead to that clip. "Add" stands at the right
/// end, outside the row that scrolls, so it is on screen however many clips there are.
struct FilmstripView: View {
    @ObservedObject var vm: EditorViewModel
    let onAdd: () -> Void

    init(vm: EditorViewModel, onAdd: @escaping () -> Void) {
        _vm = ObservedObject(wrappedValue: vm)
        self.onAdd = onAdd
    }

    var body: some View {
        HStack(spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(vm.project.clips) { clip in
                            card(for: clip)
                                .id(clip.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .onChange(of: vm.currentClipID) { newID in
                    guard let target = newID else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
                .onAppear {
                    if let target = vm.currentClipID {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }
            addCard
        }
        .padding(.trailing, 8)
    }

    private func card(for clip: Clip) -> some View {
        let index = vm.project.clipIndex(id: clip.id) ?? 0
        let clipID = clip.id
        return FilmstripCard(clip: clip,
                             index: index,
                             isCurrent: vm.currentClipID == clipID,
                             mediaFolder: vm.mediaFolder,
                             onTap: { vm.selectClip(clipID) })
    }

    private var addCard: some View {
        Button(action: {
            Haptics.tap()
            onAdd()
        }) {
            VStack(spacing: 2) {
                Image(systemName: "plus")
                    .font(.system(size: 26, weight: .bold))
                    .frame(height: 30)
                Text(T("Add", "थप्नुहोस्"))
                    .font(Theme.toolFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(Theme.accent)
            .padding(.horizontal, 4)
            .frame(width: 84, height: FilmstripCard.height)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier("editor.add")
    }
}

/// One clip: its picture, its length and a small photo or video sign.
private struct FilmstripCard: View {
    static let width: CGFloat = 104
    static let height: CGFloat = 76

    let clip: Clip
    let index: Int
    let isCurrent: Bool
    let mediaFolder: URL
    let onTap: () -> Void

    var body: some View {
        Button(action: {
            Haptics.tap()
            onTap()
        }) {
            ZStack(alignment: .bottomTrailing) {
                FilmstripPicture(clip: clip, mediaFolder: mediaFolder)
                    .frame(width: FilmstripCard.width, height: FilmstripCard.height)
                    .clipped()
                lengthBadge
            }
            .frame(width: FilmstripCard.width, height: FilmstripCard.height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isCurrent ? Theme.accent : Color.clear, lineWidth: 5)
            )
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(T("Clip", "टुक्रा") + " \(index + 1)")
        .accessibilityIdentifier("clip.\(index)")
    }

    private var lengthBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: clip.kind == ClipKind.photo ? "photo.on.rectangle" : "video.fill")
                .font(.system(size: 13, weight: .bold))
            // A piece under one second would read "0:00", as if it had no length: it reads "0:01".
            // (The exact "0.7 seconds" is in the Speed and Shorten panels; here the words would not fit.)
            Text(TimeText.clock(max(clip.playDuration, 1)))
                .font(Theme.toolFont.monospacedDigit())
                .lineLimit(1)
        }
        .foregroundColor(Color.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Color.black.opacity(0.68))
        .clipShape(Capsule())
        .padding(5)
    }
}

/// Loads the clip's still picture off the main thread and shows it once it is there. A still that
/// is in memory already is in the card from the start, so the row does not blink grey when a tool
/// opens or closes and the cards are made anew.
private struct FilmstripPicture: View {
    let clip: Clip
    let mediaFolder: URL
    @State private var picture: UIImage?

    init(clip: Clip, mediaFolder: URL) {
        self.clip = clip
        self.mediaFolder = mediaFolder
        // A read of the memory cache only: nothing is decoded here.
        _picture = State(initialValue: Thumbnailer.cached(for: clip, mediaFolder: mediaFolder, maxPixel: 320))
    }

    /// Changes when another still is needed: another file, or a new beginning after shortening.
    private var loadKey: String {
        clip.id.uuidString + "|" + clip.fileName + "|" + String(Int((clip.trimStart * 10).rounded()))
    }

    var body: some View {
        ZStack {
            Theme.cardHi
            if let shown = picture {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFill()
            }
        }
        .task(id: loadKey) {
            let loaded = await Thumbnailer.image(for: clip, mediaFolder: mediaFolder, sourceTime: nil, maxPixel: 320)
            if !Task.isCancelled {
                picture = loaded
            }
        }
    }
}
