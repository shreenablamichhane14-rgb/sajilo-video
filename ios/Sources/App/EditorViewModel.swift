import SwiftUI
import AVFoundation
import Combine

/// The tools of the editor. Each one opens a panel under the preview.
enum EditorTool: String, CaseIterable, Identifiable {
    case magic, template, trim, split, text, music, effects, filter, speed, volume, sticker, adjust, rotate,
         format, transition, greenScreen, voice, arrange
    /// Moving effects over the picture (since 1.6). `effects` above is the fun sounds tool.
    case visual
    var id: String { rawValue }
}

/// The playhead, in seconds of the finished video. Its own object so that only the views that
/// show the time redraw while the video plays. Read it with `@ObservedObject var clock = vm.clock`.
final class PlaybackClock: ObservableObject {
    @Published var time: Double = 0
}

/// Everything the editor screen and its tool panels need: the project, the player, undo, saving.
/// All changes to the project go through `apply` (or one of the helpers built on it).
@MainActor
final class EditorViewModel: ObservableObject {
    // MARK: What the screens read

    @Published private(set) var project: Project
    /// Timing of the finished video. Always matches `project`.
    @Published private(set) var layout: TimelineLayout
    /// Length of the finished video in seconds.
    @Published private(set) var duration: Double
    /// The clip under the playhead. The clip tools (trim, speed, filter ...) work on this one.
    @Published private(set) var currentClipID: UUID?
    @Published private(set) var isPlaying = false
    /// True while the preview is being prepared after a change. While changes keep coming (a slider
    /// is pulled) it stays true until the newest state is on the preview.
    @Published private(set) var isBuilding = false
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// Pixel size of the preview picture. Its aspect ratio is the finished video's.
    @Published private(set) var renderSize: CGSize
    /// The open tool panel, nil when none.
    @Published var activeTool: EditorTool?
    /// The text or sticker being edited (it can be dragged on the preview while its panel is open).
    @Published var selectedOverlayID: UUID?
    /// A problem to show in an alert. Set it back to nil when shown.
    @Published var errorMessage: String?
    /// True while the phone's own volume is at 0, 1 or 2 of its 16 steps: she would hear nothing.
    @Published private(set) var phoneIsQuiet = false

    let clock = PlaybackClock()
    let player = AVPlayer()
    let mediaFolder: URL
    /// Counts the pictures put on the preview while `isBuilding` stays true (a slider or a dragged text
    /// is followed). Not published: the preview's "please wait" wheel reads it to see whether she is
    /// really waiting.
    private(set) var previewsShown = 0

    // MARK: Private state

    private var undoStack: [Project] = []
    private var redoStack: [Project] = []
    private var coalesceKey: String?
    private var coalesceAt = Date.distantPast
    /// The one preview build under way (its short wait included), nil when none.
    private var rebuildTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    /// Counts the states of the project a preview was asked for. A build remembers the count it was
    /// made from: a different count at its end means that more changes are waiting.
    private var generation = 0
    private var structureKey: String?
    private var timeObserver: Any?
    private var endObserver: AnyCancellable?
    /// A call, an alarm or another app took the sound away.
    private var interruptionObserver: AnyCancellable?
    /// The earphones came out.
    private var routeObserver: AnyCancellable?
    private var volumeObserver: AnyCancellable?
    /// The "changes cannot be kept" message is said once per sitting, not after every change.
    private var saidSaveFailed = false
    private var isScrubbing = false
    private var resumeAfterScrub = false
    private var seekBusy = false
    private var seekWanted: Double?
    private var pendingSeek: Double?
    private var stopAt: Double?
    private var isShutDown = false

