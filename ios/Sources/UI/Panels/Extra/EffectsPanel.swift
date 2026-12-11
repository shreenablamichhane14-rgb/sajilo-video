import SwiftUI
import AVFoundation

// The "Fun sounds" panel: short sounds (applause, a whoosh ...) placed at a moment of the video.
// She taps a sound to hear it, then "Put it here" lays it where the time slider is. "Add sounds for me"
// places a few by itself. Under that: the sounds already on the video, each with Delete, and one loudness.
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

    private static let columns = 3

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    /// The sounds on the video, earliest first.
    private var placed: [SoundEffect] {
        vm.project.soundEffects.sorted { a, b in
            if a.start != b.start { return a.start < b.start }
            return a.id.uuidString < b.id.uuidString
        }
    }

    /// New sounds get the loudness the others already have.
    private var currentVolume: Double {
        vm.project.soundEffects.first?.volume ?? 0.8
    }

    var body: some View {
        PanelScaffold(
            title: T("Fun sounds", "रमाइलो आवाज"),
            hint: T("Tap a sound to hear it. Then press \"Put it here\" below.",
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
                    // "Put it here" sits under five rows of sounds: bring it, its line and its note into view.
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
        .onDisappear {
            preview.stop()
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
                    EffectsPanelPlacedRow(
                        index: pair.offset,
                        title: rowTitle(pair.element),
                        isAsking: askDeleteID == pair.element.id,
                        onGo: { vm.seek(to: pair.element.start) },
                        onDelete: { askDeleteID = pair.element.id },
                        onConfirm: { confirmDelete(pair.element.id) },
                        onCancel: { askDeleteID = nil }
                    )
                }
                StepSlider(T("How loud", "कति ठूलो आवाज"),
                           value: volumeBinding,
                           range: 0...1,
                           step: 0.1,
                           valueText: "\(Int((currentVolume * 100).rounded()))%",
                           id: "sfx.volume")
            }
        }
    }

    private func rowTitle(_ effect: SoundEffect) -> String {
        let time = TimeText.clock(effect.start)
        let symbol = BuiltInSounds.sound(id: effect.soundID)?.symbol ?? "♪"
        let name = soundName(effect.soundID)
        return T("\(symbol) \(name) at \(time)", "\(symbol) \(name), \(time) मा")
    }

    private func soundName(_ soundID: String) -> String {
        if let sound = BuiltInSounds.sound(id: soundID) {
            return T(sound.titleEN, sound.titleNE)
        }
        return T("Sound", "आवाज")
    }

    private var volumeBinding: Binding<Double> {
        Binding<Double>(
            get: {
                vm.project.soundEffects.first?.volume ?? 0.8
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
                        "\(sound.symbol) \(name) अलि अगाडि, \(time) मा राखियो, ताकि भिडियो सकिनुअघि पूरै सुनियोस्।")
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
        vm.deleteSoundEffect(id)
        askDeleteID = nil
        addNote = nil
        autoNote = nil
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

/// One sound that is on the video: tap its name to go there, or Delete (which asks first, right here).
private struct EffectsPanelPlacedRow: View {
    let index: Int
    let title: String
    let isAsking: Bool
    let onGo: () -> Void
    let onDelete: () -> Void
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button(action: { Haptics.tap(); onGo() }) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(Theme.bodyFont.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                    }
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4, alignment: .leading)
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
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 6)
                    .frame(width: 104)
                    .frame(minHeight: Theme.minTap + 4)
                    .background(Theme.danger)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityIdentifier("sfx.delete.\(index)")
            }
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
        }
    }
}
