import Foundation
import XCTest
@testable import Sajilo

/// The ready-made styles and the automatic edit. Pure logic on plain projects: no media files are needed.
final class TemplateTests: XCTestCase {

    // MARK: - Helpers

    private func video(_ file: String, seconds: Double, width: Double = 1920, height: Double = 1080) -> Clip {
        Clip(kind: .video, fileName: file, sourceDuration: seconds,
             displayWidth: width, displayHeight: height, hasAudio: true)
    }

    private func photo(_ file: String) -> Clip {
        Clip(kind: .photo, fileName: file, sourceDuration: 0,
             displayWidth: 1200, displayHeight: 900, hasAudio: false)
    }

    /// A shortened video, a faster video and a photo: 12 seconds before any style, long enough for
    /// the closing words whatever the style does to the blend and the photo.
    private func sampleProject() -> Project {
        var first = video("a.mp4", seconds: 8)
        first.trimStart = 1
        first.trimEnd = 7
        var second = video("b.mp4", seconds: 4)
        second.speed = 2
        var result = Project(name: "Test")
        result.clips = [first, second, photo("c.jpg")]
        return result
    }

    private func style(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> VideoTemplate {
        try XCTUnwrap(TemplateLibrary.template(id: id), "The style \(id) is missing", file: file, line: line)
    }

    /// A folder that does not exist: every still is unreadable, so the automatic edit finds nothing to correct.
    private func emptyFolder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("sajilo-template-tests-" + UUID().uuidString, isDirectory: true)
    }

    private func assertSameClips(_ after: Project, _ before: Project, _ note: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(after.clips.count, before.clips.count, note, file: file, line: line)
        XCTAssertEqual(after.clips.map { $0.id }, before.clips.map { $0.id }, note, file: file, line: line)
        XCTAssertEqual(after.clips.map { $0.fileName }, before.clips.map { $0.fileName }, note, file: file, line: line)
        XCTAssertEqual(after.clips.map { $0.trimStart }, before.clips.map { $0.trimStart }, note, file: file, line: line)
        XCTAssertEqual(after.clips.map { $0.trimEnd }, before.clips.map { $0.trimEnd }, note, file: file, line: line)
        XCTAssertEqual(after.clips.map { $0.speed }, before.clips.map { $0.speed }, note, file: file, line: line)
        XCTAssertEqual(after.clips.map { $0.sourceDuration }, before.clips.map { $0.sourceDuration }, note,
                       file: file, line: line)
    }

    /// A moving effect that no style uses: one she can only have chosen herself.
    private func herOwnEffect(file: StaticString = #filePath, line: UInt = #line) throws -> EffectKind {
        let used: Set<EffectKind> = Set(TemplateLibrary.all.map { $0.effect })
        let found: EffectKind? = EffectKind.allCases.first(where: { $0 != EffectKind.none && !used.contains($0) })
        return try XCTUnwrap(found, "This test needs an effect that no style uses", file: file, line: line)
    }

    // MARK: - The library

    func testEveryStyleUsesTunesAndSoundsThatExist() {
        let all = TemplateLibrary.all
        XCTAssertGreaterThanOrEqual(all.count, 12)
        XCTAssertEqual(Set(all.map { $0.id }).count, all.count, "Style ids must be unique")

        for template in all {
            XCTAssertFalse(template.id.isEmpty)
            XCTAssertFalse(template.titleEN.isEmpty, template.id)
            XCTAssertFalse(template.titleNE.isEmpty, template.id)
            XCTAssertFalse(template.symbol.isEmpty, template.id)
            XCTAssertFalse(template.blurbEN.isEmpty, template.id)
            XCTAssertFalse(template.blurbNE.isEmpty, template.id)
            if let tune = template.tuneID {
                XCTAssertNotNil(BuiltInMusic.tune(id: tune), "\(template.id): the tune \(tune) does not exist")
            }
            if let sound = template.openingSoundID {
                XCTAssertNotNil(BuiltInSounds.sound(id: sound), "\(template.id): the sound \(sound) does not exist")
            }
            XCTAssertLessThanOrEqual(template.stickers.count, 2, template.id)
            XCTAssertFalse(template.stickers.contains(where: { $0.isEmpty }), template.id)
            XCTAssertTrue(template.musicVolume >= 0 && template.musicVolume <= 1, template.id)
            XCTAssertTrue(template.photoSeconds >= 2 && template.photoSeconds <= 8, template.id)
            // Words come in both languages or not at all.
            XCTAssertEqual(template.openingEN == nil, template.openingNE == nil, template.id)
            XCTAssertEqual(template.closingEN == nil, template.closingNE == nil, template.id)
            XCTAssertEqual(TemplateLibrary.template(id: template.id), template)
        }

        XCTAssertNil(TemplateLibrary.template(id: "no-such-style"))
        // The smoke test taps this one, in the start question and in the styles panel.
        XCTAssertNotNil(TemplateLibrary.template(id: "birthday"))
        // "Simple" is the last tile.
        XCTAssertEqual(all.last?.id, "simple")
    }

    func testTheThreeNewStylesAreInTheLibrary() throws {
        let ids: [String] = TemplateLibrary.all.map { $0.id }
        XCTAssertEqual(Set(ids).count, ids.count, "Style ids must be unique")
        for id in ["love", "memories", "party"] {
            let template = try style(id)
            // Everything a style has.
            let tune = try XCTUnwrap(template.tuneID, "\(id): a tune")
            XCTAssertNotNil(BuiltInMusic.tune(id: tune), "\(id): the tune \(tune) does not exist")
            let sound = try XCTUnwrap(template.openingSoundID, "\(id): an opening sound")
            XCTAssertNotNil(BuiltInSounds.sound(id: sound), "\(id): the sound \(sound) does not exist")
            XCTAssertNotNil(template.openingEN, id)
            XCTAssertNotNil(template.openingNE, id)
            XCTAssertNotNil(template.closingEN, id)
            XCTAssertNotNil(template.closingNE, id)
            XCTAssertEqual(template.stickers.count, 2, id)
            XCTAssertNotEqual(template.effect, EffectKind.none, id)
            XCTAssertNotEqual(template.wordsMotion, OverlayMotion.none, id)
            XCTAssertNotEqual(template.stickerMotion, OverlayMotion.none, id)
        }

        // Each has the character it was made for.
        let love = try style("love")
        XCTAssertEqual(love.effect, EffectKind.hearts)
        XCTAssertEqual(love.filter, FilterKind.rose)
        let memories = try style("memories")
        XCTAssertEqual(memories.effect, EffectKind.oldFilm)
        XCTAssertTrue(memories.filter == FilterKind.retro || memories.filter == FilterKind.film,
                      "Memories has the look of an old print")
        XCTAssertEqual(memories.transition, TransitionStyle.dissolve, "Memories fades softly")
        let party = try style("party")
        XCTAssertTrue(party.effect == EffectKind.confetti || party.effect == EffectKind.pulse)
        XCTAssertEqual(party.filter, FilterKind.festive)
        XCTAssertEqual(party.transition, TransitionStyle.flash)
    }

