import SwiftUI
import AVFoundation
import UIKit

// The "My voice" panel: she presses one of two big buttons, sees 3, 2, 1, and then talks while the video
// plays without its sound, so the microphone hears only her. What she says is laid over the video a little
// louder than normal. The video's own sound and the music get quieter for the seconds she talks: the
// sound mix does that by itself (CompositionBuilder), nothing in the project is changed for it.
// Recording again at the same place replaces the earlier try.
// Her recordings are listed with Listen and Delete, and one slider sets how loud all of them are.

// MARK: - The recorder

private enum VoicePhase {
    case idle, asking, counting, recording, saving
}

/// A finished recording: its file in the media folder and where in the video it began.
private struct VoiceTake {
    let fileName: String
    let url: URL
    let start: Double
    /// Seconds recorded, as the recorder itself counted them when it was stopped. 0 when it could not
    /// say (it had already stopped by itself): the file is measured then.
    var length: Double
}

/// Seconds recorded so far. Its own object so only the small time line redraws while she talks.
private final class VoiceMeter: ObservableObject {
    @Published var seconds: Double = 0
}

/// Owns the AVAudioRecorder. Everything here runs on the main actor.
@MainActor
private final class VoiceRecorderBox: ObservableObject {
    @Published private(set) var phase: VoicePhase = .idle
    /// The number shown while she gets ready: 3, then 2, then 1.
    @Published private(set) var countdown: Int = 3
    /// Goes up by one when the phone takes the microphone away in the middle of a recording (a call,
    /// for example). The panel then ends the recording and keeps what was said so far.
    @Published private(set) var micLost: Int = 0
    let meter = VoiceMeter()

    private var recorder: AVAudioRecorder?
    /// The empty file of a recording that is ready but has not started yet.
    private var readyFile: (fileName: String, url: URL)?
    private var take: VoiceTake?
    private var meterTask: Task<Void, Never>?
    /// Tells one 3, 2, 1 from the next, so one that was stopped can never start a recording.
    private var countdownRun: Int = 0

    /// True once the panel has gone away: a pending start must then not begin recording.
    private(set) var isAbandoned = false

    func markAsking() {
        isAbandoned = false
        phase = .asking
    }

    func abandon() {
        isAbandoned = true
    }

    /// Back to the start state (after saving, a refusal or a failure).
    func settle() {
        phase = .idle
    }

    /// Asks for the microphone. The system answers on another queue; the await brings us back to the main actor.
    func askPermission() async -> Bool {
        let allowed: Bool = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
        return allowed
    }

