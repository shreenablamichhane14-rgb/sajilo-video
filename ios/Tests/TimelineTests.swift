import CoreGraphics
import Foundation
import XCTest
@testable import Sajilo

/// The timeline maths of Models.swift. No media files are needed here.
final class TimelineTests: XCTestCase {

    private let tiny = 0.000001

    private func video(_ file: String, seconds: Double, width: Double = 640, height: Double = 360) -> Clip {
        Clip(kind: .video, fileName: file, sourceDuration: seconds,
             displayWidth: width, displayHeight: height, hasAudio: true)
    }

    private func photo(_ file: String, seconds: Double = 4) -> Clip {
        var clip = Clip(kind: .photo, fileName: file, sourceDuration: 0,
                        displayWidth: 1200, displayHeight: 900, hasAudio: false)
        clip.photoDuration = seconds
        return clip
    }

    private func project(_ clips: [Clip], transition: TransitionStyle = .none) -> Project {
        var result = Project(name: "Test")
        result.clips = clips
        result.transition = transition
        return result
    }

    // MARK: - Clip length

    func testPlayDuration() {
        var clip = video("a.mp4", seconds: 4)
        XCTAssertEqual(clip.playDuration, 4, accuracy: tiny)
        XCTAssertEqual(clip.trimEnd, 4, accuracy: tiny)

        clip.speed = 2
        XCTAssertEqual(clip.playDuration, 2, accuracy: tiny)
        clip.speed = 0.5
        XCTAssertEqual(clip.playDuration, 8, accuracy: tiny)

        clip.speed = 1
        clip.trimStart = 1
        clip.trimEnd = 3
        XCTAssertEqual(clip.playDuration, 2, accuracy: tiny)

        // Speeds outside the allowed range are clamped, never a division by zero.
        clip.speed = 0
        XCTAssertEqual(clip.playDuration, 20, accuracy: tiny)
        clip.speed = 100
        XCTAssertEqual(clip.playDuration, 0.25, accuracy: tiny)

        // A trim that is the wrong way round gives an empty clip, not a negative one.
        clip.speed = 1
        clip.trimStart = 3
        clip.trimEnd = 1
        XCTAssertEqual(clip.playDuration, 0, accuracy: tiny)

        XCTAssertEqual(photo("p.jpg", seconds: 4).playDuration, 4, accuracy: tiny)
        XCTAssertEqual(photo("p.jpg", seconds: 0.01).playDuration, Clip.minPlayDuration, accuracy: tiny)
        XCTAssertEqual(photo("p.jpg", seconds: 500).playDuration, Clip.maxPhotoDuration, accuracy: tiny)
    }

    func testRotatedSize() {
        var clip = video("a.mp4", seconds: 4, width: 360, height: 640)
        XCTAssertEqual(clip.rotatedSize, CGSize(width: 360, height: 640))
        clip.rotation = 1
        XCTAssertEqual(clip.rotatedSize, CGSize(width: 640, height: 360))
        clip.rotation = 2
        XCTAssertEqual(clip.rotatedSize, CGSize(width: 360, height: 640))
        clip.rotation = 3
        XCTAssertEqual(clip.rotatedSize, CGSize(width: 640, height: 360))
        clip.rotation = -1
        XCTAssertEqual(clip.rotatedSize, CGSize(width: 640, height: 360))
    }

    // MARK: - Starts and overlaps

    func testStartsWithoutTransition() {
        let layout = project([video("a.mp4", seconds: 4), video("b.mp4", seconds: 3), photo("c.jpg", seconds: 4)]).layout
        XCTAssertEqual(layout.segments.count, 3)
        XCTAssertEqual(layout.segments[0].start, 0, accuracy: tiny)
        XCTAssertEqual(layout.segments[1].start, 4, accuracy: tiny)
        XCTAssertEqual(layout.segments[2].start, 7, accuracy: tiny)
        XCTAssertEqual(layout.total, 11, accuracy: tiny)
        for segment in layout.segments {
            XCTAssertEqual(segment.transitionIn, 0, accuracy: tiny)
            XCTAssertEqual(segment.transitionOut, 0, accuracy: tiny)
        }
        XCTAssertEqual(layout.segments.map { $0.index }, [0, 1, 2])
    }

