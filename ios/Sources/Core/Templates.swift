import CoreGraphics
import Foundation

// Sajilo Video: the ready-made styles ("templates"). One tap dresses a whole video: a colour grade, a
// moving effect on every clip (balloons, falling flowers, a slow step closer ...), the change from one
// clip to the next, a tune, words at the beginning and at the end that move in, two small stickers in
// the top corners that keep moving, and a sound. Plain values and pure functions. No UI and no
// AVFoundation in here.
//
// How the screens use it, always inside ONE `vm.apply`, so that Undo takes it back in one step:
//     vm.apply { project in template.apply(to: &project) }
//     vm.apply { project in VideoTemplate.removeTemplate(from: &project) }

// MARK: - One style

/// A ready-made style for a whole video.
struct VideoTemplate: Identifiable, Hashable {
    var id: String
    var titleEN: String
    var titleNE: String
    /// One emoji shown large on its tile.
    var symbol: String
    /// One short line under the name.
    var blurbEN: String
    var blurbNE: String
    /// The look every clip gets.
    var filter: FilterKind
    /// The change from one clip to the next.
    var transition: TransitionStyle
    /// The moving effect every clip gets. `none` = the picture stays as it is. Since 1.6.
    var effect: EffectKind
    /// A tune of `BuiltInMusic`. nil = this style brings no music.
    var tuneID: String?
    /// 0 to 1. On a video with sound of its own the tune comes in quieter (`VideoTemplate.musicLevel`).
    var musicVolume: Double
    /// Words shown for the first 3.5 seconds, for example "Happy Birthday!". nil = none.
    var openingEN: String?
    var openingNE: String?
    /// How the opening and the closing words are drawn.
    var openingStyle: TextStyle
    /// Words over the last 3 seconds. nil = none.
    var closingEN: String?
    var closingNE: String?
    /// Zero to two emoji shown small in the top corners for the whole video.
    var stickers: [String]
    /// A sound of `BuiltInSounds` played at the very beginning. nil = none.
    var openingSoundID: String?
    /// Seconds a photo stays on screen.
    var photoSeconds: Double
    /// How the opening and the closing words come in: pop, rise or drop. `none` = they just appear.
    /// Since 1.6.
    var wordsMotion: OverlayMotion
    /// How the small corner stickers move for as long as they show: float, pulse or swing. `none` =
    /// they stand still. Since 1.6.
    var stickerMotion: OverlayMotion

    init(id: String, titleEN: String, titleNE: String, symbol: String, blurbEN: String, blurbNE: String,
         filter: FilterKind, transition: TransitionStyle, effect: EffectKind = EffectKind.none,
         tuneID: String?, musicVolume: Double = 0.35,
         openingEN: String? = nil, openingNE: String? = nil, openingStyle: TextStyle = TextStyle.plain,
         closingEN: String? = nil, closingNE: String? = nil, stickers: [String] = [],
         openingSoundID: String? = nil, photoSeconds: Double = 4,
         wordsMotion: OverlayMotion = OverlayMotion.none, stickerMotion: OverlayMotion = OverlayMotion.none) {
        self.id = id
        self.titleEN = titleEN
        self.titleNE = titleNE
        self.symbol = symbol
        self.blurbEN = blurbEN
        self.blurbNE = blurbNE
        self.filter = filter
        self.transition = transition
        self.effect = effect
        self.tuneID = tuneID
        self.musicVolume = musicVolume
        self.openingEN = openingEN
        self.openingNE = openingNE
        self.openingStyle = openingStyle
        self.closingEN = closingEN
        self.closingNE = closingNE
        self.stickers = stickers
        self.openingSoundID = openingSoundID
        self.photoSeconds = photoSeconds
        self.wordsMotion = wordsMotion
        self.stickerMotion = stickerMotion
    }
}

// MARK: - The styles that ship with the app

/// The ready-made styles, in the order the screens show them (two in a row): the celebrations first,
/// then people, then places and things. "Simple" stays last.
enum TemplateLibrary {
    static let all: [VideoTemplate] = [
        birthday, festival, party, wedding, family, love, baby, memories, travel, prayer, food, simple
    ]

    static func template(id: String) -> VideoTemplate? {
        return all.first { $0.id == id }
    }