    /// Every style but "Simple" changes the whole video at a glance: a colour grade of 1.6, a moving
    /// effect of its own, a blend, words that move in and stickers that keep moving. "Simple" stays plain.
    func testEveryStyleButSimpleHasALookAnEffectAndMotions() throws {
        let grades: Set<FilterKind> = [FilterKind.cinema, FilterKind.golden, FilterKind.sunset, FilterKind.rose,
                                       FilterKind.pastel, FilterKind.forest, FilterKind.moonlight, FilterKind.film,
                                       FilterKind.drama, FilterKind.dream, FilterKind.festive, FilterKind.retro]
        let comingIn: Set<OverlayMotion> = [OverlayMotion.pop, OverlayMotion.rise, OverlayMotion.drop]
        let moving: Set<OverlayMotion> = [OverlayMotion.float, OverlayMotion.pulse, OverlayMotion.swing]
        var effects: [EffectKind] = []
        for template in TemplateLibrary.all where template.id != "simple" {
            XCTAssertNotEqual(template.filter, FilterKind.none, "\(template.id): a style needs a look")
            XCTAssertTrue(grades.contains(template.filter), "\(template.id): one of the colour grades of 1.6")
            XCTAssertNotEqual(template.effect, EffectKind.none, "\(template.id): a style needs a moving effect")
            XCTAssertNotEqual(template.transition, TransitionStyle.none, "\(template.id): a style needs a blend")
            XCTAssertTrue(comingIn.contains(template.wordsMotion), "\(template.id): the words pop, rise or drop in")
            XCTAssertTrue(moving.contains(template.stickerMotion), "\(template.id): the stickers float, pulse or swing")
            effects.append(template.effect)
        }
        XCTAssertEqual(Set(effects).count, effects.count, "No two styles share a moving effect")

        let simple = try style("simple")
        XCTAssertEqual(simple.effect, EffectKind.none)
        XCTAssertEqual(simple.wordsMotion, OverlayMotion.none)
        XCTAssertEqual(simple.stickerMotion, OverlayMotion.none)
        XCTAssertEqual(simple.filter, VideoTemplate.plainLook)

        // The two blends of 1.6 are used, and nothing falls over the food.
        XCTAssertTrue(TemplateLibrary.all.contains(where: { $0.transition == TransitionStyle.flash }))
        XCTAssertTrue(TemplateLibrary.all.contains(where: { $0.transition == TransitionStyle.zoom }))
        let food = try style("food")
        XCTAssertFalse(food.effect.hasParticles, "Nothing falls over the food")
    }

    // MARK: - Putting a style on

    func testAStylePutsItsItemsWhereTheyBelong() {
        for template in TemplateLibrary.all {
            var project = sampleProject()
            template.apply(to: &project)
            let total = project.layout.total
            XCTAssertGreaterThanOrEqual(total, VideoTemplate.shortVideoSeconds, template.id)

            XCTAssertEqual(project.templateID, template.id)
            XCTAssertEqual(project.transition, template.transition, template.id)
            XCTAssertTrue(project.clips.allSatisfy { $0.filter == template.filter }, template.id)
            XCTAssertTrue(project.clips.allSatisfy { $0.effect == template.effect }, template.id)
            XCTAssertEqual(project.music?.builtInID, template.tuneID, template.id)
            XCTAssertEqual(project.clips[2].photoDuration, template.photoSeconds, accuracy: 0.0001, template.id)
            XCTAssertTrue(project.overlays.allSatisfy { $0.fromTemplate }, template.id)
            XCTAssertTrue(project.soundEffects.allSatisfy { $0.fromTemplate }, template.id)

            let words = project.overlays.filter { $0.kind == OverlayKind.text }
            let stickers = project.overlays.filter { $0.kind == OverlayKind.sticker }
            let hasOpening: Bool = template.openingEN != nil
            let hasClosing: Bool = template.closingEN != nil
            var expectedWords: Int = 0
            if hasOpening { expectedWords += 1 }
            if hasClosing { expectedWords += 1 }
            let expectedSounds: Int = template.openingSoundID == nil ? 0 : 1
            XCTAssertEqual(words.count, expectedWords, template.id)
            XCTAssertEqual(stickers.count, template.stickers.count, template.id)
            XCTAssertEqual(project.soundEffects.count, expectedSounds, template.id)

            if hasOpening, let opening = words.first {
                XCTAssertEqual(opening.start, 0, accuracy: 0.0001, template.id)
                XCTAssertEqual(opening.duration ?? -1, VideoTemplate.openingSeconds, accuracy: 0.0001, template.id)
                XCTAssertEqual(opening.style, template.openingStyle, template.id)
                XCTAssertEqual(opening.motion, template.wordsMotion, template.id)
                XCTAssertFalse(opening.text.isEmpty, template.id)
            }
            if hasClosing, let closing = words.last {
                XCTAssertEqual(closing.start, total - VideoTemplate.closingSeconds, accuracy: 0.001, template.id)
                XCTAssertEqual(closing.end(total: total), total, accuracy: 0.001, template.id)
                XCTAssertEqual(closing.motion, template.wordsMotion, template.id)
                XCTAssertFalse(closing.text.isEmpty, template.id)
            }
            for sticker in stickers {
                XCTAssertEqual(sticker.start, 0, accuracy: 0.0001, template.id)
                XCTAssertNil(sticker.duration, "\(template.id): a sticker stays for the whole video")
                XCTAssertTrue(sticker.x > 0 && sticker.x < 1, template.id)
                XCTAssertTrue(sticker.y > 0 && sticker.y < 0.3, "\(template.id): stickers sit near the top")
                XCTAssertEqual(sticker.motion, template.stickerMotion, template.id)
            }
            if stickers.count == 2 {
                XCTAssertLessThan(stickers[0].x, 0.5, "\(template.id): the first sticker is on the left")
                XCTAssertGreaterThan(stickers[1].x, 0.5, "\(template.id): the second sticker is on the right")
            }
            for sound in project.soundEffects {
                XCTAssertEqual(sound.start, 0, accuracy: 0.0001, template.id)
                XCTAssertEqual(sound.soundID, template.openingSoundID, template.id)
            }
        }
    }