    func testTransitionsOverlapNeighbours() {
        let layout = project([video("a.mp4", seconds: 4), video("b.mp4", seconds: 3), photo("c.jpg", seconds: 4)],
                             transition: .dissolve).layout
        let length = TimelineLayout.transitionLength
        XCTAssertEqual(length, 0.6, accuracy: tiny)

        XCTAssertEqual(layout.segments[0].start, 0, accuracy: tiny)
        XCTAssertEqual(layout.segments[0].transitionIn, 0, accuracy: tiny)
        XCTAssertEqual(layout.segments[0].transitionOut, 0.6, accuracy: tiny)

        XCTAssertEqual(layout.segments[1].start, 3.4, accuracy: tiny)
        XCTAssertEqual(layout.segments[1].transitionIn, 0.6, accuracy: tiny)
        XCTAssertEqual(layout.segments[1].transitionOut, 0.6, accuracy: tiny)

        XCTAssertEqual(layout.segments[2].start, 5.8, accuracy: tiny)
        XCTAssertEqual(layout.segments[2].transitionIn, 0.6, accuracy: tiny)
        XCTAssertEqual(layout.segments[2].transitionOut, 0, accuracy: tiny)

        XCTAssertEqual(layout.total, 9.8, accuracy: tiny)

        // Every clip starts exactly `transitionOut` seconds before the clip in front of it ends.
        for index in 0..<(layout.segments.count - 1) {
            let current = layout.segments[index]
            let next = layout.segments[index + 1]
            XCTAssertEqual(next.start, current.end - current.transitionOut, accuracy: tiny)
            XCTAssertEqual(next.transitionIn, current.transitionOut, accuracy: tiny)
        }
        XCTAssertEqual(layout.total, layout.segments[2].end, accuracy: tiny)
    }

    func testShortClipsShortenOrDropTheTransition() {
        var short = video("b.mp4", seconds: 0.9)
        var layout = project([video("a.mp4", seconds: 4), short], transition: .slide).layout
        // A transition never takes more than a third of either clip.
        XCTAssertEqual(layout.segments[0].transitionOut, 0.3, accuracy: tiny)
        XCTAssertEqual(layout.segments[1].start, 3.7, accuracy: tiny)
        XCTAssertEqual(layout.total, 4.6, accuracy: tiny)

        // Below a tenth of a second there is no transition at all.
        short.trimEnd = 0.24
        layout = project([video("a.mp4", seconds: 4), short], transition: .slide).layout
        XCTAssertEqual(layout.segments[0].transitionOut, 0, accuracy: tiny)
        XCTAssertEqual(layout.segments[1].start, 4, accuracy: tiny)
        XCTAssertEqual(layout.total, 4.24, accuracy: tiny)
    }

    func testSplitPiecesContinueWithoutTransition() {
        var first = video("x.mp4", seconds: 4)
        first.trimEnd = 2
        var second = video("x.mp4", seconds: 4)
        second.trimStart = 2
        second.trimEnd = 4
        let other = video("y.mp4", seconds: 3)

        XCTAssertTrue(TimelineLayout.isContinuous(first, second))
        XCTAssertFalse(TimelineLayout.isContinuous(second, first))
        XCTAssertFalse(TimelineLayout.isContinuous(first, other))
        XCTAssertEqual(TimelineLayout.transitionSeconds(.dissolve, from: first, to: second), 0, accuracy: tiny)

        let layout = project([first, second, other], transition: .fadeBlack).layout
        XCTAssertEqual(layout.segments[0].transitionOut, 0, accuracy: tiny)
        XCTAssertEqual(layout.segments[1].start, 2, accuracy: tiny)
        XCTAssertEqual(layout.segments[1].transitionIn, 0, accuracy: tiny)
        XCTAssertEqual(layout.segments[1].transitionOut, 0.6, accuracy: tiny)
        XCTAssertEqual(layout.segments[2].start, 3.4, accuracy: tiny)
        XCTAssertEqual(layout.total, 6.4, accuracy: tiny)

        // The two pieces together are exactly as long as the clip was before the split.
        let whole = project([video("x.mp4", seconds: 4)], transition: .fadeBlack).layout.total
        let pieces = project([first, second], transition: .fadeBlack).layout.total
        XCTAssertEqual(whole, pieces, accuracy: tiny)

        // A different speed on one piece makes it a new scene: the transition comes back.
        var faster = second
        faster.speed = 2
        XCTAssertFalse(TimelineLayout.isContinuous(first, faster))
        XCTAssertGreaterThan(TimelineLayout.transitionSeconds(.dissolve, from: first, to: faster), 0.1)

        // Two photos never count as one continuing clip.
        XCTAssertFalse(TimelineLayout.isContinuous(photo("p.jpg"), photo("p.jpg")))
    }

