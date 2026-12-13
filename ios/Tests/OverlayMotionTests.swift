import CoreGraphics
import CoreImage
import UIKit
import XCTest
@testable import Sajilo

// Moving texts and stickers (since 1.6). `RenderOverlay.placed(at:)` scales, turns or lifts the block that
// was drawn once, about the middle of its own rectangle, from the time alone: pop, rise and drop come in once
// from the overlay's start; float, pulse and swing move for as long as it shows; a text that stays still is
// the drawn picture itself. The checks read the extent of what comes back, which is where the compositor
// draws it. No test here needs the network or depends on timing.
// With SHOTS_DIR set, every move is written there as a strip of moments of a real drawn text and sticker.

final class OverlayMotionTests: XCTestCase {

    /// The drawn block at its place on a 360 x 640 canvas (Core Image counts y from the bottom).
    private let blockRect = CGRect(x: 80, y: 400, width: 200, height: 80)

    // MARK: - Helpers

    /// A plain yellow block standing for a drawn text: its extent is exactly `blockRect`.
    private func drawnBlock() -> CIImage {
        return CIImage(color: CIColor(red: 1, green: 0.86, blue: 0.1)).cropped(to: blockRect)
    }

    private func overlay(_ motion: OverlayMotion, start: Double, end: Double = 30) -> RenderOverlay {
        return RenderOverlay(image: drawnBlock(), start: start, end: end, fadesIn: start > 0.05,
                             fadesOut: true, dims: false, motion: motion)
    }

    /// Where the block stands at `time`.
    private func extent(of item: RenderOverlay, at time: Double) -> CGRect {
        return item.placed(at: time).extent
    }

    /// How far the middle of `rect` stands above the middle of the block's own place, in points.
    private func lift(_ rect: CGRect) -> CGFloat {
        return rect.midY - blockRect.midY
    }

    private func isFiniteRect(_ rect: CGRect) -> Bool {
        return rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.size.width.isFinite && rect.size.height.isFinite
    }

    // MARK: - Stays still

    /// A text that stays still is the drawn picture itself at every moment, also at a moment that is not a
    /// number; and the initialiser used before 1.6 (without `motion`) still makes one that stays still.
    func testAStillTextIsTheDrawnPictureItselfAtEveryMoment() {
        let still: RenderOverlay = overlay(OverlayMotion.none, start: 2, end: 8)
        let times: [Double] = [-3, 0, 1.99, 2, 2.05, 2.3, 4, 7.99, 8, 12, 1e9,
                               Double.nan, Double.infinity, -Double.infinity]
        for time in times {
            let made: CIImage = still.placed(at: time)
            XCTAssertTrue(made === still.image, "Stays still: not the drawn picture itself at \(time) s")
            XCTAssertEqual(made.extent, blockRect, "Stays still: moved at \(time) s")
        }

        let before16 = RenderOverlay(image: drawnBlock(), start: 0, end: 4, fadesIn: false, fadesOut: true,
                                     dims: false)
        XCTAssertEqual(before16.motion, OverlayMotion.none, "Without a motion an overlay stays still")
        XCTAssertTrue(before16.placed(at: 0) === before16.image, "Without a motion: the drawn picture at 0 s")
        XCTAssertTrue(before16.placed(at: 1.5) === before16.image, "Without a motion: the drawn picture at 1.5 s")
    }

    // MARK: - Moves that come in once