    /// Makes the microphone and a new .m4a in the project's media folder ready, before the 3, 2, 1.
    /// False when the microphone cannot be used (for example on the simulator); the phase is then idle again.
    func prepare(projectID: UUID) -> Bool {
        discardReady()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
        } catch {
            phase = .idle
            return false
        }
        // Without this the phone silences every tick in the hand while the microphone records, so the
        // Stop button would feel dead.
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        guard session.isInputAvailable else {
            phase = .idle
            return false
        }
        let file = ProjectStore.shared.newMediaFile(for: projectID, ext: "m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        guard let fresh = try? AVAudioRecorder(url: file.url, settings: settings) else {
            phase = .idle
            return false
        }
        guard fresh.prepareToRecord() else {
            fresh.stop()
            try? FileManager.default.removeItem(at: file.url)
            phase = .idle
            return false
        }
        recorder = fresh
        readyFile = file
        return true
    }

    /// Shows 3, 2, 1, one second each, with a tick in the hand for each number (felt before the
    /// microphone records, so nothing lands in the take). True when it ran to the end, false when it
    /// was stopped on the way.
    func runCountdown() async -> Bool {
        countdownRun += 1
        let run = countdownRun
        var left = 3
        countdown = left
        phase = .counting
        Haptics.tap()
        while left > 0 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard phase == .counting, run == countdownRun else { return false }
            left -= 1
            if left > 0 { countdown = left; Haptics.tap() }
        }
        return true
    }

    /// Calls the recording off before it began. Nothing is kept.
    func cancelCountdown() {
        guard phase == .counting else { return }
        countdownRun += 1
        discardReady()
        phase = .idle
    }

    /// Starts the recording that `prepare` made ready. `start` is where in the video it begins.
    /// False when the microphone would not start; the phase is then idle again.
    func startRecording(at start: Double) -> Bool {
        guard let ready = recorder, let file = readyFile, ready.record() else {
            discardReady()
            phase = .idle
            return false
        }
        readyFile = nil
        take = VoiceTake(fileName: file.fileName, url: file.url, start: start, length: 0)
        meter.seconds = 0
        phase = .recording
        startMeter()
        return true
    }

    /// Stops recording and hands back the file together with its length as the recorder counted it.
    /// The phase becomes saving until `settle()`.
    func end() -> VoiceTake? {
        meterTask?.cancel()
        meterTask = nil
        // Asked before the stop: a stopped recorder answers 0.
        var length: Double = 0
        if let current = recorder, current.isRecording {
            length = current.currentTime
        }
        if !length.isFinite || length < 0 { length = 0 }
        recorder?.stop()
        recorder = nil
        var finished = take
        finished?.length = length
        take = nil
        phase = .saving
        return finished
    }

    /// Throws away a recording that was made ready but never started, together with its empty file.
    private func discardReady() {
        guard let file = readyFile else { return }
        recorder?.stop()
        recorder = nil
        readyFile = nil
        try? FileManager.default.removeItem(at: file.url)
    }

    private func startMeter() {
        meterTask?.cancel()
        meterTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                guard let current = self.recorder, current.isRecording else {
                    // The recorder stopped by itself: the phone took the microphone away.
                    if self.phase == .recording { self.micLost += 1 }
                    return
                }
                self.meter.seconds = current.currentTime
            }
        }
    }
}

// MARK: - The panel

struct VoicePanel: View {
    @ObservedObject var vm: EditorViewModel
    @StateObject private var recorder = VoiceRecorderBox()
    @Environment(\.scenePhase) private var scenePhase