    func testApplyingTwiceChangesNothingMore() throws {
        let hers: EffectKind = try herOwnEffect()
        for template in TemplateLibrary.all {
            var once = sampleProject()
            once.overlays = [TextOverlay(text: "Mine")]
            once.soundEffects = [SoundEffect(soundID: "applause", start: 2)]
            // A mixed video: one clip carries a moving effect of her own, the others are free.
            once.clips[1].effect = hers
            template.apply(to: &once)
            XCTAssertEqual(once.clips.map { $0.effect }, [template.effect, hers, template.effect], template.id)

            var twice = once
            template.apply(to: &twice)
            XCTAssertEqual(twice.overlays.count, once.overlays.count, template.id)
            XCTAssertEqual(twice.soundEffects.count, once.soundEffects.count, template.id)
            XCTAssertEqual(twice.clips.map { $0.effect }, once.clips.map { $0.effect }, template.id)
            XCTAssertEqual(twice.clips.map { $0.filter }, once.clips.map { $0.filter }, template.id)
            XCTAssertEqual(twice.overlays.map { $0.motion }, once.overlays.map { $0.motion }, template.id)
            XCTAssertEqual(twice.overlays.map { $0.id }, once.overlays.map { $0.id }, template.id)
            XCTAssertEqual(twice, once, "\(template.id): the same style a second time must change nothing at all")

            // Also with her own text added after the style: its place in the list stays.
            var later = once
            later.overlays.append(TextOverlay(text: "Added later"))
            var again = later
            template.apply(to: &again)
            XCTAssertEqual(again, later, "\(template.id): the same style again must not move her later text")
        }
    }

    func testASecondStyleReplacesTheFirst() throws {
        let first = try style("birthday")
        let second = try style("prayer")
        XCTAssertNotEqual(first.filter, second.filter, "This test needs two styles with different looks")
        XCTAssertNotEqual(first.tuneID, second.tuneID, "This test needs two styles with different tunes")

        var changed = sampleProject()
        first.apply(to: &changed)
        let firstItems = Set(changed.overlays.map { $0.text })
        XCTAssertFalse(firstItems.isEmpty)
        second.apply(to: &changed)

        // Exactly what the second style alone puts on the same video.
        var alone = sampleProject()
        second.apply(to: &alone)

        XCTAssertEqual(changed.templateID, second.id)
        XCTAssertEqual(changed.overlays.map { $0.text }, alone.overlays.map { $0.text })
        XCTAssertEqual(changed.overlays.map { $0.start }, alone.overlays.map { $0.start })
        XCTAssertEqual(changed.soundEffects.map { $0.soundID }, alone.soundEffects.map { $0.soundID })
        XCTAssertEqual(changed.clips.map { $0.filter }, alone.clips.map { $0.filter })
        XCTAssertEqual(changed.clips.map { $0.effect }, alone.clips.map { $0.effect })
        XCTAssertEqual(changed.overlays.map { $0.motion }, alone.overlays.map { $0.motion })
        XCTAssertEqual(changed.clips.map { $0.photoDuration }, alone.clips.map { $0.photoDuration })
        XCTAssertEqual(changed.transition, alone.transition)
        XCTAssertEqual(changed.music?.builtInID, second.tuneID)
        XCTAssertEqual(changed.music?.volume, alone.music?.volume)
        XCTAssertEqual(changed.layout.total, alone.layout.total, accuracy: 0.0001)

        // Nothing of the first style is left.
        XCTAssertTrue(Set(changed.overlays.map { $0.text }).isDisjoint(with: firstItems))
        XCTAssertTrue(changed.overlays.allSatisfy { $0.fromTemplate })
        XCTAssertTrue(changed.soundEffects.allSatisfy { $0.fromTemplate })
    }

    func testAShortVideoGetsOnlyTheOpeningWords() {
        for template in TemplateLibrary.all {
            var project = Project(name: "Short")
            project.clips = [video("a.mp4", seconds: 5)]
            template.apply(to: &project)
            XCTAssertLessThan(project.layout.total, VideoTemplate.shortVideoSeconds, template.id)

            XCTAssertTrue(project.soundEffects.isEmpty, template.id)
            XCTAssertFalse(project.overlays.contains(where: { $0.kind == OverlayKind.sticker }), template.id)
            let expectedOverlays: Int = template.openingEN == nil ? 0 : 1
            XCTAssertEqual(project.overlays.count, expectedOverlays, template.id)
            if let opening = project.overlays.first {
                XCTAssertEqual(opening.start, 0, accuracy: 0.0001, template.id)
                XCTAssertTrue(opening.fromTemplate, template.id)
                XCTAssertEqual(opening.motion, template.wordsMotion, template.id)
            }
            // The look, the moving effect, the blend and the tune come all the same.
            XCTAssertEqual(project.clips[0].filter, template.filter, template.id)
            XCTAssertEqual(project.clips[0].effect, template.effect, template.id)
            XCTAssertEqual(project.transition, template.transition, template.id)
            XCTAssertEqual(project.music?.builtInID, template.tuneID, template.id)
        }
    }

    func testAnOddStyleIsHandledCalmly() {
        // No tune that exists, words in one language only, three stickers, a sound that does not exist.
        let odd = VideoTemplate(id: "odd-test-style", titleEN: "Odd", titleNE: "Odd", symbol: "*",
                                blurbEN: "Odd", blurbNE: "Odd",
                                filter: FilterKind.none, transition: TransitionStyle.none,
                                tuneID: "no-such-tune",
                                openingEN: "Only English",
                                stickers: ["a", "b", "c"],
                                openingSoundID: "no-such-sound")
        var project = sampleProject()
        odd.apply(to: &project)

        XCTAssertEqual(project.templateID, "odd-test-style")
        XCTAssertNil(project.music)
        XCTAssertTrue(project.soundEffects.isEmpty)
        let words = project.overlays.filter { $0.kind == OverlayKind.text }
        let stickers = project.overlays.filter { $0.kind == OverlayKind.sticker }
        XCTAssertEqual(words.map { $0.text }, ["Only English"])
        XCTAssertEqual(stickers.map { $0.text }, ["a", "b"])
        XCTAssertTrue(project.clips.allSatisfy { $0.filter == FilterKind.none })
        // A style made without an effect and without motions: nothing moves.
        XCTAssertTrue(project.clips.allSatisfy { $0.effect == EffectKind.none })
        XCTAssertTrue(project.overlays.allSatisfy { $0.motion == OverlayMotion.none })
        XCTAssertEqual(project.transition, TransitionStyle.none)

        // A style the app does not know can still be taken off.
        VideoTemplate.removeTemplate(from: &project)
        XCTAssertNil(project.templateID)
        XCTAssertTrue(project.overlays.isEmpty)
    }

