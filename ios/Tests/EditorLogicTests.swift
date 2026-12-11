import Foundation
import XCTest
@testable import Sajilo

/// The editing rules that need no player: "Remove everything before here" and "after here" (the Cut panel),
/// worked out on plain projects with `Project.removePart`, which is what the editor's view model calls.
final class EditorLogicTests: XCTestCase {

    // MARK: - Helpers

    private func video(_ file: String, seconds: Double) -> Clip {
        Clip(kind: .video, fileName: file, sourceDuration: seconds,
             displayWidth: 1920, displayHeight: 1080, hasAudio: true)
    }

    private func photo(_ file: String, seconds: Double = 4) -> Clip {
        var clip = Clip(kind: .photo, fileName: file, sourceDuration: 0,
                        displayWidth: 1200, displayHeight: 900, hasAudio: false)
        clip.photoDuration = seconds
        return clip
    }

    /// A video of 8 s, a video of 4 s and a photo of 4 s with straight changes:
    /// the clips begin at 0, 8 and 12 and the video is 16 s long.
    private func threeClips() -> Project {
        var result = Project(name: "Test")
        result.clips = [video("a.mp4", seconds: 8), video("b.mp4", seconds: 4), photo("c.jpg")]
        return result
    }

    // MARK: - Remove everything before here

    func testRemoveBeforeAlsoTakesTheEarlierClips() {
        var project = threeClips()
        let second = project.clips[1]
        let third = project.clips[2]
        XCTAssertEqual(project.layout.total, 16, accuracy: 0.0001)

        // 9.5 s is one and a half seconds into the second clip.
        XCTAssertTrue(project.removePart(beforePlayhead: true, clipID: second.id, time: 9.5))
        XCTAssertEqual(project.clips.map { $0.id }, [second.id, third.id])
        XCTAssertEqual(project.clips[0].trimStart, 1.5, accuracy: 0.0001)
        XCTAssertEqual(project.clips[0].trimEnd, 4, accuracy: 0.0001)
        XCTAssertEqual(project.clips[1], third)
        // What is left is exactly what came after 9.5 s.
        XCTAssertEqual(project.layout.total, 16 - 9.5, accuracy: 0.0001)
    }

    func testRemoveBeforeAtTheMeetingPointOfTwoClips() {
        // Tapping a card puts the playhead a hundredth of a second into that clip.
        var project = threeClips()
        let second = project.clips[1]
        let third = project.clips[2]
        XCTAssertTrue(project.removePart(beforePlayhead: true, clipID: second.id, time: 8.01))
        XCTAssertEqual(project.clips, [second, third], "The earlier clip goes, this one stays whole")

        // On the very first clip there is nothing before: nothing changes.
        var first = threeClips()
        let untouched = first
        XCTAssertFalse(first.removePart(beforePlayhead: true, clipID: first.clips[0].id, time: 0.1))
        XCTAssertEqual(first, untouched)
    }

    func testRemoveBeforeNeedsSomethingLeftOfTheClip() {
        // A tenth of a second before the end of the first clip: nothing of it would be left.
        var project = threeClips()
        let untouched = project
        XCTAssertFalse(project.removePart(beforePlayhead: true, clipID: project.clips[0].id, time: 7.9))
        XCTAssertFalse(project.removePart(beforePlayhead: true, clipID: project.clips[2].id, time: 15.9))
        XCTAssertEqual(project, untouched)
    }

    // MARK: - Remove everything after here

    func testRemoveAfterAlsoTakesTheLaterClips() {
        var project = threeClips()
        let first = project.clips[0]
        let second = project.clips[1]

        XCTAssertTrue(project.removePart(beforePlayhead: false, clipID: second.id, time: 9.5))
        XCTAssertEqual(project.clips.map { $0.id }, [first.id, second.id])
        XCTAssertEqual(project.clips[0], first)
        XCTAssertEqual(project.clips[1].trimStart, 0, accuracy: 0.0001)
        XCTAssertEqual(project.clips[1].trimEnd, 1.5, accuracy: 0.0001)
        // The video now ends where the slider was.
        XCTAssertEqual(project.layout.total, 9.5, accuracy: 0.0001)
    }

    func testRemoveAfterNearTheEndOfAClip() {
        // A tenth of a second before the end of the second clip: it stays whole, the photo after it goes.
        var project = threeClips()
        let first = project.clips[0]
        let second = project.clips[1]
        XCTAssertTrue(project.removePart(beforePlayhead: false, clipID: second.id, time: 11.9))
        XCTAssertEqual(project.clips, [first, second])

        // At the end of the last clip there is nothing after: nothing changes.
        var last = threeClips()
        let untouched = last
        XCTAssertFalse(last.removePart(beforePlayhead: false, clipID: last.clips[2].id, time: 15.9))
        // And right at the beginning of a clip nothing of it would be left.
        XCTAssertFalse(last.removePart(beforePlayhead: false, clipID: last.clips[1].id, time: 8.1))
        XCTAssertFalse(last.removePart(beforePlayhead: false, clipID: last.clips[0].id, time: 0.1))
        XCTAssertEqual(last, untouched)
    }

    // MARK: - Kinds of clips