    @State private var note: String?
    @State private var noteIsProblem = false
    @State private var micRefused = false
    @State private var pendingDeleteID: UUID?

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    var body: some View {
        PanelScaffold(
            title: T("My voice", "मेरो आवाज"),
            hint: T("After 3, 2, 1 talk while the video plays.",
                    "तलको बटन थिच्नुहोस्। 3, 2, 1 पछि भिडियो चल्दै गर्दा बोल्नुहोस्।"),
            onDone: {
                stopEverything(leaving: true)
                vm.closeTool()
            }
        ) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    if micRefused {
                        refusedCard
                    }
                    if let note {
                        VoiceNoteRow(text: note, isProblem: noteIsProblem)
                    }
                    recordArea
                    if !vm.project.voiceOvers.isEmpty {
                        loudnessCard
                        recordingsList
                    }
                }
                .padding(.bottom, 12)
            }
        }
        .onChange(of: vm.isPlaying) { playing in
            // The video reached its end or was stopped: the recording ends with it and is kept.
            if !playing { finishRecording(playBack: true) }
        }
        .onChange(of: recorder.micLost) { _ in
            // The phone took the microphone away (a call, for example): keep what was said so far.
            finishRecording(playBack: false)
        }
        .onChange(of: scenePhase) { phase in
            // The app is no longer on the screen: nothing keeps recording behind her back.
            if phase == .background { stopEverything(leaving: false) }
        }
        .onAppear {
            // Home and Save video call this first, so a recording that is still running is ended and
            // put on the video before the video is saved, tidied up or made into a file.
            vm.beforeLeaving = { stopEverything(leaving: false) }
        }
        .onDisappear {
            stopEverything(leaving: true)
            vm.beforeLeaving = nil
        }
    }

    // MARK: Start and Stop

    @ViewBuilder private var recordArea: some View {
        if vm.duration <= 0 {
            Text(T("Add a video first. Then you can talk over it.",
                   "पहिले एउटा भिडियो थप्नुहोस्। अनि त्यसमाथि बोल्न सक्नुहुन्छ।"))
                .font(Theme.bodyFont)
                .foregroundColor(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            switch recorder.phase {
            case .idle:
                VoiceHugeButton(title: T("Talk over the whole video", "पूरै भिडियोमा बोल्नुहोस्"),
                                icon: "mic.fill", id: "voice.record") {
                    startTapped(fromBeginning: true)
                }
                VoiceHereButton(clock: vm.clock, total: vm.duration) {
                    startTapped(fromBeginning: false)
                }
            case .asking:
                VoiceBusyRow(text: T("One moment please.", "एकछिन पर्खनुहोस्।"))
            case .counting:
                VoiceCountdownRow(number: recorder.countdown)
                VoiceHugeButton(title: T("Stop", "रोक्नुहोस्"), icon: "stop.fill", id: "voice.stop") {
                    stopTapped()
                }
            case .recording:
                VoiceRecordingLine(meter: recorder.meter)
                VoiceHugeButton(title: T("Stop", "रोक्नुहोस्"), icon: "stop.fill", id: "voice.stop") {
                    stopTapped()
                }
                Text(T("Speak now. The video is silent so that only your voice is recorded. Press Stop when you finish.",
                       "अब बोल्नुहोस्। तपाईंको आवाज मात्र रेकर्ड होस् भनेर भिडियोको आवाज बन्द गरिएको छ। सकिएपछि \"रोक्नुहोस्\" थिच्नुहोस्।"))
                    .font(Theme.bodyFont)
                    .foregroundColor(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            case .saving:
                VoiceBusyRow(text: T("Saving your voice. Please wait.", "तपाईंको आवाज सेभ हुँदैछ। एकछिन पर्खनुहोस्।"))
            }
        }
    }

    private var refusedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(Theme.danger)
                Text(T("The microphone is turned off for this app. To allow it: press Open Settings, then turn on Microphone and come back.",
                       "यो एपलाई माइक चलाउन दिइएको छैन। \"सेटिङ खोल्नुहोस्\" थिच्नुहोस्, अनि Microphone खोलिदिनुहोस् र फर्केर आउनुहोस्।"))
                    .font(Theme.bodyFont)
                    .foregroundColor(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("voice.refused")
                Spacer(minLength: 0)
            }
            BigButton(T("Open Settings", "सेटिङ खोल्नुहोस्"), icon: "gearshape.fill", kind: .primary, id: "voice.settings") {
                openSettings()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }

    // MARK: How loud her voice is

    /// All recordings share one loudness. The newest one says what it is.
    private var voiceLevel: Double {
        let level = vm.project.voiceOvers.last?.volume ?? 1.5
        return min(max(level, 0.5), 2.0)
    }

    private var voiceLevelBinding: Binding<Double> {
        Binding<Double>(
            get: {
                let level = vm.project.voiceOvers.last?.volume ?? 1.5
                return min(max(level, 0.5), 2.0)
            },
            set: { newValue in
                // Whole steps of 0.25, also while the slider is dragged.
                let stepped = (newValue / 0.25).rounded() * 0.25
                let level = min(max(stepped, 0.5), 2.0)
                vm.apply(coalesce: "voice.volume") { project in
                    for index in project.voiceOvers.indices {
                        project.voiceOvers[index].volume = level
                    }
                }
            }
        )
    }

    private var loudnessCard: some View {
        let locked = recorder.phase != .idle
        let percent = Int((voiceLevel * 100).rounded())
        return StepSlider(T("How loud is my voice", "मेरो आवाज कति ठूलो"),
                          value: voiceLevelBinding,
                          range: 0.5...2.0,
                          step: 0.25,
                          valueText: "\(percent)%",
                          id: "voice.volume")
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bg)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .disabled(locked)
            .opacity(locked ? 0.5 : 1)
    }

    // MARK: Her recordings

    private var recordingsList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(T("Your recordings", "तपाईंका रेकर्डिङहरू"))
                .font(Theme.bodyFont.weight(.semibold))
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(vm.project.voiceOvers.enumerated()), id: \.element.id) { pair in
                VoiceTakeRow(
                    index: pair.offset,
                    voice: pair.element,
                    isAsking: pendingDeleteID == pair.element.id,
                    isLocked: recorder.phase != .idle,
                    onListen: { listen(pair.element) },
                    onDelete: { pendingDeleteID = pair.element.id },
                    onConfirm: { confirmDelete(pair.element.id) },
                    onCancel: { pendingDeleteID = nil }
                )
            }
        }
    }

    // MARK: Actions

    private var microphoneProblem: String {
        T("The microphone could not be started. Please press the button again.",
          "माइक सुरु गर्न सकिएन। फेरि बटन थिच्नुहोस्।")
    }

    /// Either start button. She gets the 3, 2, 1 first and the recording starts after it.
    /// `fromBeginning`: the whole video from its first picture. Otherwise from where the slider is.
    private func startTapped(fromBeginning: Bool) {
        guard recorder.phase == .idle else { return }
        note = nil
        micRefused = false
        pendingDeleteID = nil
        vm.pause()
        if fromBeginning {
            // She sees the first picture of the video while she gets ready.
            vm.seek(to: 0)
        }
        let box = recorder
        let model = vm
        box.markAsking()
        Task { @MainActor in
            let allowed = await box.askPermission()
            if box.isAbandoned {
                // The panel was closed while the phone was asking: do not start.
                box.settle()
                return
            }
            guard allowed else {
                box.settle()
                micRefused = true
                Haptics.warning()
                return
            }
            // The microphone is made ready before the 3, 2, 1, so a phone that has none says so at once.
            guard box.prepare(projectID: model.project.id) else {
                giveSoundBack()
                Haptics.warning()
                showNote(microphoneProblem, isProblem: true)
                return
            }
            // Get ready: 3, 2, 1. Stop, Done or leaving the app calls it off and tidies up.
            let ran = await box.runCountdown()
            guard ran else { return }
            // In case the video was set going while she got ready.
            model.pause()
            // At the very end of the video playing starts again from the beginning, so the voice does too.
            var start: Double = fromBeginning ? 0 : model.currentTime
            if start >= model.duration - 0.06 { start = 0 }
            if abs(model.currentTime - start) > 0.02 { model.seek(to: start) }
            guard model.player.currentItem != nil, model.duration > 0 else {
                box.cancelCountdown()
                giveSoundBack()
                Haptics.warning()
                showNote(T("The video is not ready yet. Please wait a moment and press the button again.",
                           "भिडियो अझै तयार भएको छैन। एकछिन पर्खेर फेरि बटन थिच्नुहोस्।"), isProblem: true)
                return
            }
            guard box.startRecording(at: start) else {
                giveSoundBack()
                Haptics.warning()
                showNote(microphoneProblem, isProblem: true)
                return
            }
            // The video plays but is silent, so the microphone hears only her.
            model.player.isMuted = true
            model.play()
        }
    }

    /// The big Stop button: during the 3, 2, 1 it calls the recording off, later it ends the recording.
    private func stopTapped() {
        if recorder.phase == .counting {
            cancelCountdown(say: true)
        } else {
            finishRecording(playBack: true)
        }
    }

    /// Calls the recording off before it began. Nothing is kept.
    private func cancelCountdown(say: Bool) {
        guard recorder.phase == .counting else { return }
        recorder.cancelCountdown()
        vm.pause()
        giveSoundBack()
        if say {
            showNote(T("Stopped. Nothing was recorded.", "रोकियो। केही रेकर्ड भएन।"), isProblem: false)
        }
    }

    /// Done, the panel going away, or the app leaving the screen: nothing keeps running, a recording
    /// that was being made is kept, and the video never stays silent.
    private func stopEverything(leaving: Bool) {
        if leaving { recorder.abandon() }
        cancelCountdown(say: !leaving)
        finishRecording(playBack: false)
        vm.player.isMuted = false
    }

    /// The video's own sound is on again and the phone is back to normal playing.
    private func giveSoundBack() {
        vm.player.isMuted = false
        vm.configureAudioSession()
    }

    /// Stops the recording, keeps it when it is long enough, and gives the sound back to the video player.
    /// Safe to call at any time: it does nothing unless a recording is running.
    /// `playBack`: play the kept stretch to her right away (not when she is leaving).
    private func finishRecording(playBack: Bool) {
        guard recorder.phase == .recording else { return }
        let box = recorder
        let model = vm
        let finished = box.end()
        model.pause()
        // The recording is over: the video gets its sound back at once, whatever happens next.
        giveSoundBack()
        let stoppedAt = model.currentTime
        // The take goes onto the video at once, from the recorder's own count of its length, with no
        // waiting in between: Home and Save video come right after this and must find it in the project.
        // (The sound mix never plays more of a recording than its file holds.)
        var early: VoiceOver?
        var earlyReplaced = false
        if let take = finished, take.length >= 0.3 {
            let voice = VoiceOver(fileName: take.fileName, start: take.start, duration: take.length, volume: 1.5)
            earlyReplaced = keep(voice, in: model)
            early = voice
        }
        let keptAtOnce: VoiceOver? = early
        let replacedAtOnce: Bool = earlyReplaced
        Task { @MainActor in
            var kept: VoiceOver? = keptAtOnce
            var replaced: Bool = replacedAtOnce
            if kept == nil, let take = finished {
                // The recorder could not say how long it ran (the phone took the microphone away), or
                // it was very short: measure the file itself.
                let length = await MediaProbe.duration(of: take.url)
                if length >= 0.3 {
                    let voice = VoiceOver(fileName: take.fileName, start: take.start, duration: length, volume: 1.5)
                    replaced = keep(voice, in: model)
                    kept = voice
                } else {
                    try? FileManager.default.removeItem(at: take.url)
                }
            }
            guard let voice = kept else {
                box.settle()
                showNote(T("That was too short, so I did not keep it. Press the button again and speak a little longer.",
                           "त्यो धेरै छोटो भयो, त्यसैले राखिएन। फेरि बटन थिचेर अलि लामो बोल्नुहोस्।"),
                         isProblem: true)
                return
            }
            // The preview is put together again with her voice in it. Wait for that (a moment, a few
            // seconds at most), so that what she hears next is the finished mix from its first word.
            var tries = 0
            while model.isBuilding && tries < 80 && !box.isAbandoned {
                try? await Task.sleep(nanoseconds: 100_000_000)
                tries += 1
            }
            box.settle()
            Haptics.success()
            var saved = T("Saved. While you talk, the video's sound and the music get quieter by themselves.",
                          "सेभ भयो। तपाईं बोल्दा भिडियोको आवाज र गीत आफैँ सानो हुन्छ।")
            if replaced {
                saved += " " + T("Your earlier recording at this place was replaced by this one.",
                                 "यहाँको पहिलेको रेकर्डिङको सट्टा यो राखियो।")
            }
            showNote(saved, isProblem: false)
            // When she has gone on to something else by now, the video stays where she put it.
            guard !model.isPlaying, abs(model.currentTime - stoppedAt) < 0.25 else { return }
            let stillHere = model.activeTool == EditorTool.voice && !box.isAbandoned
            let inFront = UIApplication.shared.applicationState == .active && !editorIsCovered
            if playBack && stillHere && inFront {
                // She hears the result at once, with sound.
                model.play(from: voice.start, to: voice.start + voice.duration)
            } else {
                model.seek(to: voice.start)
            }
        }
    }

    /// True while a sheet or another full screen (the Save screen, for example) lies over the editor.
    /// Nothing starts playing under it.
    private var editorIsCovered: Bool {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.isKeyWindow {
                if window.rootViewController?.presentedViewController != nil { return true }
            }
        }
        return false
    }

    /// Puts the recording on the video in ONE change, so one press of Undo takes it back. An older
    /// recording that the new one covers for at least half of its length is taken out in the same
    /// change: recording again at the same place replaces the earlier try instead of talking over it
    /// (a short patch inside a long recording never takes the long one out).
    /// Nothing else in the project changes: the sound mix turns the video's own sound and the music
    /// down by itself for the seconds she talks.
    /// True when an older recording was replaced.
    private func keep(_ voice: VoiceOver, in model: EditorViewModel) -> Bool {
        let from = voice.start
        let until = voice.start + voice.duration
        var replaced = false
        model.apply { project in
            let before = project.voiceOvers.count
            project.voiceOvers.removeAll { old in
                let overlap = min(old.start + old.duration, until) - max(old.start, from)
                return overlap > 0.3 && overlap >= old.duration * 0.5
            }
            replaced = project.voiceOvers.count < before
            project.voiceOvers.append(voice)
        }
        return replaced
    }

    private func listen(_ voice: VoiceOver) {
        guard recorder.phase == .idle else { return }
        note = nil
        let end = min(voice.start + voice.duration, vm.duration)
        vm.play(from: voice.start, to: end)
    }

    private func confirmDelete(_ id: UUID) {
        vm.pause()
        vm.deleteVoiceOver(id)
        pendingDeleteID = nil
        // The video's own sound and the music are loud again there by themselves: only the mix had
        // turned them down under her voice.
        showNote(T("The recording is deleted. Press Undo at the top to bring it back.",
                   "रेकर्डिङ मेटियो। फर्काउन माथिको \"फिर्ता\" थिच्नुहोस्।"),
                 isProblem: false)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func showNote(_ text: String, isProblem: Bool) {
        note = text
        noteIsProblem = isProblem
    }
}

