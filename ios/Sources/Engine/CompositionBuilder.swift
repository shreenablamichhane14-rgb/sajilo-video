import AVFoundation
import CoreGraphics
import Foundation

// Turns a Project into an AVComposition, a video composition for FrameCompositor and an audio mix.
// Track IDs are fixed: video A = 1, video B = 2, clip sound A = 3, B = 4, music = 5, voice-overs = 6 and
// 9 to 19, green-screen backdrop videos = 7 (even clip index) and 8 (odd), fun sounds = 20 and up.

// MARK: - Private build state

/// A video (or carrier) file as the builder needs it.
fileprivate struct RenderVideoSource {
    /// Held on purpose: a track has only a weak reference to its asset, and an insert from a track
    /// whose asset is gone fails. The session keeps every source until the build is over.
    let asset: AVAsset
    let videoTrack: AVAssetTrack
    let videoRange: CMTimeRange
    let naturalSize: CGSize
    let preferredTransform: CGAffineTransform
    let audioTrack: AVAssetTrack?
    let audioRange: CMTimeRange
}

/// A sound file (music, a voice recording or a fun sound).
fileprivate struct RenderAudioSource {
    /// Held on purpose, like the asset of a video source.
    let asset: AVAsset
    let track: AVAssetTrack
    let range: CMTimeRange
}

/// One clip after it was put into the tracks. Times are ticks of 1/600 s.
fileprivate struct RenderPlacedClip {
    let startTicks: Int64
    let endTicks: Int64
    /// nil only when not even the black carrier could be placed.
    let layer: RenderLayer?
    /// The sound track (3 or 4) that carries this clip's sound, when it has any.
    let audioKey: CMPersistentTrackID?
    let volume: Float
}

fileprivate struct RenderVideoPlacement {
    let layer: RenderLayer
    let audioKey: CMPersistentTrackID?
}

/// One stretch of the finished video in which her own voice is heard. Times are ticks of 1/600 s.
fileprivate struct RenderTalkSpan {
    let startTicks: Int64
    let endTicks: Int64
}

/// The seconds she talks over the video. While she talks the clips' own sound and the music are turned
/// down, in the mix only: the project keeps the loudness she chose, so deleting a recording brings the
/// full sound back by itself.
fileprivate struct RenderTalkPlan {
    /// What is left of a clip's own sound while she talks.
    static let clipShare: Float = 0.25
    /// What is left of the music while she talks.
    static let musicShare: Float = 0.33
    /// The sound goes down over the 0.3 s before she starts and comes back over the 0.3 s after she ends.
    static let slopeTicks: Int64 = 180
    /// Recordings less than 1 s apart count as one stretch, so the sound does not pump up in between.
    static let joinTicks: Int64 = 600

    /// In time order, inside the video, at least `joinTicks` apart.
    let spans: [RenderTalkSpan]

    init(voices: [RenderTalkSpan], totalTicks: Int64) {
        let ordered = voices.sorted { first, second in
            if first.startTicks != second.startTicks { return first.startTicks < second.startTicks }
            return first.endTicks < second.endTicks
        }
        var joined: [RenderTalkSpan] = []
        for voice in ordered {
            let start = min(max(voice.startTicks, 0), totalTicks)
            let end = min(max(voice.endTicks, 0), totalTicks)
            if end <= start { continue }
            if let last = joined.last, start - last.endTicks < RenderTalkPlan.joinTicks {
                joined[joined.count - 1] = RenderTalkSpan(startTicks: last.startTicks,
                                                          endTicks: max(last.endTicks, end))
            } else {
                joined.append(RenderTalkSpan(startTicks: start, endTicks: end))
            }
        }
        spans = joined
    }

    /// The share of its own loudness another sound keeps at a time: 1 away from her voice, `quiet`
    /// under it, and a straight slope in between.
    func share(at tick: Int64, under quiet: Float) -> Float {
        let slope = RenderTalkPlan.slopeTicks
        for span in spans {
            if tick <= span.startTicks - slope || tick >= span.endTicks + slope { continue }
            if tick < span.startTicks {
                let done = Float(tick - (span.startTicks - slope)) / Float(slope)
                return 1 + (quiet - 1) * done
            }
            if tick <= span.endTicks { return quiet }
            let done = Float(tick - span.endTicks) / Float(slope)
            return quiet + (1 - quiet) * done
        }
        return 1
    }

    /// The times strictly between `low` and `high` at which that share starts or stops changing.
    func turningTicks(after low: Int64, before high: Int64) -> [Int64] {
        let slope = RenderTalkPlan.slopeTicks
        var result: [Int64] = []
        for span in spans {
            let candidates: [Int64] = [span.startTicks - slope, span.startTicks,
                                       span.endTicks, span.endTicks + slope]
            for tick in candidates where tick > low && tick < high {
                result.append(tick)
            }
        }
        return result
    }
}

/// How loud one sound is at one time.
fileprivate struct RenderVolumePoint {
    let tick: Int64
    let volume: Float
}

/// The loudness of one sound over its time as ONE list of points in time order, and that list written
/// into the audio mix. Everything that changes the loudness (the cross-fade with a neighbour, the
/// music's fades at the start and at the end, her voice) ends up in the same list, so no two ramps can
/// overlap in time.
fileprivate enum RenderVolumeCurve {

    /// A sound that rises from silence between `startTicks` and `fullFrom`, plays at `volume` until
    /// `fullUntil` and falls to silence at `endTicks` (no rise when `fullFrom` is the start, no fall when
    /// `fullUntil` is the end), turned down to `quiet` of that while she talks.
    static func points(startTicks: Int64, fullFrom: Int64, fullUntil: Int64, endTicks: Int64,
                       volume: Float, talk: RenderTalkPlan, quiet: Float) -> [RenderVolumePoint] {
        guard endTicks > startTicks else { return [] }
        let riseEnd = min(max(fullFrom, startTicks), endTicks)
        let fallStart = min(max(fullUntil, riseEnd), endTicks)
        var ticks: Set<Int64> = [startTicks, riseEnd, fallStart, endTicks]
        for tick in talk.turningTicks(after: startTicks, before: endTicks) {
            ticks.insert(tick)
        }
        var result: [RenderVolumePoint] = []
        for tick in ticks.sorted() {
            var own: Float = volume
            if tick < riseEnd {
                own = volume * Float(tick - startTicks) / Float(riseEnd - startTicks)
            } else if tick > fallStart {
                own = volume * Float(endTicks - tick) / Float(endTicks - fallStart)
            }
            let share: Float = talk.share(at: tick, under: quiet)
            result.append(RenderVolumePoint(tick: tick, volume: own * share))
        }
        return result
    }

    /// Writes the points in time order: a ramp between two points of different loudness, nothing between
    /// two of the same loudness (the level reached last stays), and one plain volume at the first point
    /// when the sound starts level.
    static func write(_ points: [RenderVolumePoint], to input: AVMutableAudioMixInputParameters) {
        guard let first = points.first else { return }
        if points.count == 1 {
            input.setVolume(first.volume, at: RenderTime.time(ticks: first.tick))
            return
        }
        var levelIsSet = false
        for index in 0..<(points.count - 1) {
            let from = points[index]
            let to = points[index + 1]
            if abs(from.volume - to.volume) < 0.0005 {
                if !levelIsSet {
                    input.setVolume(from.volume, at: RenderTime.time(ticks: from.tick))
                }
            } else {
                input.setVolumeRamp(fromStartVolume: from.volume, toEndVolume: to.volume,
                                    timeRange: RenderTime.range(fromTicks: from.tick, toTicks: to.tick))
            }
            levelIsSet = true
        }
    }
}