    // MARK: - What is hers stays

    func testHerOwnTextStickerAndSoundSurvive() throws {
        let first = try style("birthday")
        let second = try style("festival")
        let ownText = TextOverlay(text: "Mine", style: .boxed, start: 1, duration: 2)
        let ownSticker = TextOverlay(kind: .sticker, text: "*", size: 0.2, x: 0.5, y: 0.5)
        let ownSound = SoundEffect(soundID: "applause", start: 2, volume: 0.5)

        var project = sampleProject()
        project.overlays = [ownText, ownSticker]
        project.soundEffects = [ownSound]

        first.apply(to: &project)
        XCTAssertEqual(project.overlays.filter { !$0.fromTemplate }, [ownText, ownSticker])
        XCTAssertEqual(project.soundEffects.filter { !$0.fromTemplate }, [ownSound])
        XCTAssertTrue(project.overlays.contains(where: { $0.fromTemplate }))
        // A new sound is as loud as the ones she already has.
        for sound in project.soundEffects where sound.fromTemplate {
            XCTAssertEqual(sound.volume, 0.5, accuracy: 0.0001)
        }

        second.apply(to: &project)
        XCTAssertEqual(project.overlays.filter { !$0.fromTemplate }, [ownText, ownSticker])
        XCTAssertEqual(project.soundEffects.filter { !$0.fromTemplate }, [ownSound])

        VideoTemplate.removeTemplate(from: &project)
        XCTAssertEqual(project.overlays, [ownText, ownSticker])
        XCTAssertEqual(project.soundEffects, [ownSound])
    }

    /// A video saved before 1.6 with a style carries that style's look of then (Birthday gave Vivid). It is
    /// still the style's look: a new style replaces it and taking the style off clears it, while a look
    /// she chose herself stays.
    func testALookFromAStyleBefore16IsStillTheStyles() throws {
        let birthday = try style("birthday")
        let family = try style("family")
        XCTAssertEqual(VideoTemplate.earlierLooks["birthday"], FilterKind.vivid)
        XCTAssertNotEqual(birthday.filter, FilterKind.vivid, "the test needs a look that changed in 1.6")

        var saved = sampleProject()
        birthday.apply(to: &saved)
        // As 1.5 saved it: the old look on the clips, except one she changed herself.
        for index in saved.clips.indices {
            saved.clips[index].filter = FilterKind.vivid
        }
        saved.clips[0].filter = FilterKind.mono

        var changed = saved
        family.apply(to: &changed)
        XCTAssertEqual(changed.clips[0].filter, FilterKind.mono, "her own look stays")
        for index in changed.clips.indices.dropFirst() {
            XCTAssertEqual(changed.clips[index].filter, family.filter, "clip \(index) takes the new style's look")
        }

        var plain = saved
        VideoTemplate.removeTemplate(from: &plain)
        XCTAssertEqual(plain.clips[0].filter, FilterKind.mono, "her own look stays")
        for index in plain.clips.indices.dropFirst() {
            XCTAssertEqual(plain.clips[index].filter, FilterKind.none, "clip \(index) loses the old style's look")
        }
    }

    func testALookSheChoseHerselfStays() throws {
        let first = try style("birthday")
        let second = try style("family")
        XCTAssertNotEqual(first.filter, FilterKind.mono)
        XCTAssertNotEqual(second.filter, FilterKind.mono)
        XCTAssertNotEqual(first.filter, FilterKind.none)
        XCTAssertNotEqual(second.filter, FilterKind.none)
        XCTAssertNotEqual(first.filter, second.filter)

        var project = sampleProject()
        project.clips[0].filter = .mono

        first.apply(to: &project)
        XCTAssertEqual(project.clips[0].filter, FilterKind.mono)
        XCTAssertEqual(project.clips[1].filter, first.filter)
        XCTAssertEqual(project.clips[2].filter, first.filter)

        second.apply(to: &project)
        XCTAssertEqual(project.clips[0].filter, FilterKind.mono)
        XCTAssertEqual(project.clips[1].filter, second.filter)
        XCTAssertEqual(project.clips[2].filter, second.filter)

        VideoTemplate.removeTemplate(from: &project)
        XCTAssertEqual(project.clips[0].filter, FilterKind.mono)
        XCTAssertEqual(project.clips[1].filter, FilterKind.none)
        XCTAssertEqual(project.clips[2].filter, FilterKind.none)

        // While a style is in use, even the plain nice look is a choice of her own.
        let third = try style("travel")
        XCTAssertNotEqual(second.filter, VideoTemplate.plainLook)
        XCTAssertNotEqual(third.filter, VideoTemplate.plainLook)
        XCTAssertNotEqual(third.filter, second.filter)
        var styled = sampleProject()
        second.apply(to: &styled)
        styled.clips[0].filter = VideoTemplate.plainLook
        third.apply(to: &styled)
        XCTAssertEqual(styled.clips[0].filter, VideoTemplate.plainLook)
        XCTAssertEqual(styled.clips[1].filter, third.filter)
    }