    // MARK: - Looking things up

    func testIndexAtTime() {
        let layout = project([video("a.mp4", seconds: 4), video("b.mp4", seconds: 3), photo("c.jpg", seconds: 4)],
                             transition: .dissolve).layout
        // Starts are 0, 3.4 and 5.8. The incoming clip counts from the middle of its transition: 3.7 and 6.1.
        XCTAssertEqual(layout.index(at: 0), 0)
        XCTAssertEqual(layout.index(at: 3.45), 0)
        XCTAssertEqual(layout.index(at: 3.69), 0)
        XCTAssertEqual(layout.index(at: 3.71), 1)
        XCTAssertEqual(layout.index(at: 6.09), 1)
        XCTAssertEqual(layout.index(at: 6.11), 2)
        XCTAssertEqual(layout.index(at: 9.8), 2)
        XCTAssertEqual(layout.index(at: -5), 0)
        XCTAssertEqual(layout.index(at: 1000), 2)

        let plain = project([video("a.mp4", seconds: 4), video("b.mp4", seconds: 3)]).layout
        XCTAssertEqual(plain.index(at: 3.99), 0)
        XCTAssertEqual(plain.index(at: 4.01), 1)

        let empty = project([]).layout
        XCTAssertNil(empty.index(at: 0))
        XCTAssertEqual(empty.total, 0, accuracy: tiny)
        XCTAssertTrue(empty.segments.isEmpty)
    }

    func testSegmentLookupAndSourceTime() {
        let first = video("a.mp4", seconds: 4)
        var second = video("b.mp4", seconds: 4)
        second.trimStart = 1
        second.trimEnd = 3
        second.speed = 2
        let still = photo("c.jpg", seconds: 3)
        let layout = project([first, second, still]).layout

        let segment = layout.segment(for: second.id)
        XCTAssertNotNil(segment)
        XCTAssertEqual(segment?.index, 1)
        XCTAssertEqual(segment?.start ?? -1, 4, accuracy: tiny)
        XCTAssertEqual(segment?.duration ?? -1, 1, accuracy: tiny)
        XCTAssertNil(layout.segment(for: UUID()))

        // Double speed: a quarter second of the result is half a second of the file.
        XCTAssertEqual(layout.sourceTime(at: 4.25, clip: second) ?? -1, 1.5, accuracy: tiny)
        XCTAssertEqual(layout.sourceTime(at: 0, clip: second) ?? -1, 1, accuracy: tiny)
        XCTAssertEqual(layout.sourceTime(at: 99, clip: second) ?? -1, 3, accuracy: tiny)
        // A photo: seconds since it appeared.
        XCTAssertEqual(layout.sourceTime(at: 6, clip: still) ?? -1, 1, accuracy: tiny)
        XCTAssertNil(layout.sourceTime(at: 1, clip: video("z.mp4", seconds: 1)))
    }

    // MARK: - Canvas

    func testRenderSizes() {
        var item = project([video("a.mp4", seconds: 4, width: 360, height: 640)])

        item.canvas = .vertical
        XCTAssertEqual(item.renderSize(shortSide: 1080), CGSize(width: 1080, height: 1920))
        XCTAssertEqual(item.renderSize(shortSide: 720), CGSize(width: 720, height: 1280))
        item.canvas = .wide
        XCTAssertEqual(item.renderSize(shortSide: 1080), CGSize(width: 1920, height: 1080))
        XCTAssertEqual(item.renderSize(shortSide: 720), CGSize(width: 1280, height: 720))
        item.canvas = .square
        XCTAssertEqual(item.renderSize(shortSide: 1080), CGSize(width: 1080, height: 1080))
        item.canvas = .portrait45
        XCTAssertEqual(item.renderSize(shortSide: 1080), CGSize(width: 1080, height: 1350))

        // "original" follows the first clip, including the user's own rotation.
        item.canvas = .original
        XCTAssertEqual(item.renderSize(shortSide: 1080), CGSize(width: 1080, height: 1920))
        item.clips[0].rotation = 1
        XCTAssertEqual(item.renderSize(shortSide: 1080), CGSize(width: 1920, height: 1080))

        // Both numbers are always even, whatever the shape.
        var odd = project([video("o.mp4", seconds: 1, width: 853, height: 481)])
        odd.canvas = .original
        for side in [359.0, 540.0, 721.0, 1080.0] {
            let size = odd.renderSize(shortSide: CGFloat(side))
            XCTAssertEqual(Int(size.width) % 2, 0)
            XCTAssertEqual(Int(size.height) % 2, 0)
            XCTAssertGreaterThanOrEqual(size.width, 2)
            XCTAssertGreaterThanOrEqual(size.height, 2)
        }

        // No clips: a sensible upright default.
        let empty = project([])
        XCTAssertEqual(empty.canvasAspect, 9.0 / 16.0, accuracy: 0.0001)
    }