    init(project: Project) {
        let startLayout = project.layout
        self.project = project
        self.layout = startLayout
        self.duration = startLayout.total
        self.currentClipID = project.clips.first?.id
        self.renderSize = project.renderSize(shortSide: RenderOptions.preview.shortSide)
        self.mediaFolder = ProjectStore.shared.mediaFolder(for: project.id)
        player.actionAtItemEnd = .pause
        configureAudioSession()
        // The silent switch does not mute this app, but the phone's own volume can be at zero.
        volumeObserver = AVAudioSession.sharedInstance().publisher(for: \.outputVolume)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] level in
                let quiet: Bool = level < 0.13
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.phoneIsQuiet != quiet { self.phoneIsQuiet = quiet }
                }
            }
        let interval = CMTime(value: 1, timescale: 20)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in
                self?.tick(seconds)
            }
        }
        // When the system stops the sound (a call, an alarm, earphones pulled out) the button must go
        // back to "Play", so every press does what the button says.
        interruptionObserver = NotificationCenter.default
            .publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let began: Bool = raw == AVAudioSession.InterruptionType.began.rawValue
                guard began else { return }
                Task { @MainActor [weak self] in
                    self?.pause()
                }
            }
        routeObserver = NotificationCenter.default
            .publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                let unplugged: Bool = raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
                guard unplugged else { return }
                Task { @MainActor [weak self] in
                    self?.pause()
                }
            }
        scheduleRebuild(delay: 0)
    }

    /// Sound plays even when the phone's silent switch is on. Call again after recording a voice
    /// and after the camera, which can leave the session in a recording category.
    func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    // MARK: Current clip

    var currentTime: Double { clock.time }

    var currentClip: Clip? {
        guard let id = currentClipID else { return nil }
        return project.clip(id: id)
    }

    var currentClipIndex: Int? {
        guard let id = currentClipID else { return nil }
        return project.clipIndex(id: id)
    }

    var currentSegment: TimelineSegment? {
        guard let id = currentClipID else { return nil }
        return layout.segment(for: id)
    }

    // MARK: Playing

    func play() {
        guard player.currentItem != nil, duration > 0 else { return }
        stopAt = nil
        // Near the very end (where Shorten and Cut leave the playhead) Play starts from the beginning,
        // so the button never gives a dead press.
        if clock.time >= duration - 0.3 { seek(to: 0) }
        player.play()
        isPlaying = true
    }

    /// Plays one stretch of the finished video and stops at its end.
    func play(from start: Double, to end: Double) {
        guard player.currentItem != nil, duration > 0 else { return }
        seek(to: start)
        stopAt = min(end, duration)
        player.play()
        isPlaying = true
    }

    func pause() {
        player.pause()
        stopAt = nil
        if isPlaying { isPlaying = false }
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    /// Moves the playhead. Exact to the frame (while the time slider is pulled the player may show a
    /// near frame; the exact one is drawn when the finger lifts).
    func seek(to seconds: Double) {
        let t = min(max(seconds, 0), max(duration - 0.02, 0))
        setClock(t)
        if isBuilding || player.currentItem == nil { pendingSeek = t }
        guard player.currentItem != nil else { return }
        seekWanted = t
        if !seekBusy { runSeek() }
    }

    /// Puts the playhead on a clip (just after its incoming transition).
    func selectClip(_ id: UUID) {
        guard let seg = layout.segment(for: id) else { return }
        let t = min(seg.start + seg.transitionIn + 0.01, max(seg.end - 0.02, seg.start))
        seek(to: t)
    }

    /// Call when a finger lands on the time slider, `scrub(to:)` while it moves, `endScrub()` when it lifts.
    func beginScrub() {
        guard !isScrubbing else { return }
        isScrubbing = true
        resumeAfterScrub = isPlaying
        pause()
    }

    func scrub(to seconds: Double) { seek(to: seconds) }

    func endScrub() {
        guard isScrubbing else { return }
        isScrubbing = false
        // While the finger was down the player was allowed a near frame. Now the exact frame of the
        // shown time is drawn, so Cut and Shorten work on exactly what she sees.
        seek(to: clock.time)
        if resumeAfterScrub {
            resumeAfterScrub = false
            play()
        }
    }

    private func runSeek() {
        guard let t = seekWanted, player.currentItem != nil else {
            seekBusy = false
            return
        }
        seekWanted = nil
        seekBusy = true
        let time = CMTime(seconds: t, preferredTimescale: 600)
        // An exact frame is decoded from the key frame before it, too slow for every step of a pull.
        // While the time slider is pulled the player may show a frame up to half a second away.
        let slack: CMTime = isScrubbing ? CMTime(value: 300, timescale: 600) : CMTime.zero
        player.seek(to: time, toleranceBefore: slack, toleranceAfter: slack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.seekWanted != nil {
                    self.runSeek()
                } else {
                    self.seekBusy = false
                }
            }
        }
    }

    private func tick(_ seconds: Double) {
        guard isPlaying, !isScrubbing, !seekBusy, seconds.isFinite else { return }
        if let stop = stopAt, seconds >= stop {
            pause()
            return
        }
        setClock(min(max(seconds, 0), duration))
    }

    private func reachedEnd() {
        stopAt = nil
        isPlaying = false
        setClock(duration)
    }

    private func setClock(_ t: Double) {
        if abs(clock.time - t) > 0.0005 { clock.time = t }
        var id: UUID?
        if let index = layout.index(at: t), index < project.clips.count {
            id = project.clips[index].id
        }
        if id != currentClipID { currentClipID = id }
    }

    // MARK: Changing the project

    /// Every change goes through here. It records an undo step, refreshes the preview and saves.
    /// `coalesce`: calls with the same key less than 1.2 s apart share ONE undo step. Pass a key for
    /// sliders and drags (for example "volume"), nothing for a single tap. Typing is slow: a key that
    /// starts with "text.edit" shares one step for up to 60 s between letters (`endCoalescing()` ends it).
    func apply(coalesce key: String? = nil, _ change: (inout Project) -> Void) {
        var next = project
        change(&next)
        next.sanitize()
        // The closing words of a style stay on the last seconds when the length of the video changes.
        if abs(next.layout.total - layout.total) > 0.0005 {
            VideoTemplate.retimeClosingWords(in: &next)
        }
        guard next != project else { return }
        let now = Date()
        let window: TimeInterval = (key?.hasPrefix("text.edit") == true) ? 60 : 1.2
        let merge = key != nil && key == coalesceKey && now.timeIntervalSince(coalesceAt) < window
        // Answering the "What is this video for?" question is not something Undo should bring back:
        // the step that is kept for Undo already counts as answered.
        var previous = project
        if next.startOfferDone { previous.startOfferDone = true }
        if !merge && previous != next {
            undoStack.append(previous)
            if undoStack.count > 60 { undoStack.removeFirst() }
        }
        redoStack.removeAll()
        coalesceKey = key
        coalesceAt = now
        commit(next)
    }

    /// Makes the next change start a new Undo step, whatever its key. Call it when a text box is left.
    func endCoalescing() {
        coalesceKey = nil
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(project)
        coalesceKey = nil
        commit(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(project)
        coalesceKey = nil
        commit(next)
    }

    private func commit(_ next: Project) {
        project = next
        layout = next.layout
        duration = layout.total
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
        if let id = selectedOverlayID, !next.overlays.contains(where: { $0.id == id }) {
            selectedOverlayID = nil
        }
        setClock(min(clock.time, duration))
        scheduleRebuild(delay: 0.12)
        scheduleSave()
    }

    // MARK: Clips

    func updateClip(_ id: UUID, coalesce key: String? = nil, _ change: (inout Clip) -> Void) {
        apply(coalesce: key) { p in
            guard let i = p.clipIndex(id: id) else { return }
            change(&p.clips[i])
        }
    }

    /// Changes the clip under the playhead.
    func updateCurrentClip(coalesce key: String? = nil, _ change: (inout Clip) -> Void) {
        guard let id = currentClipID else { return }
        updateClip(id, coalesce: key, change)
    }

    func updateAllClips(coalesce key: String? = nil, _ change: (inout Clip) -> Void) {
        apply(coalesce: key) { p in
            for i in p.clips.indices { change(&p.clips[i]) }
        }
    }

    /// Adds clips at the end and moves the playhead to the first new one.
    func appendClips(_ clips: [Clip]) {
        guard !clips.isEmpty else { return }
        apply { p in p.clips.append(contentsOf: clips) }
        selectClip(clips[0].id)
    }

    /// Cuts the clip under the playhead in two at the playhead. False when the playhead is too
    /// close to the clip's beginning or end (less than a quarter second).
    @discardableResult
    func splitAtPlayhead() -> Bool {
        guard let clip = currentClip, let seg = layout.segment(for: clip.id),
              let index = project.clipIndex(id: clip.id) else { return false }
        let local = clock.time - seg.start
        guard local > 0.25, seg.duration - local > 0.25 else { return false }
        var first = clip
        var second = clip
        second.id = UUID()
        switch clip.kind {
        case .video:
            let cut = clip.trimStart + local * clip.speed
            first.trimEnd = cut
            second.trimStart = cut
        case .photo:
            first.photoDuration = local
            second.photoDuration = seg.duration - local
        }
        apply { p in
            p.clips.replaceSubrange(index...index, with: [first, second])
        }
        return true
    }

    /// "Remove everything before here" / "after here": throws away the part of the video that lies before
    /// (or after) the playhead: that part of the clip under the playhead and every clip before (after) it.
    /// One change, so one Undo brings it all back. False when nothing would change, or when the playhead
    /// is so close to the far edge of its clip (less than a quarter second) that nothing of it would be left.
    @discardableResult
    func removePartOfCurrentClip(beforePlayhead: Bool) -> Bool {
        guard let clip = currentClip else { return false }
        let time = clock.time
        var changed = false
        apply { p in
            changed = p.removePart(beforePlayhead: beforePlayhead, clipID: clip.id, time: time)
        }
        guard changed else { return false }
        if beforePlayhead {
            selectClip(clip.id)
        } else if let after = layout.segment(for: clip.id) {
            seek(to: max(after.end - 0.05, after.start))
        }
        return true
    }

    func deleteClip(_ id: UUID) {
        guard let index = project.clipIndex(id: id) else { return }
        apply { p in p.clips.remove(at: index) }
        if layout.segments.isEmpty {
            setClock(0)
        } else {
            let seg = layout.segments[min(index, layout.segments.count - 1)]
            seek(to: min(seg.start + seg.transitionIn + 0.01, max(seg.end - 0.02, seg.start)))
        }
    }

    /// Puts a copy of the clip right after it.
    func duplicateClip(_ id: UUID) {
        guard let index = project.clipIndex(id: id) else { return }
        var copy = project.clips[index]
        copy.id = UUID()
        apply { p in p.clips.insert(copy, at: index + 1) }
        selectClip(copy.id)
    }

    /// Moves a clip earlier (-1) or later (+1) in the video.
    func moveClip(_ id: UUID, by offset: Int) {
        guard let index = project.clipIndex(id: id) else { return }
        let target = index + offset
        guard target >= 0, target < project.clips.count, target != index else { return }
        apply { p in
            let clip = p.clips.remove(at: index)
            p.clips.insert(clip, at: target)
        }
        selectClip(id)
    }

    // MARK: Text and stickers

    func addOverlay(_ overlay: TextOverlay) {
        apply { p in p.overlays.append(overlay) }
        selectedOverlayID = overlay.id
    }

    func updateOverlay(_ id: UUID, coalesce key: String? = nil, _ change: (inout TextOverlay) -> Void) {
        apply(coalesce: key) { p in
            guard let i = p.overlays.firstIndex(where: { $0.id == id }) else { return }
            change(&p.overlays[i])
        }
    }

    func deleteOverlay(_ id: UUID) {
        apply { p in p.overlays.removeAll(where: { $0.id == id }) }
    }

    // MARK: Sound

    func setMusic(_ track: MusicTrack?) {
        apply { p in p.music = track }
    }

    func updateMusic(coalesce key: String? = nil, _ change: (inout MusicTrack) -> Void) {
        apply(coalesce: key) { p in
            guard var track = p.music else { return }
            change(&track)
            p.music = track
        }
    }

    func addVoiceOver(_ voice: VoiceOver) {
        apply { p in p.voiceOvers.append(voice) }
    }

    func deleteVoiceOver(_ id: UUID) {
        apply { p in p.voiceOvers.removeAll(where: { $0.id == id }) }
    }

    func addSoundEffect(_ effect: SoundEffect) {
        apply { p in p.soundEffects.append(effect) }
    }

    func deleteSoundEffect(_ id: UUID) {
        apply { p in p.soundEffects.removeAll(where: { $0.id == id }) }
    }

    /// Changes every fun sound at once (for one loudness slider).
    func updateSoundEffects(coalesce key: String? = nil, _ change: (inout SoundEffect) -> Void) {
        apply(coalesce: key) { p in
            for i in p.soundEffects.indices { change(&p.soundEffects[i]) }
        }
    }

    // MARK: Tools

    /// The tool used last, so the tool row can come back to the same place.
    private(set) var lastTool: EditorTool?

    func openTool(_ tool: EditorTool) {
        pause()
        lastTool = tool
        activeTool = tool
    }

    func closeTool() {
        activeTool = nil
        selectedOverlayID = nil
        endCoalescing()
    }

    // MARK: Saving and closing

    func saveNow() {
        saveTask?.cancel()
        ProjectStore.shared.save(project)
    }

    /// Work an open panel must finish before the editor is left or the video is saved (the voice panel
    /// ends a running recording here, so the take is in the project). The panel sets and clears it.
    var beforeLeaving: (() -> Void)?

    /// Call once when the editor is left for good (the Home button), never from onDisappear.
    func shutdown() {
        beforeLeaving?()
        guard !isShutDown else { return }
        isShutDown = true
        rebuildTask?.cancel()
        rebuildTask = nil
        saveTask?.cancel()
        player.pause()
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
            timeObserver = nil
        }
        endObserver = nil
        interruptionObserver = nil
        routeObserver = nil
        volumeObserver = nil
        player.replaceCurrentItem(with: nil)
        CompositionBuilder.forgetSources()
        ProjectStore.shared.save(project)
        ProjectStore.shared.cleanMedia(for: project)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled, let self else { return }
            ProjectStore.shared.save(self.project)
            // A full phone must not swallow her work without a word. Said once, not after every change.
            if ProjectStore.shared.lastSaveFailed, !self.saidSaveFailed {
                self.saidSaveFailed = true
                self.errorMessage = T("The phone is full, so your changes cannot be kept. Delete some old photos or videos.",
                                      "फोन भरिएकोले तपाईंले गरेका परिवर्तन सेभ हुन सकेनन्। केही पुराना फोटो वा भिडियो हटाउनुहोस्।")
            }
        }
    }

    // MARK: Preview

    /// Asks for the preview of the project as it is now. A build that is already under way is never
    /// thrown away: it ends, is shown when it fits the player, and the newest state is built after it.
    /// So the picture follows a slider or a dragged text while the finger still moves.
    private func scheduleRebuild(delay: Double) {
        generation += 1
        // After the editor was left nothing is built any more.
        guard !isShutDown else { return }
        guard !project.clips.isEmpty else {
            rebuildTask?.cancel()
            rebuildTask = nil
            isBuilding = false
            structureKey = nil
            endObserver = nil
            player.replaceCurrentItem(with: nil)
            if isPlaying { isPlaying = false }
            return
        }
        isBuilding = true
        // A build is under way (or in its short wait): it sees this change by `generation`.
        if rebuildTask != nil { return }
        startRebuild(delay: delay)
    }

    /// Starts the one build. Only `scheduleRebuild` and `rebuildEnded` call it, and only while
    /// `rebuildTask` is nil.
    private func startRebuild(delay: Double) {
        let folder = mediaFolder
        rebuildTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            // The project is read only now, so every change that came during the short wait is in it.
            guard !Task.isCancelled, let wanted = self?.generation, let snapshot = self?.project else { return }
            let built: BuiltComposition? = try? await CompositionBuilder.build(project: snapshot, mediaFolder: folder,
                                                                              options: RenderOptions.preview)
            if Task.isCancelled {
                // The editor was left while this was built: the build may have kept its files open
                // again after `shutdown()` let them go.
                if self?.isShutDown ?? true { CompositionBuilder.forgetSources() }
                return
            }
            self?.rebuildEnded(built, for: wanted)
        }
    }

    /// A build has ended; `built` is nil when it failed. `wanted` is the state of the project it was made from.
    private func rebuildEnded(_ built: BuiltComposition?, for wanted: Int) {
        rebuildTask = nil
        guard !isShutDown else { return }
        guard !project.clips.isEmpty else {
            isBuilding = false
            return
        }
        if wanted != generation {
            // More changes came while this was built. A change of look only is shown at once, in place;
            // anything else (and a build that failed) waits for the build of the newest state, which
            // alone goes through `install`. `isBuilding` stays true and `pendingSeek` is not touched.
            if let built, let item = player.currentItem, structureKey == built.structureKey {
                item.videoComposition = built.videoComposition
                item.audioMix = built.audioMix
                previewsShown += 1
                if !isPlaying { redrawFrame() }
            }
            startRebuild(delay: 0)
            return
        }
        if let built {
            install(built)
        } else {
            isBuilding = false
            errorMessage = T("This video could not be opened.", "यो भिडियो खोल्न सकिएन।")
        }
    }

    /// Draws the frame under the playhead again after the renderer was swapped. The playhead does
    /// not move and `pendingSeek` is left alone.
    private func redrawFrame() {
        guard player.currentItem != nil else { return }
        seekWanted = min(max(clock.time, 0), max(duration - 0.02, 0))
        if !seekBusy { runSeek() }
    }

    private func install(_ built: BuiltComposition) {
        isBuilding = false
        if renderSize != built.renderSize { renderSize = built.renderSize }
        let target = min(pendingSeek ?? clock.time, max(built.duration - 0.03, 0))
        pendingSeek = nil
        if let item = player.currentItem, structureKey == built.structureKey {
            // Same clips and timing: only the look changed. Swap the renderer in place, no flicker.
            item.videoComposition = built.videoComposition
            item.audioMix = built.audioMix
            if !isPlaying { seek(to: target) }
            return
        }
        let resume = isPlaying
        let item = built.makePlayerItem()
        structureKey = built.structureKey
        seekBusy = false
        seekWanted = nil
        player.replaceCurrentItem(with: item)
        endObserver = NotificationCenter.default
            .publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reachedEnd()
            }
        seek(to: target)
        if resume { player.play() }
    }
}

