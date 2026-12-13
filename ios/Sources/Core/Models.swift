import Foundation
import CoreGraphics

// Sajilo Video: the data model. Plain values saved as JSON. No UI and no AVFoundation in here.
// Decoding is tolerant on purpose: a project saved by an older build must always open.

// MARK: - Small enums

enum ClipKind: String, Codable { case video, photo }

enum FilterKind: String, Codable, CaseIterable, Identifiable {
    case none, vivid, bright, warm, cool, vintage, sepia, mono, noir, fade, chrome
    // Since 1.6: colour grades worked out in code (`LookGrades`), each with a character of its own.
    case cinema, golden, sunset, rose, pastel, forest, moonlight, film, drama, dream, festive, retro
    var id: String { rawValue }
}

enum TransitionStyle: String, Codable, CaseIterable, Identifiable {
    case none, dissolve, fadeBlack, slide
    // Since 1.6: a flash of white light, and the picture coming closer.
    case flash, zoom
    var id: String { rawValue }
}

/// A moving effect on one clip (since 1.6). Drawn by `EffectRenderer`.
enum EffectKind: String, Codable, CaseIterable, Identifiable {
    case none
    // Things that move over the picture (`EffectParticles`).
    case sparkles, hearts, confetti, petals, snow, bokeh, balloons, fireworks, bubbles, butterflies
    // The picture itself changes.
    case lightLeak, glow, oldFilm, vhs, pulse, slowZoom, comic, cinemaBars
    var id: String { rawValue }

    /// True for the effects that are things moving over the picture.
    var hasParticles: Bool {
        switch self {
        case .sparkles, .hearts, .confetti, .petals, .snow, .bokeh, .balloons, .fireworks, .bubbles, .butterflies:
            return true
        case .none, .lightLeak, .glow, .oldFilm, .vhs, .pulse, .slowZoom, .comic, .cinemaBars:
            return false
        }
    }
}

/// How a text or a sticker moves (since 1.6). Worked out by `RenderOverlay.placed(at:)`.
enum OverlayMotion: String, Codable, CaseIterable, Identifiable {
    case none
    // Comes in once: grows with a small bounce, rises from below, drops from above.
    case pop, rise, drop
    // Moves for as long as it shows: bobs gently, beats like a heart, swings from side to side.
    case float, pulse, swing
    var id: String { rawValue }
}

/// What a green-screen clip makes see-through (since 1.6).
enum ChromaMode: String, Codable, CaseIterable, Identifiable {
    /// One plain colour: a green cloth, a blue wall.
    case color
    /// Everything but the people in the picture. No cloth is needed.
    case person
    var id: String { rawValue }
}

enum CanvasFormat: String, Codable, CaseIterable, Identifiable {
    case original, vertical, square, wide, portrait45
    var id: String { rawValue }
    /// width / height. nil means: follow the first clip.
    var aspect: CGFloat? {
        switch self {
        case .original: return nil
        case .vertical: return 9.0 / 16.0
        case .square: return 1.0
        case .wide: return 16.0 / 9.0
        case .portrait45: return 4.0 / 5.0
        }
    }
}

enum CanvasBackground: String, Codable, CaseIterable, Identifiable {
    case blur, black, white
    var id: String { rawValue }
}

enum OverlayKind: String, Codable { case text, sticker }

enum TextStyle: String, Codable, CaseIterable, Identifiable {
    case plain      // white letters, soft shadow
    case outline    // white letters, black outline
    case boxed      // white letters on a dark rounded box
    case yellow     // bold yellow letters, black outline
    case banner     // white letters on a red band
    case elegant    // serif white letters, soft shadow
    var id: String { rawValue }
}

enum ExportQuality: String, Codable, CaseIterable, Identifiable {
    case high       // 1080p
    case small      // 720p, smaller file for sharing
    var id: String { rawValue }
    /// Pixels of the picture's shorter side.
    var shortSide: CGFloat { self == .high ? 1080 : 720 }
}

