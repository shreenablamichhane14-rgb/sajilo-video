import SwiftUI
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers

// The "Music" panel: the tunes that ship with the app (each can be heard first), the sound of one of
// her own videos, or a song from the Files app. When music is set: its name, how loud, where the song
// starts (5 seconds a press), whether it comes in softly, and Remove.

// MARK: - Hearing a tune before choosing it

/// Plays one built-in tune at a time so it can be heard before it is chosen.
@MainActor
private final class MusicPreviewPlayer: ObservableObject {
    /// The id of the tune that is playing now, nil when silent.
    @Published private(set) var playingID: String?

    private var player: AVAudioPlayer?
    private var watcher: Task<Void, Never>?

    /// Starts a tune (any other one stops first). False when the file cannot be played.
    func start(id: String, url: URL) -> Bool {
        stop()
        guard let fresh = try? AVAudioPlayer(contentsOf: url) else { return false }
        fresh.numberOfLoops = 0
        fresh.volume = 1
        fresh.prepareToPlay()
        guard fresh.play() else { return false }
        player = fresh
        playingID = id
        // Notice when the tune ends by itself, so the button goes back to "Listen".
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

// MARK: - The panel

struct MusicPanel: View {
    @ObservedObject var vm: EditorViewModel
    @StateObject private var importer = MediaImporter()
    @StateObject private var preview = MusicPreviewPlayer()

    @State private var pickedVideo: PhotosPickerItem?
    @State private var showFiles = false
    @State private var isImporting = false
    @State private var note: String?
    @State private var noteIsProblem = false
    @State private var scrollTick = 0
    @State private var showMore = false
    /// The music that was on the video when "More music" was opened, to tell afterwards whether she chose a song.
    @State private var musicBeforeMore: MusicTrack?
    /// Her own song file whose length has been measured, nil when none was measured yet.
    @State private var measuredSongFile: String?
    /// The length of that file in seconds, 0 when it could not be read.
    @State private var measuredSongLength: Double = 0

    /// One press moves the place where the song starts by this many seconds.
    private static let startStep: Double = 5
    /// "Start the song softly": the song comes in over this many seconds.
    private static let softStartSeconds: Double = 2.0

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    private var busy: Bool { isImporting || importer.isWorking }

    var body: some View {
        PanelScaffold(
            title: T("Music", "गीत"),
            hint: T("Choose a tune. Press Listen to hear it first.",
                    "एउटा धुन छान्नुहोस्। पहिले सुन्न \"सुन्नुहोस्\" थिच्नुहोस्।"),
            onDone: {
                preview.stop()
                vm.closeTool()
            }
        ) {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 14) {
                        if busy {
                            MusicBusyRow(text: T("Getting the sound ready. Please wait.",
                                                 "आवाज तयार हुँदैछ। एकछिन पर्खनुहोस्।"))
                        }
                        if let note {
                            MusicNoteRow(text: note, isProblem: noteIsProblem)
                        }
                        if let track = vm.project.music {
                            currentCard(track)
                        }
                        tuneList
                        moreMusicButton
                        ownSoundButtons
                    }
                    .padding(.bottom, 12)
                    .id("music.top")
                }
                .onChange(of: scrollTick) { _ in
                    withAnimation {
                        proxy.scrollTo("music.top", anchor: .top)
                    }
                }
            }
        }
        .onChange(of: pickedVideo) { item in
            guard let item else { return }
            pickedVideo = nil
            importVideoSound(item)
        }
        .onChange(of: vm.isPlaying) { playing in
            // The video and a tune preview never play on top of each other.
            if playing { preview.stop() }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [UTType.audio],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    importSongFile(url)
                }
            case .failure:
                showNote(T("I could not open that song. Please choose another one.",
                           "त्यो गीत खोल्न सकिएन। अर्को गीत छान्नुहोस्।"), isProblem: true)
            }
        }
        .fullScreenCover(isPresented: $showMore) {
            MoreMusicSheet(vm: vm, onClose: {
                showMore = false
                if vm.project.music != musicBeforeMore {
                    // She chose a song there. Say so, and go to the top where its name and loudness are.
                    musicBeforeMore = vm.project.music
                    showNote(T("This song is now on your video. Press Play to hear it.",
                               "यो गीत अब तपाईंको भिडियोमा छ। सुन्न \"चलाउनुहोस्\" थिच्नुहोस्।"), isProblem: false)
                }
            })
        }
        .onDisappear {
            preview.stop()
        }
        .task(id: ownSongFile) {
            // The length of her own song says how late it may start. Measured once for each file.
            let name: String = ownSongFile
            guard !name.isEmpty, measuredSongFile != name else { return }
            let seconds: Double = await MediaProbe.duration(of: vm.mediaFolder.appendingPathComponent(name))
            if !Task.isCancelled {
                measuredSongLength = seconds
                measuredSongFile = name
            }
        }
    }

    // MARK: More songs from the free library

    private var moreMusicButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(T("Want other songs?", "अरू गीत चाहियो?"))
                .font(Theme.bodyFont.weight(.semibold))
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            BigButton(T("More music", "थप गीतहरू"), icon: "square.and.arrow.down", kind: .primary, id: "music.more") {
                preview.stop()
                vm.pause()
                musicBeforeMore = vm.project.music
                showMore = true
            }
        }
        .disabled(busy)
        .opacity(busy ? 0.5 : 1)
    }

    // MARK: The music that is on the video now

    private func currentCard(_ track: MusicTrack) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "music.note")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("Music on this video", "यो भिडियोमा राखिएको गीत"))
                        .font(Theme.smallFont)
                        .foregroundColor(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(displayName(track))
                        .font(Theme.bodyFont.weight(.semibold))
                        .foregroundColor(Theme.text)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .accessibilityIdentifier("music.current")
                }
                Spacer(minLength: 0)
            }
            StepSlider(T("How loud", "आवाज कति ठूलो"), value: volumeBinding, range: 0...1, step: 0.1,
                       valueText: volumeText, id: "music.volume")
            startRow(track)
            MusicSoftStartButton(isOn: track.fadeIn > 0.05, action: { toggleSoftStart() })
            QuietDangerButton(T("Remove music", "गीत हटाउनुहोस्"), icon: "trash", id: "music.remove") {
                removeMusic()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }

    // MARK: Where the song starts

    /// "Where the song starts": a button that moves the place 5 seconds earlier, the place itself, a
    /// button that moves it 5 seconds later, and one sentence that says what the number means.
    private func startRow(_ track: MusicTrack) -> some View {
        let step: Int = Int(MusicPanel.startStep)
        let offset: Double = startOffset(of: track)
        let length: Double? = songLength(track)
        let latest: Double = max((length ?? 0) - MusicPanel.startStep, 0)
        let canEarlier: Bool = offset > 0.001
        let canLater: Bool = offset < latest - 0.001
        return VStack(alignment: .leading, spacing: 8) {
            Text(T("Where the song starts", "गीत कहाँबाट सुरु गर्ने"))
                .font(Theme.bodyFont)
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                MusicStartStepButton(title: T("\(step) seconds earlier", "\(step) सेकेन्ड अघि"),
                                     icon: "minus",
                                     canPress: canEarlier,
                                     id: "music.start.minus",
                                     action: { moveStart(by: -MusicPanel.startStep) })
                Text(TimeText.clock(offset))
                    .font(Theme.headFont.monospacedDigit())
                    .foregroundColor(Theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(minWidth: 62)
                    .accessibilityIdentifier("music.start.value")
                MusicStartStepButton(title: T("\(step) seconds later", "\(step) सेकेन्ड पछि"),
                                     icon: "plus",
                                     canPress: canLater,
                                     id: "music.start.plus",
                                     action: { moveStart(by: MusicPanel.startStep) })
            }
            // The two buttons are as tall as the taller one.
            .fixedSize(horizontal: false, vertical: true)
            Text(startLine(offset: offset, length: length))
                .font(Theme.smallFont)
                .foregroundColor(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The seconds skipped at the start of the song as a number that can be worked with: never below 0.
    private func startOffset(of track: MusicTrack) -> Double {
        return track.startOffset.isFinite ? min(max(track.startOffset, 0), 360_000) : 0
    }

    /// One plain sentence under the two buttons: what the number between them means.
    private func startLine(offset: Double, length: Double?) -> String {
        let skipped: Int = Int(offset.rounded())
        if skipped <= 0 {
            if let known = length, known <= MusicPanel.startStep {
                return T("This song is too short to start later.", "यो गीत छोटो भएकाले पछिबाट सुरु गर्न मिल्दैन।")
            }
            return T("The song plays from its beginning.", "गीत सुरुदेखि नै बज्छ।")
        }
        if skipped == 1 {
            return T("The first second of the song is left out.", "गीतको सुरुको 1 सेकेन्ड छोडिन्छ।")
        }
        return T("The first \(skipped) seconds of the song are left out.",
                 "गीतको सुरुको \(skipped) सेकेन्ड छोडिन्छ।")
    }

    /// Her own song file that is on the video, "" for a tune that ships with the app and for no music.
    private var ownSongFile: String {
        guard let track = vm.project.music else { return "" }
        if let id = track.builtInID, BuiltInMusic.tune(id: id) != nil { return "" }
        return track.fileName ?? ""
    }

    /// The length of the song on the video in seconds. nil while her own file is still being measured.
    private func songLength(_ track: MusicTrack) -> Double? {
        if let id = track.builtInID, let tune = BuiltInMusic.tune(id: id) {
            return tune.duration
        }
        if let name = track.fileName, !name.isEmpty, measuredSongFile == name {
            return measuredSongLength
        }
        return nil
    }

    private var volumeBinding: Binding<Double> {
        Binding(
            get: { vm.project.music?.volume ?? 0.45 },
            set: { newValue in
                vm.updateMusic(coalesce: "music.volume") { $0.volume = newValue }
            }
        )
    }

    private var volumeText: String {
        let volume = vm.project.music?.volume ?? 0.45
        return "\(Int((volume * 100).rounded()))%"
    }

    private func displayName(_ track: MusicTrack) -> String {
        if let id = track.builtInID, let tune = BuiltInMusic.tune(id: id) {
            return T(tune.titleEN, tune.titleNE)
        }
        let cleaned = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? T("My song", "मेरो गीत") : cleaned
    }

    // MARK: The tunes that ship with the app

    private var tuneList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(T("Tunes that come with the app", "एपमै भएका धुनहरू"))
                .font(Theme.bodyFont.weight(.semibold))
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(BuiltInMusic.all) { tune in
                MusicTuneRow(
                    tuneID: tune.id,
                    title: T(tune.titleEN, tune.titleNE),
                    isChosen: vm.project.music?.builtInID == tune.id,
                    isPlaying: preview.playingID == tune.id,
                    onChoose: { choose(tune) },
                    onPreview: { togglePreview(tune) }
                )
            }
        }
    }

    // MARK: Her own sound

    private var ownSoundButtons: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(T("Or use your own", "वा आफ्नै गीत राख्नुहोस्"))
                .font(Theme.bodyFont.weight(.semibold))
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            PhotosPicker(selection: $pickedVideo, matching: .videos, preferredItemEncoding: .current) {
                MusicWideLabel(title: T("Use the sound of one of my videos", "मेरो एउटा भिडियोको आवाज राख्नुहोस्"),
                               icon: "video.fill")
            }
            .accessibilityIdentifier("music.fromVideo")
            BigButton(T("Choose a song from Files", "Files बाट गीत छान्नुहोस्"), icon: "music.note",
                      kind: .secondary, id: "music.fromFiles") {
                preview.stop()
                vm.pause()
                showFiles = true
            }
        }
        .disabled(busy)
        .opacity(busy ? 0.5 : 1)
    }

    // MARK: Actions

    private func choose(_ tune: BuiltInTune) {
        preview.stop()
        let hadMusic = vm.project.music != nil
        vm.setMusic(MusicTrack(builtInID: tune.id, title: T(tune.titleEN, tune.titleNE), volume: keptVolume(),
                               fadeIn: keptFadeIn()))
        note = nil
        if !hadMusic {
            // The card with the name and the loudness appears at the top: show it.
            showNote(T("This tune is now on your video. Press play to hear it.",
                       "यो धुन अब तपाईंको भिडियोमा छ। सुन्न \"चलाउनुहोस्\" थिच्नुहोस्।"), isProblem: false)
        }
    }

    private func togglePreview(_ tune: BuiltInTune) {
        if preview.playingID == tune.id {
            preview.stop()
            return
        }
        vm.pause()
        guard let url = BuiltInMusic.url(forID: tune.id), preview.start(id: tune.id, url: url) else {
            showNote(T("This tune could not be played. Please try another one.",
                       "यो धुन बजाउन सकिएन। अर्को धुन छान्नुहोस्।"), isProblem: true)
            return
        }
    }

    private func removeMusic() {
        preview.stop()
        vm.setMusic(nil)
        showNote(T("The music is removed. You can choose one again below.",
                   "गीत हटाइयो। फेरि राख्न मन भए तलबाट छान्नुहोस्।"), isProblem: false)
    }

    /// A new tune keeps the loudness she already set, unless that was silent.
    private func keptVolume() -> Double {
        if let volume = vm.project.music?.volume, volume >= 0.05 { return volume }
        return 0.45
    }

    /// A new tune comes in the way she chose for the one before it: softly or at once.
    private func keptFadeIn() -> Double {
        return vm.project.music?.fadeIn ?? 0
    }

    /// Moves the place where the song starts by `seconds` (earlier when negative), never before the
    /// beginning of the song and never into its last 5 seconds. Then the video plays from its beginning
    /// as soon as the preview has the change, so she hears where the song starts now.
    private func moveStart(by seconds: Double) {
        guard let track = vm.project.music else { return }
        let now: Double = startOffset(of: track)
        // While the length of her own song is still being measured the start can only go earlier.
        var latest: Double = now
        if let length = songLength(track) {
            latest = max(length - MusicPanel.startStep, 0)
        }
        var wanted: Double = now + seconds
        if seconds > 0 {
            wanted = min(wanted, latest)
            if wanted <= now + 0.001 { return }
        } else {
            wanted = max(wanted, 0)
            if wanted >= now - 0.001 { return }
        }
        preview.stop()
        let place: Double = wanted
        vm.updateMusic { $0.startOffset = place }
        TemplatePreview.playFromStart(vm)
    }

    /// Switches between the song coming in softly and the song starting at once, then plays the video
    /// from its beginning so she hears the difference.
    private func toggleSoftStart() {
        guard let track = vm.project.music else { return }
        let seconds: Double = track.fadeIn > 0.05 ? 0 : MusicPanel.softStartSeconds
        preview.stop()
        vm.updateMusic { $0.fadeIn = seconds }
        TemplatePreview.playFromStart(vm)
    }

    private func showNote(_ text: String, isProblem: Bool) {
        note = text
        noteIsProblem = isProblem
        scrollTick += 1
    }

    private func importVideoSound(_ item: PhotosPickerItem) {
        guard !busy else { return }
        preview.stop()
        vm.pause()
        note = nil
        isImporting = true
        // The waiting row is at the top and her buttons are at the bottom: glide up to it at once.
        scrollTick += 1
        let worker = importer
        let projectID = vm.project.id
        Task { @MainActor in
            let sound = await worker.importSound(fromVideo: item, projectID: projectID)
            isImporting = false
            useImported(sound, problem: T(
                "I could not take the sound from that video. Maybe it has no sound. Please choose another video.",
                "त्यो भिडियोबाट आवाज लिन सकिएन। त्यसमा आवाज नहुन सक्छ। अर्को भिडियो छान्नुहोस्।"))
        }
    }

    private func importSongFile(_ url: URL) {
        guard !busy else { return }
        preview.stop()
        vm.pause()
        note = nil
        isImporting = true
        // The waiting row is at the top and her buttons are at the bottom: glide up to it at once.
        scrollTick += 1
        let worker = importer
        let projectID = vm.project.id
        Task { @MainActor in
            // A file from the Files app may only be read between these two calls.
            let scoped = url.startAccessingSecurityScopedResource()
            let sound = await worker.importAudioFile(at: url, projectID: projectID)
            if scoped { url.stopAccessingSecurityScopedResource() }
            isImporting = false
            useImported(sound, problem: T("I could not use that song. Please choose another one.",
                                          "त्यो गीत राख्न सकिएन। अर्को गीत छान्नुहोस्।"))
        }
    }

    private func useImported(_ sound: ImportedSound?, problem: String) {
        guard let sound else {
            Haptics.warning()
            showNote(problem, isProblem: true)
            return
        }
        let cleaned = sound.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = cleaned.isEmpty ? T("My song", "मेरो गीत") : cleaned
        vm.setMusic(MusicTrack(fileName: sound.fileName, title: title, volume: keptVolume(),
                               fadeIn: keptFadeIn()))
        Haptics.success()
        showNote(T("This sound is now on your video. Press play to hear it.",
                   "यो आवाज अब तपाईंको भिडियोमा छ। सुन्न \"चलाउनुहोस्\" थिच्नुहोस्।"), isProblem: false)
    }
}