    func testHerOwnMusicStays() throws {
        let first = try style("birthday")
        let second = try style("prayer")
        XCTAssertNotEqual(first.tuneID, second.tuneID)
        XCTAssertNotNil(first.tuneID)
        XCTAssertNotNil(second.tuneID)

        // A song of her own from a file.
        let song = MusicTrack(fileName: "song.m4a", title: "Song", volume: 0.5)
        var withSong = sampleProject()
        withSong.music = song
        first.apply(to: &withSong)
        XCTAssertEqual(withSong.music, song)
        second.apply(to: &withSong)
        XCTAssertEqual(withSong.music, song)
        VideoTemplate.removeTemplate(from: &withSong)
        XCTAssertEqual(withSong.music, song)

        // A tune of the app that she picked before any style is hers too
        // (unless it is the one the plain nice look gives by itself).
        let tune = MusicTrack(builtInID: "raga", title: "Raga", volume: 0.6)
        XCTAssertNotNil(BuiltInMusic.tune(id: "raga"))
        XCTAssertNotEqual(first.tuneID, tune.builtInID)
        XCTAssertNotEqual(second.tuneID, tune.builtInID)
        XCTAssertNotEqual(VideoTemplate.plainTuneID, tune.builtInID)
        var withTune = sampleProject()
        withTune.music = tune
        first.apply(to: &withTune)
        XCTAssertEqual(withTune.music, tune)
        second.apply(to: &withTune)
        XCTAssertEqual(withTune.music, tune)
        VideoTemplate.removeTemplate(from: &withTune)
        XCTAssertEqual(withTune.music, tune)

        // With no music of her own the tune follows the style, and leaves with it.
        var plain = sampleProject()
        first.apply(to: &plain)
        XCTAssertEqual(plain.music?.builtInID, first.tuneID)
        // She turns the style's tune down: the same style again keeps her loudness.
        plain.music?.volume = 0.1
        first.apply(to: &plain)
        XCTAssertEqual(plain.music?.volume ?? -1, 0.1, accuracy: 0.0001)
        second.apply(to: &plain)
        XCTAssertEqual(plain.music?.builtInID, second.tuneID)
        VideoTemplate.removeTemplate(from: &plain)
        XCTAssertNil(plain.music)
    }

    func testClipsAreNeverRemovedReorderedOrTrimmed() {
        let before = sampleProject()
        for template in TemplateLibrary.all {
            var project = before
            template.apply(to: &project)
            assertSameClips(project, before, template.id)

            for next in TemplateLibrary.all {
                var changed = project
                next.apply(to: &changed)
                assertSameClips(changed, before, template.id + " then " + next.id)
            }

            VideoTemplate.removeTemplate(from: &project)
            assertSameClips(project, before, template.id + " taken off")
        }
    }

    // MARK: - The moving effect

    func testTheEffectGoesOnlyOntoFreeClips() throws {
        let template = try style("birthday")
        let hers: EffectKind = try herOwnEffect()
        XCTAssertNotEqual(template.effect, EffectKind.none, "This test needs a style with a moving effect")

        var project = sampleProject()
        project.clips[0].effect = hers
        template.apply(to: &project)
        XCTAssertEqual(project.clips[0].effect, hers, "An effect she chose herself is never touched")
        XCTAssertEqual(project.clips[1].effect, template.effect)
        XCTAssertEqual(project.clips[2].effect, template.effect)

        // A clip added later has no effect yet: the same style once more dresses it as well and leaves
        // the other clips as they are.
        project.clips.append(photo("d.jpg"))
        template.apply(to: &project)
        XCTAssertEqual(project.clips.map { $0.effect }, [hers, template.effect, template.effect, template.effect])
    }

    func testHerOwnEffectSurvivesAStyleAChangeOfStyleAndTakingItOff() throws {
        let first = try style("birthday")
        let second = try style("festival")
        let hers: EffectKind = try herOwnEffect()
        XCTAssertNotEqual(first.effect, second.effect, "This test needs two styles with different effects")
        XCTAssertNotEqual(first.effect, EffectKind.none)
        XCTAssertNotEqual(second.effect, EffectKind.none)

        var project = sampleProject()
        project.clips[2].effect = hers

        first.apply(to: &project)
        XCTAssertEqual(project.clips.map { $0.effect }, [first.effect, first.effect, hers])

        second.apply(to: &project)
        XCTAssertEqual(project.clips.map { $0.effect }, [second.effect, second.effect, hers])

        // She gives one clip an effect herself while the style is in use: from then on it is hers.
        project.clips[0].effect = hers
        first.apply(to: &project)
        XCTAssertEqual(project.clips.map { $0.effect }, [hers, first.effect, hers])

        VideoTemplate.removeTemplate(from: &project)
        XCTAssertEqual(project.clips.map { $0.effect }, [hers, EffectKind.none, hers])
    }

    func testAChangeOfStyleReplacesTheEarlierEffect() throws {
        let first = try style("birthday")
        let second = try style("love")
        let plain = try style("simple")
        XCTAssertNotEqual(first.effect, second.effect, "This test needs two styles with different effects")
        XCTAssertNotEqual(first.effect, EffectKind.none)
        XCTAssertNotEqual(second.effect, EffectKind.none)
        XCTAssertEqual(plain.effect, EffectKind.none)

        var project = sampleProject()
        first.apply(to: &project)
        second.apply(to: &project)
        XCTAssertTrue(project.clips.allSatisfy { $0.effect == second.effect })
        XCTAssertFalse(project.clips.contains(where: { $0.effect == first.effect }),
                       "Nothing of the effect of the first style is left")

        // Exactly what the second style alone gives.
        var alone = sampleProject()
        second.apply(to: &alone)
        XCTAssertEqual(project.clips.map { $0.effect }, alone.clips.map { $0.effect })

        // "Simple" has no moving effect: it takes the earlier one away.
        plain.apply(to: &project)
        XCTAssertTrue(project.clips.allSatisfy { $0.effect == EffectKind.none })

        // The next style finds the clips free again.
        first.apply(to: &project)
        XCTAssertTrue(project.clips.allSatisfy { $0.effect == first.effect })
    }

    func testTakingAStyleOffTakesItsEffectAway() {
        var tested: Int = 0
        for template in TemplateLibrary.all where template.effect != EffectKind.none {
            var project = sampleProject()
            template.apply(to: &project)
            XCTAssertTrue(project.clips.allSatisfy { $0.effect == template.effect }, template.id)

            VideoTemplate.removeTemplate(from: &project)
            XCTAssertTrue(project.clips.allSatisfy { $0.effect == EffectKind.none }, template.id)
            tested += 1
        }
        XCTAssertEqual(tested, TemplateLibrary.all.count - 1, "Every style but Simple has an effect to take away")
    }

    // MARK: - Words and stickers that move