/// The plain colour shown behind a green-screen clip when no photo or video was chosen for it.
enum ChromaBackdropColor: String, Codable, CaseIterable, Identifiable {
    case black, white, blue, pink
    // Since 1.6: ready-made pictures drawn in code (`ChromaBackdropArt`), and `blur`: the clip's own
    // picture, blurred (the room behind a person who was cut out without a cloth).
    case sky, sunset, studio, stage, garden, blur
    var id: String { rawValue }
}

// MARK: - Tolerant decoding

extension KeyedDecodingContainer {
    /// The stored value, or `fallback` when the key is missing or holds something unreadable.
    func value<T: Decodable>(_ key: Key, _ fallback: @autoclosure () -> T) -> T {
        if let v = try? decodeIfPresent(T.self, forKey: key) { return v }
        return fallback()
    }
}

// MARK: - Clip

/// One piece of the video: a video file (possibly trimmed) or a photo shown for some seconds.
struct Clip: Codable, Identifiable, Equatable {
    var id: UUID
    var kind: ClipKind
    /// File inside the project's media folder.
    var fileName: String
    /// Length of the video file in seconds (0 for a photo).
    var sourceDuration: Double
    /// Upright picture size in pixels (after the orientation the camera recorded).
    var displayWidth: Double
    var displayHeight: Double
    var hasAudio: Bool
    /// The part of the video file that is used, in seconds of the file.
    var trimStart: Double
    var trimEnd: Double
    /// Seconds a photo stays on screen (max 60).
    var photoDuration: Double
    /// 1 = normal, 0.5 = slow motion, 2 = double speed. Videos only.
    var speed: Double
    /// 0 = silent, 1 = normal, 2 = double.
    var volume: Double
    var filter: FilterKind
    /// Picture adjustments, each from -1 to 1, 0 = untouched.
    var brightness: Double
    var contrast: Double
    var saturation: Double
    var warmth: Double
    /// Quarter turns clockwise, 0 to 3.
    var rotation: Int
    var mirrored: Bool
    /// false: the whole picture is visible. true: the picture fills the frame and its edges are cut.
    var fill: Bool
    /// Green screen: when set, one plain colour of this clip is see-through. nil = off.
    var chroma: ChromaKey?
    /// How strong the look (`filter`) is: 0 = not at all, 1 = fully. Since 1.6.
    var filterStrength: Double
    /// A moving effect over this clip. Since 1.6.
    var effect: EffectKind

    static let minPlayDuration = 0.3
    static let maxPhotoDuration = 60.0

    init(id: UUID = UUID(), kind: ClipKind, fileName: String, sourceDuration: Double,
         displayWidth: Double, displayHeight: Double, hasAudio: Bool) {
        self.id = id
        self.kind = kind
        self.fileName = fileName
        self.sourceDuration = sourceDuration
        self.displayWidth = displayWidth
        self.displayHeight = displayHeight
        self.hasAudio = hasAudio
        self.trimStart = 0
        self.trimEnd = sourceDuration
        self.photoDuration = 4
        self.speed = 1
        self.volume = 1
        self.filter = .none
        self.brightness = 0
        self.contrast = 0
        self.saturation = 0
        self.warmth = 0
        self.rotation = 0
        self.mirrored = false
        self.fill = false
        self.chroma = nil
        self.filterStrength = 1
        self.effect = .none
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        kind = c.value(.kind, ClipKind.video)
        fileName = c.value(.fileName, "")
        let fileSeconds: Double = c.value(.sourceDuration, 0)
        sourceDuration = fileSeconds
        displayWidth = c.value(.displayWidth, 1080)
        displayHeight = c.value(.displayHeight, 1920)
        hasAudio = c.value(.hasAudio, false)
        trimStart = c.value(.trimStart, 0)
        trimEnd = c.value(.trimEnd, fileSeconds)
        photoDuration = c.value(.photoDuration, 4)
        speed = c.value(.speed, 1)
        volume = c.value(.volume, 1)
        filter = c.value(.filter, FilterKind.none)
        brightness = c.value(.brightness, 0)
        contrast = c.value(.contrast, 0)
        saturation = c.value(.saturation, 0)
        warmth = c.value(.warmth, 0)
        rotation = c.value(.rotation, 0)
        mirrored = c.value(.mirrored, false)
        fill = c.value(.fill, false)
        chroma = try? c.decodeIfPresent(ChromaKey.self, forKey: .chroma)
        filterStrength = c.value(.filterStrength, 1)
        effect = c.value(.effect, EffectKind.none)
    }