extension Project {
    /// The work of "Remove everything before here" (or "after here") on plain values, so it can be tested
    /// without a player. `time` is a second of the finished video inside the clip `clipID`.
    /// Before: needs more than a quarter second of that clip after `time`; the clip loses its beginning
    /// when `time` is more than a quarter second into it, and every earlier clip goes.
    /// After: the mirror image. True when something changed.
    mutating func removePart(beforePlayhead: Bool, clipID: UUID, time: Double) -> Bool {
        guard let index = clipIndex(id: clipID), let seg = layout.segment(for: clipID) else { return false }
        let edge: Double = 0.25
        let local: Double = time - seg.start
        let rest: Double = seg.duration - local
        if beforePlayhead {
            guard rest > edge else { return false }
            let trims: Bool = local > edge
            guard trims || index > 0 else { return false }
            if trims {
                switch clips[index].kind {
                case .video:
                    clips[index].trimStart = clips[index].trimStart + local * clips[index].speed
                case .photo:
                    clips[index].photoDuration = rest
                }
            }
            if index > 0 {
                clips.removeFirst(index)
            }
        } else {
            guard local > edge else { return false }
            let trims: Bool = rest > edge
            let lastIndex: Int = clips.count - 1
            guard trims || index < lastIndex else { return false }
            if trims {
                switch clips[index].kind {
                case .video:
                    clips[index].trimEnd = clips[index].trimStart + local * clips[index].speed
                case .photo:
                    clips[index].photoDuration = local
                }
            }
            if index < lastIndex {
                clips.removeLast(lastIndex - index)
            }
        }
        return true
    }
}