    // Every style but "Simple" is seen at a glance: its own moving effect (no two styles share one),
    // one of the colour grades of 1.6, words that move in and corner stickers that keep moving.

    /// Bright party colours, balloons that rise, a flash of light between the clips.
    private static let birthday = VideoTemplate(
        id: "birthday",
        titleEN: "Birthday", titleNE: "जन्मदिन",
        symbol: "🎂",
        blurbEN: "Cake, balloons and a happy tune", blurbNE: "केक, बेलुन र रमाइलो धुन",
        filter: FilterKind.festive, transition: TransitionStyle.flash,
        effect: EffectKind.balloons,
        tuneID: "happy", musicVolume: 0.4,
        openingEN: "Happy Birthday!", openingNE: "जन्मदिनको शुभकामना!",
        openingStyle: TextStyle.yellow,
        closingEN: "With love and blessings", closingNE: "धेरै धेरै माया र आशीर्वाद",
        stickers: ["🎂", "🎈"],
        openingSoundID: "tada",
        photoSeconds: 4,
        wordsMotion: OverlayMotion.pop, stickerMotion: OverlayMotion.float)

    /// Marigold and tika colours, flowers falling over every clip.
    private static let festival = VideoTemplate(
        id: "festival",
        titleEN: "Festival", titleNE: "चाडपर्व",
        symbol: "🪔",
        blurbEN: "Dashain, Tihar and other festivals", blurbNE: "दसैँ, तिहार र अरू चाडपर्व",
        filter: FilterKind.festive, transition: TransitionStyle.dissolve,
        effect: EffectKind.petals,
        tuneID: "festive", musicVolume: 0.4,
        openingEN: "Festival greetings!", openingNE: "चाडपर्वको शुभकामना!",
        openingStyle: TextStyle.banner,
        closingEN: "Best wishes to everyone", closingNE: "सबैलाई शुभकामना",
        stickers: ["🪔", "🌺"],
        openingSoundID: "sparkle",
        photoSeconds: 4,
        wordsMotion: OverlayMotion.pop, stickerMotion: OverlayMotion.swing)

    /// Rich colours, falling paper and a flash between the clips, for a dance or a celebration.
    private static let party = VideoTemplate(
        id: "party",
        titleEN: "Party", titleNE: "नाचगान",
        symbol: "🎉",
        blurbEN: "For dancing and celebrations", blurbNE: "नाचगान र रमाइलोको लागि",
        filter: FilterKind.festive, transition: TransitionStyle.flash,
        effect: EffectKind.confetti,
        tuneID: "festive", musicVolume: 0.4,
        openingEN: "Party time!", openingNE: "रमाइलो गरौँ!",
        openingStyle: TextStyle.yellow,
        closingEN: "Dance and be happy!", closingNE: "नाच्नुहोस्, खुसी रहनुहोस्!",
        stickers: ["🎉", "💃"],
        openingSoundID: "drumroll",
        photoSeconds: 3,
        wordsMotion: OverlayMotion.drop, stickerMotion: OverlayMotion.swing)

    /// Golden light and glittering sparkles.
    private static let wedding = VideoTemplate(
        id: "wedding",
        titleEN: "Wedding", titleNE: "बिहे",
        symbol: "💐",
        blurbEN: "Golden colours, sitar and tabla", blurbNE: "सुनौलो रङ, सितार र तबलाको धुन",
        filter: FilterKind.golden, transition: TransitionStyle.dissolve,
        effect: EffectKind.sparkles,
        tuneID: "raga", musicVolume: 0.4,
        openingEN: "Happy wedding day!", openingNE: "बिहेको शुभकामना!",
        openingStyle: TextStyle.banner,
        closingEN: "Best wishes to the couple", closingNE: "नयाँ जोडीलाई शुभकामना",
        stickers: ["💐", "💕"],
        openingSoundID: "sparkle",
        photoSeconds: 5,
        wordsMotion: OverlayMotion.rise, stickerMotion: OverlayMotion.pulse)