    /// Seconds this clip plays in the finished video.
    var playDuration: Double {
        switch kind {
        case .photo: return min(max(photoDuration, Clip.minPlayDuration), Clip.maxPhotoDuration)
        case .video: return max(trimEnd - trimStart, 0) / min(max(speed, 0.1), 8)
        }
    }

    /// Upright size after the user's own rotation.
    var rotatedSize: CGSize {
        let turns = ((rotation % 4) + 4) % 4
        return turns % 2 == 0
            ? CGSize(width: displayWidth, height: displayHeight)
            : CGSize(width: displayHeight, height: displayWidth)
    }

    var hasAdjustments: Bool { brightness != 0 || contrast != 0 || saturation != 0 || warmth != 0 }
    var isSilent: Bool { !hasAudio || volume <= 0.001 || kind == .photo }
}

// MARK: - Green screen

/// Green-screen removal for one clip: one plain colour of the clip becomes see-through and a
/// photo, a video or a plain colour shows behind it.
struct ChromaKey: Codable, Equatable {
    /// The colour to remove, as a hue from 0 to 1 (green is about 0.33, blue about 0.62).
    var hue: Double
    /// How much around that colour is removed: 0 = only the exact colour, 1 = a wide range. Start at 0.5.
    var strength: Double
    /// A photo or video in the media folder shown behind the clip. nil = `backdropColor`.
    var backdropFileName: String?
    var backdropIsVideo: Bool
    var backdropColor: ChromaBackdropColor
    /// What is made see-through: one plain colour, or everything but the people. Since 1.6.
    var mode: ChromaMode
    /// How far the edge of what stays is trimmed and softened: 0 = not at all, 1 = a lot. Since 1.6.
    var edge: Double

    static let greenHue = 0.33
    static let blueHue = 0.62
    static let defaultEdge = 0.3

    init(hue: Double = ChromaKey.greenHue, strength: Double = 0.5, backdropFileName: String? = nil,
         backdropIsVideo: Bool = false, backdropColor: ChromaBackdropColor = .black,
         mode: ChromaMode = .color, edge: Double = ChromaKey.defaultEdge) {
        self.hue = hue
        self.strength = strength
        self.backdropFileName = backdropFileName
        self.backdropIsVideo = backdropIsVideo
        self.backdropColor = backdropColor
        self.mode = mode
        self.edge = edge
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hue = c.value(.hue, ChromaKey.greenHue)
        strength = c.value(.strength, 0.5)
        backdropFileName = try? c.decodeIfPresent(String.self, forKey: .backdropFileName)
        backdropIsVideo = c.value(.backdropIsVideo, false)
        backdropColor = c.value(.backdropColor, ChromaBackdropColor.black)
        mode = c.value(.mode, ChromaMode.color)
        edge = c.value(.edge, ChromaKey.defaultEdge)
    }
}

// MARK: - Text and stickers

/// Words (or one emoji sticker) drawn on top of the video.
struct TextOverlay: Codable, Identifiable, Equatable {
    var id: UUID
    var kind: OverlayKind
    var text: String
    var style: TextStyle
    /// Letter size as a fraction of the picture's shorter side (text about 0.07, sticker about 0.2).
    var size: Double
    /// Centre of the text. x: 0 = left edge, 1 = right edge. y: 0 = top edge, 1 = bottom edge.
    var x: Double
    var y: Double
    /// When it appears, in seconds of the finished video.
    var start: Double
    /// How long it stays. nil = until the end of the video.
    var duration: Double?
    /// True when a ready-made template put it there (so another template can replace it).
    var fromTemplate: Bool
    /// How it moves: comes in with a bounce, bobs gently ... Since 1.6.
    var motion: OverlayMotion

