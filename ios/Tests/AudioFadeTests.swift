import AVFoundation
import XCTest
@testable import Sajilo

// The music's two fades (since 1.6): the song comes in over `MusicTrack.fadeIn` seconds from the start
// of the video and goes out over `MusicTrack.fadeOut` seconds at its end. They are looked at in the
// sound mix, the way VoiceMixTests looks at the turning down under her voice: which change of loudness
// is under way at a given moment. The music's track always has the ID 5.

// MARK: - Helpers outside the test class

/// Collects what the validation of a video composition complains about, so a failure explains itself.
private final class AudioFadeValidationLog: NSObject, AVVideoCompositionValidationHandling {
    var problems: [String] = []

    func videoComposition(_ videoComposition: AVVideoComposition,
                          shouldContinueValidatingAfterFindingInvalidValueForKey key: String) -> Bool {
        problems.append("invalid value for key \(key)")
        return true
    }

    func videoComposition(_ videoComposition: AVVideoComposition,
                          shouldContinueValidatingAfterFindingEmptyTimeRange timeRange: CMTimeRange) -> Bool {
        problems.append("no instruction from \(timeRange.start.seconds) for \(timeRange.duration.seconds) s")
        return true
    }

    func videoComposition(_ videoComposition: AVVideoComposition,
                          shouldContinueValidatingAfterFindingInvalidTimeRangeIn videoCompositionInstruction: AVVideoCompositionInstructionProtocol) -> Bool {
        let range = videoCompositionInstruction.timeRange
        problems.append("bad instruction time range from \(range.start.seconds) for \(range.duration.seconds) s")
        return true
    }
}

/// The synchronous validation call, kept in a function that is not async on purpose.
private func audioFadeValidate(_ videoComposition: AVVideoComposition, asset: AVAsset, log: AudioFadeValidationLog) -> Bool {
    let range = CMTimeRange(start: .zero, duration: asset.duration)
    return videoComposition.isValid(for: asset, timeRange: range, validationDelegate: log)
}

/// What the mix says about the music at one moment: a stretch of time with the loudness at its two ends.
private struct AudioFadeAnswer {
    let from: Float
    let to: Float
    /// Where the stretch begins and ends, in seconds of the finished video.
    let start: Double
    let end: Double
    /// False when the asked time lies in no stretch: the system then hands back the NEXT one.
    let holds: Bool

    /// True when the loudness is really changing at the asked time.
    var isChanging: Bool {
        return holds && abs(from - to) > 0.01
    }
}

/// The music's part of the mix. Its track always has the ID 5.
private func audioFadeMusicInput(in mix: AVAudioMix) -> AVAudioMixInputParameters? {
    for input in mix.inputParameters where input.trackID == 5 {
        return input
    }
    return nil
}

/// What the mix answers for the music at `seconds`, written into the log. nil when the music is not in
/// the mix or the time lies behind everything that was set for it.
private func audioFadeMusicAnswer(in mix: AVAudioMix, at seconds: Double) -> AudioFadeAnswer? {
    guard let input = audioFadeMusicInput(in: mix) else {
        print("SAJILO-TEST: audio fade, music at \(seconds) s: the music is not in the mix")
        return nil
    }
    let time = CMTime(value: Int64((seconds * 600).rounded()), timescale: 600)
    var startVolume: Float = -1
    var endVolume: Float = -1
    var range = CMTimeRange.zero
    let found = input.getVolumeRamp(for: time, startVolume: &startVolume, endVolume: &endVolume, timeRange: &range)
    print("SAJILO-TEST: audio fade, music at \(seconds) s: found \(found), "
          + "volume \(startVolume) to \(endVolume), from \(range.start.seconds) s for \(range.duration.seconds) s")
    guard found else { return nil }
    return AudioFadeAnswer(from: startVolume, to: endVolume,
                           start: range.start.seconds, end: range.end.seconds,
                           holds: range.containsTime(time))
}

/// The change of the music's loudness that is under way at `seconds`, nil while the music is level
/// there. For a time that lies in no ramp the system hands back the NEXT ramp, and a level stretch comes
/// back as a ramp between two equal volumes: so only an answer whose time range holds the asked time and
/// whose two volumes differ counts, as in VoiceMixTests.
private func audioFadeMusicRamp(in mix: AVAudioMix, at seconds: Double) -> AudioFadeAnswer? {
    guard let answer = audioFadeMusicAnswer(in: mix, at: seconds), answer.isChanging else { return nil }
    return answer
}