/// Opened files kept between builds. Every change to the video builds it again, and without this each
/// build opened every file anew. A file is served from here only while its size, its date and its file
/// number on the disk are the ones it had when it was opened: a file that is gone, or that was written
/// again, is never served and is opened (or refused) exactly as if there were no shelf. A file that
/// could not be opened is never put here.
fileprivate enum RenderSourceShelf {
    private struct KeptVideo {
        let stamp: String
        let source: RenderVideoSource
    }

    private struct KeptSound {
        let stamp: String
        let source: RenderAudioSource
    }

    private static let lock = NSLock()
    private static var videos: [String: KeptVideo] = [:]
    private static var sounds: [String: KeptSound] = [:]
    private static let limit = 64

    /// What tells one state of a file from another: its size, its date and its file number, read from
    /// the disk at this moment. nil when the file is not there.
    static func stamp(for url: URL) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else { return nil }
        var changed: Double = 0
        if let date = attributes[.modificationDate] as? Date {
            changed = date.timeIntervalSinceReferenceDate
        }
        var fileNumber: UInt64 = 0
        if let number = attributes[.systemFileNumber] as? NSNumber {
            fileNumber = number.uint64Value
        }
        return "\(size.int64Value)|\(changed)|\(fileNumber)"
    }

    /// The video kept for this path, when the file still has the stamp it was kept with.
    static func video(at path: String, stamp: String) -> RenderVideoSource? {
        lock.lock()
        defer { lock.unlock() }
        guard let kept = videos[path] else { return nil }
        if kept.stamp == stamp { return kept.source }
        videos[path] = nil
        return nil
    }

    /// The sound kept for this path, when the file still has the stamp it was kept with.
    static func sound(at path: String, stamp: String) -> RenderAudioSource? {
        lock.lock()
        defer { lock.unlock() }
        guard let kept = sounds[path] else { return nil }
        if kept.stamp == stamp { return kept.source }
        sounds[path] = nil
        return nil
    }

    static func keep(_ source: RenderVideoSource, at path: String, stamp: String) {
        lock.lock()
        defer { lock.unlock() }
        if videos.count >= limit { videos.removeAll() }
        videos[path] = KeptVideo(stamp: stamp, source: source)
    }

    static func keep(_ source: RenderAudioSource, at path: String, stamp: String) {
        lock.lock()
        defer { lock.unlock() }
        if sounds.count >= limit { sounds.removeAll() }
        sounds[path] = KeptSound(stamp: stamp, source: source)
    }

    /// Lets go of every file that is gone or was written again since it was opened, so a deleted file
    /// is not held open by the shelf. A build that is using such a file keeps it alive by itself.
    static func dropLost() {
        lock.lock()
        defer { lock.unlock() }
        var lostVideos: [String] = []
        for (path, kept) in videos {
            if RenderSourceShelf.stamp(for: URL(fileURLWithPath: path)) != kept.stamp {
                lostVideos.append(path)
            }
        }
        for path in lostVideos {
            videos[path] = nil
        }
        var lostSounds: [String] = []
        for (path, kept) in sounds {
            if RenderSourceShelf.stamp(for: URL(fileURLWithPath: path)) != kept.stamp {
                lostSounds.append(path)
            }
        }
        for path in lostSounds {
            sounds[path] = nil
        }
    }

    /// True when this file would be served from the shelf right now.
    static func holds(_ url: URL) -> Bool {
        guard let now = stamp(for: url) else { return false }
        lock.lock()
        defer { lock.unlock() }
        if let kept = videos[url.path], kept.stamp == now { return true }
        if let kept = sounds[url.path], kept.stamp == now { return true }
        return false
    }

    static func clear() {
        lock.lock()
        videos.removeAll()
        sounds.removeAll()
        lock.unlock()
    }
}