    init(id: UUID = UUID(), kind: OverlayKind = .text, text: String, style: TextStyle = .plain,
         size: Double = 0.07, x: Double = 0.5, y: Double = 0.82, start: Double = 0, duration: Double? = nil,
         fromTemplate: Bool = false, motion: OverlayMotion = .none) {
        self.id = id
        self.kind = kind
        self.text = text
        self.style = style
        self.size = size
        self.x = x
        self.y = y
        self.start = start
        self.duration = duration
        self.fromTemplate = fromTemplate
        self.motion = motion
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        kind = c.value(.kind, OverlayKind.text)
        text = c.value(.text, "")
        style = c.value(.style, TextStyle.plain)
        size = c.value(.size, 0.07)
        x = c.value(.x, 0.5)
        y = c.value(.y, 0.82)
        start = c.value(.start, 0)
        duration = try? c.decodeIfPresent(Double.self, forKey: .duration)
        fromTemplate = c.value(.fromTemplate, false)
        motion = c.value(.motion, OverlayMotion.none)
    }

    func end(total: Double) -> Double {
        guard let d = duration else { return max(total, start) }
        return min(start + max(d, 0), max(total, start))
    }

    func isVisible(at time: Double, total: Double) -> Bool {
        time >= start - 0.0001 && time < end(total: total) + 0.0001
    }
}

// MARK: - Sound

/// Background music for the whole video: a tune that ships with the app, or a file in the media folder.
struct MusicTrack: Codable, Equatable {
    var builtInID: String?
    var fileName: String?
    var title: String
    /// 0 to 1.
    var volume: Double
    /// Seconds skipped at the start of the song.
    var startOffset: Double
    /// Start again when the song ends before the video does.
    var loops: Bool
    /// Seconds over which the song comes in at the start of the video. 0 = at once. Since 1.6.
    var fadeIn: Double
    /// Seconds over which the song goes out at the end of the video. Since 1.6 (1.5 before, always).
    var fadeOut: Double

    static let defaultFadeOut = 1.5

    init(builtInID: String? = nil, fileName: String? = nil, title: String, volume: Double = 0.45,
         startOffset: Double = 0, loops: Bool = true, fadeIn: Double = 0,
         fadeOut: Double = MusicTrack.defaultFadeOut) {
        self.builtInID = builtInID
        self.fileName = fileName
        self.title = title
        self.volume = volume
        self.startOffset = startOffset
        self.loops = loops
        self.fadeIn = fadeIn
        self.fadeOut = fadeOut
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        builtInID = try? c.decodeIfPresent(String.self, forKey: .builtInID)
        fileName = try? c.decodeIfPresent(String.self, forKey: .fileName)
        title = c.value(.title, "")
        volume = c.value(.volume, 0.45)
        startOffset = c.value(.startOffset, 0)
        loops = c.value(.loops, true)
        fadeIn = c.value(.fadeIn, 0)
        fadeOut = c.value(.fadeOut, MusicTrack.defaultFadeOut)
    }
}

/// A voice recording placed at a point of the video.
struct VoiceOver: Codable, Identifiable, Equatable {
    var id: UUID
    var fileName: String
    /// Where it starts, in seconds of the finished video.
    var start: Double
    var duration: Double
    var volume: Double

    init(id: UUID = UUID(), fileName: String, start: Double, duration: Double, volume: Double = 1) {
        self.id = id
        self.fileName = fileName
        self.start = start
        self.duration = duration
        self.volume = volume
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        fileName = c.value(.fileName, "")
        start = c.value(.start, 0)
        duration = c.value(.duration, 0)
        volume = c.value(.volume, 1)
    }
}

/// A short fun sound (applause, a whoosh ...) placed at a point of the video.
struct SoundEffect: Codable, Identifiable, Equatable {
    var id: UUID
    /// A sound that ships with the app (`BuiltInSounds`).
    var soundID: String
    /// When it plays, in seconds of the finished video.
    var start: Double
    /// 0 to 1.
    var volume: Double
    /// True when a ready-made template put it there (so another template can replace it).
    var fromTemplate: Bool

    init(id: UUID = UUID(), soundID: String, start: Double, volume: Double = 0.8, fromTemplate: Bool = false) {
        self.id = id
        self.soundID = soundID
        self.start = start
        self.volume = volume
        self.fromTemplate = fromTemplate
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        soundID = c.value(.soundID, "")
        start = c.value(.start, 0)
        volume = c.value(.volume, 0.8)
        fromTemplate = c.value(.fromTemplate, false)
    }
}