    func testTheWordsAndStickersOfAStyleMoveInItsWay() throws {
        // Her own sticker moves in a way she chose: a style never changes it.
        let ownSticker = TextOverlay(kind: OverlayKind.sticker, text: "*", size: 0.2, x: 0.5, y: 0.5,
                                     motion: OverlayMotion.swing)
        let ownText = TextOverlay(text: "Mine", start: 1, duration: 2)
        for template in TemplateLibrary.all {
            var project = sampleProject()
            project.overlays = [ownText, ownSticker]
            template.apply(to: &project)

            let words = project.overlays.filter { $0.fromTemplate && $0.kind == OverlayKind.text }
            let stickers = project.overlays.filter { $0.fromTemplate && $0.kind == OverlayKind.sticker }
            if template.id != "simple" {
                XCTAssertFalse(words.isEmpty, template.id)
                XCTAssertFalse(stickers.isEmpty, template.id)
            }
            XCTAssertTrue(words.allSatisfy { $0.motion == template.wordsMotion }, template.id)
            XCTAssertTrue(stickers.allSatisfy { $0.motion == template.stickerMotion }, template.id)
            XCTAssertEqual(project.overlays.filter { !$0.fromTemplate }, [ownText, ownSticker], template.id)

            VideoTemplate.removeTemplate(from: &project)
            XCTAssertEqual(project.overlays, [ownText, ownSticker], template.id)
        }

        // A change of style brings the moves of the new one.
        let first = try style("birthday")
        let second = try style("love")
        XCTAssertNotEqual(first.wordsMotion, second.wordsMotion, "This test needs words that move differently")
        XCTAssertNotEqual(first.stickerMotion, second.stickerMotion, "This test needs stickers that move differently")
        var project = sampleProject()
        first.apply(to: &project)
        second.apply(to: &project)
        XCTAssertFalse(project.overlays.isEmpty)
        for item in project.overlays {
            let wanted: OverlayMotion = item.kind == OverlayKind.sticker ? second.stickerMotion : second.wordsMotion
            XCTAssertEqual(item.motion, wanted, item.text)
        }
    }

    // MARK: - Music under voices

    func testATuneThePhoneChoosesIsQuietUnderVoices() async {
        var photos = Project(name: "Photos")
        photos.clips = [photo("a.jpg"), photo("b.jpg"), photo("c.jpg")]

        // A video without a sound track and a video she switched to "No sound" do not count as voices.
        var noTrack = video("a.mp4", seconds: 5)
        noTrack.hasAudio = false
        var muted = video("b.mp4", seconds: 5)
        muted.volume = 0
        var silent = Project(name: "Silent")
        silent.clips = [noTrack, muted, photo("c.jpg")]

        XCTAssertEqual(VideoTemplate.musicLevel(0.4, for: sampleProject()), 0.15, accuracy: 0.0001)
        XCTAssertEqual(VideoTemplate.musicLevel(0.1, for: sampleProject()), 0.1, accuracy: 0.0001)
        XCTAssertEqual(VideoTemplate.musicLevel(0.4, for: photos), 0.4, accuracy: 0.0001)
        XCTAssertEqual(VideoTemplate.musicLevel(0.35, for: silent), 0.35, accuracy: 0.0001)
        XCTAssertEqual(VideoTemplate.musicLevel(0.35, for: Project(name: "Empty")), 0.35, accuracy: 0.0001)

        for template in TemplateLibrary.all where template.tuneID != nil {
            var talking = sampleProject()
            template.apply(to: &talking)
            XCTAssertEqual(talking.music?.volume ?? -1, min(template.musicVolume, 0.15), accuracy: 0.0001,
                           "\(template.id): quiet under the people talking")

            var quiet = photos
            template.apply(to: &quiet)
            XCTAssertEqual(quiet.music?.volume ?? -1, template.musicVolume, accuracy: 0.0001,
                           "\(template.id): photos keep the loudness of the style")
        }

        // "Just make it nice" follows the same rule.
        let photoSource = photos
        let made = await AutoDirector.makeBeautiful(photoSource, template: nil, mediaFolder: emptyFolder())
        XCTAssertEqual(made.music?.builtInID, VideoTemplate.plainTuneID)
        XCTAssertEqual(made.music?.volume ?? -1, VideoTemplate.plainMusicVolume, accuracy: 0.0001)
    }

    // MARK: - Closing words after a change of length

    /// The closing words of a style: put there by the style, not at the beginning.
    private func closingWords(of project: Project) -> TextOverlay? {
        project.overlays.first(where: { $0.fromTemplate && $0.kind == OverlayKind.text && $0.start > 0.01 })
    }