    /// Warm golden light and soft round lights drifting by.
    private static let family = VideoTemplate(
        id: "family",
        titleEN: "Family", titleNE: "परिवार",
        symbol: "👪",
        blurbEN: "Sweet memories with family", blurbNE: "परिवारसँगको मीठो सम्झना",
        filter: FilterKind.golden, transition: TransitionStyle.dissolve,
        effect: EffectKind.bokeh,
        tuneID: "warm", musicVolume: 0.35,
        openingEN: "Our family", openingNE: "हाम्रो परिवार",
        openingStyle: TextStyle.boxed,
        closingEN: "Together, always", closingNE: "सधैँ सँगै",
        stickers: ["💖", "🏡"],
        openingSoundID: nil,
        photoSeconds: 5,
        wordsMotion: OverlayMotion.rise, stickerMotion: OverlayMotion.float)

    /// A soft rosy look and hearts that float up, for an anniversary or someone dear.
    private static let love = VideoTemplate(
        id: "love",
        titleEN: "Love", titleNE: "माया",
        symbol: "❤️",
        blurbEN: "For an anniversary or someone dear", blurbNE: "बिहेको वर्षगाँठ वा प्यारो मान्छेको लागि",
        filter: FilterKind.rose, transition: TransitionStyle.dissolve,
        effect: EffectKind.hearts,
        tuneID: "warm", musicVolume: 0.35,
        openingEN: "All my love", openingNE: "मेरो सबै माया",
        openingStyle: TextStyle.elegant,
        closingEN: "Love you always", closingNE: "सधैँ माया गरिरहन्छु",
        stickers: ["💞", "🌹"],
        openingSoundID: "kiss",
        photoSeconds: 5,
        wordsMotion: OverlayMotion.rise, stickerMotion: OverlayMotion.pulse)

    /// Soft airy colours and bubbles.
    private static let baby = VideoTemplate(
        id: "baby",
        titleEN: "Baby", titleNE: "नानीबाबु",
        symbol: "👶",
        blurbEN: "Soft light and a gentle tune", blurbNE: "नरम उज्यालो र शान्त धुन",
        filter: FilterKind.pastel, transition: TransitionStyle.dissolve,
        effect: EffectKind.bubbles,
        tuneID: "calm", musicVolume: 0.3,
        openingEN: "Our little joy", openingNE: "हाम्रो सानो खुसी",
        openingStyle: TextStyle.plain,
        closingEN: "Lots of love to you", closingNE: "तिमीलाई धेरै माया",
        stickers: ["👶", "🍼"],
        openingSoundID: "kiss",
        photoSeconds: 5,
        wordsMotion: OverlayMotion.pop, stickerMotion: OverlayMotion.float)

    /// An old cine film: faded print colours, grain and scratches, for old photos and looking back.
    private static let memories = VideoTemplate(
        id: "memories",
        titleEN: "Memories", titleNE: "सम्झना",
        symbol: "🖼️",
        blurbEN: "For old photos and days gone by", blurbNE: "पुराना फोटो र बितेका दिनको लागि",
        filter: FilterKind.film, transition: TransitionStyle.dissolve,
        effect: EffectKind.oldFilm,
        tuneID: "calm", musicVolume: 0.35,
        openingEN: "Those golden days", openingNE: "ती सुनौला दिन",
        openingStyle: TextStyle.boxed,
        closingEN: "Forever in our hearts", closingNE: "सधैँ हाम्रो मनमा",
        stickers: ["📷", "💛"],
        openingSoundID: "camera",
        photoSeconds: 5,
        wordsMotion: OverlayMotion.rise, stickerMotion: OverlayMotion.float)

    /// The cinema look, every clip slowly coming closer, and a step closer from one clip to the next.
    private static let travel = VideoTemplate(
        id: "travel",
        titleEN: "Trip", titleNE: "घुमघाम",
        symbol: "🗻",
        blurbEN: "For trips and outings", blurbNE: "घुम्न गएको बेलाको लागि",
        filter: FilterKind.cinema, transition: TransitionStyle.zoom,
        effect: EffectKind.slowZoom,
        tuneID: "happy", musicVolume: 0.35,
        openingEN: "Our trip", openingNE: "हाम्रो घुमघाम",
        openingStyle: TextStyle.outline,
        closingEN: "What a lovely time!", closingNE: "कस्तो रमाइलो भयो!",
        stickers: ["🗻", "📸"],
        openingSoundID: "camera",
        photoSeconds: 4,
        wordsMotion: OverlayMotion.rise, stickerMotion: OverlayMotion.swing)

