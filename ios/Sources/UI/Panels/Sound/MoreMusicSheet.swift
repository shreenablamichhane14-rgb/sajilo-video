import SwiftUI
import AVFoundation

// "More music": free songs that are not inside the app. She presses "Get it" once (that needs the
// internet), and from then on the song is on the phone and can be put on any video.
// The songs come from their author's own site and the credit is always on screen: the licence asks for it.

// MARK: - Hearing a song before choosing it

/// Plays one fetched song at a time so it can be heard before it is chosen.
@MainActor
private final class MoreMusicPreviewPlayer: ObservableObject {
    /// The id of the song that is playing now, nil when silent.
    @Published private(set) var playingID: String?

    private var player: AVAudioPlayer?
    private var watcher: Task<Void, Never>?

    /// Starts a song (any other one stops first). False when the file cannot be played.
    func start(id: String, url: URL) -> Bool {
        stop()
        guard let fresh = try? AVAudioPlayer(contentsOf: url) else { return false }
        fresh.numberOfLoops = 0
        fresh.volume = 1
        fresh.prepareToPlay()
        guard fresh.play() else { return false }
        player = fresh
        playingID = id
        // Notice when the song ends by itself, so the button goes back to "Listen".
        watcher = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                if let current = self.player, current.isPlaying { continue }
                self.player = nil
                self.playingID = nil
                return
            }
        }
        return true
    }

    func stop() {
        watcher?.cancel()
        watcher = nil
        player?.stop()
        player = nil
        if playingID != nil { playingID = nil }
    }
}

// MARK: - The screen

struct MoreMusicSheet: View {
    @ObservedObject var vm: EditorViewModel
    /// The one library of the app. It outlives this screen, so a song keeps arriving after Close.
    @StateObject private var library = MusicLibrary.shared
    @StateObject private var preview = MoreMusicPreviewPlayer()

    /// The mood whose songs are shown, nil for all of them.
    @State private var chosenMood: String?
    /// One sentence about something that went wrong, with what to press.
    @State private var note: String?

    private let onClose: () -> Void

    init(vm: EditorViewModel, onClose: @escaping () -> Void) {
        _vm = ObservedObject(wrappedValue: vm)
        self.onClose = onClose
    }

    private var shownTracks: [LibraryTrack] {
        guard let chosenMood else { return library.tracks }
        return library.tracks.filter { $0.mood == chosenMood }
    }

