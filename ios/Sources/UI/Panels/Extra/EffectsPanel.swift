import SwiftUI
import AVFoundation

// The "Fun sounds" panel: short sounds (applause, a whoosh ...) placed at a moment of the video.
// She taps a sound to hear it, then "Put it here" lays it where the time slider is. "Add sounds for me"
// places a few by itself. Under that: the sounds already on the video. Each has Delete and four small
// buttons: earlier and later move it by half a second, quieter and louder change how loud that one
// sound is. After such a press the stretch of the video around the sound plays, so she hears the
// change. Last comes one loudness for all sounds at once.
// The label, note and very large button come from GreenScreenPanel.swift in this folder.

// MARK: - Hearing a sound before placing it

/// Plays one fun sound at a time so it can be heard before it is placed.
@MainActor
private final class EffectsPanelPlayer: ObservableObject {
    private var player: AVAudioPlayer?

    /// Plays the sound from its beginning (one that is still playing stops first). False when it cannot be played.
    func play(soundID: String) -> Bool {
        stop()
        guard let url = BuiltInSounds.url(forID: soundID) else { return false }
        guard let fresh = try? AVAudioPlayer(contentsOf: url) else { return false }
        fresh.numberOfLoops = 0
        fresh.volume = 1
        fresh.prepareToPlay()
        guard fresh.play() else { return false }
        player = fresh
        return true
    }

    func stop() {
        player?.stop()
        player = nil
    }
}

// MARK: - The panel

struct EffectsPanel: View {
    @ObservedObject var vm: EditorViewModel
    @StateObject private var preview = EffectsPanelPlayer()

    /// The sound she tapped last. "Put it here" places this one.
    @State private var chosenID: String?
    @State private var addNote: String?
    @State private var addNoteIsProblem = false
    @State private var autoNote: String?
    @State private var autoNoteIsProblem = false
    /// The placed sound whose row asks "really delete?".
    @State private var askDeleteID: UUID?
    /// Counts up whenever "Put it here" and the lines under it should glide into view.
    @State private var scrollTick = 0
    /// The order of the cards of the sounds on the video: by time when the panel opens and whenever a
    /// sound is added or taken away. While she only moves a sound its card stays where it is, so the
    /// button under her finger keeps belonging to the same sound.
    @State private var shownOrder: [UUID] = []
    /// The wait before the stretch around a changed sound is played. A new press starts a new wait.
    @State private var hearTask: Task<Void, Never>?

    private static let columns = 3
    /// One press of "Earlier" or "Later" moves a sound by this many seconds.
    private static let startStep: Double = 0.5
    /// One press of "Quieter" or "Louder" changes the loudness of a sound by this much.
    private static let volumeStep: Double = 0.1
    /// The quietest a sound can be made with its own buttons.
    private static let quietest: Double = 0.1

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    /// The sounds on the video, earliest first.
    private var byTime: [SoundEffect] {
        vm.project.soundEffects.sorted { a, b in
            if a.start != b.start { return a.start < b.start }
            return a.id.uuidString < b.id.uuidString
        }
    }

    /// The ids of the sounds on the video, earliest first.
    private var timeOrderIDs: [UUID] {
        return byTime.map { $0.id }
    }

    /// The ids of the sounds as the project holds them. A move changes neither the ids nor their order
    /// there, so this changes exactly when a sound is added or taken away.
    private var soundIDs: [UUID] {
        return vm.project.soundEffects.map { $0.id }
    }

    /// The sounds on the video in the order of their cards: `shownOrder` while it names exactly the
    /// sounds that are there, otherwise earliest first.
    private var placed: [SoundEffect] {
        let sorted: [SoundEffect] = byTime
        guard shownOrder.count == sorted.count else { return sorted }
        var left: [UUID: SoundEffect] = [:]
        for effect in sorted {
            left[effect.id] = effect
        }
        var result: [SoundEffect] = []
        for id in shownOrder {
            guard let effect = left.removeValue(forKey: id) else { return sorted }
            result.append(effect)
        }
        return result
    }

    /// The loudness most of the sounds on the video have (the louder one when two are as common). New
    /// sounds get it and the slider for all sounds shows it. As long as all sounds are equally loud,
    /// which they are until she changes a single one, this is simply their loudness.
    private var currentVolume: Double {
        var counts: [Double: Int] = [:]
        for effect in vm.project.soundEffects where effect.volume.isFinite {
            counts[effect.volume, default: 0] += 1
        }
        var best: Double = 0.8
        var bestCount: Int = 0
        for (volume, count) in counts {
            if count > bestCount || (count == bestCount && volume > best) {
                best = volume
                bestCount = count
            }
        }
        return best
    }