/// The mutable state of one build. Lives only inside `CompositionBuilder.build`. The files it opens
/// come from `RenderSourceShelf` when they were opened before, and stay there for the next build.
fileprivate final class RenderBuildSession {
    let composition = AVMutableComposition()
    let mediaFolder: URL
    let renderSize: CGSize

    /// Composition tracks by the ID we asked for (1...).
    private var tracks: [CMPersistentTrackID: AVMutableCompositionTrack] = [:]
    /// Where the last insert into a track ends.
    private var trackEnds: [CMPersistentTrackID: Int64] = [:]
    private var mixParameters: [CMPersistentTrackID: AVMutableAudioMixInputParameters] = [:]
    private var videoSources: [String: RenderVideoSource] = [:]
    /// Sound files by their path. Kept until the build ends, so their assets stay alive through every insert.
    private var audioSources: [String: RenderAudioSource] = [:]
    private var unreadableFiles: Set<String> = []
    private var carrier: RenderVideoSource?
    private var carrierWasLoaded = false

    init(mediaFolder: URL, renderSize: CGSize) {
        self.mediaFolder = mediaFolder
        self.renderSize = renderSize
    }

    // MARK: Tracks

    func endOfTrack(_ key: CMPersistentTrackID) -> Int64 {
        return trackEnds[key] ?? 0
    }

    /// The composition track for a fixed ID. It is created only when something is about to be inserted.
    private func track(_ key: CMPersistentTrackID, _ mediaType: AVMediaType) -> AVMutableCompositionTrack? {
        if let existing = tracks[key] { return existing }
        guard let made = composition.addMutableTrack(withMediaType: mediaType, preferredTrackID: key) else { return nil }
        tracks[key] = made
        return made
    }

    /// A track that got nothing (its first insert failed) must not stay in the composition.
    private func discardIfEmpty(_ key: CMPersistentTrackID) {
        guard let existing = tracks[key] else { return }
        let segments: [AVCompositionTrackSegment] = existing.segments ?? []
        if segments.isEmpty {
            composition.removeTrack(existing)
            tracks[key] = nil
            mixParameters[key] = nil
            trackEnds[key] = nil
        }
    }

    func parameters(for key: CMPersistentTrackID) -> AVMutableAudioMixInputParameters? {
        if let existing = mixParameters[key] { return existing }
        guard let soundTrack = tracks[key] else { return nil }
        let made = AVMutableAudioMixInputParameters(track: soundTrack)
        mixParameters[key] = made
        return made
    }

    func allMixParameters() -> [AVMutableAudioMixInputParameters] {
        var result: [AVMutableAudioMixInputParameters] = []
        for key in mixParameters.keys.sorted() {
            if let input = mixParameters[key] {
                result.append(input)
            }
        }
        return result
    }

    // MARK: Loading

    private static func loadVideoSource(url: URL) async -> RenderVideoSource? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        do {
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            guard let video = videoTracks.first else { return nil }
            let (naturalSize, preferredTransform, timeRange) =
                try await video.load(.naturalSize, .preferredTransform, .timeRange)
            guard naturalSize.width >= 1, naturalSize.height >= 1 else { return nil }
            guard timeRange.start.seconds.isFinite, timeRange.duration.seconds.isFinite,
                  timeRange.duration.seconds > 0 else { return nil }

            var audioTrack: AVAssetTrack?
            var audioRange = CMTimeRange.zero
            let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
            if let audio = audioTracks.first, let range = try? await audio.load(.timeRange),
               range.start.seconds.isFinite, range.duration.seconds.isFinite, range.duration.seconds > 0 {
                audioTrack = audio
                audioRange = range
            }
            return RenderVideoSource(asset: asset, videoTrack: video, videoRange: timeRange,
                                     naturalSize: naturalSize, preferredTransform: preferredTransform,
                                     audioTrack: audioTrack, audioRange: audioRange)
        } catch {
            print("SAJILO-ENGINE: could not read the video \(url.lastPathComponent): \(error)")
            return nil
        }
    }

    private static func loadAudioSource(url: URL) async -> RenderAudioSource? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        do {
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            guard let audio = audioTracks.first else { return nil }
            var range = try await audio.load(.timeRange)
            guard range.start.seconds.isFinite, range.duration.seconds.isFinite,
                  range.duration.seconds > 0 else { return nil }
            // Never trust more sound than the file says it has.
            if let fileDuration = try? await asset.load(.duration),
               fileDuration.seconds.isFinite, fileDuration.seconds > 0, range.end > fileDuration,
               fileDuration > range.start {
                range = CMTimeRange(start: range.start, end: fileDuration)
            }
            return RenderAudioSource(asset: asset, track: audio, range: range)
        } catch {
            print("SAJILO-ENGINE: could not read the sound \(url.lastPathComponent): \(error)")
            return nil
        }
    }

    /// True when the file of a clip that could not be placed is gone or cannot be read at all. False when
    /// the file is fine and only this piece of it has nothing to show (a trim at the very end of the
    /// file, a track that took no insert): that never was a reason to refuse a save.
    func cannotOpen(_ clip: Clip) -> Bool {
        switch clip.kind {
        case .video:
            return clip.fileName.isEmpty || unreadableFiles.contains(clip.fileName)
        case .photo:
            // `placePhoto` gives nil only for a photo that is not there or cannot be read.
            return true
        }
    }

    /// A video file: from the shelf when it is still the very file that was opened before, otherwise
    /// opened now and put on the shelf. nil, and nothing on the shelf, when it is gone or cannot be read.
    private static func openVideoSource(url: URL) async -> RenderVideoSource? {
        let stamp: String? = RenderSourceShelf.stamp(for: url)
        if let known = stamp, let kept = RenderSourceShelf.video(at: url.path, stamp: known) {
            return kept
        }
        guard let loaded = await RenderBuildSession.loadVideoSource(url: url) else { return nil }
        // Kept only when the file did not change while it was being opened.
        if let known = stamp, RenderSourceShelf.stamp(for: url) == known {
            RenderSourceShelf.keep(loaded, at: url.path, stamp: known)
        }
        return loaded
    }

    /// A sound file, the same way.
    private static func openAudioSource(url: URL) async -> RenderAudioSource? {
        let stamp: String? = RenderSourceShelf.stamp(for: url)
        if let known = stamp, let kept = RenderSourceShelf.sound(at: url.path, stamp: known) {
            return kept
        }
        guard let loaded = await RenderBuildSession.loadAudioSource(url: url) else { return nil }
        if let known = stamp, RenderSourceShelf.stamp(for: url) == known {
            RenderSourceShelf.keep(loaded, at: url.path, stamp: known)
        }
        return loaded
    }

    /// A video of the project, opened once for this build. The session's own list keeps it (and with it
    /// its asset) alive until the build ends, also when it came from the shelf.
    private func videoSource(fileName: String) async -> RenderVideoSource? {
        if fileName.isEmpty { return nil }
        if let known = videoSources[fileName] { return known }
        if unreadableFiles.contains(fileName) { return nil }
        let url = mediaFolder.appendingPathComponent(fileName)
        if let loaded = await RenderBuildSession.openVideoSource(url: url) {
            videoSources[fileName] = loaded
            return loaded
        }
        unreadableFiles.insert(fileName)
        return nil
    }

    /// A sound file, opened once for this build. The session keeps it (and with it its asset) until
    /// the build ends.
    private func audioSource(url: URL) async -> RenderAudioSource? {
        let key = url.path
        if let known = audioSources[key] { return known }
        guard let loaded = await RenderBuildSession.openAudioSource(url: url) else { return nil }
        audioSources[key] = loaded
        return loaded
    }

    private func carrierSource() async -> RenderVideoSource? {
        if carrierWasLoaded { return carrier }
        carrierWasLoaded = true
        guard let url = Bundle.main.url(forResource: "carrier", withExtension: "mp4") else { return nil }
        carrier = await RenderBuildSession.openVideoSource(url: url)
        return carrier
    }

    // MARK: Placing clips

    /// Puts a video clip (and its sound) into the tracks. nil when the file cannot be used.
    func placeVideo(clip: Clip, videoKey: CMPersistentTrackID, audioKey: CMPersistentTrackID,
                    startTicks: Int64, endTicks: Int64) async -> RenderVideoPlacement? {
        guard let source = await videoSource(fileName: clip.fileName) else { return nil }

        // Clamp the trim into what the file really holds.
        let fileStart = source.videoRange.start.seconds
        let fileEnd = source.videoRange.end.seconds
        let lowest = max(fileStart, 0.0)
        let trimStart: Double = clip.trimStart.isFinite ? clip.trimStart : lowest
        let trimEnd: Double = clip.trimEnd.isFinite ? clip.trimEnd : fileEnd
        let low = max(trimStart, lowest)
        let high = min(trimEnd, fileEnd)
        guard high - low >= 0.02 else { return nil }

        let oriented = RenderLayer.upright(naturalSize: source.naturalSize,
                                           preferredTransform: source.preferredTransform)
        guard oriented.size.width >= 1, oriented.size.height >= 1 else { return nil }

        let at = RenderTime.time(ticks: startTicks)
        let target = RenderTime.time(ticks: endTicks - startTicks)
        let sourceStart = RenderTime.time(low)
        var sourceDuration = RenderTime.time(high - low)
        if abs(sourceDuration.value - target.value) <= 2 {
            // Normal speed: take exactly the timeline length, so nothing has to be stretched.
            sourceDuration = target
        }
        if sourceStart + sourceDuration > source.videoRange.end {
            sourceDuration = source.videoRange.end - sourceStart
        }
        guard sourceDuration.seconds.isFinite, sourceDuration.seconds >= 0.02 else { return nil }

        guard let videoTrack = track(videoKey, .video) else { return nil }
        do {
            try videoTrack.insertTimeRange(CMTimeRange(start: sourceStart, duration: sourceDuration),
                                           of: source.videoTrack, at: at)
        } catch {
            print("SAJILO-ENGINE: insert failed for the video \(clip.fileName): \(error)")
            discardIfEmpty(videoKey)
            return nil
        }
        if sourceDuration != target {
            // Speed change (or a file a little shorter than expected): stretch to the timeline length.
            videoTrack.scaleTimeRange(CMTimeRange(start: at, duration: sourceDuration), toDuration: target)
        }
        trackEnds[videoKey] = endTicks

        var usedAudioKey: CMPersistentTrackID?
        if clip.hasAudio, let audioTrack = source.audioTrack {
            let ratio = target.seconds / sourceDuration.seconds
            let placedSound = placeClipSound(fileName: clip.fileName,
                                             track: audioTrack, trackRange: source.audioRange,
                                             wantedStart: sourceStart, wantedDuration: sourceDuration,
                                             ratio: ratio, audioKey: audioKey,
                                             startTicks: startTicks, endTicks: endTicks)
            if placedSound { usedAudioKey = audioKey }
        }

        let layer = RenderLayer(trackID: videoTrack.trackID, kind: .video,
                                naturalSize: source.naturalSize,
                                uprightTransform: oriented.transform,
                                uprightSize: oriented.size,
                                clip: clip, photo: nil,
                                start: RenderTime.seconds(ticks: startTicks),
                                duration: RenderTime.seconds(ticks: endTicks - startTicks))
        return RenderVideoPlacement(layer: layer, audioKey: usedAudioKey)
    }

    /// The sound of a video clip. `ratio` is timeline seconds per second of the file (1 / speed).
    /// `fileName` is only used to name the clip in the log.
    private func placeClipSound(fileName: String, track sourceTrack: AVAssetTrack, trackRange: CMTimeRange,
                                wantedStart: CMTime, wantedDuration: CMTime, ratio: Double,
                                audioKey: CMPersistentTrackID, startTicks: Int64, endTicks: Int64) -> Bool {
        guard ratio.isFinite, ratio > 0 else { return false }
        // The part of the wanted range that the sound track really has.
        let wantedEnd = wantedStart + wantedDuration
        let partStart = max(wantedStart, trackRange.start)
        let partEnd = min(wantedEnd, trackRange.end)
        guard partEnd > partStart else { return false }
        var part = partEnd - partStart
        guard part.seconds.isFinite, part.seconds >= 0.02 else { return false }

        let lead = (partStart - wantedStart).seconds * ratio
        var atTicks = startTicks + RenderTime.ticks(lead)
        atTicks = max(atTicks, endOfTrack(audioKey))
        guard atTicks < endTicks else { return false }
        let room = endTicks - atTicks

        let sameSpeed = abs(ratio - 1) < 0.002
        var scaledTicks: Int64 = 0
        if sameSpeed {
            // Normal speed: never stretch sound, just do not take more than fits.
            let roomTime = RenderTime.time(ticks: room)
            if part > roomTime { part = roomTime }
        } else {
            scaledTicks = min(RenderTime.ticks(part.seconds * ratio), room)
            guard scaledTicks > 0 else { return false }
        }

        guard let audioTrack = track(audioKey, .audio) else { return false }
        let at = RenderTime.time(ticks: atTicks)
        do {
            try audioTrack.insertTimeRange(CMTimeRange(start: partStart, duration: part), of: sourceTrack, at: at)
        } catch {
            print("SAJILO-ENGINE: insert failed for the sound of the video \(fileName): \(error)")
            discardIfEmpty(audioKey)
            return false
        }
        if !sameSpeed {
            let scaled = RenderTime.time(ticks: scaledTicks)
            if part != scaled {
                audioTrack.scaleTimeRange(CMTimeRange(start: at, duration: part), toDuration: scaled)
            }
        }
        trackEnds[audioKey] = endTicks
        return true
    }

    /// Black carrier frames for a stretch of the timeline. Returns the real track ID, nil when it failed.
    private func placeCarrier(videoKey: CMPersistentTrackID, startTicks: Int64, endTicks: Int64) async -> CMPersistentTrackID? {
        guard endTicks > startTicks, let source = await carrierSource() else { return nil }
        let target = RenderTime.time(ticks: endTicks - startTicks)
        let whole = source.videoRange.duration
        // Stay half a second clear of the file's end.
        var usable = whole - CMTime(value: 300, timescale: 600)
        if usable.seconds < 0.2 { usable = whole }
        guard usable.seconds.isFinite, usable.seconds >= 0.05 else { return nil }
        let sourceDuration = min(target, usable)

        guard let videoTrack = track(videoKey, .video) else { return nil }
        let at = RenderTime.time(ticks: startTicks)
        do {
            try videoTrack.insertTimeRange(CMTimeRange(start: source.videoRange.start, duration: sourceDuration),
                                           of: source.videoTrack, at: at)
        } catch {
            print("SAJILO-ENGINE: insert failed for the carrier carrier.mp4: \(error)")
            discardIfEmpty(videoKey)
            return nil
        }
        if sourceDuration != target {
            // Longer than the carrier file: stretch the black frames.
            videoTrack.scaleTimeRange(CMTimeRange(start: at, duration: sourceDuration), toDuration: target)
        }
        trackEnds[videoKey] = endTicks
        return videoTrack.trackID
    }

    /// Puts a photo clip into the tracks (as carrier frames; the compositor draws the photo).
    /// nil when the photo cannot be read. Throws when the carrier file is not in the app.
    func placePhoto(clip: Clip, videoKey: CMPersistentTrackID, startTicks: Int64, endTicks: Int64) async throws -> RenderLayer? {
        if clip.fileName.isEmpty { return nil }
        let url = mediaFolder.appendingPathComponent(clip.fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let longestSide = max(renderSize.width, renderSize.height)
        guard let photo = RenderPhotoSource(url: url, maxPixel: longestSide * 1.5) else { return nil }
        guard let trackID = await placeCarrier(videoKey: videoKey, startTicks: startTicks, endTicks: endTicks) else {
            throw EngineError.missingMedia("carrier.mp4")
        }
        return RenderLayer(trackID: trackID, kind: .photo,
                           naturalSize: .zero,
                           uprightTransform: .identity,
                           uprightSize: CGSize(width: clip.displayWidth, height: clip.displayHeight),
                           clip: clip, photo: photo,
                           start: RenderTime.seconds(ticks: startTicks),
                           duration: RenderTime.seconds(ticks: endTicks - startTicks))
    }

    /// Keeps the time of a clip that cannot be shown: black carrier frames, drawn as plain background.
    func placePlaceholder(clip: Clip, videoKey: CMPersistentTrackID, startTicks: Int64, endTicks: Int64) async -> RenderLayer? {
        guard let trackID = await placeCarrier(videoKey: videoKey, startTicks: startTicks, endTicks: endTicks) else {
            return nil
        }
        return RenderLayer(trackID: trackID, kind: .placeholder,
                           naturalSize: .zero,
                           uprightTransform: .identity,
                           uprightSize: .zero,
                           clip: clip, photo: nil,
                           start: RenderTime.seconds(ticks: startTicks),
                           duration: RenderTime.seconds(ticks: endTicks - startTicks))
    }

    // MARK: Green screen backdrops

    /// What shows behind a green-screen clip besides its plain colour: its photo, or its video put on the
    /// backdrop track `videoKey` (7 or 8) for the clip's time. nil when the clip names no file or the file
    /// cannot be used: the compositor then draws the plain colour.
    func placeBackdrop(for clip: Clip, videoKey: CMPersistentTrackID,
                       startTicks: Int64, endTicks: Int64) async -> RenderBackdrop? {
        guard let chroma = clip.chroma, let name = chroma.backdropFileName, !name.isEmpty else { return nil }
        let url = mediaFolder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }

        if chroma.backdropIsVideo {
            return await placeBackdropVideo(fileName: name, videoKey: videoKey,
                                            startTicks: startTicks, endTicks: endTicks)
        }
        // A photo: decoded like a photo clip, when a frame first needs it.
        let longestSide = max(renderSize.width, renderSize.height)
        guard let photo = RenderPhotoSource(url: url, maxPixel: longestSide * 1.5) else { return nil }
        return RenderBackdrop(photo: photo, trackID: kCMPersistentTrackID_Invalid,
                              naturalSize: .zero, uprightTransform: .identity)
    }

    /// A backdrop video: picture only, at normal speed from its beginning, started again as often as
    /// needed to cover the clip's time.
    private func placeBackdropVideo(fileName: String, videoKey: CMPersistentTrackID,
                                    startTicks: Int64, endTicks: Int64) async -> RenderBackdrop? {
        guard let source = await videoSource(fileName: fileName) else { return nil }
        let oriented = RenderLayer.upright(naturalSize: source.naturalSize,
                                           preferredTransform: source.preferredTransform)
        guard oriented.size.width >= 1, oriented.size.height >= 1 else { return nil }

        // One round of the video in whole ticks, rounded down, so a piece never reaches past the end of the file.
        let pieceTicks = Int64((source.videoRange.duration.seconds * 600).rounded(.down))
        guard pieceTicks >= 60 else { return nil }

        // Never insert before something that is already in the track.
        let firstTick = max(startTicks, endOfTrack(videoKey))
        guard firstTick < endTicks, let backdropTrack = track(videoKey, .video) else { return nil }
        var cursor = firstTick
        var rounds = 0
        while cursor < endTicks && rounds < 3000 {
            let ticks = min(pieceTicks, endTicks - cursor)
            do {
                try backdropTrack.insertTimeRange(CMTimeRange(start: source.videoRange.start,
                                                              duration: RenderTime.time(ticks: ticks)),
                                                  of: source.videoTrack, at: RenderTime.time(ticks: cursor))
            } catch {
                print("SAJILO-ENGINE: insert failed for the backdrop video \(fileName): \(error)")
                break
            }
            cursor += ticks
            rounds += 1
        }
        if cursor == firstTick {
            // Nothing went in: no backdrop video, the plain colour is drawn.
            discardIfEmpty(videoKey)
            return nil
        }
        trackEnds[videoKey] = cursor
        return RenderBackdrop(photo: nil, trackID: backdropTrack.trackID,
                              naturalSize: source.naturalSize, uprightTransform: oriented.transform)
    }

    // MARK: Music and voice

    /// Music from 0 with `startOffset` skipped, repeated to the end when it loops. How loud it is comes
    /// afterwards, from `setMusicVolume`, once it is known where she talks.
    func placeMusic(_ music: MusicTrack, totalTicks: Int64) async {
        let musicKey: CMPersistentTrackID = 5
        var found: URL?
        if let id = music.builtInID, !id.isEmpty {
            found = BuiltInMusic.url(forID: id)
        }
        if found == nil, let name = music.fileName, !name.isEmpty {
            found = mediaFolder.appendingPathComponent(name)
        }
        guard let url = found, let source = await audioSource(url: url) else { return }

        let fileStart = source.range.start.seconds
        let length = source.range.duration.seconds
        guard length >= 0.2 else { return }
        var offset = RenderMath.clamp(music.startOffset, 0, length, fallback: 0)
        if length - offset < 0.5 { offset = 0 }
        // Whole ticks, rounded down and one short, so a piece never reaches past the end of the file.
        let pieceTicks = Int64(((length - offset) * 600).rounded(.down)) - 1
        guard pieceTicks >= 60 else { return }
        let pieceStart = RenderTime.time(fileStart + offset)

        guard let musicTrack = track(musicKey, .audio) else { return }
        var cursor: Int64 = 0
        var rounds = 0
        while cursor < totalTicks && rounds < 5000 {
            let ticks = min(pieceTicks, totalTicks - cursor)
            if ticks <= 0 { break }
            do {
                try musicTrack.insertTimeRange(CMTimeRange(start: pieceStart, duration: RenderTime.time(ticks: ticks)),
                                               of: source.track, at: RenderTime.time(ticks: cursor))
            } catch {
                print("SAJILO-ENGINE: insert failed for the music \(url.lastPathComponent): \(error)")
                break
            }
            cursor += ticks
            rounds += 1
            if !music.loops { break }
        }
        if cursor == 0 {
            discardIfEmpty(musicKey)
            return
        }
        trackEnds[musicKey] = cursor
    }

    /// How loud the music is: it comes in over its `fadeIn` seconds from the start of the video (0: at its
    /// own volume from the first moment), is quieter while she talks, and goes out over its `fadeOut`
    /// seconds at the end of the video. `CompositionBuilder.musicFadeTicks` cuts the two fades so that
    /// they can never meet. Does nothing when no music went into the video.
    func setMusicVolume(_ music: MusicTrack, totalTicks: Int64, talk: RenderTalkPlan) {
        let musicKey: CMPersistentTrackID = 5
        guard let musicInput = self.parameters(for: musicKey) else { return }
        let volume = Float(RenderMath.clamp(music.volume, 0, 1, fallback: 0.45))
        let fades = CompositionBuilder.musicFadeTicks(fadeIn: music.fadeIn, fadeOut: music.fadeOut,
                                                      totalTicks: totalTicks)
        let points = RenderVolumeCurve.points(startTicks: 0, fullFrom: fades.rise,
                                              fullUntil: totalTicks - fades.fall, endTicks: totalTicks,
                                              volume: volume, talk: talk, quiet: RenderTalkPlan.musicShare)
        RenderVolumeCurve.write(points, to: musicInput)
    }

    /// Voice recordings at their start. One track is enough when they do not overlap, otherwise more are used.
    /// Hands back the stretches of the video in which a recording really plays.
    func placeVoiceOvers(_ voiceOvers: [VoiceOver], totalTicks: Int64) async -> [RenderTalkSpan] {
        let ordered = voiceOvers.sorted { first, second in
            if first.start != second.start { return first.start < second.start }
            return first.fileName < second.fileName
        }
        var heard: [RenderTalkSpan] = []
        var voiceKeys: [CMPersistentTrackID] = []
        for voice in ordered {
            if voice.fileName.isEmpty || !voice.start.isFinite { continue }
            let startTicks = RenderTime.ticks(voice.start)
            if startTicks >= totalTicks { continue }
            let url = mediaFolder.appendingPathComponent(voice.fileName)
            guard let source = await audioSource(url: url) else { continue }

            let fileLength = source.range.duration.seconds
            var wanted = fileLength
            if voice.duration.isFinite, voice.duration > 0.01 {
                wanted = min(voice.duration, fileLength)
            }
            var ticks = Int64((wanted * 600).rounded(.down))
            if wanted >= fileLength { ticks -= 1 }
            ticks = min(ticks, totalTicks - startTicks)
            if ticks < 12 { continue }

            // The first voice track that is free at this time, or a new one.
            var chosen: CMPersistentTrackID?
            for key in voiceKeys {
                if endOfTrack(key) <= startTicks {
                    chosen = key
                    break
                }
            }
            if chosen == nil {
                // Voice tracks are 6 and 9 to 19: 7 and 8 belong to the green-screen backdrop videos.
                if voiceKeys.count >= 12 { continue }
                let key: CMPersistentTrackID = voiceKeys.isEmpty ? 6 : CMPersistentTrackID(8 + voiceKeys.count)
                voiceKeys.append(key)
                chosen = key
            }
            guard let key = chosen, let voiceTrack = track(key, .audio) else { continue }
            let at = RenderTime.time(ticks: startTicks)
            do {
                try voiceTrack.insertTimeRange(CMTimeRange(start: source.range.start, duration: RenderTime.time(ticks: ticks)),
                                               of: source.track, at: at)
            } catch {
                print("SAJILO-ENGINE: insert failed for the voice-over \(voice.fileName): \(error)")
                discardIfEmpty(key)
                continue
            }
            trackEnds[key] = startTicks + ticks
            heard.append(RenderTalkSpan(startTicks: startTicks, endTicks: startTicks + ticks))
            if let voiceInput = self.parameters(for: key) {
                let volume = Float(RenderMath.clamp(voice.volume, 0, 2, fallback: 1))
                voiceInput.setVolume(volume, at: at)
            }
        }
        return heard
    }

    // MARK: Fun sounds

    /// Fun sounds: each plays its whole file from its start, cut at the end of the video, at its own volume.
    /// They use the tracks 20 and up: two sounds that overlap in time go on different tracks, and a track
    /// is used again once it is free. A sound this app does not ship is skipped.
    func placeSoundEffects(_ effects: [SoundEffect], totalTicks: Int64) async {
        let ordered = effects.sorted { first, second in
            if first.start != second.start { return first.start < second.start }
            return first.soundID < second.soundID
        }
        var soundKeys: [CMPersistentTrackID] = []
        for effect in ordered {
            if effect.soundID.isEmpty || !effect.start.isFinite { continue }
            guard let url = BuiltInSounds.url(forID: effect.soundID) else { continue }
            let startTicks = RenderTime.ticks(effect.start)
            if startTicks >= totalTicks { continue }
            guard let source = await audioSource(url: url) else { continue }

            // The whole file in whole ticks, rounded down and one short, so it never reaches past the
            // end of the file. Cut where the video ends.
            var ticks = Int64((source.range.duration.seconds * 600).rounded(.down)) - 1
            ticks = min(ticks, totalTicks - startTicks)
            if ticks < 12 { continue }

            // The first sound track that is free at this time, or a new one.
            var chosen: CMPersistentTrackID?
            for key in soundKeys {
                if endOfTrack(key) <= startTicks {
                    chosen = key
                    break
                }
            }
            if chosen == nil {
                if soundKeys.count >= 12 { continue }
                let key = CMPersistentTrackID(20 + soundKeys.count)
                soundKeys.append(key)
                chosen = key
            }
            guard let key = chosen, let soundTrack = track(key, .audio) else { continue }
            let at = RenderTime.time(ticks: startTicks)
            do {
                try soundTrack.insertTimeRange(CMTimeRange(start: source.range.start, duration: RenderTime.time(ticks: ticks)),
                                               of: source.track, at: at)
            } catch {
                print("SAJILO-ENGINE: insert failed for the fun sound \(effect.soundID): \(error)")
                discardIfEmpty(key)
                continue
            }
            trackEnds[key] = startTicks + ticks
            if let soundInput = self.parameters(for: key) {
                let volume = Float(RenderMath.clamp(effect.volume, 0, 1, fallback: 0.8))
                soundInput.setVolume(volume, at: at)
            }
        }
    }
}