    /// Pop: from about 0.3 of its size, a little past it (about 1.12, near 70 percent of the way) and back,
    /// in 0.45 s from the overlay's start, also when that start is the very beginning of the video; always
    /// about its own middle.
    func testPopGrowsInPastItsSizeAndSettles() {
        let width: CGFloat = blockRect.width
        let starts: [Double] = [0, 2]
        for start in starts {
            let pop: RenderOverlay = overlay(OverlayMotion.pop, start: start)
            let name: String = "Pop from \(start) s"

            let first: CGRect = extent(of: pop, at: start)
            XCTAssertEqual(first.width / width, 0.3, accuracy: 0.03, "\(name): about 0.3 of its size at its start")
            XCTAssertEqual(first.midX, blockRect.midX, accuracy: 0.5, "\(name): grows about its middle")
            XCTAssertEqual(first.midY, blockRect.midY, accuracy: 0.5, "\(name): grows about its middle")

            let justAfter: CGRect = extent(of: pop, at: start + 0.05)
            let aSecondLater: CGRect = extent(of: pop, at: start + 1)
            XCTAssertLessThan(justAfter.width, aSecondLater.width, "\(name): smaller just after its start")
            XCTAssertLessThan(justAfter.height, aSecondLater.height, "\(name): smaller just after its start")
            XCTAssertEqual(aSecondLater, blockRect, "\(name): at its own place and size a second later")
            XCTAssertTrue(pop.placed(at: start + 1) === pop.image, "\(name): the drawn picture itself a second later")

            // Core Image keeps outlines on whole pixels, so the top is flat for a few steps (0.25 to 0.33 s
            // for this block): the middle of that flat top is the peak.
            var largest: CGFloat = 0
            var firstAt: Double = 0
            var lastAt: Double = 0
            for step in 0..<45 {
                let time: Double = start + Double(step) * 0.01
                let ratio: CGFloat = extent(of: pop, at: time).width / width
                if ratio > largest + 0.0001 {
                    largest = ratio
                    firstAt = time - start
                    lastAt = firstAt
                } else if abs(ratio - largest) <= 0.0001 {
                    lastAt = time - start
                }
            }
            let largestAt: Double = (firstAt + lastAt) / 2
            XCTAssertEqual(largest, 1.12, accuracy: 0.03, "\(name): a little past its own size")
            XCTAssertEqual(largestAt, 0.7 * 0.45, accuracy: 0.05, "\(name): largest near 70 percent of the way")
            XCTAssertEqual(extent(of: pop, at: start + 0.45), blockRect, "\(name): settled after 0.45 s")
        }
    }

    /// Rise comes up from about its own height below its place, quickly first and gently at the end, and is
    /// on its place after 0.5 s. Drop comes down from about its own height above, lands, bounces once a
    /// little, and is on its place after 0.6 s. Neither changes its size or moves sideways.
    func testRiseAndDropComeFromBelowAndAboveAndLandOnTheirPlace() {
        let height: CGFloat = blockRect.height
        let starts: [Double] = [0, 2]
        for start in starts {
            let rise: RenderOverlay = overlay(OverlayMotion.rise, start: start)
            let riseName: String = "Rise from \(start) s"
            let below: CGRect = extent(of: rise, at: start)
            XCTAssertEqual(lift(below), -height, accuracy: 0.15 * height, "\(riseName): starts its own height below")
            XCTAssertEqual(below.midX, blockRect.midX, accuracy: 0.5, "\(riseName): straight up")
            XCTAssertEqual(below.width, blockRect.width, accuracy: 2.5, "\(riseName): keeps its size")
            XCTAssertEqual(below.height, blockRect.height, accuracy: 2.5, "\(riseName): keeps its size")
            let quarter: CGFloat = lift(extent(of: rise, at: start + 0.25))
            XCTAssertGreaterThan(quarter - lift(below), 0 - quarter, "\(riseName): quickly first, gently at the end")
            XCTAssertLessThan(lift(extent(of: rise, at: start + 0.1)), quarter, "\(riseName): comes up")
            for step in 0..<50 {
                let time: Double = start + Double(step) * 0.01
                XCTAssertLessThanOrEqual(lift(extent(of: rise, at: time)), 0.5, "\(riseName): above its place at \(time) s")
            }
            XCTAssertEqual(extent(of: rise, at: start + 0.5), blockRect, "\(riseName): on its place after 0.5 s")
            XCTAssertEqual(extent(of: rise, at: start + 1), blockRect, "\(riseName): on its place a second later")

            let drop: RenderOverlay = overlay(OverlayMotion.drop, start: start)
            let dropName: String = "Drop from \(start) s"
            let above: CGRect = extent(of: drop, at: start)
            XCTAssertEqual(lift(above), height, accuracy: 0.15 * height, "\(dropName): starts its own height above")
            XCTAssertEqual(above.midX, blockRect.midX, accuracy: 0.5, "\(dropName): straight down")
            XCTAssertEqual(above.width, blockRect.width, accuracy: 2.5, "\(dropName): keeps its size")
            XCTAssertEqual(above.height, blockRect.height, accuracy: 2.5, "\(dropName): keeps its size")
            XCTAssertGreaterThan(lift(extent(of: drop, at: start + 0.1)), lift(extent(of: drop, at: start + 0.3)),
                                 "\(dropName): comes down")
            var bounce: CGFloat = 0
            for step in 40..<60 {
                bounce = max(bounce, lift(extent(of: drop, at: start + Double(step) * 0.01)))
            }
            XCTAssertGreaterThan(bounce, 0.03 * height, "\(dropName): bounces once after it lands")
            XCTAssertLessThan(bounce, 0.25 * height, "\(dropName): a small bounce")
            XCTAssertEqual(extent(of: drop, at: start + 0.6), blockRect, "\(dropName): on its place after 0.6 s")
            XCTAssertEqual(extent(of: drop, at: start + 1), blockRect, "\(dropName): on its place a second later")
        }
    }