    var body: some View {
        PanelScaffold(
            title: T("Fun sounds", "रमाइलो आवाज"),
            hint: T("Tap a sound, then press \"Put it here\".",
                    "आवाज सुन्न थिच्नुहोस्। अनि तलको \"यहाँ राख्नुहोस्\" थिच्नुहोस्।"),
            onDone: {
                preview.stop()
                vm.closeTool()
            }
        ) {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 14) {
                        if vm.project.clips.isEmpty {
                            ExtraPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"),
                                           isProblem: true)
                        } else if BuiltInSounds.all.isEmpty {
                            ExtraPanelNote(T("The fun sounds are missing from this app.",
                                             "यो एपमा रमाइला आवाज भेटिएनन्।"), isProblem: true)
                        } else {
                            soundGrid
                            addSection
                                .id("sfx.addSection")
                            autoSection
                        }
                        placedSection
                    }
                    .padding(.bottom, 12)
                }
                .onChange(of: scrollTick) { _ in
                    // "Put it here" sits under all the rows of sounds, however many the app ships: bring
                    // it, its line and its note into view.
                    withAnimation {
                        proxy.scrollTo("sfx.addSection", anchor: .bottom)
                    }
                }
            }
        }
        .onChange(of: vm.isPlaying) { playing in
            // The video and a sound that is being tried never play on top of each other.
            if playing { preview.stop() }
        }
        .onChange(of: soundIDs) { _ in
            // A sound came or went: the cards are in time order again.
            shownOrder = timeOrderIDs
        }
        .onAppear {
            shownOrder = timeOrderIDs
        }
        .onDisappear {
            preview.stop()
            hearTask?.cancel()
        }
    }

    // MARK: The sounds to choose from

    private var soundRows: [[BuiltInSound]] {
        let all = BuiltInSounds.all
        var rows: [[BuiltInSound]] = []
        var index = 0
        while index < all.count {
            let end = min(index + EffectsPanel.columns, all.count)
            rows.append(Array(all[index..<end]))
            index = end
        }
        return rows
    }

    private var soundGrid: some View {
        let rows = soundRows
        return VStack(spacing: 10) {
            ForEach(0..<rows.count, id: \.self) { rowIndex in
                HStack(spacing: 10) {
                    ForEach(rows[rowIndex]) { sound in
                        EffectsPanelSoundTile(symbol: sound.symbol,
                                              title: T(sound.titleEN, sound.titleNE),
                                              isChosen: chosenID == sound.id,
                                              id: "sfx." + sound.id,
                                              action: { choose(sound) })
                    }
                    // Empty places keep the tiles of a short last row the same width as the others.
                    if rows[rowIndex].count < EffectsPanel.columns {
                        ForEach(0..<(EffectsPanel.columns - rows[rowIndex].count), id: \.self) { _ in
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    // MARK: Put it here

    private var addSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ExtraPanelHugeButton(T("Put it here", "यहाँ राख्नुहोस्"),
                                 icon: "plus",
                                 kind: chosenID == nil ? BigButtonKind.secondary : BigButtonKind.primary,
                                 id: "sfx.add") {
                addChosen()
            }
            if chosenID != nil {
                EffectsPanelPlaceLine(clock: vm.clock)
            } else {
                Text(T("First tap a sound above.", "पहिले माथिको एउटा आवाज थिच्नुहोस्।"))
                    .font(Theme.smallFont)
                    .foregroundColor(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let addNote {
                ExtraPanelNote(addNote, isProblem: addNoteIsProblem, id: "sfx.message")
            }
        }
    }

    // MARK: Add sounds for me

    private var autoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            BigButton(T("Add sounds for me", "आफैँ आवाज राखिदिनुहोस्"), icon: "wand.and.stars", kind: .secondary,
                      id: "sfx.auto") {
                addAutomatic()
            }
            if let autoNote {
                ExtraPanelNote(autoNote, isProblem: autoNoteIsProblem, id: "sfx.auto.message")
            }
        }
    }

    // MARK: The sounds on the video

    @ViewBuilder
    private var placedSection: some View {
        let list = placed
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ExtraPanelLabel(T("Sounds on this video", "यो भिडियोमा राखिएका आवाज"))
                ForEach(Array(list.enumerated()), id: \.element.id) { pair in
                    placedRow(index: pair.offset, effect: pair.element)
                }
                StepSlider(T("All sounds: how loud", "सबै आवाज कति ठूलो"),
                           value: volumeBinding,
                           range: 0...1,
                           step: 0.1,
                           valueText: "\(Int((currentVolume * 100).rounded()))%",
                           id: "sfx.volume")
            }
        }
    }

    /// The card of one sound that is on the video. A button that cannot go further (the start of the
    /// video, the last place where the whole sound still fits, the quietest, the loudest) is dimmed.
    private func placedRow(index: Int, effect: SoundEffect) -> EffectsPanelPlacedRow {
        let id: UUID = effect.id
        let start: Double = EffectsPanel.safeStart(effect)
        let volume: Double = EffectsPanel.safeVolume(effect)
        let latest: Double = latestStart(for: effect)
        return EffectsPanelPlacedRow(
            index: index,
            title: rowTitle(effect),
            detail: rowDetail(effect),
            isAsking: askDeleteID == id,
            canEarlier: start > 0.001,
            canLater: start < latest - 0.001,
            canQuieter: volume > EffectsPanel.quietest + 0.001,
            canLouder: volume < 1 - 0.001,
            onGo: { vm.seek(to: start) },
            onDelete: { askDeleteID = id },
            onConfirm: { confirmDelete(id) },
            onCancel: { askDeleteID = nil },
            onEarlier: { move(id, by: -EffectsPanel.startStep) },
            onLater: { move(id, by: EffectsPanel.startStep) },
            onQuieter: { changeVolume(id, by: -EffectsPanel.volumeStep) },
            onLouder: { changeVolume(id, by: EffectsPanel.volumeStep) }
        )
    }

    /// The second at which a sound starts, as a number that can be worked with: never below 0.
    private static func safeStart(_ effect: SoundEffect) -> Double {
        return effect.start.isFinite ? max(effect.start, 0) : 0
    }

    /// How loud a sound is, as a number that can be worked with: between 0 and 1.
    private static func safeVolume(_ effect: SoundEffect) -> Double {
        return effect.volume.isFinite ? min(max(effect.volume, 0), 1) : 0.8
    }

    /// The latest second at which this sound may start: so late that all of it is still heard before
    /// the video ends, which is the rule of "Put it here". 0 when the sound is longer than the video.
    private func latestStart(for effect: SoundEffect) -> Double {
        let length: Double = BuiltInSounds.sound(id: effect.soundID)?.duration ?? 0
        return max(vm.duration - length - 0.05, 0)
    }

    /// 5.5 -> "0:05.5". The place of a sound to the tenth of a second, because one press moves it by
    /// half a second and the line must show that.
    private static func stamp(_ seconds: Double) -> String {
        let safe: Double = seconds.isFinite ? min(max(seconds, 0), 360_000) : 0
        let tenths: Int = Int((safe * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
    }

    private func rowTitle(_ effect: SoundEffect) -> String {
        let time = EffectsPanel.stamp(effect.start)
        let symbol = BuiltInSounds.sound(id: effect.soundID)?.symbol ?? "♪"
        let name = soundName(effect.soundID)
        return T("\(symbol) \(name) at \(time)", "\(symbol) \(name), \(time) मा")
    }

    /// The second line of a card: how loud this one sound is.
    private func rowDetail(_ effect: SoundEffect) -> String {
        let percent: Int = Int((EffectsPanel.safeVolume(effect) * 100).rounded())
        return T("How loud: \(percent)%", "आवाज कति ठूलो: \(percent)%")
    }

    private func soundName(_ soundID: String) -> String {
        if let sound = BuiltInSounds.sound(id: soundID) {
            return T(sound.titleEN, sound.titleNE)
        }
        return T("Sound", "आवाज")
    }

    /// The slider for all sounds at once: it shows the loudness most of them have and gives its new
    /// value to every one of them.
    private var volumeBinding: Binding<Double> {
        Binding<Double>(
            get: {
                currentVolume
            },
            set: { newValue in
                let level = min(max(newValue, 0), 1)
                vm.updateSoundEffects(coalesce: "sfx.volume") { $0.volume = level }
            }
        )
    }

    // MARK: Actions

    private func choose(_ sound: BuiltInSound) {
        vm.pause()
        chosenID = sound.id
        addNote = nil
        if !preview.play(soundID: sound.id) {
            addNote = T("This sound could not be played. Please try another one.",
                        "यो आवाज बजाउन सकिएन। अर्को आवाज छान्नुहोस्।")
            addNoteIsProblem = true
        }
        scrollTick += 1
    }

    private func addChosen() {
        guard let id = chosenID, let sound = BuiltInSounds.sound(id: id) else {
            Haptics.warning()
            addNote = T("First tap a sound above, then press this button.",
                        "पहिले माथिको एउटा आवाज थिच्नुहोस्, अनि यो बटन थिच्नुहोस्।")
            addNoteIsProblem = true
            scrollTick += 1
            return
        }
        preview.stop()
        // The whole sound must fit before the video ends: placed later it would be cut off, and at the
        // very end it would not be heard at all.
        let wanted = max(vm.currentTime, 0)
        let room = max(vm.duration - sound.duration - 0.05, 0)
        let start = min(wanted, room)
        let movedEarlier = start < wanted - 0.05 && sound.duration + 0.05 <= vm.duration
        let already = vm.project.soundEffects.contains(where: { $0.soundID == id && abs($0.start - start) < 0.05 })
        if already {
            Haptics.warning()
            addNote = T("This sound is already at this place.", "यो आवाज यही ठाउँमा पहिल्यै छ।")
            addNoteIsProblem = true
            scrollTick += 1
            return
        }
        vm.addSoundEffect(SoundEffect(soundID: id, start: start, volume: currentVolume))
        askDeleteID = nil
        autoNote = nil
        Haptics.success()
        let name = T(sound.titleEN, sound.titleNE)
        let time = TimeText.clock(start)
        if movedEarlier {
            addNote = T("\(sound.symbol) \(name) is now on the video at \(time), a little earlier, so all of it is heard before the video ends.",
                        "\(sound.symbol) \(name) अलि पहिले, \(time) मा राखियो। यसो गर्दा भिडियो सकिनुअघि पूरै सुनिन्छ।")
        } else {
            addNote = T("\(sound.symbol) \(name) is now on the video at \(time).",
                        "\(sound.symbol) \(name) अब भिडियोको \(time) मा राखियो।")
        }
        addNoteIsProblem = false
        scrollTick += 1
    }

    private func addAutomatic() {
        preview.stop()
        let fresh = EffectsPanel.automaticSounds(project: vm.project, layout: vm.layout, volume: currentVolume)
        guard !fresh.isEmpty else {
            Haptics.warning()
            autoNote = T("I found no new place for a sound. Sounds go where one clip changes to the next, and where a text or sticker appears.",
                         "नयाँ आवाज राख्ने ठाउँ भेटिएन। एउटा टुक्राबाट अर्कोमा जाने ठाउँमा र अक्षर वा स्टिकर आउने ठाउँमा आवाज राखिन्छ।")
            autoNoteIsProblem = true
            return
        }
        vm.apply { project in
            project.soundEffects.append(contentsOf: fresh)
        }
        askDeleteID = nil
        addNote = nil
        Haptics.success()
        let count = fresh.count
        if count == 1 {
            autoNote = T("I added 1 sound. Press Undo at the top to take it away.",
                         "1 वटा आवाज राखियो। मन परेन भने माथिको \"फिर्ता\" थिच्नुहोस्।")
        } else {
            autoNote = T("I added \(count) sounds. Press Undo at the top to take them away.",
                         "\(count) वटा आवाज राखियो। मन परेन भने माथिको \"फिर्ता\" थिच्नुहोस्।")
        }
        autoNoteIsProblem = false
    }

    private func confirmDelete(_ id: UUID) {
        hearTask?.cancel()
        vm.deleteSoundEffect(id)
        askDeleteID = nil
        addNote = nil
        autoNote = nil
    }

    /// Moves one sound by `seconds` (earlier when negative): never before the start of the video and
    /// never so late that its end would be cut off. A press that cannot move it does nothing. Then
    /// the stretch around the sound plays.
    private func move(_ id: UUID, by seconds: Double) {
        guard let effect = vm.project.soundEffects.first(where: { $0.id == id }) else { return }
        let now: Double = EffectsPanel.safeStart(effect)
        var wanted: Double = now + seconds
        if seconds > 0 {
            wanted = min(wanted, latestStart(for: effect))
            if wanted <= now + 0.001 { return }
        } else {
            wanted = max(wanted, 0)
            if wanted >= now - 0.001 { return }
        }
        // Whole thousandths, so half-second steps do not gather crumbs.
        let place: Double = (wanted * 1000).rounded() / 1000
        preview.stop()
        vm.apply { project in
            guard let index = project.soundEffects.firstIndex(where: { $0.id == id }) else { return }
            project.soundEffects[index].start = place
        }
        hear(id)
    }

    /// Makes one sound quieter or louder by `amount`, in whole tenths between 0.1 and 1. "Quieter"
    /// never makes a sound louder and "Louder" never quieter, whatever the slider for all sounds left
    /// behind. Then the stretch around the sound plays.
    private func changeVolume(_ id: UUID, by amount: Double) {
        guard let effect = vm.project.soundEffects.first(where: { $0.id == id }) else { return }
        let now: Double = EffectsPanel.safeVolume(effect)
        var wanted: Double = ((now + amount) * 10).rounded() / 10
        wanted = min(max(wanted, EffectsPanel.quietest), 1)
        if amount > 0 {
            if wanted <= now + 0.001 { return }
        } else {
            if wanted >= now - 0.001 { return }
        }
        let level: Double = wanted
        preview.stop()
        vm.apply { project in
            guard let index = project.soundEffects.firstIndex(where: { $0.id == id }) else { return }
            project.soundEffects[index].volume = level
        }
        hear(id)
    }

    /// Plays the short stretch of the video around one sound, so she hears what her press changed.
    /// The play waits until the preview has the change (a moment, a few seconds at most): played at
    /// once, the sound would still be at its old place or as loud as before. A new press starts the
    /// wait anew, and when she has gone on to something else by then (Play, Done, another tool, the
    /// sound deleted), nothing is played.
    private func hear(_ id: UUID) {
        hearTask?.cancel()
        hearTask = nil
        guard let effect = vm.project.soundEffects.first(where: { $0.id == id }) else { return }
        let toolWhenAsked: EditorTool? = vm.activeTool
        vm.pause()
        vm.seek(to: max(EffectsPanel.safeStart(effect) - 0.4, 0))
        hearTask = Task { @MainActor in
            var tries: Int = 0
            while vm.isBuilding && tries < 60 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if Task.isCancelled { return }
                tries += 1
            }
            if Task.isCancelled { return }
            guard !vm.isPlaying, vm.activeTool == toolWhenAsked,
                  let changed = vm.project.soundEffects.first(where: { $0.id == id }) else { return }
            let start: Double = EffectsPanel.safeStart(changed)
            let length: Double = BuiltInSounds.sound(id: changed.soundID)?.duration ?? 1.0
            let from: Double = max(start - 0.4, 0)
            let to: Double = min(start + length + 0.3, vm.duration)
            guard to > from + 0.05 else { return }
            vm.play(from: from, to: to)
        }
    }

    /// The automatic choice: a whoosh just before every change from one clip to the next (not inside one
    /// video that was only cut in two) and a pop where each text or sticker appears. A place that already
    /// has the same sound is left alone.
    private static func automaticSounds(project: Project, layout: TimelineLayout, volume: Double) -> [SoundEffect] {
        let total = layout.total
        var taken: [SoundEffect] = project.soundEffects
        var fresh: [SoundEffect] = []

        func place(_ soundID: String, at time: Double) {
            let start = max(time, 0)
            if start >= total - 0.05 { return }
            if taken.contains(where: { $0.soundID == soundID && abs($0.start - start) < 0.3 }) { return }
            let effect = SoundEffect(soundID: soundID, start: start, volume: volume)
            taken.append(effect)
            fresh.append(effect)
        }

        if BuiltInSounds.sound(id: "whoosh") != nil {
            let clips = project.clips
            for segment in layout.segments {
                let index = segment.index
                if index < 1 || index >= clips.count { continue }
                if TimelineLayout.isContinuous(clips[index - 1], clips[index]) { continue }
                let join = segment.start + segment.transitionIn / 2
                place("whoosh", at: join - 0.15)
            }
        }

        if BuiltInSounds.sound(id: "pop") != nil {
            for overlay in project.overlays {
                if overlay.start > 0.2 {
                    place("pop", at: overlay.start)
                }
            }
        }

        return fresh
    }
}

// MARK: - Pieces

/// One sound to choose: its emoji with its name under it. The chosen one has an orange border.
private struct EffectsPanelSoundTile: View {
    let symbol: String
    let title: String
    let isChosen: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            VStack(spacing: 4) {
                Text(symbol)
                    .font(.system(size: 34))
                    .frame(height: 42)
                Text(title)
                    .font(Theme.toolFont)
                    .foregroundColor(isChosen ? Theme.accent : Theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 92)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isChosen ? Theme.accent : Color.clear, lineWidth: 4)
            )
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}

/// "It will play at 0:05": follows the playhead, so it is its own small view.
private struct EffectsPanelPlaceLine: View {
    @ObservedObject var clock: PlaybackClock

    private var line: String {
        let time = TimeText.clock(clock.time)
        return T("It will play at \(time), where the slider is now.",
                 "यो \(time) मा बज्छ, अहिले भिडियो जहाँ छ त्यहीँ।")
    }

    var body: some View {
        Text(line)
            .font(Theme.smallFont)
            .foregroundColor(Theme.textDim)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("sfx.place")
    }
}

/// One of the four small buttons under a sound that is on the video: a sign with its word under it.
/// At its limit it is dimmed and does nothing.
private struct EffectsPanelStepButton: View {
    let title: String
    let icon: String
    let canPress: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .bold))
                    .frame(height: 26)
                Text(title)
                    .font(Theme.toolFont)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(Theme.text)
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4, maxHeight: .infinity)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!canPress)
        .opacity(canPress ? 1 : 0.5)
        .accessibilityIdentifier(id)
    }
}