// MARK: - Builder

enum CompositionBuilder {

    /// A string that changes exactly when the AVComposition's tracks or timing would change.
    /// It does not change for: filter, adjustments, mirror, fill, background, overlays, volumes, nor for a
    /// green screen's hue, strength, backdrop photo or backdrop colour. A rotation changes it only when it
    /// changes the shape of the picture (the first clip turned by a quarter on the "original" canvas).
    /// The music's two fades are loudness, like its volume: they do not change it either. Where the song
    /// starts (`startOffset`) does: other sound goes into the track.
    static func structureKey(for project: Project) -> String {
        var parts: [String] = []
        parts.append("canvas=\(project.canvas.rawValue)")
        // The shape of the picture, and with it the render size.
        parts.append("aspect=" + String(format: "%.3f", Double(project.canvasAspect)))
        parts.append("transition=\(project.transition.rawValue)")
        for clip in project.clips {
            // A backdrop VIDEO sits on its own track. A backdrop photo or colour is only drawn.
            var backdrop: String = "bv-"
            if let chroma = clip.chroma, chroma.backdropIsVideo,
               let name = chroma.backdropFileName, !name.isEmpty {
                backdrop = "bv=" + name
            }
            switch clip.kind {
            case .video:
                let sound: String = clip.hasAudio ? "a" : "n"
                let fields: [String] = ["v", clip.fileName, number(clip.trimStart), number(clip.trimEnd),
                                        number(clip.speed), sound, backdrop]
                parts.append(fields.joined(separator: ":"))
            case .photo:
                let fields: [String] = ["p", clip.fileName, number(clip.photoDuration), backdrop]
                parts.append(fields.joined(separator: ":"))
            }
        }
        if let music = project.music {
            let builtIn: String = music.builtInID ?? ""
            let file: String = music.fileName ?? ""
            let repeats: String = music.loops ? "loop" : "once"
            let fields: [String] = ["m", builtIn, file, number(music.startOffset), repeats]
            parts.append(fields.joined(separator: ":"))
        } else {
            parts.append("m:none")
        }
        let voices = project.voiceOvers.sorted { first, second in
            if first.start != second.start { return first.start < second.start }
            return first.fileName < second.fileName
        }
        for voice in voices {
            let fields: [String] = ["vo", voice.fileName, number(voice.start), number(voice.duration)]
            parts.append(fields.joined(separator: ":"))
        }
        // Fun sounds: which sound and when. Never how loud.
        let sounds = project.soundEffects.sorted { first, second in
            if first.start != second.start { return first.start < second.start }
            return first.soundID < second.soundID
        }
        for sound in sounds {
            let fields: [String] = ["fx", sound.soundID, number(sound.start)]
            parts.append(fields.joined(separator: ":"))
        }
        return parts.joined(separator: "|")
    }