private extension Project {
    /// Keeps every number inside the range the renderer expects, whatever a panel wrote.
    mutating func sanitize() {
        for i in clips.indices {
            var c = clips[i]
            c.speed = min(max(c.speed, 0.25), 4)
            c.volume = min(max(c.volume, 0), 2)
            c.photoDuration = min(max(c.photoDuration, 0.5), Clip.maxPhotoDuration)
            c.rotation = ((c.rotation % 4) + 4) % 4
            c.brightness = min(max(c.brightness, -1), 1)
            c.contrast = min(max(c.contrast, -1), 1)
            c.saturation = min(max(c.saturation, -1), 1)
            c.warmth = min(max(c.warmth, -1), 1)
            c.filterStrength = min(max(c.filterStrength, 0), 1)
            if c.kind == .video {
                let length = max(c.sourceDuration, 0.1)
                let minSpan = min(Clip.minPlayDuration * c.speed, length)
                c.trimStart = min(max(c.trimStart, 0), max(length - minSpan, 0))
                c.trimEnd = min(max(c.trimEnd, c.trimStart + minSpan), length)
            }
            if var key = c.chroma {
                key.hue = min(max(key.hue, 0), 1)
                key.strength = min(max(key.strength, 0), 1)
                key.edge = min(max(key.edge, 0), 1)
                c.chroma = key
            }
            clips[i] = c
        }
        for i in soundEffects.indices {
            soundEffects[i].volume = min(max(soundEffects[i].volume, 0), 1)
            soundEffects[i].start = max(soundEffects[i].start, 0)
        }
        for i in overlays.indices {
            overlays[i].x = min(max(overlays[i].x, 0), 1)
            overlays[i].y = min(max(overlays[i].y, 0), 1)
            overlays[i].size = min(max(overlays[i].size, 0.02), 0.6)
            overlays[i].start = max(overlays[i].start, 0)
        }
        if var m = music {
            m.volume = min(max(m.volume, 0), 1)
            m.startOffset = max(m.startOffset, 0)
            m.fadeIn = min(max(m.fadeIn, 0), 10)
            m.fadeOut = min(max(m.fadeOut, 0), 10)
            music = m
        }
        for i in voiceOvers.indices {
            voiceOvers[i].volume = min(max(voiceOvers[i].volume, 0), 2)
            voiceOvers[i].start = max(voiceOvers[i].start, 0)
        }
    }
}