    /// Warm golden light, and the lamps and bright parts glow softly.
    private static let prayer = VideoTemplate(
        id: "prayer",
        titleEN: "Prayer", titleNE: "पूजा",
        symbol: "🙏",
        blurbEN: "For puja and temple visits", blurbNE: "पूजा र मन्दिर दर्शनको लागि",
        filter: FilterKind.golden, transition: TransitionStyle.dissolve,
        effect: EffectKind.glow,
        tuneID: "calm", musicVolume: 0.3,
        openingEN: "Our puja", openingNE: "हाम्रो पूजा",
        openingStyle: TextStyle.elegant,
        closingEN: "May everyone be blessed", closingNE: "सबैको कल्याण होस्",
        stickers: ["🙏", "🌼"],
        openingSoundID: "bell",
        photoSeconds: 5,
        wordsMotion: OverlayMotion.rise, stickerMotion: OverlayMotion.float)

    /// Rich colours that make food look tasty, and warm light at the edges. Nothing falls over the food.
    private static let food = VideoTemplate(
        id: "food",
        titleEN: "Food", titleNE: "खाना",
        symbol: "🍛",
        blurbEN: "For cooking and feasts", blurbNE: "भान्सा र भोजको भिडियो",
        filter: FilterKind.festive, transition: TransitionStyle.slide,
        effect: EffectKind.lightLeak,
        tuneID: "happy", musicVolume: 0.35,
        openingEN: "Today's tasty food", openingNE: "आजको मीठो खाना",
        openingStyle: TextStyle.yellow,
        closingEN: "Come and eat!", closingNE: "खान आउनुहोस्!",
        stickers: ["🍛", "😋"],
        openingSoundID: "pop",
        photoSeconds: 4,
        wordsMotion: OverlayMotion.pop, stickerMotion: OverlayMotion.pulse)

    /// Plain on purpose: the plain nice look and calm music, nothing that moves.
    private static let simple = VideoTemplate(
        id: "simple",
        titleEN: "Simple", titleNE: "सादा",
        symbol: "🎬",
        blurbEN: "No words, just calm music", blurbNE: "अक्षर छैन, शान्त धुन मात्र",
        filter: FilterKind.vivid, transition: TransitionStyle.dissolve,
        effect: EffectKind.none,
        tuneID: "calm", musicVolume: 0.3,
        openingEN: nil, openingNE: nil,
        openingStyle: TextStyle.plain,
        closingEN: nil, closingNE: nil,
        stickers: [],
        openingSoundID: nil,
        photoSeconds: 4,
        wordsMotion: OverlayMotion.none, stickerMotion: OverlayMotion.none)
}

// MARK: - Putting a style on a video, and taking it off

extension VideoTemplate {
    /// Seconds the opening words stay on screen.
    static let openingSeconds: Double = 3.5
    /// Seconds the closing words stay, counted back from the end of the video.
    static let closingSeconds: Double = 3.0
    /// A video shorter than this gets the opening words only.
    static let shortVideoSeconds: Double = 7.0
    /// What a photo has when no style has set it (the value in `Clip.init`).
    static let plainPhotoSeconds: Double = 4.0
    /// Letter size of the opening and closing words, as a fraction of the picture's shorter side.
    static let wordsSize: Double = 0.085
    /// The same on a wide picture (wider than 6:5). Its shorter side is small on an upright phone, so
    /// the letters are about two fifths larger there.
    static let wideWordsSize: Double = 0.12
    /// Size of the small corner stickers, as a fraction of the picture's shorter side.
    static let stickerSize: Double = 0.12

    /// The plain nice look: what "Just make it nice" and the Magic button give by themselves (this look
    /// on clips that have none, and the first tune of the app at this loudness). She did not choose these
    /// herself, so the first style that is put on such a video may replace them.
    static let plainLook: FilterKind = FilterKind.vivid

    /// The look each style gave before 1.6, when the real colour grades came. A video saved then still
    /// carries it on its clips, and there it is the style's look, not one she chose: changing the style or
    /// taking it off replaces it the same way as the style's present look.
    static let earlierLooks: [String: FilterKind] = [
        "birthday": FilterKind.vivid, "festival": FilterKind.vivid, "family": FilterKind.warm,
        "travel": FilterKind.chrome, "prayer": FilterKind.warm, "wedding": FilterKind.warm,
        "baby": FilterKind.bright, "food": FilterKind.vivid,
    ]