    private static func number(_ value: Double) -> String {
        return String(format: "%.4f", value)
    }

    /// The photos these layers draw: a photo clip's own picture and the photo behind a green-screen clip.
    private static func photoSources(of layers: [RenderLayer]) -> [RenderPhotoSource] {
        var found: [RenderPhotoSource] = []
        for layer in layers {
            if let photo = layer.photo {
                found.append(photo)
            }
            if let behind = layer.backdrop?.photo {
                found.append(behind)
            }
        }
        return found
    }

    /// Builds everything needed to play or export the project.
    static func build(project: Project, mediaFolder: URL, options: RenderOptions) async throws -> BuiltComposition {
        guard !project.clips.isEmpty else { throw EngineError.emptyProject }
        let layout = TimelineLayout(project: project)
        let totalTicks = RenderTime.ticks(layout.total)
        guard totalTicks > 0 else { throw EngineError.emptyProject }

        let askedShortSide: CGFloat = options.shortSide.isFinite ? options.shortSide : 540
        let shortSide: CGFloat = max(askedShortSide, 32)
        let renderSize = project.renderSize(shortSide: shortSide)
        let fps = max(options.fps, 1)
        // Files that were deleted or written again since the last build leave the shelf first.
        RenderSourceShelf.dropLost()
        let session = RenderBuildSession(mediaFolder: mediaFolder, renderSize: renderSize)

        // 1. Clips, in timeline order, exactly where the layout says.
        var placed: [RenderPlacedClip] = []
        var firstMissing: String?
        /// The first clip whose file is gone or unreadable. Saving refuses it (RenderOptions.failOnMissing).
        var firstLost: String?
        var usableClips = 0
        /// The photos met so far. Each photo gets its number, so every second one zooms the other way.
        var photoCount: Int = 0
        // The polish engine (`Project.polish`): every file is measured once and remembered while the app
        // runs, so each clip can carry what it needs to look its best. Off: no clip carries anything.
        var tunings: [String: PolishTuning] = [:]
        if project.polish {
            tunings = await PolishAnalyser.tunings(for: project.clips, mediaFolder: mediaFolder)
        }

        for (index, clip) in project.clips.enumerated() {
            if index >= layout.segments.count { break }
            let segment = layout.segments[index]
            let videoKey: CMPersistentTrackID = index % 2 == 0 ? 1 : 2
            let audioKey: CMPersistentTrackID = index % 2 == 0 ? 3 : 4

            var startTicks = min(RenderTime.ticks(segment.start), totalTicks)
            let endTicks = min(RenderTime.ticks(segment.end), totalTicks)
            // Never insert before something that is already in the track.
            startTicks = max(startTicks, session.endOfTrack(videoKey))
            if endTicks <= startTicks { continue }

            var layer: RenderLayer?
            var soundKey: CMPersistentTrackID?
            if clip.playDuration >= 0.05 {
                switch clip.kind {
                case .video:
                    if let done = await session.placeVideo(clip: clip, videoKey: videoKey, audioKey: audioKey,
                                                           startTicks: startTicks, endTicks: endTicks) {
                        layer = done.layer
                        soundKey = done.audioKey
                    }
                case .photo:
                    layer = try await session.placePhoto(clip: clip, videoKey: videoKey,
                                                         startTicks: startTicks, endTicks: endTicks)
                    // A photo cut in two gets neighbouring numbers: the first half ends at the scale
                    // where the second begins.
                    if var moving = layer {
                        moving.photoIndex = photoCount
                        layer = moving
                    }
                    photoCount += 1
                }
                if layer == nil && firstMissing == nil {
                    firstMissing = clip.fileName
                }
                if layer == nil && firstLost == nil && session.cannotOpen(clip) {
                    firstLost = clip.fileName
                }
            }
            if var usable = layer {
                usableClips += 1
                if project.polish {
                    // A clip that could not be measured is still finished, with its colours left alone.
                    usable.polish = tunings[clip.fileName] ?? PolishTuning.plain
                }
                if clip.chroma != nil {
                    // Green screen: the clip's backdrop. A backdrop video goes on its own track,
                    // 7 for a clip with an even index, 8 for an odd one.
                    let backdropKey: CMPersistentTrackID = index % 2 == 0 ? 7 : 8
                    usable.backdrop = await session.placeBackdrop(for: clip, videoKey: backdropKey,
                                                                  startTicks: startTicks, endTicks: endTicks)
                }
                layer = usable
            } else {
                // Skipped clip: its time stays in the video as plain background.
                layer = await session.placePlaceholder(clip: clip, videoKey: videoKey,
                                                       startTicks: startTicks, endTicks: endTicks)
            }
            let volume = Float(RenderMath.clamp(clip.volume, 0, 2, fallback: 1))
            placed.append(RenderPlacedClip(startTicks: startTicks, endTicks: endTicks, layer: layer,
                                           audioKey: soundKey, volume: volume))
        }

        // Saving: a clip whose file is lost stops the work here, before the long wait. The preview goes on.
        if options.failOnMissing, let name = firstLost {
            throw EngineError.missingMedia(name)
        }

        guard usableClips > 0 else {
            if let name = firstMissing { throw EngineError.missingMedia(name) }
            throw EngineError.emptyProject
        }

        // A photo that opens the video starts decoding now, on its own queue, while the sounds and the
        // texts are still being prepared.
        if let opening = placed.first?.layer {
            for photo in photoSources(of: [opening]) {
                photo.warm()
            }
        }

        // 2. Music, voice recordings and fun sounds go into their tracks.
        if let music = project.music {
            await session.placeMusic(music, totalTicks: totalTicks)
        }
        var heardVoices: [RenderTalkSpan] = []
        if !project.voiceOvers.isEmpty {
            heardVoices = await session.placeVoiceOvers(project.voiceOvers, totalTicks: totalTicks)
        }
        if !project.soundEffects.isEmpty {
            await session.placeSoundEffects(project.soundEffects, totalTicks: totalTicks)
        }

        // 3. How loud the clips and the music are. Where she talks (recordings less than 1 s apart count
        //    as one stretch) both are turned down, here in the mix and nowhere else.
        //    Clip sound: the clip's own volume, ramped across the overlaps with its neighbours. The clips
        //    of one sound track never share time and come in time order, so its ramps do too.
        let talk = RenderTalkPlan(voices: heardVoices, totalTicks: totalTicks)
        for (position, item) in placed.enumerated() {
            guard let key = item.audioKey, let clipInput = session.parameters(for: key) else { continue }
            var fadeInEnd = item.startTicks
            if position > 0 {
                let previous = placed[position - 1]
                if previous.endTicks > item.startTicks {
                    fadeInEnd = min(previous.endTicks, item.endTicks)
                }
            }
            var fadeOutStart = item.endTicks
            if position + 1 < placed.count {
                let next = placed[position + 1]
                if next.startTicks < item.endTicks {
                    fadeOutStart = max(next.startTicks, item.startTicks)
                }
            }
            if fadeInEnd > fadeOutStart {
                let middle = (item.startTicks + item.endTicks) / 2
                fadeInEnd = middle
                fadeOutStart = middle
            }
            let points = RenderVolumeCurve.points(startTicks: item.startTicks, fullFrom: fadeInEnd,
                                                  fullUntil: fadeOutStart, endTicks: item.endTicks,
                                                  volume: item.volume, talk: talk,
                                                  quiet: RenderTalkPlan.clipShare)
            RenderVolumeCurve.write(points, to: clipInput)
        }
        if let music = project.music {
            session.setMusicVolume(music, totalTicks: totalTicks, talk: talk)
        }

        // 4. Overlays, on the main actor. A text or sticker that an earlier build drew is not drawn again.
        let totalSeconds = RenderTime.seconds(ticks: totalTicks)
        let overlays = await OverlayRenderer.renderAll(project.overlays, canvas: renderSize, total: totalSeconds)

        // 5. Instructions: cut the timeline at every clip start and end. Each piece holds the clips that
        //    are on screen for all of it: one normally, two during a transition, none in a hole.
        var cutSet: Set<Int64> = [0, totalTicks]
        for item in placed {
            cutSet.insert(item.startTicks)
            cutSet.insert(item.endTicks)
        }
        let cuts = cutSet.filter { $0 >= 0 && $0 <= totalTicks }.sorted()
        var pieces: [(range: CMTimeRange, layers: [RenderLayer])] = []
        if cuts.count >= 2 {
            for position in 0..<(cuts.count - 1) {
                let from = cuts[position]
                let to = cuts[position + 1]
                if to <= from { continue }
                var active = placed.filter { $0.startTicks <= from && $0.endTicks >= to }
                if active.count > 2 {
                    active = Array(active.suffix(2))
                }
                var layers: [RenderLayer] = []
                for item in active {
                    if let layer = item.layer {
                        layers.append(layer)
                    }
                }
                pieces.append((range: RenderTime.range(fromTicks: from, toTicks: to), layers: layers))
            }
        }
        // Each piece also names the photos of the two pieces after it, which it does not draw itself:
        // the compositor has them decoded ahead, so a new photo does not hold up its first frame.
        var instructions: [RenderInstruction] = []
        for (position, piece) in pieces.enumerated() {
            let own: [RenderPhotoSource] = photoSources(of: piece.layers)
            var upcoming: [RenderPhotoSource] = []
            var ahead = position + 1
            while ahead < pieces.count && ahead <= position + 2 {
                for photo in photoSources(of: pieces[ahead].layers) {
                    let isOwn: Bool = own.contains(where: { $0 === photo })
                    let isListed: Bool = upcoming.contains(where: { $0 === photo })
                    if !isOwn && !isListed {
                        upcoming.append(photo)
                    }
                }
                ahead += 1
            }
            let style: TransitionStyle = piece.layers.count >= 2 ? project.transition : .none
            instructions.append(RenderInstruction(timeRange: piece.range,
                                                  layers: piece.layers,
                                                  transition: style,
                                                  canvas: renderSize,
                                                  background: project.background,
                                                  overlays: overlays,
                                                  total: totalSeconds,
                                                  upcoming: upcoming))
        }
        guard !instructions.isEmpty else { throw EngineError.emptyProject }

        // 6. The video composition: our compositor, SDR Rec. 709.
        let videoComposition = AVMutableVideoComposition()
        videoComposition.customVideoCompositorClass = FrameCompositor.self
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: fps)
        videoComposition.instructions = instructions
        videoComposition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        videoComposition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        videoComposition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2