// MARK: - Pieces

/// A very large button. Red for the main start button and for Stop, grey for the quieter second start button.
private struct VoiceHugeButton: View {
    let title: String
    let icon: String
    let id: String
    let quiet: Bool
    let action: () -> Void

    init(title: String, icon: String, id: String, quiet: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.id = id
        self.quiet = quiet
        self.action = action
    }

    private var iconSize: CGFloat { quiet ? 28 : 34 }
    private var tall: CGFloat { quiet ? 80 : 96 }
    private var fill: Color { quiet ? Theme.cardHi : Theme.danger }
    private var wordFont: Font { quiet ? Theme.headFont : Theme.titleFont }

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: iconSize, weight: .bold))
                Text(title)
                    .font(wordFont)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(quiet ? Theme.text : Theme.onAccent)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: tall)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}

/// The second, quieter start button: talk from where the time slider is. Its words follow the live
/// playhead, so it is its own small view.
private struct VoiceHereButton: View {
    @ObservedObject var clock: PlaybackClock
    let total: Double
    let action: () -> Void

    /// At the very end of the video the recording starts again from the beginning.
    private var atEnd: Bool { clock.time >= total - 0.06 }

    /// At the start and at the end of the video this button would do just what the red one above it
    /// does. It is shown only once the slider is inside the video, where "Talk from 0:12" means something.
    private var isDifferent: Bool { clock.time >= 0.5 && !atEnd }