// MARK: - Tests

final class AudioFadeTests: XCTestCase {

    private var folder: URL!

    /// The music's own volume in these projects.
    private let musicVolume: Double = 0.6
    /// How many copies of the sample this test has made: every copy gets a file name of its own.
    private var copiesMade: Int = 0

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-audiofade-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        folder = url
        copiesMade = 0
    }

    override func tearDownWithError() throws {
        if let used = folder {
            try? FileManager.default.removeItem(at: used)
        }
        folder = nil
        try super.tearDownWithError()
    }

    // MARK: Set-up

    private func audioFadeSampleURL(_ resource: String) throws -> URL {
        let name = resource as NSString
        let found = Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension)
        return try XCTUnwrap(found, "The sample \(resource) is missing from the app bundle")
    }

    /// Copies a sample from the app bundle into this test's media folder under the clip's file name.
    private func audioFadeCopySample(_ resource: String, as fileName: String) throws {
        let source = try audioFadeSampleURL(resource)
        let target = folder.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.copyItem(at: source, to: target)
    }

    /// A video of exactly `pieces` times `pieceSeconds`: the landscape sample (4 s, with its own sound),
    /// one copy per piece, each cut to `pieceSeconds`, with no blend in between. So the length of the
    /// video is known to the tick, whatever the exact length of the sample file is.
    private func audioFadeProject(_ name: String, pieces: Int, pieceSeconds: Double) async throws -> Project {
        var clips: [Clip] = []
        for _ in 0..<pieces {
            copiesMade += 1
            let fileName = "piece\(copiesMade).mp4"
            try audioFadeCopySample("sample_landscape.mp4", as: fileName)
            var clip = try await MediaProbe.videoClip(fileName: fileName, mediaFolder: folder)
            XCTAssertGreaterThan(clip.sourceDuration, pieceSeconds + 0.2, "The sample is shorter than this test needs")
            XCTAssertTrue(clip.hasAudio, "The sample must have sound: the music is then one sound among others")
            clip.trimStart = 0
            clip.trimEnd = pieceSeconds
            clips.append(clip)
        }
        var project = Project(name: name)
        project.clips = clips
        project.canvas = .wide
        project.background = .black
        project.transition = .none
        return project
    }

    /// The first built-in tune at this test's volume, with the two fades asked for.
    // `Sajilo.` because AVFoundation brings AudioToolbox's own `MusicTrack` type into this file.
    private func audioFadeTune(fadeIn: Double, fadeOut: Double) throws -> Sajilo.MusicTrack {
        let tune = try XCTUnwrap(BuiltInMusic.all.first, "The app has no built-in tune")
        XCTAssertNotNil(BuiltInMusic.url(forID: tune.id), "The tune \(tune.id) is missing from the app bundle")
        return MusicTrack(builtInID: tune.id, title: tune.titleEN, volume: musicVolume,
                          fadeIn: fadeIn, fadeOut: fadeOut)
    }

    private func audioFadeAssertValid(_ built: BuiltComposition, _ name: String,
                                      file: StaticString = #filePath, line: UInt = #line) {
        let log = AudioFadeValidationLog()
        let valid = audioFadeValidate(built.videoComposition, asset: built.composition, log: log)
        if !log.problems.isEmpty {
            print("SAJILO-TEST: \(name) validation problems: \(log.problems.joined(separator: "; "))")
        }
        XCTAssertTrue(valid, "\(name): the video composition is not valid: \(log.problems.joined(separator: "; "))",
                      file: file, line: line)
    }

    // MARK: - The song comes in softly

    func testFadeInBringsTheMusicUpFromSilence() async throws {
        var project = try await audioFadeProject("Soft start", pieces: 2, pieceSeconds: 3.0)
        project.music = try audioFadeTune(fadeIn: 2.0, fadeOut: MusicTrack.defaultFadeOut)
        XCTAssertEqual(project.layout.total, 6.0, accuracy: 0.0001, "The test video must be 6 s long")

        let built = try await CompositionBuilder.build(project: project, mediaFolder: folder, options: RenderOptions.preview)
        XCTAssertEqual(built.duration, 6.0, accuracy: 0.01)
        let mix = try XCTUnwrap(built.audioMix, "A project with music needs an audio mix")
        XCTAssertNotNil(audioFadeMusicInput(in: mix), "The music must have its own part of the mix (track 5)")
        audioFadeAssertValid(built, "soft start")

        // One second in, the music is on its way up: from silence at the start of the video to its own
        // volume at 2 s.
        let full = Float(musicVolume)
        let rising = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 1.0),
                                   "With a fade in of 2 s the music must be getting louder at 1 s")
        XCTAssertEqual(rising.from, 0, accuracy: 0.001, "The music must start from silence")
        XCTAssertEqual(rising.to, full, accuracy: 0.001, "The music must reach its own volume")
        XCTAssertEqual(rising.start, 0, accuracy: 0.01, "The fade in must begin with the video")
        XCTAssertEqual(rising.end, 2.0, accuracy: 0.01, "The fade in must be over at 2 s")

        // The same rise is under way right after the start and just before 2 s.
        let early = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 0.05), "The music must be rising right after the start")
        XCTAssertEqual(early.end, 2.0, accuracy: 0.01)
        let late = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 1.95), "The music must still be rising just before 2 s")
        XCTAssertEqual(late.start, 0, accuracy: 0.01)

        // Then it stays level until the usual fade out, 1.5 s before the end.
        XCTAssertNil(audioFadeMusicRamp(in: mix, at: 2.5), "After the fade in the music must be level")
        XCTAssertNil(audioFadeMusicRamp(in: mix, at: 4.3), "Before the fade out the music must be level")
        let falling = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 5.25), "The music must go out at the end")
        XCTAssertEqual(falling.from, full, accuracy: 0.001)
        XCTAssertEqual(falling.to, 0, accuracy: 0.001)
        XCTAssertEqual(falling.start, 4.5, accuracy: 0.01)
        XCTAssertEqual(falling.end, 6.0, accuracy: 0.01)
    }

    // MARK: - No fade in: the curve of the versions before

    func testWithoutAFadeInTheMusicPlaysAsBefore() async throws {
        var project = try await audioFadeProject("As before", pieces: 2, pieceSeconds: 3.0)
        // A song as every older version put it on, and as code that names no fades still does.
        let tune = try XCTUnwrap(BuiltInMusic.all.first, "The app has no built-in tune")
        project.music = MusicTrack(builtInID: tune.id, title: tune.titleEN, volume: musicVolume)
        XCTAssertEqual(project.music?.fadeIn ?? -1, 0, accuracy: 0.0001, "A song starts at once unless she asks otherwise")
        XCTAssertEqual(project.music?.fadeOut ?? -1, 1.5, accuracy: 0.0001)

        let built = try await CompositionBuilder.build(project: project, mediaFolder: folder, options: RenderOptions.preview)
        let mix = try XCTUnwrap(built.audioMix, "A project with music needs an audio mix")
        let full = Float(musicVolume)

        // The control for the test above: nothing changes at the start. The music is at its own volume
        // from the first moment and stays level until 1.5 s before the end.
        let opening = try XCTUnwrap(audioFadeMusicAnswer(in: mix, at: 0.05), "The mix must know the music's loudness at the start")
        XCTAssertEqual(opening.from, full, accuracy: 0.001, "Without a fade in the music must start at its own volume")
        let levelMoments: [Double] = [0.05, 0.5, 1.0, 1.95, 3.0, 4.3]
        for moment in levelMoments {
            XCTAssertNil(audioFadeMusicRamp(in: mix, at: moment),
                         "Without a fade in the music's loudness must not change at \(moment) s")
        }
        // The fade out of every version so far: from its own volume to silence over the last 1.5 s.
        let falling = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 5.25), "The music must go out at the end")
        XCTAssertEqual(falling.from, full, accuracy: 0.001)
        XCTAssertEqual(falling.to, 0, accuracy: 0.001)
        XCTAssertEqual(falling.start, 4.5, accuracy: 0.01)
        XCTAssertEqual(falling.end, 6.0, accuracy: 0.01)

        // A video shorter than the fade out: as before, the music goes out over the whole of it.
        var short = try await audioFadeProject("As before, short", pieces: 1, pieceSeconds: 1.0)
        short.music = MusicTrack(builtInID: tune.id, title: tune.titleEN, volume: musicVolume)
        let builtShort = try await CompositionBuilder.build(project: short, mediaFolder: folder, options: RenderOptions.preview)
        let shortMix = try XCTUnwrap(builtShort.audioMix, "A project with music needs an audio mix")
        let whole = try XCTUnwrap(audioFadeMusicRamp(in: shortMix, at: 0.5), "In a 1 s video the music must be going out")
        XCTAssertEqual(whole.from, full, accuracy: 0.001)
        XCTAssertEqual(whole.to, 0, accuracy: 0.001)
        XCTAssertEqual(whole.start, 0, accuracy: 0.01)
        XCTAssertEqual(whole.end, 1.0, accuracy: 0.01)
    }

    // MARK: - A longer fade out

    func testALongerFadeOutIsHonoured() async throws {
        var project = try await audioFadeProject("Long ending", pieces: 2, pieceSeconds: 3.0)
        project.music = try audioFadeTune(fadeIn: 0, fadeOut: 2.5)
        let built = try await CompositionBuilder.build(project: project, mediaFolder: folder, options: RenderOptions.preview)
        let mix = try XCTUnwrap(built.audioMix, "A project with music needs an audio mix")
        let full = Float(musicVolume)

        // Two seconds before the end the usual fade out has not begun. This one has, half a second ago.
        let falling = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 4.0),
                                    "With a fade out of 2.5 s the music must be going out 2 s before the end")
        XCTAssertEqual(falling.from, full, accuracy: 0.001)
        XCTAssertEqual(falling.to, 0, accuracy: 0.001)
        XCTAssertEqual(falling.start, 3.5, accuracy: 0.01)
        XCTAssertEqual(falling.end, 6.0, accuracy: 0.01)
        XCTAssertNil(audioFadeMusicRamp(in: mix, at: 3.0), "Before its fade out the music must be level")

        // The control: the same video with the usual fade out is still level at that moment.
        var usual = project
        usual.music = try audioFadeTune(fadeIn: 0, fadeOut: MusicTrack.defaultFadeOut)
        let builtUsual = try await CompositionBuilder.build(project: usual, mediaFolder: folder, options: RenderOptions.preview)
        let usualMix = try XCTUnwrap(builtUsual.audioMix, "A project with music needs an audio mix")
        XCTAssertNil(audioFadeMusicRamp(in: usualMix, at: 4.0), "With the usual fade out nothing changes 2 s before the end")

        // Together with a fade in: 2 s and 2.5 s both fit into 6 s, so both are what she asked for.
        var both = project
        both.music = try audioFadeTune(fadeIn: 2.0, fadeOut: 2.5)
        let builtBoth = try await CompositionBuilder.build(project: both, mediaFolder: folder, options: RenderOptions.preview)
        let bothMix = try XCTUnwrap(builtBoth.audioMix, "A project with music needs an audio mix")
        let rising = try XCTUnwrap(audioFadeMusicRamp(in: bothMix, at: 1.0), "The music must be coming in at 1 s")
        XCTAssertEqual(rising.end, 2.0, accuracy: 0.01)
        XCTAssertEqual(rising.to, full, accuracy: 0.001)
        XCTAssertNil(audioFadeMusicRamp(in: bothMix, at: 2.75), "Between the two fades the music must be level")
        let goingOut = try XCTUnwrap(audioFadeMusicRamp(in: bothMix, at: 4.0), "The music must be going out at 4 s")
        XCTAssertEqual(goingOut.from, full, accuracy: 0.001)
        XCTAssertEqual(goingOut.start, 3.5, accuracy: 0.01)
        XCTAssertEqual(goingOut.end, 6.0, accuracy: 0.01)

        // The fades are loudness only: the three builds have the same tracks and timing.
        XCTAssertEqual(built.structureKey, builtUsual.structureKey, "A fade out must not change the structure key")
        XCTAssertEqual(built.structureKey, builtBoth.structureKey, "A fade in must not change the structure key")
    }

    // MARK: - A video too short for the fades

    func testAShortVideoKeepsTheTwoFadesApart() async throws {
        var project = try await audioFadeProject("Short", pieces: 1, pieceSeconds: 1.0)
        project.music = try audioFadeTune(fadeIn: 2.0, fadeOut: 4.0)
        XCTAssertEqual(project.layout.total, 1.0, accuracy: 0.0001, "The test video must be 1 s long")

        // Both fades are longer than the video. The build must simply work.
        let built = try await CompositionBuilder.build(project: project, mediaFolder: folder, options: RenderOptions.preview)
        XCTAssertEqual(built.duration, 1.0, accuracy: 0.01)
        let mix = try XCTUnwrap(built.audioMix, "A project with music needs an audio mix")
        audioFadeAssertValid(built, "short video")

        // Each fade gets 45 percent of the second: up until 0.45 s, level, down from 0.55 s.
        let full = Float(musicVolume)
        let rising = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 0.2), "The music must come in at the start")
        let falling = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 0.8), "The music must go out at the end")
        XCTAssertEqual(rising.from, 0, accuracy: 0.001)
        XCTAssertEqual(rising.to, full, accuracy: 0.001, "Even in a short video the music must reach its own volume")
        XCTAssertEqual(rising.start, 0, accuracy: 0.01)
        XCTAssertEqual(rising.end, 0.45, accuracy: 0.01)
        XCTAssertEqual(falling.from, full, accuracy: 0.001)
        XCTAssertEqual(falling.to, 0, accuracy: 0.001)
        XCTAssertEqual(falling.start, 0.55, accuracy: 0.01)
        XCTAssertEqual(falling.end, 1.0, accuracy: 0.01)
        XCTAssertLessThanOrEqual(rising.end, falling.start + 0.0001, "The two fades must not overlap")
        XCTAssertNil(audioFadeMusicRamp(in: mix, at: 0.5), "Between the two fades the music must be level")
    }

    // MARK: - How long the fades are (no media needed)

    func testFadeLengthsFitEveryVideo() {
        // Room for both: exactly what was asked for. 600 ticks are one second.
        var cut = CompositionBuilder.musicFadeTicks(fadeIn: 2.0, fadeOut: 1.5, totalTicks: 3600)
        XCTAssertEqual(cut.rise, 1200)
        XCTAssertEqual(cut.fall, 900)
        cut = CompositionBuilder.musicFadeTicks(fadeIn: 2.0, fadeOut: 2.5, totalTicks: 3600)
        XCTAssertEqual(cut.rise, 1200)
        XCTAssertEqual(cut.fall, 1500)

        // Too long for the video: with a fade in, each of the two gets at most 45 percent of it.
        cut = CompositionBuilder.musicFadeTicks(fadeIn: 2.0, fadeOut: 4.0, totalTicks: 600)
        XCTAssertEqual(cut.rise, 270)
        XCTAssertEqual(cut.fall, 270)
        cut = CompositionBuilder.musicFadeTicks(fadeIn: 2.0, fadeOut: 4.0, totalTicks: 3600)
        XCTAssertEqual(cut.rise, 1200)
        XCTAssertEqual(cut.fall, 1620)
        cut = CompositionBuilder.musicFadeTicks(fadeIn: 10, fadeOut: 10, totalTicks: 3600)
        XCTAssertEqual(cut.rise, 1620)
        XCTAssertEqual(cut.fall, 1620)

        // More than the 10 s a saved video can hold counts as 10 s.
        cut = CompositionBuilder.musicFadeTicks(fadeIn: 500, fadeOut: 500, totalTicks: 72_000)
        XCTAssertEqual(cut.rise, 6000)
        XCTAssertEqual(cut.fall, 6000)

        // Not a number: no fade in, the usual fade out.
        cut = CompositionBuilder.musicFadeTicks(fadeIn: Double.nan, fadeOut: Double.nan, totalTicks: 3600)
        XCTAssertEqual(cut.rise, 0)
        XCTAssertEqual(cut.fall, 900)

        // Without a fade in the fade out is the one of every version before 1.6: 1.5 s, or the whole
        // video when that is shorter.
        let lengths: [Int64] = [1, 60, 300, 600, 899, 900, 901, 1999, 2000, 2001, 3600, 4440, 36_000]
        for total in lengths {
            let before = CompositionBuilder.musicFadeTicks(fadeIn: 0, fadeOut: MusicTrack.defaultFadeOut,
                                                           totalTicks: total)
            XCTAssertEqual(before.rise, 0, "No fade in was asked for in a video of \(total) ticks")
            XCTAssertEqual(before.fall, min(900, total), "The fade out of the versions before, in a video of \(total) ticks")
        }

        // Whatever is asked for and however long the video is: never negative, and the two fades
        // together never longer than the video, so they cannot meet.
        let asked: [Double] = [Double.nan, Double.infinity, -Double.infinity, -3, 0, 0.0001, 0.5, 2, 10, 500, 1e300]
        let videos: [Int64] = [-600, 0, 1, 2, 3, 19, 20, 21, 599, 600, 601, 3600, 720_000]
        for total in videos {
            let room: Int64 = max(total, 0)
            for fadeIn in asked {
                for fadeOut in asked {
                    let fades = CompositionBuilder.musicFadeTicks(fadeIn: fadeIn, fadeOut: fadeOut, totalTicks: total)
                    let what = "fade in \(fadeIn), fade out \(fadeOut), video of \(total) ticks"
                    XCTAssertGreaterThanOrEqual(fades.rise, 0, what)
                    XCTAssertGreaterThanOrEqual(fades.fall, 0, what)
                    XCTAssertLessThanOrEqual(fades.rise + fades.fall, room, what)
                    if fades.rise > 0 {
                        // With a fade in, each of the two stays under half of the video.
                        XCTAssertLessThanOrEqual(fades.rise * 20, room * 9, what)
                        XCTAssertLessThanOrEqual(fades.fall * 20, room * 9, what)
                    }
                }
            }
        }
    }

    // MARK: - The structure key

    func testStructureKeyIgnoresTheFadesAndFollowsWhereTheSongStarts() {
        var clip = Clip(kind: .video, fileName: "a.mp4", sourceDuration: 4,
                        displayWidth: 640, displayHeight: 360, hasAudio: true)
        clip.trimEnd = 3
        var base = Project(name: "Key")
        base.clips = [clip]
        base.canvas = .wide
        base.music = MusicTrack(builtInID: "happy", title: "Happy morning", volume: 0.45)
        let key = CompositionBuilder.structureKey(for: base)
        XCTAssertEqual(key, CompositionBuilder.structureKey(for: base), "The key must be stable")

        // The control: the key does look at the music.
        var silent = base
        silent.music = nil
        XCTAssertNotEqual(key, CompositionBuilder.structureKey(for: silent), "Taking the music away must change the key")

        // The two fades are loudness, like the volume: the tracks and their timing stay as they are.
        var soft = base
        soft.music?.fadeIn = 2.0
        XCTAssertNotEqual(base, soft, "The control: the two projects do differ")
        XCTAssertEqual(key, CompositionBuilder.structureKey(for: soft), "A fade in must not change the key")
        var longEnding = base
        longEnding.music?.fadeOut = 4.0
        XCTAssertEqual(key, CompositionBuilder.structureKey(for: longEnding), "A longer fade out must not change the key")
        var noEnding = base
        noEnding.music?.fadeIn = 2.0
        noEnding.music?.fadeOut = 0
        XCTAssertEqual(key, CompositionBuilder.structureKey(for: noEnding), "No fade out must not change the key")

        // Where the song starts puts other sound into the track: that does change the key.
        var later = base
        later.music?.startOffset = 5
        let laterKey = CompositionBuilder.structureKey(for: later)
        XCTAssertNotEqual(key, laterKey, "Where the song starts must change the key")
        var evenLater = base
        evenLater.music?.startOffset = 10
        XCTAssertNotEqual(laterKey, CompositionBuilder.structureKey(for: evenLater), "Every other start of the song is another key")
        var laterSoft = later
        laterSoft.music?.fadeIn = 2.0
        XCTAssertEqual(laterKey, CompositionBuilder.structureKey(for: laterSoft),
                       "A fade in must not change the key of a song that starts later either")
    }

    // MARK: - Together with her voice

    func testHerVoiceStillTurnsTheMusicDownDuringTheFadeIn() async throws {
        var project = try await audioFadeProject("Voice and fades", pieces: 2, pieceSeconds: 3.0)
        project.music = try audioFadeTune(fadeIn: 2.0, fadeOut: MusicTrack.defaultFadeOut)
        // Her voice from 1 s to 3 s, made from the sample's own sound: she starts to talk while the music
        // is still coming in.
        let source = try audioFadeSampleURL("sample_landscape.mp4")
        try await MediaProbe.extractAudio(from: source, to: folder.appendingPathComponent("voice.m4a"))
        project.voiceOvers = [VoiceOver(fileName: "voice.m4a", start: 1.0, duration: 2.0, volume: 1.0)]

        let built = try await CompositionBuilder.build(project: project, mediaFolder: folder, options: RenderOptions.preview)
        let mix = try XCTUnwrap(built.audioMix, "A project with music and a voice-over needs an audio mix")
        audioFadeAssertValid(built, "voice and fades")
        let soundIDs = built.composition.tracks(withMediaType: .audio).map { Int($0.trackID) }.sorted()
        print("SAJILO-TEST: audio fade with voice: sound tracks \(soundIDs), \(String(format: "%.2f", built.duration)) s")
        XCTAssertTrue(soundIDs.contains(5), "The music must be in the video, the sound tracks are \(soundIDs)")
        XCTAssertTrue(soundIDs.contains(6), "Her voice must be in the video, or this test checks nothing: \(soundIDs)")

        let full = Float(musicVolume)
        // What is left of the music while she talks: a third.
        let quiet = Float(musicVolume * 0.33)

        // 0 to 0.7 s: only the fade in. At 0.7 s it is 0.7 / 2 of the way up.
        let comingIn = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 0.35), "The music must be coming in at the start")
        XCTAssertEqual(comingIn.from, 0, accuracy: 0.001, "The music must start from silence")
        XCTAssertEqual(comingIn.to, full * 0.35, accuracy: 0.002)
        XCTAssertEqual(comingIn.start, 0, accuracy: 0.01)
        XCTAssertEqual(comingIn.end, 0.7, accuracy: 0.01)

        // 0.7 to 1.0 s: the music makes room for her voice. It goes down although the fade in goes on:
        // at 1 s the fade in is half way up, and a third of that is left.
        let makingRoom = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 0.85), "The music must go down just before she talks")
        XCTAssertEqual(makingRoom.from, full * 0.35, accuracy: 0.002)
        XCTAssertEqual(makingRoom.to, quiet * 0.5, accuracy: 0.002)
        XCTAssertLessThan(makingRoom.to, makingRoom.from, "Just before she talks the music must get quieter, not louder")
        XCTAssertEqual(makingRoom.start, 0.7, accuracy: 0.01)
        XCTAssertEqual(makingRoom.end, 1.0, accuracy: 0.01)

        // 1.0 to 2.0 s: under her voice the fade in finishes, up to a third of the music's volume.
        let underVoice = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 1.5), "Under her voice the fade in must go on")
        XCTAssertEqual(underVoice.from, quiet * 0.5, accuracy: 0.002)
        XCTAssertEqual(underVoice.to, quiet, accuracy: 0.002)
        XCTAssertEqual(underVoice.start, 1.0, accuracy: 0.01)
        XCTAssertEqual(underVoice.end, 2.0, accuracy: 0.01)

        // 2.0 to 3.0 s: level at a third while she talks.
        XCTAssertNil(audioFadeMusicRamp(in: mix, at: 2.5), "While she talks after the fade in the music must be level")

        // 3.0 to 3.3 s: she has stopped, the music comes back to its own volume.
        let comingBack = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 3.15), "The music must come back after she stops talking")
        XCTAssertEqual(comingBack.from, quiet, accuracy: 0.002)
        XCTAssertEqual(comingBack.to, full, accuracy: 0.001)
        XCTAssertEqual(comingBack.start, 3.0, accuracy: 0.01)
        XCTAssertEqual(comingBack.end, 3.3, accuracy: 0.01)

        // Level again, then the usual fade out over the last 1.5 s.
        XCTAssertNil(audioFadeMusicRamp(in: mix, at: 4.0), "Between her voice and the fade out the music must be level")
        let falling = try XCTUnwrap(audioFadeMusicRamp(in: mix, at: 5.25), "The music must go out at the end")
        XCTAssertEqual(falling.from, full, accuracy: 0.001)
        XCTAssertEqual(falling.to, 0, accuracy: 0.001)
        XCTAssertEqual(falling.start, 4.5, accuracy: 0.01)
        XCTAssertEqual(falling.end, 6.0, accuracy: 0.01)
    }
}
