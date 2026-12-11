import XCTest
@testable import Sajilo

/// The first, smallest check that the unit test target runs inside the app on the simulator.
final class ModelSanityTests: XCTestCase {
    private func video(_ name: String, seconds: Double) -> Clip {
        Clip(kind: .video, fileName: name, sourceDuration: seconds, displayWidth: 1920, displayHeight: 1080, hasAudio: true)
    }

    func testLayoutWithoutTransitions() {
        var p = Project(name: "t")
        p.clips = [video("a.mp4", seconds: 4), video("b.mp4", seconds: 6)]
        let layout = p.layout
        XCTAssertEqual(layout.total, 10, accuracy: 0.0001)
        XCTAssertEqual(layout.segments[1].start, 4, accuracy: 0.0001)
        XCTAssertEqual(layout.index(at: 3.9), 0)
        XCTAssertEqual(layout.index(at: 4.1), 1)
    }

    func testLayoutWithDissolveOverlaps() {
        var p = Project(name: "t")
        p.transition = .dissolve
        p.clips = [video("a.mp4", seconds: 4), video("b.mp4", seconds: 6)]
        let layout = p.layout
        XCTAssertEqual(layout.segments[0].transitionOut, 0.6, accuracy: 0.0001)
        XCTAssertEqual(layout.segments[1].start, 3.4, accuracy: 0.0001)
        XCTAssertEqual(layout.total, 9.4, accuracy: 0.0001)
    }

    func testSplitPiecesGetNoTransition() {
        var p = Project(name: "t")
        p.transition = .dissolve
        var a = video("a.mp4", seconds: 8)
        a.trimEnd = 3
        var b = video("a.mp4", seconds: 8)
        b.trimStart = 3
        p.clips = [a, b]
        XCTAssertEqual(p.layout.total, 8, accuracy: 0.0001)
    }

    func testProjectSurvivesJSONWithMissingKeys() throws {
        let json = #"{"name":"old","clips":[{"kind":"video","fileName":"a.mp4","sourceDuration":5}]}"#
        let p = try JSONDecoder().decode(Project.self, from: Data(json.utf8))
        XCTAssertEqual(p.clips.count, 1)
        XCTAssertEqual(p.clips[0].trimEnd, 5, accuracy: 0.0001)
        XCTAssertEqual(p.clips[0].speed, 1, accuracy: 0.0001)
        XCTAssertEqual(p.canvas, .original)
    }

    func testRenderSizeIsEven() {
        var p = Project(name: "t")
        p.clips = [video("a.mp4", seconds: 4)]
        p.canvas = .vertical
        XCTAssertEqual(p.renderSize(shortSide: 1080), CGSize(width: 1080, height: 1920))
        p.canvas = .portrait45
        XCTAssertEqual(p.renderSize(shortSide: 1080), CGSize(width: 1080, height: 1350))
    }
}