// MARK: - Pieces

/// One built-in tune: a wide button that puts it on the video and a Listen / Stop button beside it.
private struct MusicTuneRow: View {
    let tuneID: String
    let title: String
    let isChosen: Bool
    let isPlaying: Bool
    let onChoose: () -> Void
    let onPreview: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: { Haptics.tap(); onChoose() }) {
                HStack(spacing: 10) {
                    Image(systemName: isChosen ? "checkmark" : "music.note")
                        .font(.system(size: 24, weight: .bold))
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(Theme.bodyFont.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        Text(isChosen ? T("On your video", "भिडियोमा राखिएको छ") : T("Press to use", "राख्न थिच्नुहोस्"))
                            .font(Theme.toolFont)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundColor(isChosen ? Theme.onAccent : Theme.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                .background(isChosen ? Theme.accent : Theme.cardHi)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityIdentifier("music.tune.\(tuneID)")

            Button(action: { Haptics.tap(); onPreview() }) {
                VStack(spacing: 4) {
                    Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .frame(height: 28)
                    Text(isPlaying ? T("Stop", "रोक्नुहोस्") : T("Listen", "सुन्नुहोस्"))
                        .font(Theme.toolFont)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundColor(isPlaying ? Theme.onAccent : Theme.text)
                .padding(.horizontal, 6)
                .frame(width: 100)
                .frame(minHeight: 72)
                .background(isPlaying ? Theme.good : Theme.cardHi)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityIdentifier("music.preview.\(tuneID)")
        }
    }
}

/// One of the two buttons that move the place where the song starts: a sign with its words under it.
/// At its limit it is dimmed and does nothing.
private struct MusicStartStepButton: View {
    let title: String
    let icon: String
    let canPress: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .bold))
                    .frame(height: 28)
                Text(title)
                    .font(Theme.toolFont)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .foregroundColor(Theme.text)
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 76, maxHeight: .infinity)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!canPress)
        .opacity(canPress ? 1 : 0.5)
        .accessibilityIdentifier(id)
    }
}