/// A fun sound that ships inside the app.
struct BuiltInSound: Identifiable, Hashable {
    let id: String
    let titleEN: String
    let titleNE: String
    /// One emoji shown large on its button, for example "👏".
    let symbol: String
    /// Resource name in the app bundle, with its extension, for example "sfx_applause.m4a".
    let resource: String
    let duration: Double
    /// Who made it and under which licence. Shown on the About screen.
    let credit: String
}

enum BuiltInSounds {
    static var all: [BuiltInSound] { BuiltInSoundCatalog.sounds }

    static func sound(id: String) -> BuiltInSound? { all.first { $0.id == id } }

    static func url(forID id: String) -> URL? {
        guard let sound = sound(id: id) else { return nil }
        let ns = sound.resource as NSString
        return Bundle.main.url(forResource: ns.deletingPathExtension, withExtension: ns.pathExtension)
    }
}

/// A tune that ships inside the app.
struct BuiltInTune: Identifiable, Hashable {
    let id: String
    let titleEN: String
    let titleNE: String
    /// Resource name in the app bundle, with its extension, for example "tune_morning.m4a".
    let resource: String
    let duration: Double
    /// Who made it and under which licence. Shown on the About screen.
    let credit: String
}

enum BuiltInMusic {
    static var all: [BuiltInTune] { BuiltInMusicCatalog.tunes }

    static func tune(id: String) -> BuiltInTune? { all.first { $0.id == id } }

    static func url(forID id: String) -> URL? {
        guard let tune = tune(id: id) else { return nil }
        let ns = tune.resource as NSString
        return Bundle.main.url(forResource: ns.deletingPathExtension, withExtension: ns.pathExtension)
    }
}

// MARK: - Project

struct Project: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date
    var modifiedAt: Date
    var clips: [Clip]
    var overlays: [TextOverlay]
    var music: MusicTrack?
    var voiceOvers: [VoiceOver]
    var soundEffects: [SoundEffect]
    var canvas: CanvasFormat
    var background: CanvasBackground
    /// The change used between clips that do not continue each other.
    var transition: TransitionStyle
    /// The ready-made template in use (`TemplateLibrary`), nil when none.
    var templateID: String?
    /// False until the "What is this video for?" question was answered or skipped for this project.
    var startOfferDone: Bool
    /// True only for the project the automated test makes for itself. Such a project is never shown in normal use.
    var isSample: Bool
    /// The polish engine (`PolishRenderer`): every clip is measured once, a dark, hazy or dull one is
    /// corrected and every frame is sharpened a little. Off for videos made before 1.6, so they look as
    /// they did; the app switches it on for a new video (`ProjectStore.createProject`). Since 1.6.
    var polish: Bool

    init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
        self.createdAt = Date()
        self.modifiedAt = Date()
        self.clips = []
        self.overlays = []
        self.music = nil
        self.voiceOvers = []
        self.soundEffects = []
        self.canvas = .original
        self.background = .blur
        self.transition = .none
        self.templateID = nil
        self.startOfferDone = false
        self.isSample = false
        self.polish = false
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        name = c.value(.name, "Video")
        createdAt = c.value(.createdAt, Date())
        modifiedAt = c.value(.modifiedAt, Date())
        clips = c.value(.clips, [Clip]())
        overlays = c.value(.overlays, [TextOverlay]())
        music = try? c.decodeIfPresent(MusicTrack.self, forKey: .music)
        voiceOvers = c.value(.voiceOvers, [VoiceOver]())
        soundEffects = c.value(.soundEffects, [SoundEffect]())
        canvas = c.value(.canvas, CanvasFormat.original)
        background = c.value(.background, CanvasBackground.blur)
        transition = c.value(.transition, TransitionStyle.none)
        templateID = try? c.decodeIfPresent(String.self, forKey: .templateID)
        startOfferDone = c.value(.startOfferDone, true)
        isSample = c.value(.isSample, false)
        polish = c.value(.polish, false)
    }

    /// width / height of the finished picture.
    var canvasAspect: CGFloat {
        if let fixed = canvas.aspect { return fixed }
        guard let first = clips.first else { return 9.0 / 16.0 }
        let size = first.rotatedSize
        guard size.width > 0, size.height > 0 else { return 9.0 / 16.0 }
        return min(max(size.width / size.height, 0.42), 2.4)
    }

    /// Pixel size of the finished picture for a given shorter side. Both numbers are even.
    func renderSize(shortSide: CGFloat) -> CGSize {
        let aspect = canvasAspect
        func even(_ v: CGFloat) -> CGFloat { max(2, (v / 2).rounded() * 2) }
        if aspect >= 1 {
            return CGSize(width: even(shortSide * aspect), height: even(shortSide))
        }
        return CGSize(width: even(shortSide), height: even(shortSide / aspect))
    }

    var layout: TimelineLayout { TimelineLayout(project: self) }
    var totalDuration: Double { layout.total }

    func clip(id: UUID) -> Clip? { clips.first { $0.id == id } }
    func clipIndex(id: UUID) -> Int? { clips.firstIndex { $0.id == id } }
}