    // MARK: - Overlays

    func testOverlayVisibility() {
        let timed = TextOverlay(text: "Hello", start: 1, duration: 2)
        XCTAssertFalse(timed.isVisible(at: 0.5, total: 10))
        XCTAssertTrue(timed.isVisible(at: 1, total: 10))
        XCTAssertTrue(timed.isVisible(at: 2.5, total: 10))
        XCTAssertFalse(timed.isVisible(at: 3.5, total: 10))
        XCTAssertEqual(timed.end(total: 10), 3, accuracy: tiny)
        XCTAssertEqual(timed.end(total: 2.5), 2.5, accuracy: tiny)

        let open = TextOverlay(text: "Always", start: 2, duration: nil)
        XCTAssertFalse(open.isVisible(at: 1, total: 10))
        XCTAssertTrue(open.isVisible(at: 2, total: 10))
        XCTAssertTrue(open.isVisible(at: 9.99, total: 10))
        XCTAssertEqual(open.end(total: 10), 10, accuracy: tiny)
    }

    // MARK: - Saving

    func testOldOrBrokenFilesStillOpen() throws {
        let nothing = try JSONDecoder().decode(Project.self, from: Data("{}".utf8))
        XCTAssertTrue(nothing.clips.isEmpty)
        XCTAssertEqual(nothing.canvas, .original)
        XCTAssertEqual(nothing.background, .blur)
        XCTAssertEqual(nothing.transition, TransitionStyle.none)
        XCTAssertNil(nothing.music)

        let text = "{\"kind\":\"photo\",\"fileName\":\"p.jpg\",\"filter\":\"not-a-filter\",\"speed\":\"fast\"}"
        let clip = try JSONDecoder().decode(Clip.self, from: Data(text.utf8))
        XCTAssertEqual(clip.kind, .photo)
        XCTAssertEqual(clip.fileName, "p.jpg")
        XCTAssertEqual(clip.filter, FilterKind.none)
        XCTAssertEqual(clip.speed, 1, accuracy: tiny)
        XCTAssertEqual(clip.photoDuration, 4, accuracy: tiny)
        XCTAssertEqual(clip.volume, 1, accuracy: tiny)
    }

    func testProjectSurvivesSavingAndOpening() throws {
        var first = video("a.mp4", seconds: 4)
        first.trimStart = 0.5
        first.speed = 2
        first.filter = .vintage
        first.brightness = 0.25
        first.rotation = 3
        first.mirrored = true
        first.fill = true
        var item = project([first, photo("c.jpg", seconds: 2.5)], transition: .slide)
        item.createdAt = Date(timeIntervalSinceReferenceDate: 800_000_000)
        item.modifiedAt = Date(timeIntervalSinceReferenceDate: 800_000_600)
        item.canvas = .portrait45
        item.background = .white
        item.overlays = [
            TextOverlay(text: "Hello", style: .banner, size: 0.08, x: 0.5, y: 0.25, start: 1, duration: 2),
            TextOverlay(kind: .sticker, text: "*", size: 0.2, x: 0.75, y: 0.5)
        ]
        item.music = MusicTrack(fileName: "song.m4a", title: "Song", volume: 0.5, startOffset: 1.5, loops: false)
        item.voiceOvers = [VoiceOver(fileName: "voice.m4a", start: 0.5, duration: 1.25, volume: 0.75)]

        let data = try JSONEncoder().encode(item)
        let opened = try JSONDecoder().decode(Project.self, from: data)
        XCTAssertEqual(opened, item)
        XCTAssertEqual(opened.layout, item.layout)
    }
}