/// One sound that is on the video, as a card. First row: its name with its place and its loudness (a
/// press goes there) and Delete, which asks first, right here. Second row: earlier and later move the
/// sound by half a second, quieter and louder change how loud this one sound is.
private struct EffectsPanelPlacedRow: View {
    let index: Int
    let title: String
    let detail: String
    let isAsking: Bool
    let canEarlier: Bool
    let canLater: Bool
    let canQuieter: Bool
    let canLouder: Bool
    let onGo: () -> Void
    let onDelete: () -> Void
    let onConfirm: () -> Void
    let onCancel: () -> Void
    let onEarlier: () -> Void
    let onLater: () -> Void
    let onQuieter: () -> Void
    let onLouder: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button(action: { Haptics.tap(); onGo() }) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                                .font(Theme.bodyFont.weight(.semibold))
                                .foregroundColor(Theme.text)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                            Text(detail)
                                .font(Theme.toolFont)
                                .foregroundColor(Theme.textDim)
                                .multilineTextAlignment(.leading)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4, maxHeight: .infinity, alignment: .leading)
                    .background(Theme.cardHi)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityIdentifier("sfx.item.\(index)")

                Button(action: { Haptics.tap(); onDelete() }) {
                    VStack(spacing: 2) {
                        Image(systemName: "trash")
                            .font(.system(size: 22, weight: .bold))
                            .frame(height: 26)
                        Text(T("Delete", "हटाउनुहोस्"))
                            .font(Theme.toolFont)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .foregroundColor(Theme.dangerText)
                    .padding(.horizontal, 6)
                    .frame(width: 104)
                    .frame(minHeight: Theme.minTap + 4, maxHeight: .infinity)
                    .background(Theme.cardHi)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityIdentifier("sfx.delete.\(index)")
            }
            // The two buttons of a row are as tall as the taller one.
            .fixedSize(horizontal: false, vertical: true)
            if isAsking {
                Text(T("Take this sound off the video?", "यो आवाज भिडियोबाट हटाउने हो?"))
                    .font(Theme.bodyFont)
                    .foregroundColor(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    BigButton(T("Yes, delete", "हो, हटाउनुहोस्"), kind: .danger, id: "sfx.delete.yes",
                              action: onConfirm)
                    BigButton(T("No, keep it", "होइन, राख्नुहोस्"), kind: .secondary, id: "sfx.delete.no",
                              action: onCancel)
                }
            }
            HStack(spacing: 8) {
                EffectsPanelStepButton(title: T("Earlier", "अघि"), icon: "arrow.left", canPress: canEarlier,
                                       id: "sfx.earlier.\(index)", action: onEarlier)
                EffectsPanelStepButton(title: T("Later", "पछि"), icon: "arrow.right", canPress: canLater,
                                       id: "sfx.later.\(index)", action: onLater)
                EffectsPanelStepButton(title: T("Quieter", "आवाज कम"), icon: "minus", canPress: canQuieter,
                                       id: "sfx.quieter.\(index)", action: onQuieter)
                EffectsPanelStepButton(title: T("Louder", "आवाज बढी"), icon: "plus", canPress: canLouder,
                                       id: "sfx.louder.\(index)", action: onLouder)
            }
            // All four are as tall as the tallest: a Nepali word may need two lines.
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}