    private var creditText: String {
        T("Songs by \(library.author)\nLicence: \(library.licence)\ncreativecommons.org/licenses/by/4.0",
          "गीतहरू: \(library.author)\nलाइसेन्स: \(library.licence)\ncreativecommons.org/licenses/by/4.0")
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                moodRow
                if let note {
                    MoreMusicNoteRow(text: note, icon: "questionmark.circle", fill: Theme.card, id: "more.message")
                        .padding(.horizontal, Theme.pad)
                        .padding(.bottom, 10)
                }
                trackList
                credit
            }
        }
        .onAppear {
            vm.pause()
            library.refresh()
        }
        .onDisappear {
            preview.stop()
        }
    }

    // MARK: Pieces of the screen

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                Text(T("More music", "थप गीतहरू"))
                    .font(Theme.titleFont)
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("more.title")
                Spacer(minLength: 0)
                BigButton(T("Close", "बन्द गर्नुहोस्"), icon: "xmark", kind: .secondary, id: "more.close") {
                    closeSheet()
                }
                .frame(width: 156)
            }
            Text(T("Needs the internet the first time. After that the song stays on this phone.",
                   "पहिलो पटक इन्टरनेट चाहिन्छ। त्यसपछि गीत यही फोनमा बस्छ।"))
                .font(Theme.smallFont)
                .foregroundColor(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.pad)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    /// One chip per mood. The row scrolls sideways; "All" comes first and shows every song.
    private var moodRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ChoiceChip(MusicLibrary.moodName("all"), isSelected: chosenMood == nil, id: "more.mood.all") {
                    show(mood: nil)
                }
                ForEach(library.moods, id: \.self) { mood in
                    ChoiceChip(MusicLibrary.moodName(mood), isSelected: chosenMood == mood, id: "more.mood." + mood) {
                        show(mood: mood)
                    }
                }
            }
            .padding(.horizontal, Theme.pad)
        }
        .scrollIndicators(.hidden)
        .padding(.bottom, 12)
    }

    private var trackList: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                if library.tracks.isEmpty {
                    MoreMusicNoteRow(text: T("The list of songs could not be opened. Please press Close.",
                                             "गीतहरूको सूची खोल्न सकिएन। \"बन्द गर्नुहोस्\" थिच्नुहोस्।"),
                                     icon: "questionmark.circle", fill: Theme.card, id: "more.empty")
                }
                ForEach(shownTracks) { track in
                    MoreMusicTrackRow(
                        track: track,
                        moodName: MusicLibrary.moodName(track.mood),
                        state: library.state(of: track),
                        isPlaying: preview.playingID == track.id,
                        onGet: { fetch(track) },
                        onListen: { toggleListen(track) },
                        onUse: { use(track) }
                    )
                }
            }
            .padding(.horizontal, Theme.pad)
            .padding(.bottom, 16)
        }
        // A new mood is a new, shorter list: start it from its top.
        .id(chosenMood ?? "all")
    }

    /// The licence asks that the author and the licence are shown, so this line never scrolls away.
    private var credit: some View {
        Text(creditText)
            .font(Theme.toolFont)
            .foregroundColor(Theme.textDim)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.pad)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .background(Theme.bg)
            .accessibilityIdentifier("more.credit")
    }

    // MARK: Actions

    private func closeSheet() {
        preview.stop()
        onClose()
    }

    /// Shows the songs of one mood, or all of them for nil. A song that is playing stops first: its row
    /// (and with it its Stop button) may not be in the new list.
    private func show(mood: String?) {
        preview.stop()
        note = nil
        chosenMood = mood
    }

    /// Fetches the song from the internet. The row shows the waiting line, then the new buttons or the reason.
    private func fetch(_ track: LibraryTrack) {
        note = nil
        let store = library
        Task { @MainActor in
            let arrived = await store.download(track)
            if arrived {
                Haptics.success()
            } else if store.state(of: track) == .failed {
                Haptics.warning()
            }
        }
    }

    private func toggleListen(_ track: LibraryTrack) {
        note = nil
        if preview.playingID == track.id {
            preview.stop()
            return
        }
        vm.pause()
        guard let url = library.localURL(for: track) else {
            songIsGone()
            return
        }
        guard preview.start(id: track.id, url: url) else {
            // A file that cannot be played is of no use: take it away so that "Get it" is offered again.
            library.remove(track)
            Haptics.warning()
            note = T("This song could not be played. Please press \"Get it\" to fetch it again.",
                     "यो गीत बजाउन सकिएन। फेरि ल्याउन \"फोनमा ल्याउनुहोस्\" थिच्नुहोस्।")
            return
        }
    }

    private func use(_ track: LibraryTrack) {
        note = nil
        preview.stop()
        guard let source = library.localURL(for: track) else {
            songIsGone()
            return
        }
        // The video gets its own copy, so it keeps its music whatever happens to the library.
        let file = ProjectStore.shared.newMediaFile(for: vm.project.id, ext: "mp3")
        do {
            try FileManager.default.copyItem(at: source, to: file.url)
        } catch {
            Haptics.warning()
            note = T("I could not put this song on your video. The phone may be full. Please try again.",
                     "यो गीत भिडियोमा राख्न सकिएन। फोन भरिएको हुन सक्छ। फेरि एकपटक थिच्नुहोस्।")
            return
        }
        vm.setMusic(MusicTrack(fileName: file.fileName, title: track.title, volume: keptVolume()))
        Haptics.success()
        onClose()
    }

    private func songIsGone() {
        library.refresh()
        Haptics.warning()
        note = T("This song is not on the phone any more. Please press \"Get it\" again.",
                 "यो गीत अब फोनमा छैन। फेरि \"फोनमा ल्याउनुहोस्\" थिच्नुहोस्।")
    }

    /// A new song keeps the loudness she already set, unless that was silent.
    private func keptVolume() -> Double {
        if let volume = vm.project.music?.volume, volume >= 0.05 { return volume }
        return 0.45
    }
}