    /// The moves that come in once are over after 0.45, 0.5 and 0.6 s, and then the overlay is the drawn
    /// picture itself; the other moves never "arrive".
    func testTheEntrancesTakeTheirTimeAndThenStandStill() {
        XCTAssertEqual(OverlayRenderer.entranceSeconds(for: OverlayMotion.pop), 0.45, accuracy: 0.0001)
        XCTAssertEqual(OverlayRenderer.entranceSeconds(for: OverlayMotion.rise), 0.5, accuracy: 0.0001)
        XCTAssertEqual(OverlayRenderer.entranceSeconds(for: OverlayMotion.drop), 0.6, accuracy: 0.0001)
        let going: [OverlayMotion] = [OverlayMotion.none, OverlayMotion.float, OverlayMotion.pulse, OverlayMotion.swing]
        for motion in going {
            XCTAssertEqual(OverlayRenderer.entranceSeconds(for: motion), 0, accuracy: 0.0001, motion.rawValue)
        }
        let coming: [OverlayMotion] = [OverlayMotion.pop, OverlayMotion.rise, OverlayMotion.drop]
        for motion in coming {
            let seconds: Double = OverlayRenderer.entranceSeconds(for: motion)
            let item: RenderOverlay = overlay(motion, start: 2)
            XCTAssertNotEqual(extent(of: item, at: 2), blockRect, "\(motion.rawValue): moves at its start")
            XCTAssertNotEqual(extent(of: item, at: 2 + seconds * 0.5), blockRect, "\(motion.rawValue): on its way")
            XCTAssertTrue(item.placed(at: 2 + seconds) === item.image, "\(motion.rawValue): arrived")
            XCTAssertTrue(item.placed(at: 2 + seconds + 5) === item.image, "\(motion.rawValue): stays arrived")
        }
    }

    // MARK: - Moves that go on

    /// Float bobs about 6 percent of its height up and down, a round about every 2.6 s, and turns very
    /// little; it begins at its place.
    func testFloatBobsGentlyNearItsPlace() {
        let height: CGFloat = blockRect.height
        let floating: RenderOverlay = overlay(OverlayMotion.float, start: 2)
        var highest: CGFloat = -CGFloat.greatestFiniteMagnitude
        var lowest: CGFloat = CGFloat.greatestFiniteMagnitude
        var widest: CGFloat = 0
        for step in 0..<105 {
            let time: Double = 2 + Double(step) * 0.05
            let made: CGRect = extent(of: floating, at: time)
            highest = max(highest, lift(made))
            lowest = min(lowest, lift(made))
            widest = max(widest, made.width)
            XCTAssertEqual(made.midX, blockRect.midX, accuracy: 0.5, "Float moves sideways at \(time) s")
        }
        XCTAssertEqual(highest, 0.06 * height, accuracy: 0.02 * height, "Float bobs up about 6 percent")
        XCTAssertEqual(lowest, -0.06 * height, accuracy: 0.02 * height, "Float bobs down about 6 percent")
        XCTAssertGreaterThan(widest, blockRect.width + 0.5, "Float turns a little")
        XCTAssertLessThan(widest, blockRect.width + 0.1 * height + 3, "Float turns very little")
        // Up a quarter of the way through a round, down at three quarters, up again a round later.
        XCTAssertGreaterThan(lift(extent(of: floating, at: 2.65)), 0.03 * height, "Float: up after 0.65 s")
        XCTAssertLessThan(lift(extent(of: floating, at: 3.95)), -0.03 * height, "Float: down after 1.95 s")
        XCTAssertGreaterThan(lift(extent(of: floating, at: 5.25)), 0.03 * height, "Float: up again after 3.25 s")
        XCTAssertTrue(floating.placed(at: 2) === floating.image, "Float begins at its place")
    }