    /// True when a clip's look is this style's own: the look it gives now, or the one it gave before 1.6.
    func isOwnLook(_ look: FilterKind) -> Bool {
        if look == filter {
            return true
        }
        return VideoTemplate.earlierLooks[id] == look
    }
    static let plainMusicVolume: Double = 0.35
    static var plainTuneID: String? {
        return BuiltInMusic.all.first?.id
    }
    /// The loudest a tune that the phone chose may play on a video in which people can be heard.
    static let musicUnderVoices: Double = 0.15

    /// How loud a tune that the phone puts on by itself should be: `wanted` on a video made of photos and
    /// silent clips, and quiet (at most `musicUnderVoices`) when a clip has sound of its own, so the tune
    /// stays under the people talking. Her own loudness is never passed through here.
    static func musicLevel(_ wanted: Double, for project: Project) -> Double {
        let hasVoices: Bool = project.clips.contains(where: { clip in
            clip.kind == ClipKind.video && clip.hasAudio && clip.volume > 0.001
        })
        return hasVoices ? min(wanted, VideoTemplate.musicUnderVoices) : wanted
    }

    /// Keeps the closing words of a style on the last seconds of the video. Call it after the length of
    /// the video changed (the editor does, on every such change). Only words a style put there, that
    /// still last `closingSeconds` and do not start at the beginning, are moved: the opening words and
    /// her own texts stay where they are. On a video too short for closing words (the rule of `apply`)
    /// they wait just past the end, where nothing draws them, and come back when the video is longer.
    static func retimeClosingWords(in project: inout Project) {
        let total: Double = project.layout.total
        var wanted: Double = max(total - VideoTemplate.closingSeconds, 0)
        if total < VideoTemplate.shortVideoSeconds {
            wanted = total + VideoTemplate.closingSeconds
        }
        for index in project.overlays.indices {
            let item: TextOverlay = project.overlays[index]
            guard item.fromTemplate, item.kind == OverlayKind.text, item.start > 0.01,
                  let seconds = item.duration,
                  VideoTemplate.same(seconds, VideoTemplate.closingSeconds) else { continue }
            project.overlays[index].start = wanted
        }
    }