// MARK: - Timeline

/// Where one clip sits in the finished video.
struct TimelineSegment: Equatable {
    let clipID: UUID
    let index: Int
    /// Second of the finished video at which the clip begins (its incoming transition begins here).
    let start: Double
    /// Seconds it plays.
    let duration: Double
    /// Seconds shared with the clip before it (0 for the first clip).
    let transitionIn: Double
    /// Seconds shared with the clip after it (0 for the last clip).
    let transitionOut: Double

    var end: Double { start + duration }
}

/// The finished video's timing, worked out from a project. The screen and the renderer both use
/// this one calculation, so they always agree.
struct TimelineLayout: Equatable {
    let segments: [TimelineSegment]
    let total: Double

    static let transitionLength = 0.6

    init(project: Project) {
        var result: [TimelineSegment] = []
        var cursor = 0.0
        var previousOut = 0.0
        let clips = project.clips
        for (i, clip) in clips.enumerated() {
            let d = clip.playDuration
            var out = 0.0
            if i + 1 < clips.count {
                out = TimelineLayout.transitionSeconds(project.transition, from: clip, to: clips[i + 1])
            }
            let start = max(0, cursor - previousOut)
            result.append(TimelineSegment(clipID: clip.id, index: i, start: start, duration: d,
                                          transitionIn: previousOut, transitionOut: out))
            cursor = start + d
            previousOut = out
        }
        segments = result
        total = result.last?.end ?? 0
    }

    /// Two pieces of one video file that continue each other (the result of a split): no transition there.
    static func isContinuous(_ a: Clip, _ b: Clip) -> Bool {
        a.kind == .video && b.kind == .video && a.fileName == b.fileName
            && abs(a.trimEnd - b.trimStart) < 0.02 && abs(a.speed - b.speed) < 0.0001
    }

    static func transitionSeconds(_ style: TransitionStyle, from a: Clip, to b: Clip) -> Double {
        if style == .none || isContinuous(a, b) { return 0 }
        let t = min(transitionLength, a.playDuration / 3, b.playDuration / 3)
        return t < 0.1 ? 0 : t
    }

    func segment(for clipID: UUID) -> TimelineSegment? { segments.first { $0.clipID == clipID } }

    /// The clip on screen at a time. Inside a transition the incoming clip counts from the midpoint.
    func index(at time: Double) -> Int? {
        guard !segments.isEmpty else { return nil }
        let t = min(max(time, 0), total)
        var found = 0
        for s in segments {
            if t >= s.start + s.transitionIn / 2 { found = s.index } else { break }
        }
        return found
    }

    /// For a video clip: the second of its file shown at `time`. For a photo: seconds since it appeared.
    func sourceTime(at time: Double, clip: Clip) -> Double? {
        guard let s = segment(for: clip.id) else { return nil }
        let local = min(max(time - s.start, 0), s.duration)
        return clip.kind == .photo ? local : clip.trimStart + local * clip.speed
    }
}
