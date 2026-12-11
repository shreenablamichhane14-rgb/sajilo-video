import AVFoundation
import XCTest
@testable import Sajilo

// Her voice over a video with its own sound and music: while she talks the clips and the music are
// turned down in the sound mix (not in the project), and everything still builds, validates and exports.

// MARK: - Helpers outside the test class

private struct VoiceMixTimeoutError: Error, CustomStringConvertible {
    let seconds: Double
    var description: String { "The work did not finish within \(Int(seconds)) seconds" }
}

private final class VoiceMixProgressBox: @unchecked Sendable {
    var values: [Double] = []
}

/// Collects what the validation of a video composition complains about, so a failure explains itself.
private final class VoiceMixValidationLog: NSObject, AVVideoCompositionValidationHandling {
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
private func voiceMixValidate(_ videoComposition: AVVideoComposition, asset: AVAsset, log: VoiceMixValidationLog) -> Bool {
    let range = CMTimeRange(start: .zero, duration: asset.duration)
    return videoComposition.isValid(for: asset, timeRange: range, validationDelegate: log)
}

/// One loudness change that is under way at a moment: from which volume to which.
private struct VoiceMixRamp {
    let from: Float
    let to: Float

    func goes(from wantedFrom: Float, to wantedTo: Float) -> Bool {
        return abs(from - wantedFrom) < 0.01 && abs(to - wantedTo) < 0.01
    }
}

/// Every sound track of the mix whose loudness is changing at `seconds`. All answers go into the log.
/// For a time that lies in no ramp the system hands back the NEXT ramp, so only an answer whose time
/// range holds the asked time counts.
private func voiceMixRamps(in mix: AVAudioMix, at seconds: Double) -> [VoiceMixRamp] {
    let time = CMTime(value: Int64((seconds * 600).rounded()), timescale: 600)
    var result: [VoiceMixRamp] = []
    for input in mix.inputParameters {
        var startVolume: Float = -1
        var endVolume: Float = -1
        var range = CMTimeRange.zero
        let found = input.getVolumeRamp(for: time, startVolume: &startVolume, endVolume: &endVolume, timeRange: &range)
        print("SAJILO-TEST: voice mix, track \(input.trackID) at \(seconds) s: found \(found), "
              + "volume \(startVolume) to \(endVolume), from \(range.start.seconds) s for \(range.duration.seconds) s")
        if found && range.containsTime(time) && abs(startVolume - endVolume) > 0.01 {
            result.append(VoiceMixRamp(from: startVolume, to: endVolume))
        }
    }
    return result
}

// MARK: - Tests

final class VoiceMixTests: XCTestCase {

    private var folder: URL!

    /// The music's own volume in these projects.
    private let musicVolume: Double = 0.45
    /// She talks from here ...
    private let voiceStart: Double = 1.5
    /// ... for this long, across the place where the first clip blends into the second.
    private let voiceLength: Double = 3.0

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-voicemix-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        folder = url
    }

    override func tearDownWithError() throws {
        if let used = folder {
            try? FileManager.default.removeItem(at: used)
        }
        folder = nil
        try super.tearDownWithError()
    }

    // MARK: Set-up