    func testClosingWordsFollowTheEndOfTheVideo() throws {
        let template = try style("birthday")
        // Her own text happens to last as long as closing words do. It must never be moved.
        let own = TextOverlay(text: "Mine", start: 2, duration: VideoTemplate.closingSeconds)
        var project = sampleProject()
        project.overlays = [own]
        template.apply(to: &project)

        let styledTotal = project.layout.total
        XCTAssertGreaterThanOrEqual(styledTotal, VideoTemplate.shortVideoSeconds)
        let placed = try XCTUnwrap(closingWords(of: project))
        XCTAssertEqual(placed.start, styledTotal - VideoTemplate.closingSeconds, accuracy: 0.001)

        // Straight after a style there is nothing to move.
        var untouched = project
        VideoTemplate.retimeClosingWords(in: &untouched)
        XCTAssertEqual(untouched, project)

        // She shortens the first clip by two seconds.
        let everythingElse = project.overlays.filter { $0.id != placed.id }
        project.clips[0].trimEnd -= 2
        VideoTemplate.retimeClosingWords(in: &project)
        let shorter = project.layout.total
        XCTAssertEqual(shorter, styledTotal - 2, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(shorter, VideoTemplate.shortVideoSeconds)
        let afterShortening = try XCTUnwrap(project.overlays.first(where: { $0.id == placed.id }))
        XCTAssertEqual(afterShortening.start, shorter - VideoTemplate.closingSeconds, accuracy: 0.001)
        XCTAssertEqual(afterShortening.end(total: shorter), shorter, accuracy: 0.001)
        XCTAssertEqual(afterShortening.duration ?? -1, VideoTemplate.closingSeconds, accuracy: 0.0001)
        XCTAssertTrue(afterShortening.isVisible(at: shorter - 1, total: shorter))
        // The opening words, the stickers and her own text are where they were.
        XCTAssertEqual(project.overlays.filter { $0.id != placed.id }, everythingElse)
        // The same style once more finds everything in its place.
        var again = project
        template.apply(to: &again)
        XCTAssertEqual(again, project)

        // She adds two photos at the end.
        project.clips.append(photo("d.jpg"))
        project.clips.append(photo("e.jpg"))
        VideoTemplate.retimeClosingWords(in: &project)
        let longer = project.layout.total
        XCTAssertGreaterThan(longer, shorter + 4)
        let afterAdding = try XCTUnwrap(project.overlays.first(where: { $0.id == placed.id }))
        XCTAssertEqual(afterAdding.start, longer - VideoTemplate.closingSeconds, accuracy: 0.001)
        XCTAssertEqual(project.overlays.filter { $0.id != placed.id }, everythingElse)
    }

    func testClosingWordsWaitWhileTheVideoIsTooShort() throws {
        let template = try style("birthday")
        var project = sampleProject()
        template.apply(to: &project)
        let placed = try XCTUnwrap(closingWords(of: project))
        let opening = try XCTUnwrap(project.overlays.first(where: { $0.fromTemplate && $0.kind == OverlayKind.text
                                                                    && $0.start <= 0.01 }))

        // Only the short second clip is left: too short for closing words, as when a style is put on.
        let kept = project.clips[1]
        project.clips = [kept]
        VideoTemplate.retimeClosingWords(in: &project)
        let short = project.layout.total
        XCTAssertLessThan(short, VideoTemplate.shortVideoSeconds)
        let waiting = try XCTUnwrap(project.overlays.first(where: { $0.id == placed.id }))
        XCTAssertGreaterThanOrEqual(waiting.start, short, "Past the end, where nothing draws them")
        XCTAssertFalse(waiting.isVisible(at: 0, total: short))
        XCTAssertFalse(waiting.isVisible(at: short / 2, total: short))
        XCTAssertFalse(waiting.isVisible(at: short, total: short))
        XCTAssertEqual(project.overlays.first(where: { $0.id == opening.id }), opening)

        // The video grows again: the words are back on its last seconds.
        project.clips.append(video("f.mp4", seconds: 9))
        VideoTemplate.retimeClosingWords(in: &project)
        let grown = project.layout.total
        XCTAssertGreaterThanOrEqual(grown, VideoTemplate.shortVideoSeconds)
        let back = try XCTUnwrap(project.overlays.first(where: { $0.id == placed.id }))
        XCTAssertEqual(back.start, grown - VideoTemplate.closingSeconds, accuracy: 0.001)
        XCTAssertTrue(back.isVisible(at: grown - 1, total: grown))
    }

    func testClosingWordsSheRetimedHerselfAreLeftAlone() throws {
        let template = try style("birthday")
        var project = sampleProject()
        template.apply(to: &project)
        let placed = try XCTUnwrap(closingWords(of: project))
        let index = try XCTUnwrap(project.overlays.firstIndex(where: { $0.id == placed.id }))

        // "Whole video" in the Text panel: from the beginning, until the end.
        project.overlays[index].start = 0
        project.overlays[index].duration = nil
        let hers = project.overlays[index]
        project.clips[0].trimEnd -= 2
        VideoTemplate.retimeClosingWords(in: &project)
        XCTAssertEqual(project.overlays[index], hers)

        // A length of her own somewhere in the video.
        project.overlays[index].start = 1.5
        project.overlays[index].duration = 2
        let timed = project.overlays[index]
        project.clips.append(photo("d.jpg"))
        VideoTemplate.retimeClosingWords(in: &project)
        XCTAssertEqual(project.overlays[index], timed)
    }

    // MARK: - Taking a style off

    func testTakingAStyleOffLeavesNothingOfIt() {
        let before = sampleProject()
        for template in TemplateLibrary.all {
            var project = before
            template.apply(to: &project)
            XCTAssertEqual(project.templateID, template.id)

            VideoTemplate.removeTemplate(from: &project)
            XCTAssertNil(project.templateID, template.id)
            XCTAssertFalse(project.overlays.contains(where: { $0.fromTemplate }), template.id)
            XCTAssertFalse(project.soundEffects.contains(where: { $0.fromTemplate }), template.id)
            XCTAssertEqual(project, before, "\(template.id): taking the style off must give back the video as it was")
        }

        // Taking a style off a video that has none changes nothing.
        var untouched = before
        VideoTemplate.removeTemplate(from: &untouched)
        XCTAssertEqual(untouched, before)
    }

    // MARK: - The automatic edit

    func testMakeBeautifulWithoutAStyle() async {
        var start = sampleProject()
        // An upright video in between: 4 of 16 seconds, so most of the play time is lying.
        start.clips.insert(video("p.mov", seconds: 4, width: 1080, height: 1920), at: 1)
        let source = start
        let made = await AutoDirector.makeBeautiful(source, template: nil, mediaFolder: emptyFolder())

        XCTAssertTrue(made.startOfferDone)
        XCTAssertNil(made.templateID)
        XCTAssertTrue(made.clips.allSatisfy { $0.filter == FilterKind.vivid })
        // The plain nice look moves nothing: no effect on any clip.
        XCTAssertTrue(made.clips.allSatisfy { $0.effect == EffectKind.none })
        XCTAssertEqual(made.transition, TransitionStyle.dissolve)
        XCTAssertEqual(made.music?.builtInID, BuiltInMusic.all.first?.id)
        // The sample has videos with sound of their own, so the tune comes in quiet.
        XCTAssertEqual(made.music?.volume ?? -1, VideoTemplate.musicUnderVoices, accuracy: 0.0001)
        XCTAssertEqual(VideoTemplate.musicUnderVoices, 0.15, accuracy: 0.0001)
        XCTAssertTrue(made.overlays.isEmpty)
        XCTAssertTrue(made.soundEffects.isEmpty)
        XCTAssertEqual(made.canvas, CanvasFormat.wide)
        XCTAssertEqual(made.background, CanvasBackground.blur)
        // No still could be read: nothing was corrected.
        XCTAssertFalse(made.clips.contains(where: { $0.hasAdjustments }))
        assertSameClips(made, source, "automatic edit")
    }

    func testAStyleReplacesThePlainNiceLook() async throws {
        let template = try style("prayer")
        XCTAssertNotEqual(template.filter, VideoTemplate.plainLook, "This test needs a style with its own look")
        XCTAssertNotEqual(template.tuneID, VideoTemplate.plainTuneID, "This test needs a style with its own tune")

        // "Just make it nice" first, a style afterwards: the look and the tune she did not choose
        // herself make room for the ones of the style.
        let source = sampleProject()
        var project = await AutoDirector.makeBeautiful(source, template: nil, mediaFolder: emptyFolder())
        XCTAssertNil(project.templateID)
        XCTAssertTrue(project.clips.allSatisfy { $0.filter == VideoTemplate.plainLook })
        XCTAssertEqual(project.music?.builtInID, VideoTemplate.plainTuneID)

        template.apply(to: &project)
        XCTAssertEqual(project.templateID, template.id)
        XCTAssertTrue(project.clips.allSatisfy { $0.filter == template.filter })
        XCTAssertTrue(project.clips.allSatisfy { $0.effect == template.effect })
        XCTAssertEqual(project.music?.builtInID, template.tuneID)
        XCTAssertEqual(project.transition, template.transition)
        assertSameClips(project, source, "a style after the automatic edit")
    }

    func testMakeBeautifulKeepsWhatIsHers() async throws {
        let hers: EffectKind = try herOwnEffect()
        var start = sampleProject()
        start.clips[0].filter = .mono
        start.clips[0].brightness = 0.3
        start.clips[0].effect = hers
        start.transition = .slide
        start.canvas = .square
        start.background = .black
        let song = MusicTrack(fileName: "song.m4a", title: "Song", volume: 0.5)
        start.music = song
        let source = start
        let made = await AutoDirector.makeBeautiful(source, template: nil, mediaFolder: emptyFolder())

        XCTAssertTrue(made.startOfferDone)
        XCTAssertEqual(made.clips[0].filter, FilterKind.mono)
        XCTAssertEqual(made.clips[0].brightness, 0.3, accuracy: 0.0001)
        XCTAssertEqual(made.clips[0].effect, hers)
        XCTAssertEqual(made.clips[1].filter, FilterKind.vivid)
        XCTAssertEqual(made.clips[1].effect, EffectKind.none)
        XCTAssertEqual(made.transition, TransitionStyle.slide)
        XCTAssertEqual(made.canvas, CanvasFormat.square)
        XCTAssertEqual(made.background, CanvasBackground.black)
        XCTAssertEqual(made.music, song)
        assertSameClips(made, source, "automatic edit")

        // With a style her look and her effect stay as well; the free clips get the style's.
        let template = try style("birthday")
        let styled = await AutoDirector.makeBeautiful(source, template: template, mediaFolder: emptyFolder())
        XCTAssertEqual(styled.clips[0].filter, FilterKind.mono)
        XCTAssertEqual(styled.clips[0].effect, hers)
        XCTAssertEqual(styled.clips[1].filter, template.filter)
        XCTAssertEqual(styled.clips[1].effect, template.effect)
        XCTAssertEqual(styled.clips[2].effect, template.effect)
        XCTAssertEqual(styled.music, song)
        assertSameClips(styled, source, "automatic edit with a style")
    }

    func testMakeBeautifulChoosesTheShapeByPlayTime() async {
        let folder = emptyFolder()

        // Mostly upright: 8 seconds upright, 3 lying.
        var tall = Project(name: "Tall")
        tall.clips = [video("l.mp4", seconds: 3), video("p.mov", seconds: 8, width: 1080, height: 1920)]
        let tallSource = tall
        let tallMade = await AutoDirector.makeBeautiful(tallSource, template: nil, mediaFolder: folder)
        XCTAssertEqual(tallMade.canvas, CanvasFormat.vertical)
        XCTAssertEqual(tallMade.background, CanvasBackground.blur)

        // Her own quarter turn counts: both clips lie now, so they agree and the shape stays.
        var turned = tallSource
        turned.clips[1].rotation = 1
        let turnedSource = turned
        let turnedMade = await AutoDirector.makeBeautiful(turnedSource, template: nil, mediaFolder: folder)
        XCTAssertEqual(turnedMade.canvas, CanvasFormat.original)

        // All clips stand the same way: the shape stays as recorded.
        let sameSource = sampleProject()
        let sameMade = await AutoDirector.makeBeautiful(sameSource, template: nil, mediaFolder: folder)
        XCTAssertEqual(sameMade.canvas, CanvasFormat.original)
    }

    func testMakeBeautifulWithAStyle() async throws {
        let template = try style("birthday")
        XCTAssertEqual(template.stickers.count, 2, "This test needs a style with two stickers")

        // The first clip is upright, but most of the play time is lying: the video becomes wide.
        var start = sampleProject()
        start.clips.insert(video("p.mov", seconds: 3, width: 1080, height: 1920), at: 0)
        let source = start
        let made = await AutoDirector.makeBeautiful(source, template: template, mediaFolder: emptyFolder())

        XCTAssertTrue(made.startOfferDone)
        XCTAssertEqual(made.templateID, template.id)
        XCTAssertEqual(made.canvas, CanvasFormat.wide)
        XCTAssertEqual(made.background, CanvasBackground.blur)
        XCTAssertEqual(made.music?.builtInID, template.tuneID)
        XCTAssertEqual(made.transition, template.transition)
        XCTAssertTrue(made.clips.allSatisfy { $0.filter == template.filter })
        XCTAssertTrue(made.clips.allSatisfy { $0.effect == template.effect })
        assertSameClips(made, source, "automatic edit with a style")

        // The style sits on the finished shape exactly as if it had been put on a wide video.
        var direct = source
        direct.canvas = .wide
        template.apply(to: &direct)
        XCTAssertEqual(made.overlays.count, direct.overlays.count)
        XCTAssertEqual(made.overlays.map { $0.text }, direct.overlays.map { $0.text })
        XCTAssertEqual(made.overlays.map { $0.x }, direct.overlays.map { $0.x })
        XCTAssertEqual(made.overlays.map { $0.y }, direct.overlays.map { $0.y })
        XCTAssertEqual(made.overlays.map { $0.start }, direct.overlays.map { $0.start })
        XCTAssertEqual(made.overlays.map { $0.motion }, direct.overlays.map { $0.motion })
        XCTAssertEqual(made.soundEffects.map { $0.soundID }, direct.soundEffects.map { $0.soundID })
        XCTAssertEqual(made.overlays.filter { $0.fromTemplate }.count, made.overlays.count)

        // On a wide picture the corner stickers are as far from the top as from the side.
        let stickers = made.overlays.filter { $0.kind == OverlayKind.sticker }
        XCTAssertEqual(stickers.count, 2)
        if let left = stickers.first {
            let fromTheSide = left.x * 16.0 / 9.0
            XCTAssertEqual(fromTheSide, left.y, accuracy: 0.001)
        }
    }
}