        // 7. The audio mix, only when there is sound.
        var audioMix: AVAudioMix?
        let mixParameters = session.allMixParameters()
        if !mixParameters.isEmpty {
            let mix = AVMutableAudioMix()
            mix.inputParameters = mixParameters
            audioMix = mix
        }

        let finished: AVComposition = (session.composition.copy() as? AVComposition) ?? session.composition
        return BuiltComposition(composition: finished,
                                videoComposition: videoComposition,
                                audioMix: audioMix,
                                layout: layout,
                                duration: totalSeconds,
                                renderSize: renderSize,
                                structureKey: structureKey(for: project))
    }
}

// MARK: - The music's fades

extension CompositionBuilder {

    /// How long the music's two fades are in a video of `totalTicks`, in ticks of 1/600 s: `rise` from
    /// the start of the video, `fall` to its end. What the project asks for is cut so that the two can
    /// never meet: with a fade in, each of them gets at most 45 percent of the video. Without a fade in
    /// nothing can meet the fade out, and it keeps the limit it always had, the length of the video: so
    /// `fadeIn` 0 with `fadeOut` 1.5 gives exactly the curve of the versions before 1.6.
    /// Pure and cheap. Never fails: a value that is not a number counts as the default.
    static func musicFadeTicks(fadeIn: Double, fadeOut: Double, totalTicks: Int64) -> (rise: Int64, fall: Int64) {
        let total: Int64 = max(totalTicks, 0)
        // 45 percent of the video in whole ticks, rounded down.
        let share: Int64 = (total * 9) / 20
        let askedIn: Int64 = RenderTime.ticks(RenderMath.clamp(fadeIn, 0, 10, fallback: 0))
        let askedOut: Int64 = RenderTime.ticks(RenderMath.clamp(fadeOut, 0, 10,
                                                                fallback: MusicTrack.defaultFadeOut))
        let rise: Int64 = min(askedIn, share)
        let fallLimit: Int64 = rise > 0 ? share : total
        let fall: Int64 = min(askedOut, fallLimit)
        return (rise: rise, fall: fall)
    }
}

// MARK: - What is kept between builds

extension CompositionBuilder {

    /// Lets go of everything that is kept between builds: the opened video and sound files, and the
    /// drawn texts and stickers. The editor calls it when it closes, so nothing outlives it. A build
    /// that is running at that moment is not disturbed: it holds what it uses by itself.
    static func forgetSources() {
        RenderSourceShelf.clear()
        OverlayRenderer.forgetDrawn()
    }

    /// True when the next build would take this video or sound file from what is kept, without opening
    /// it again. Never true for a file that is gone or was written again. For the tests.
    static func keepsSource(at url: URL) -> Bool {
        return RenderSourceShelf.holds(url)
    }
}