    /// Pulse beats like a heart about once a second: from its own size to about 1.08 and back, about its
    /// middle; between the beats it rests and is the drawn picture itself.
    func testPulseBeatsAboutOnceASecond() {
        let width: CGFloat = blockRect.width
        let pulse: RenderOverlay = overlay(OverlayMotion.pulse, start: 2)
        var largest: CGFloat = 0
        var smallest: CGFloat = CGFloat.greatestFiniteMagnitude
        for step in 0..<200 {
            let time: Double = 2 + Double(step) * 0.01
            let made: CGRect = extent(of: pulse, at: time)
            largest = max(largest, made.width / width)
            smallest = min(smallest, made.width / width)
            XCTAssertEqual(made.midX, blockRect.midX, accuracy: 0.5, "Pulse moves at \(time) s")
            XCTAssertEqual(made.midY, blockRect.midY, accuracy: 0.5, "Pulse moves at \(time) s")
        }
        XCTAssertEqual(largest, 1.08, accuracy: 0.015, "Pulse swells to about 1.08")
        XCTAssertEqual(smallest, 1, accuracy: 0.0001, "Pulse never shrinks below its own size")
        let beat: CGFloat = extent(of: pulse, at: 2.13).width
        let nextBeat: CGFloat = extent(of: pulse, at: 3.13).width
        XCTAssertGreaterThan(beat, width * 1.04, "Pulse: a beat 0.13 s after its start")
        XCTAssertEqual(nextBeat, beat, accuracy: 0.5, "Pulse: the same beat a second later")
        XCTAssertTrue(pulse.placed(at: 2.7) === pulse.image, "Pulse rests between the beats")
    }

    /// Swing turns about 7 degrees to each side, a round about every 1.8 s, about its middle.
    func testSwingTurnsFromSideToSide() {
        let width: CGFloat = blockRect.width
        let height: CGFloat = blockRect.height
        let swing: RenderOverlay = overlay(OverlayMotion.swing, start: 2)
        var widest: CGFloat = 0
        for step in 0..<72 {
            let time: Double = 2 + Double(step) * 0.05
            let made: CGRect = extent(of: swing, at: time)
            widest = max(widest, made.width)
            XCTAssertEqual(made.midX, blockRect.midX, accuracy: 0.5, "Swing moves at \(time) s")
            XCTAssertEqual(made.midY, blockRect.midY, accuracy: 0.5, "Swing moves at \(time) s")
        }
        // A block turned by an angle a fills a box w cos a + h sin a wide.
        let seven: Double = 7 * Double.pi / 180
        let turned: CGFloat = width * CGFloat(cos(seven)) + height * CGFloat(sin(seven))
        XCTAssertEqual(widest, turned, accuracy: 2.5, "Swing turns about 7 degrees")
        // As far as it goes a quarter and three quarters of the way through a round (one way, then the
        // other), and straight half way.
        XCTAssertEqual(extent(of: swing, at: 2.45).width, turned, accuracy: 2.5, "Swing: turned after 0.45 s")
        XCTAssertEqual(extent(of: swing, at: 3.35).width, turned, accuracy: 2.5, "Swing: turned after 1.35 s")
        XCTAssertEqual(extent(of: swing, at: 2.9).width, width, accuracy: 2.5, "Swing: straight after 0.9 s")
        XCTAssertTrue(swing.placed(at: 2) === swing.image, "Swing begins straight")
    }

    // MARK: - Odd moments