    private var startText: String {
        return TimeText.clock(clock.time)
    }

    private var line: String {
        return T("\(startText) is where the slider is now.",
                 "\(startText) भनेको भिडियो अहिले भएको ठाउँ हो।")
    }

    var body: some View {
        if isDifferent {
            VStack(alignment: .leading, spacing: 6) {
                VoiceHugeButton(title: T("Talk from \(startText)", "\(startText) बाट बोल्नुहोस्"),
                                icon: "mic.fill", id: "voice.recordHere", quiet: true, action: action)
                Text(line)
                    .font(Theme.smallFont)
                    .foregroundColor(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("voice.startLine")
            }
        }
    }
}

/// The 3, 2, 1 before the recording starts, very large, with the words "Get ready".
private struct VoiceCountdownRow: View {
    let number: Int

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Text(String(number))
                .font(Font.system(size: 76, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundColor(Theme.accent)
                .lineLimit(1)
                .frame(minWidth: 60)
                .accessibilityIdentifier("voice.countdown")
            VStack(alignment: .leading, spacing: 4) {
                Text(T("Get ready", "तयार हुनुहोस्"))
                    .font(Theme.titleFont)
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(T("The video starts by itself. Then talk.", "भिडियो आफैँ सुरु हुन्छ। अनि बोल्नुहोस्।"))
                    .font(Theme.bodyFont)
                    .foregroundColor(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
    }
}

/// Shown while she talks: a red dot, the word, and the seconds so far, large and red.
/// As tall as the 3, 2, 1 row, so the Stop button under it does not move when the recording starts.
private struct VoiceRecordingLine: View {
    @ObservedObject var meter: VoiceMeter

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Theme.danger)
                .frame(width: 22, height: 22)
            Text(T("Recording", "रेकर्ड हुँदैछ") + "  " + TimeText.clock(meter.seconds))
                .font(Font.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundColor(Theme.danger)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityIdentifier("voice.recording")
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
    }
}

/// One recording in the list, with Listen and Delete. Delete asks first, right here in the row.
private struct VoiceTakeRow: View {
    let index: Int
    let voice: VoiceOver
    let isAsking: Bool
    let isLocked: Bool
    let onListen: () -> Void
    let onDelete: () -> Void
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private var detail: String {
        let at = TimeText.clock(voice.start)
        let length = TimeText.seconds(voice.duration)
        return T("Starts at \(at), \(length) long", "\(at) बाट सुरु, \(length) लामो")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(Theme.accent)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("Recording", "रेकर्डिङ") + " \(index + 1)")
                        .font(Theme.bodyFont.weight(.semibold))
                        .foregroundColor(Theme.text)
                    Text(detail)
                        .font(Theme.smallFont)
                        .foregroundColor(Theme.textDim)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
            if isAsking {
                Text(T("Delete this recording?", "यो रेकर्डिङ मेट्ने हो?"))
                    .font(Theme.bodyFont.weight(.semibold))
                    .foregroundColor(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    BigButton(T("Yes, delete", "हो, मेट्नुहोस्"), kind: .danger, id: "voice.delete.yes", action: onConfirm)
                    BigButton(T("No, keep it", "होइन, राख्नुहोस्"), kind: .secondary, id: "voice.delete.no", action: onCancel)
                }
            } else {
                HStack(spacing: 12) {
                    BigButton(T("Listen", "सुन्नुहोस्"), icon: "play.fill", kind: .secondary, id: "voice.play.\(index)",
                              action: onListen)
                    QuietDangerButton(T("Delete", "मेट्नुहोस्"), icon: "trash", id: "voice.delete.\(index)",
                                      action: onDelete)
                }
                .disabled(isLocked)
                .opacity(isLocked ? 0.5 : 1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

/// Shown while the phone asks for the microphone or the recording is being saved.
private struct VoiceBusyRow: View {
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
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .accessibilityIdentifier("voice.busy")
    }
}

/// One line that says what just happened, or what went wrong and what to press.
private struct VoiceNoteRow: View {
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
                .accessibilityIdentifier("voice.message")
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}