    func testAFasterClipIsCutAtTheRightPlaceOfItsFile() {
        // The second clip at double speed plays 2 s: the clips begin at 0, 8 and 10.
        var project = threeClips()
        project.clips[1].speed = 2
        let second = project.clips[1]
        XCTAssertEqual(project.layout.total, 14, accuracy: 0.0001)

        // One second into it is two seconds into its file.
        XCTAssertTrue(project.removePart(beforePlayhead: true, clipID: second.id, time: 9))
        XCTAssertEqual(project.clips.count, 2)
        XCTAssertEqual(project.clips[0].trimStart, 2, accuracy: 0.0001)
        XCTAssertEqual(project.clips[0].playDuration, 1, accuracy: 0.0001)
        XCTAssertEqual(project.layout.total, 5, accuracy: 0.0001)
    }

    func testAPhotoKeepsTheSecondsOnTheRightSide() {
        // The photo begins at 12 s and stays 4 s. 13 s is one second into it.
        var before = threeClips()
        let photoID = before.clips[2].id
        XCTAssertTrue(before.removePart(beforePlayhead: true, clipID: photoID, time: 13))
        XCTAssertEqual(before.clips.map { $0.id }, [photoID])
        XCTAssertEqual(before.clips[0].photoDuration, 3, accuracy: 0.0001)

        var after = threeClips()
        let lastID = after.clips[2].id
        XCTAssertTrue(after.removePart(beforePlayhead: false, clipID: lastID, time: 13))
        XCTAssertEqual(after.clips.count, 3)
        XCTAssertEqual(after.clips[2].photoDuration, 1, accuracy: 0.0001)
        XCTAssertEqual(after.layout.total, 13, accuracy: 0.0001)
    }

    func testOneClipBehavesAsBefore() {
        var start = Project(name: "One")
        start.clips = [video("a.mp4", seconds: 8)]
        let clipID = start.clips[0].id

        var head = start
        XCTAssertTrue(head.removePart(beforePlayhead: true, clipID: clipID, time: 3))
        XCTAssertEqual(head.clips.count, 1)
        XCTAssertEqual(head.clips[0].trimStart, 3, accuracy: 0.0001)
        XCTAssertEqual(head.clips[0].trimEnd, 8, accuracy: 0.0001)

        var tail = start
        XCTAssertTrue(tail.removePart(beforePlayhead: false, clipID: clipID, time: 3))
        XCTAssertEqual(tail.clips.count, 1)
        XCTAssertEqual(tail.clips[0].trimStart, 0, accuracy: 0.0001)
        XCTAssertEqual(tail.clips[0].trimEnd, 3, accuracy: 0.0001)

        // Too close to either edge: refused, as it always was.
        var edge = start
        XCTAssertFalse(edge.removePart(beforePlayhead: true, clipID: clipID, time: 0.1))
        XCTAssertFalse(edge.removePart(beforePlayhead: false, clipID: clipID, time: 0.1))
        XCTAssertFalse(edge.removePart(beforePlayhead: true, clipID: clipID, time: 7.9))
        XCTAssertFalse(edge.removePart(beforePlayhead: false, clipID: clipID, time: 7.9))
        // A clip that is not in the video.
        XCTAssertFalse(edge.removePart(beforePlayhead: true, clipID: UUID(), time: 3))
        XCTAssertEqual(edge, start)
    }

    // MARK: - With soft changes between the clips

    func testWithBlendsTheRestOfTheClipIsWhatStays() throws {
        var project = threeClips()
        project.transition = .dissolve
        let second = project.clips[1]
        let segment = try XCTUnwrap(project.layout.segment(for: second.id))
        let time = segment.start + 1.5

        var head = project
        XCTAssertTrue(head.removePart(beforePlayhead: true, clipID: second.id, time: time))
        XCTAssertEqual(head.clips.count, 2)
        XCTAssertEqual(head.clips[0].id, second.id)
        XCTAssertEqual(head.clips[0].playDuration, segment.end - time, accuracy: 0.0001)

        var tail = project
        XCTAssertTrue(tail.removePart(beforePlayhead: false, clipID: second.id, time: time))
        XCTAssertEqual(tail.clips.count, 2)
        XCTAssertEqual(tail.clips[1].id, second.id)
        XCTAssertEqual(tail.clips[1].playDuration, 1.5, accuracy: 0.0001)
    }

    // MARK: - Together with a style

    func testClosingWordsOfAStyleEndUpOnTheNewEnd() throws {
        // What the editor does on such a change: the cut, then the closing words follow the new length.
        let template = try XCTUnwrap(TemplateLibrary.template(id: "birthday"))
        var project = Project(name: "Styled")
        project.clips = [video("a.mp4", seconds: 8), video("b.mp4", seconds: 9), video("c.mp4", seconds: 6)]
        template.apply(to: &project)
        let closing = try XCTUnwrap(project.overlays.first(where: {
            $0.fromTemplate && $0.kind == OverlayKind.text && $0.start > 0.01
        }))
        let second = project.clips[1]
        let segment = try XCTUnwrap(project.layout.segment(for: second.id))

        XCTAssertTrue(project.removePart(beforePlayhead: false, clipID: second.id, time: segment.start + 5))
        VideoTemplate.retimeClosingWords(in: &project)

        let total = project.layout.total
        XCTAssertGreaterThanOrEqual(total, VideoTemplate.shortVideoSeconds)
        let moved = try XCTUnwrap(project.overlays.first(where: { $0.id == closing.id }))
        XCTAssertEqual(moved.start, total - VideoTemplate.closingSeconds, accuracy: 0.001)
        XCTAssertTrue(moved.isVisible(at: total - 1, total: total))
    }
}