// MARK: - Pieces

/// One song: its name, mood and length, and under them the buttons that fit where the song is now.
private struct MoreMusicTrackRow: View {
    let track: LibraryTrack
    let moodName: String
    let state: LibraryTrackState
    let isPlaying: Bool
    let onGet: () -> Void
    let onListen: () -> Void
    let onUse: () -> Void

    private var detail: String {
        if track.seconds >= 1 {
            return moodName + ", " + TimeText.clock(track.seconds)
        }
        return moodName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "music.note")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(Theme.accent)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(Theme.bodyFont.weight(.semibold))
                        .foregroundColor(Theme.text)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(detail)
                        .font(Theme.smallFont)
                        .foregroundColor(Theme.textDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if state == .ready {
                        Text(T("On this phone", "यो फोनमा छ"))
                            .font(Theme.toolFont)
                            .foregroundColor(Theme.good)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 0)
            }
            // One element for the whole name block, so the row can be found by its own identifier.
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("more.track." + track.id)

            controls
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    @ViewBuilder private var controls: some View {
        switch state {
        case .notDownloaded:
            BigButton(T("Get it", "फोनमा ल्याउनुहोस्"), icon: "arrow.down.circle.fill", kind: .secondary,
                      id: "more.get." + track.id, action: onGet)
        case .downloading:
            MoreMusicBusyRow(text: T("Getting it ...", "गीत आउँदैछ ..."), id: "more.get." + track.id)
        case .failed:
            MoreMusicNoteRow(
                text: T("I could not get this song. The phone needs the internet. Please look at the Wi-Fi or the mobile data, then press the button again.",
                        "यो गीत ल्याउन सकिएन। फोनमा इन्टरनेट चाहिन्छ। Wi-Fi वा मोबाइल डाटा खुला छ कि हेरेर फेरि बटन थिच्नुहोस्।"),
                icon: "wifi.slash", fill: Theme.bg, id: "more.failed." + track.id)
            BigButton(T("Try again", "फेरि गर्नुहोस्"), icon: "arrow.down.circle.fill", kind: .secondary,
                      id: "more.get." + track.id, action: onGet)
        case .ready:
            BigButton(isPlaying ? T("Stop", "रोक्नुहोस्") : T("Listen", "सुन्नुहोस्"),
                      icon: isPlaying ? "stop.fill" : "play.fill",
                      kind: isPlaying ? .good : .secondary,
                      id: "more.listen." + track.id, action: onListen)
            BigButton(T("Use this song", "यो गीत राख्नुहोस्"), icon: "checkmark", kind: .primary,
                      id: "more.use." + track.id, action: onUse)
        }
    }
}

/// Shown in place of the "Get it" button while the song is on its way.
private struct MoreMusicBusyRow: View {
    let text: String
    let id: String

    var body: some View {
        HStack(spacing: 14) {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(Theme.accent)
                .scaleEffect(1.3)
                .frame(width: 36, height: 36)
            Text(text)
                .font(Theme.buttonFont)
                .foregroundColor(Theme.text)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4, alignment: .leading)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}

/// One line that says what went wrong and what to press.
private struct MoreMusicNoteRow: View {
    let text: String
    let icon: String
    let fill: Color
    let id: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(Theme.danger)
            Text(text)
                .font(Theme.bodyFont)
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(id)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}