    private func voiceMixSampleURL(_ resource: String) throws -> URL {
        let name = resource as NSString
        let found = Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension)
        return try XCTUnwrap(found, "The sample \(resource) is missing from the app bundle")
    }

    /// Copies a sample from the app bundle into this test's media folder under the clip's file name.
    private func voiceMixCopySample(_ resource: String, as fileName: String) throws {
        let source = try voiceMixSampleURL(resource)
        let target = folder.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.copyItem(at: source, to: target)
    }

    /// The landscape sample twice with a soft blend between, a built-in tune, and (when asked) one
    /// recording of her voice, made from the sample's own sound.
    private func voiceMixProject(withVoice: Bool) async throws -> Project {
        try voiceMixCopySample("sample_landscape.mp4", as: "a.mp4")
        try voiceMixCopySample("sample_landscape.mp4", as: "b.mp4")
        let first = try await MediaProbe.videoClip(fileName: "a.mp4", mediaFolder: folder)
        let second = try await MediaProbe.videoClip(fileName: "b.mp4", mediaFolder: folder)
        XCTAssertTrue(first.hasAudio, "The sample must have sound, or this test checks nothing")

        var project = Project(name: withVoice ? "Voice mix" : "No voice")
        project.clips = [first, second]
        project.canvas = .wide
        project.background = .black
        project.transition = .dissolve

        let tune = try XCTUnwrap(BuiltInMusic.all.first, "The app has no built-in tune")
        XCTAssertNotNil(BuiltInMusic.url(forID: tune.id), "The tune \(tune.id) is missing from the app bundle")
        project.music = MusicTrack(builtInID: tune.id, title: tune.titleEN, volume: musicVolume)

        if withVoice {
            let source = try voiceMixSampleURL("sample_landscape.mp4")
            try await MediaProbe.extractAudio(from: source, to: folder.appendingPathComponent("voice.m4a"))
            project.voiceOvers = [VoiceOver(fileName: "voice.m4a", start: voiceStart, duration: voiceLength, volume: 1.5)]
        }
        return project
    }

    /// Runs `work`, but gives up (and cancels it) after `seconds`.
    private func voiceMixWithTimeLimit(seconds: Double, _ work: @escaping @Sendable () async throws -> Void) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await work()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw VoiceMixTimeoutError(seconds: seconds)
            }
            _ = try await group.next()
            group.cancelAll()
        }
    }

    private func voiceMixSaveMovie(_ url: URL, _ name: String) {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent("voicemix-\(name).mp4")
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.copyItem(at: url, to: target)
    }

    private func voiceMixAssertValid(_ built: BuiltComposition, _ name: String,
                                     file: StaticString = #filePath, line: UInt = #line) {
        let log = VoiceMixValidationLog()
        let valid = voiceMixValidate(built.videoComposition, asset: built.composition, log: log)
        if !log.problems.isEmpty {
            print("SAJILO-TEST: \(name) validation problems: \(log.problems.joined(separator: "; "))")
        }
        XCTAssertTrue(valid, "\(name): the video composition is not valid: \(log.problems.joined(separator: "; "))",
                      file: file, line: line)
    }

    // MARK: - With her voice

    func testVoiceOverTurnsTheOtherSoundsDownAndExports() async throws {
        let project = try await voiceMixProject(withVoice: true)
        let layout = project.layout
        XCTAssertEqual(layout.segments.count, 2)
        XCTAssertGreaterThan(layout.segments[1].transitionIn, 0.1, "The two clips must blend into each other")
        // The recording must cross the blend, so the turning down and the cross-fade meet.
        XCTAssertLessThan(voiceStart, layout.segments[1].start)
        XCTAssertGreaterThan(voiceStart + voiceLength, layout.segments[1].start + layout.segments[1].transitionIn)

        // Turning the sound down under her voice happens in the mix: the project is not touched.
        XCTAssertEqual(project.clips[0].volume, 1, accuracy: 0.0001)
        XCTAssertEqual(project.music?.volume ?? -1, musicVolume, accuracy: 0.0001)

        let built = try await CompositionBuilder.build(project: project, mediaFolder: folder, options: RenderOptions.preview)
        XCTAssertEqual(built.duration, layout.total, accuracy: 0.05)
        XCTAssertEqual(built.composition.duration.seconds, layout.total, accuracy: 0.05)
        let mix = try XCTUnwrap(built.audioMix, "A project with clip sound, music and a voice-over needs an audio mix")
        let soundTracks = built.composition.tracks(withMediaType: .audio)
        print("SAJILO-TEST: voice mix build: \(soundTracks.count) sound tracks, \(mix.inputParameters.count) mix inputs, "
              + "\(String(format: "%.2f", built.duration)) s")
        // Two clip sound tracks, the music and her voice.
        XCTAssertGreaterThanOrEqual(soundTracks.count, 4, "Clip sound (2 tracks), music and voice must all be in the video")
        XCTAssertGreaterThanOrEqual(mix.inputParameters.count, 4)
        voiceMixAssertValid(built, "voice mix")

        // In the 0.3 s before she starts to talk the first clip's sound goes from full to a quarter and
        // the music from its own volume to a third of it.
        let fullMusic = Float(musicVolume)
        let quietMusic = Float(musicVolume * 0.33)
        let goingDown = voiceMixRamps(in: mix, at: voiceStart - 0.15)
        let clipGoesDown = goingDown.contains { ramp in ramp.goes(from: 1, to: 0.25) }
        let musicGoesDown = goingDown.contains { ramp in ramp.goes(from: fullMusic, to: quietMusic) }
        XCTAssertTrue(clipGoesDown, "The clip's own sound must go down to a quarter just before she talks")
        XCTAssertTrue(musicGoesDown, "The music must go down to a third just before she talks")

        // In the 0.3 s after she ends the second clip's sound and the music come back.
        let comingBack = voiceMixRamps(in: mix, at: voiceStart + voiceLength + 0.15)
        let soundComesBack = comingBack.contains { ramp in ramp.to > ramp.from + 0.2 }
        XCTAssertTrue(soundComesBack, "The sound must come back after she stops talking")

        let item = built.makePlayerItem()
        XCTAssertNotNil(item.audioMix)

        // A real export: the file is whole and has sound.
        let output = folder.appendingPathComponent("out-voicemix.mp4")
        let mediaFolder: URL = folder
        let box = VoiceMixProgressBox()
        let started = Date()
        try await voiceMixWithTimeLimit(seconds: 300) {
            try await VideoExporter.export(project: project, mediaFolder: mediaFolder, quality: .small, to: output,
                                           progress: { value in
                                               box.values.append(value)
                                           })
        }
        print("SAJILO-TEST: voice mix export took \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        XCTAssertEqual(box.values.last ?? -1, 1.0, accuracy: 0.0001, "The last progress report must be 1.0")
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path), "No file was written")

        let asset = AVURLAsset(url: output, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let time = try await asset.load(.duration)
        XCTAssertEqual(time.seconds, layout.total, accuracy: 0.15, "The saved video has the wrong length")
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(videoTracks.isEmpty, "The saved video has no picture track")
        XCTAssertFalse(audioTracks.isEmpty, "The saved video has no sound track")
        voiceMixSaveMovie(output, "export")
    }

    // MARK: - Without her voice

    func testSameProjectWithoutVoiceOverStillBuilds() async throws {
        let project = try await voiceMixProject(withVoice: false)
        let layout = project.layout
        let built = try await CompositionBuilder.build(project: project, mediaFolder: folder, options: RenderOptions.preview)
        XCTAssertEqual(built.duration, layout.total, accuracy: 0.05)
        let mix = try XCTUnwrap(built.audioMix, "A project with clip sound and music needs an audio mix")
        // Two clip sound tracks and the music, no voice track.
        XCTAssertEqual(built.composition.tracks(withMediaType: .audio).count, 3)
        XCTAssertEqual(mix.inputParameters.count, 3)
        voiceMixAssertValid(built, "no voice")

        // The control for the test above: with nobody talking, nothing is turned down at those moments.
        let before = voiceMixRamps(in: mix, at: voiceStart - 0.15)
        XCTAssertTrue(before.isEmpty, "Without a voice-over no sound may change where the talking would start")
        let after = voiceMixRamps(in: mix, at: voiceStart + voiceLength + 0.15)
        XCTAssertTrue(after.isEmpty, "Without a voice-over no sound may change where the talking would end")
    }
}