    /// Every move at moments before its start, at it, in the middle, after the end, far away and not a
    /// number: always a finite rectangle near its place, never a crash; a moment that is not a number gives
    /// the drawn picture itself. A picture without a real rectangle (empty, or without end) is given back.
    func testEveryMoveAtAnyMomentStaysFiniteAndNearItsPlace() {
        let offsets: [Double] = [-1e9, -5, -0.0001, 0, 0.0001, 0.2, 0.45, 0.5, 0.6, 1, 2.6, 7.99, 8, 8.5,
                                 1e6, 1e12, Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude,
                                 Double.nan, Double.infinity, -Double.infinity]
        let starts: [Double] = [0, 2]
        for motion in OverlayMotion.allCases {
            for start in starts {
                let item: RenderOverlay = overlay(motion, start: start, end: start + 8)
                for offset in offsets {
                    let time: Double = start + offset
                    let name: String = "\(motion.rawValue) from \(start) s at \(time) s"
                    let made: CIImage = item.placed(at: time)
                    let rect: CGRect = made.extent
                    XCTAssertFalse(rect.isNull, "\(name): no rectangle")
                    XCTAssertFalse(rect.isInfinite, "\(name): a rectangle without end")
                    XCTAssertTrue(isFiniteRect(rect), "\(name): not a finite rectangle: \(rect)")
                    XCTAssertGreaterThan(rect.width, 1, "\(name): no width")
                    XCTAssertGreaterThan(rect.height, 1, "\(name): no height")
                    XCTAssertLessThan(rect.width, 1.5 * blockRect.width, "\(name): far larger than itself")
                    XCTAssertLessThan(abs(rect.midX - blockRect.midX), 1, "\(name): moved sideways")
                    XCTAssertLessThan(abs(lift(rect)), 1.25 * blockRect.height, "\(name): far from its place")
                    if !time.isFinite {
                        XCTAssertTrue(made === item.image, "\(name): not the drawn picture itself")
                    }
                }
            }
            let empty = RenderOverlay(image: CIImage.empty(), start: 0, end: 4, fadesIn: false, fadesOut: true,
                                      dims: false, motion: motion)
            let endless = RenderOverlay(image: CIImage(color: CIColor(red: 1, green: 1, blue: 1)), start: 0, end: 4,
                                        fadesIn: false, fadesOut: true, dims: false, motion: motion)
            let times: [Double] = [0, 0.1, 0.3, 1, 2]
            for time in times {
                XCTAssertTrue(empty.placed(at: time) === empty.image,
                              "\(motion.rawValue): an empty picture must come back as it is at \(time) s")
                XCTAssertTrue(endless.placed(at: time) === endless.image,
                              "\(motion.rawValue): a picture without end must come back as it is at \(time) s")
            }
        }
    }

    // MARK: - From the project to the compositor

    /// `renderAll` hands the move of each text and sticker to the compositor, and the move is not part of
    /// the drawn picture: the same words drawn for every move give the same block at the same place.
    func testRenderAllCarriesTheMoveOfEveryTextAndSticker() async {
        var asked: [TextOverlay] = []
        for motion in OverlayMotion.allCases {
            asked.append(TextOverlay(text: "Namaste", style: .yellow, start: 1, duration: 3, motion: motion))
        }
        asked.append(TextOverlay(kind: .sticker, text: "*", size: 0.2, x: 0.5, y: 0.3, start: 0, duration: nil,
                                 motion: OverlayMotion.swing))
        asked.append(TextOverlay(text: "Hello", start: 0, duration: 3, fromTemplate: true, motion: OverlayMotion.pop))
        let canvas = CGSize(width: 360, height: 640)
        let made: [RenderOverlay] = await OverlayRenderer.renderAll(asked, canvas: canvas, total: 10)
        XCTAssertEqual(made.count, asked.count, "Every text and sticker must be drawn")
        let movesMade: [OverlayMotion] = made.map { $0.motion }
        let movesAsked: [OverlayMotion] = asked.map { $0.motion }
        XCTAssertEqual(movesMade, movesAsked, "Every move must reach the compositor")
        guard made.count == asked.count else { return }

        let still: CGRect = made[0].image.extent
        XCTAssertFalse(still.isEmpty, "The words were drawn")
        for index in 0..<OverlayMotion.allCases.count {
            let move: String = asked[index].motion.rawValue
            XCTAssertEqual(made[index].image.extent, still, "The move \(move) changed the drawn block")
            XCTAssertEqual(made[index].start, 1, accuracy: 0.0001, "The move \(move) changed when it appears")
        }
    }

    // MARK: - The panels

    /// A text or sticker chosen in its panel's list while it is not on screen: the video goes to just after
    /// it appears, and for one that comes in with a move, to when it stands at its place, but never later
    /// than a quarter second before it goes.
    func testAChosenTextIsShownOnceItStandsAtItsPlace() {
        let still = TextOverlay(text: "Namaste", start: 2, duration: 4)
        let floating = TextOverlay(text: "Namaste", start: 2, duration: 4, motion: OverlayMotion.float)
        let popping = TextOverlay(text: "Namaste", start: 2, duration: 4, motion: OverlayMotion.pop)
        let dropping = TextOverlay(kind: .sticker, text: "*", size: 0.2, start: 2, duration: nil,
                                   motion: OverlayMotion.drop)
        let brief = TextOverlay(text: "Namaste", start: 2, duration: 0.5, motion: OverlayMotion.drop)
        XCTAssertEqual(OverlayMotionPreview.showMoment(for: still, total: 10), 2.05, accuracy: 0.0001)
        XCTAssertEqual(OverlayMotionPreview.showMoment(for: floating, total: 10), 2.05, accuracy: 0.0001)
        XCTAssertEqual(OverlayMotionPreview.showMoment(for: popping, total: 10), 2.5, accuracy: 0.0001)
        XCTAssertEqual(OverlayMotionPreview.showMoment(for: dropping, total: 10), 2.65, accuracy: 0.0001)
        XCTAssertEqual(OverlayMotionPreview.showMoment(for: brief, total: 10), 2.25, accuracy: 0.0001)
        let all: [TextOverlay] = [still, floating, popping, dropping, brief]
        for item in all {
            let moment: Double = OverlayMotionPreview.showMoment(for: item, total: 10)
            XCTAssertTrue(item.isVisible(at: moment, total: 10), "\(item.motion.rawValue): not on screen at \(moment) s")
        }
    }