/// "Start the song softly": one wide button. Its second line says in plain words whether it is on or
/// off and what a press does. On, it is orange with a tick, like the tune that is on the video.
private struct MusicSoftStartButton: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            HStack(spacing: 10) {
                Image(systemName: isOn ? "checkmark" : "speaker.wave.2.fill")
                    .font(.system(size: 24, weight: .bold))
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("Start the song softly", "गीत सानो आवाजबाट बिस्तारै सुरु गर्ने"))
                        .font(Theme.bodyFont.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(isOn ? T("On. Press to turn it off.", "खुला छ। बन्द गर्न थिच्नुहोस्।")
                              : T("Off. Press to turn it on.", "बन्द छ। खोल्न थिच्नुहोस्।"))
                        .font(Theme.toolFont)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
            .foregroundColor(isOn ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .background(isOn ? Theme.accent : Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier("music.softStart")
    }
}

/// The look of a wide secondary button, for the photo picker (which brings its own button).
private struct MusicWideLabel: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .bold))
            Text(title)
                .font(Theme.buttonFont)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .foregroundColor(Theme.text)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4)
        .background(Theme.cardHi)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

/// Shown while a sound is being copied in.
private struct MusicBusyRow: View {
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(Theme.accent)
                .scaleEffect(1.3)
                .frame(width: 36, height: 36)
            Text(text)
                .font(Theme.bodyFont)
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: Theme.minTap, alignment: .leading)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .accessibilityIdentifier("music.busy")
    }
}

/// One line that says what just happened, or what went wrong and what to press.
private struct MusicNoteRow: View {
    let text: String
    let isProblem: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isProblem ? "questionmark.circle" : "checkmark")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(isProblem ? Theme.danger : Theme.good)
            Text(text)
                .font(Theme.bodyFont)
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("music.message")
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}