    /// Puts this style on the video. Pure and repeatable: the same style a second time changes nothing.
    /// It never removes, reorders or trims a clip, and it leaves alone what she chose herself: a look or
    /// a moving effect on a clip, her own music, her own words, stickers and sounds.
    func apply(to project: inout Project) {
        let earlier: VideoTemplate? = VideoTemplate.inUse(by: project)

        // 1. Everything an earlier style put on the video goes away first. Their places in the lists
        //    and the loudness of the sounds are remembered, so that a second time changes nothing.
        let earlierOverlays: [TextOverlay] = project.overlays.filter { $0.fromTemplate }
        let earlierSounds: [SoundEffect] = project.soundEffects.filter { $0.fromTemplate }
        let overlaySlot: Int = project.overlays.firstIndex(where: { $0.fromTemplate }) ?? project.overlays.count
        let soundSlot: Int = project.soundEffects.firstIndex(where: { $0.fromTemplate })
            ?? project.soundEffects.count
        // The fun sounds panel has one loudness for all sounds: a new one is as loud as the others.
        let loudness: Double = project.soundEffects.first?.volume ?? 0.8
        project.overlays.removeAll(where: { $0.fromTemplate })
        project.soundEffects.removeAll(where: { $0.fromTemplate })

        project.templateID = id

        // 2. The look, the moving effect, and how long a photo stays. A clip keeps the look she chose
        //    herself: only a clip with no look yet, or with the look of the earlier style, gets this one.
        //    With no earlier style the plain nice look counts as not chosen either. The moving effect
        //    follows the same rule (no effect yet, or the effect of the earlier style), and so do photos.
        for index in project.clips.indices {
            let look = project.clips[index].filter
            var lookIsFree = look == FilterKind.none
            if let old = earlier {
                if old.isOwnLook(look) {
                    lookIsFree = true
                }
            } else if look == VideoTemplate.plainLook {
                lookIsFree = true
            }
            if lookIsFree {
                project.clips[index].filter = filter
            }

            let moving: EffectKind = project.clips[index].effect
            var effectIsFree: Bool = moving == EffectKind.none
            if let old = earlier, moving == old.effect {
                effectIsFree = true
            }
            if effectIsFree {
                project.clips[index].effect = effect
            }

            if project.clips[index].kind == ClipKind.photo {
                let seconds = project.clips[index].photoDuration
                var secondsAreFree = VideoTemplate.same(seconds, VideoTemplate.plainPhotoSeconds)
                if let old = earlier, VideoTemplate.same(seconds, old.photoSeconds) {
                    secondsAreFree = true
                }
                if secondsAreFree {
                    project.clips[index].photoDuration = photoSeconds
                }
            }
        }

        // 3. The change from one clip to the next.
        project.transition = transition

        // 4. Music, only when she has none of her own: no music at all, or the tune of the earlier style,
        //    or (with no earlier style) the tune of the plain nice look.
        var musicIsHers = false
        if let music = project.music {
            musicIsHers = true
            if let old = earlier {
                if let oldTune = old.tuneID, music.builtInID == oldTune {
                    musicIsHers = false
                }
            } else if let plainTune = VideoTemplate.plainTuneID, music.builtInID == plainTune {
                musicIsHers = false
            }
        }
        if !musicIsHers {
            if let wanted = tuneID, let tune = BuiltInMusic.tune(id: wanted) {
                // Already this tune (the same style again): left alone, so her loudness stays.
                if project.music?.builtInID != tune.id {
                    // Quiet when people talk in the video, the style's own loudness on photos.
                    project.music = MusicTrack(builtInID: tune.id, title: T(tune.titleEN, tune.titleNE),
                                               volume: VideoTemplate.musicLevel(musicVolume, for: project))
                }
            } else {
                project.music = nil
            }
        }

        // 5. Words, stickers and the sound. Their times come from the length of the video as it is now
        //    (after the blend and the photo seconds above). A short video gets the opening words only.
        //    The words come in with the style's move and the stickers keep moving in its way.
        let total: Double = project.layout.total
        var freshOverlays: [TextOverlay] = []
        var freshSounds: [SoundEffect] = []
        // The letters follow the shape the picture has now: larger on a wide one. The same style a
        // second time finds the same shape and so the same size.
        let wide: Bool = Double(project.canvasAspect) > 1.2
        let lettersSize: Double = wide ? VideoTemplate.wideWordsSize : VideoTemplate.wordsSize

        if let opening = VideoTemplate.localWords(openingEN, openingNE) {
            freshOverlays.append(TextOverlay(kind: OverlayKind.text, text: opening, style: openingStyle,
                                             size: lettersSize, x: 0.5, y: 0.5,
                                             start: 0, duration: VideoTemplate.openingSeconds,
                                             fromTemplate: true, motion: wordsMotion))
        }
        if total >= VideoTemplate.shortVideoSeconds {
            if let closing = VideoTemplate.localWords(closingEN, closingNE) {
                freshOverlays.append(TextOverlay(kind: OverlayKind.text, text: closing, style: openingStyle,
                                                 size: lettersSize, x: 0.5, y: 0.5,
                                                 start: max(total - VideoTemplate.closingSeconds, 0),
                                                 duration: VideoTemplate.closingSeconds,
                                                 fromTemplate: true, motion: wordsMotion))
            }
            let places = VideoTemplate.cornerPlaces(aspect: Double(project.canvasAspect))
            for (position, emoji) in stickers.prefix(2).enumerated() {
                let picture = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
                if picture.isEmpty { continue }
                let place = places[position]
                freshOverlays.append(TextOverlay(kind: OverlayKind.sticker, text: picture, style: TextStyle.plain,
                                                 size: VideoTemplate.stickerSize,
                                                 x: place.x, y: place.y,
                                                 start: 0, duration: nil,
                                                 fromTemplate: true, motion: stickerMotion))
            }
            if let soundID = openingSoundID, BuiltInSounds.sound(id: soundID) != nil {
                freshSounds.append(SoundEffect(soundID: soundID, start: 0, volume: loudness, fromTemplate: true))
            }
        }

        // 6. An item that is exactly what was there before keeps its id and its place in the list.
        //    Then the project is unchanged, and the editor records no empty Undo step.
        var overlayPool = earlierOverlays
        for index in freshOverlays.indices {
            let item = freshOverlays[index]
            if let match = overlayPool.firstIndex(where: { VideoTemplate.sameWords($0, item) }) {
                freshOverlays[index].id = overlayPool[match].id
                overlayPool.remove(at: match)
            }
        }
        var soundPool = earlierSounds
        for index in freshSounds.indices {
            let item = freshSounds[index]
            if let match = soundPool.firstIndex(where: { VideoTemplate.sameSound($0, item) }) {
                freshSounds[index].id = soundPool[match].id
                soundPool.remove(at: match)
            }
        }
        project.overlays.insert(contentsOf: freshOverlays, at: min(overlaySlot, project.overlays.count))
        project.soundEffects.insert(contentsOf: freshSounds, at: min(soundSlot, project.soundEffects.count))
    }