    // MARK: - Pictures for a person

    /// The moments of a strip: through the way in for a move that comes in once, across a round for one
    /// that goes on.
    private func galleryMoments(for motion: OverlayMotion) -> [Double] {
        switch motion {
        case .none:
            return [0, 0.5, 1, 1.5, 2, 2.5]
        case .pop, .rise, .drop:
            return [0, 0.08, 0.16, 0.24, 0.36, 0.8]
        case .float:
            return [0, 0.65, 1.3, 1.95, 2.6, 3.25]
        case .pulse:
            return [0, 0.07, 0.13, 0.2, 0.37, 0.7]
        case .swing:
            return [0, 0.225, 0.45, 0.9, 1.35, 1.8]
        }
    }

    /// Every move as a strip of six moments of a real drawn text and sticker, put over a picture the way the
    /// compositor does it. The strips are always drawn (Core Image must manage every moved picture); with
    /// SHOTS_DIR set they are written there as gallery-motion-<move>.jpg.
    func testEveryMoveDrawsAsAStripOfMoments() async {
        let canvas = CGSize(width: 270, height: 480)
        let canvasRect = CGRect(origin: CGPoint.zero, size: canvas)
        let lowerHalf = CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height / 2)
        let gap: CGFloat = 10
        let sheetRect = CGRect(x: 0, y: 0, width: 6 * canvas.width + 5 * gap, height: canvas.height)
        for motion in OverlayMotion.allCases {
            let asked: [TextOverlay] = [
                TextOverlay(text: "Namaste", style: .yellow, size: 0.09, x: 0.5, y: 0.62, start: 0, duration: nil,
                            motion: motion),
                TextOverlay(kind: .sticker, text: "❤️", size: 0.2, x: 0.5, y: 0.3, start: 0, duration: nil,
                            motion: motion)
            ]
            let made: [RenderOverlay] = await OverlayRenderer.renderAll(asked, canvas: canvas, total: 10)
            XCTAssertEqual(made.count, 2, "\(motion.rawValue): the text and the sticker must be drawn")

            var sheet: CIImage = CIImage(color: CIColor(red: 0.05, green: 0.05, blue: 0.06)).cropped(to: sheetRect)
            let moments: [Double] = galleryMoments(for: motion)
            for (index, moment) in moments.enumerated() {
                var frame: CIImage = CIImage(color: CIColor(red: 0.16, green: 0.24, blue: 0.36)).cropped(to: canvasRect)
                let lighter: CIImage = CIImage(color: CIColor(red: 0.42, green: 0.36, blue: 0.3)).cropped(to: lowerHalf)
                frame = lighter.composited(over: frame)
                for item in made where item.opacity(at: moment) > 0.003 {
                    frame = item.placed(at: moment).composited(over: frame)
                }
                let shift = CGAffineTransform(translationX: CGFloat(index) * (canvas.width + gap), y: 0)
                sheet = frame.cropped(to: canvasRect).transformed(by: shift).composited(over: sheet)
            }

            let drawn: CGImage? = LookRenderer.context.createCGImage(sheet, from: sheetRect)
            XCTAssertNotNil(drawn, "\(motion.rawValue): the strip could not be drawn")
            guard let picture = drawn,
                  let path = ProcessInfo.processInfo.environment["SHOTS_DIR"], !path.isEmpty,
                  let data = UIImage(cgImage: picture).jpegData(compressionQuality: 0.88) else { continue }
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: directory.appendingPathComponent("gallery-motion-\(motion.rawValue).jpg"))
        }
    }
}