    /// Takes the style off the video: its words, stickers and sound, and also its look, its moving
    /// effect, its blend, its photo seconds and its tune wherever they are still the way the style set
    /// them. What she changed since stays. Clears `templateID`.
    static func removeTemplate(from project: inout Project) {
        let earlier: VideoTemplate? = VideoTemplate.inUse(by: project)
        project.overlays.removeAll(where: { $0.fromTemplate })
        project.soundEffects.removeAll(where: { $0.fromTemplate })
        project.templateID = nil
        guard let style = earlier else { return }

        for index in project.clips.indices {
            if style.filter != FilterKind.none && style.isOwnLook(project.clips[index].filter) {
                project.clips[index].filter = FilterKind.none
            }
            if style.effect != EffectKind.none && project.clips[index].effect == style.effect {
                project.clips[index].effect = EffectKind.none
            }
            if project.clips[index].kind == ClipKind.photo
                && VideoTemplate.same(project.clips[index].photoDuration, style.photoSeconds) {
                project.clips[index].photoDuration = VideoTemplate.plainPhotoSeconds
            }
        }
        if project.transition == style.transition {
            project.transition = TransitionStyle.none
        }
        if let tune = style.tuneID, let music = project.music, music.builtInID == tune {
            project.music = nil
        }
    }

    // MARK: Helpers

    /// The style a project uses now. nil when it uses none, or one this version of the app does not know.
    private static func inUse(by project: Project) -> VideoTemplate? {
        guard let wanted = project.templateID else { return nil }
        return TemplateLibrary.template(id: wanted)
    }

    /// The words in the language of the app. When only one language is given it is used for both.
    /// nil when there are no words.
    private static func localWords(_ english: String?, _ nepali: String?) -> String? {
        guard let either = english ?? nepali else { return nil }
        let chosen = T(english ?? either, nepali ?? either)
        let text = chosen.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// The middles of the two small stickers: by the top left and the top right corner, as far from the
    /// side as from the top, whatever the shape of the picture. `aspect` is width / height.
    private static func cornerPlaces(aspect: Double) -> [(x: Double, y: Double)] {
        var shape: Double = 1
        if aspect.isFinite && aspect > 0.2 && aspect < 5 {
            shape = aspect
        }
        // How far the middle of a sticker is from the edges, in shorter sides of the picture.
        let margin: Double = 0.115
        var x: Double = margin
        var y: Double = margin
        if shape >= 1 {
            x = margin / shape
        } else {
            y = margin * shape
        }
        return [(x: x, y: y), (x: 1 - x, y: y)]
    }

    private static func same(_ first: Double, _ second: Double) -> Bool {
        return abs(first - second) < 0.001
    }

    /// True when the two are the same in everything but their id.
    private static func sameWords(_ old: TextOverlay, _ fresh: TextOverlay) -> Bool {
        var probe = old
        probe.id = fresh.id
        return probe == fresh
    }

    /// True when the two are the same in everything but their id.
    private static func sameSound(_ old: SoundEffect, _ fresh: SoundEffect) -> Bool {
        var probe = old
        probe.id = fresh.id
        return probe == fresh
    }
}
