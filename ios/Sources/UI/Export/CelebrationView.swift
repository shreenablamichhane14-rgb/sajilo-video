import SwiftUI
import Foundation

// Coloured paper that falls once over the page when a new video has just been saved.
// Decoration only: it takes no touches and is hidden from VoiceOver and from the automated
// walk-through, so every button under it works as if the paper were not there.
// The page that shows it (ExportFlowView) takes it off again after about four seconds, so that
// nothing keeps moving once the paper has fallen.

/// A small number generator with a fixed start, so the paper falls the same way every time: the
/// spread that was looked at once is the one she gets, with no unlucky clump on another day.
struct CelebrationDice {
    var state: UInt64

    /// The next number, from 0 up to but not including 1.
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let top: UInt64 = (state >> 33) % 100_000
        return Double(top) / 100_000.0
    }
}

/// Paper pieces that fall once over the page. Decoration only: it takes no touches.
struct CelebrationView: View {
    /// One piece of paper. `x` and `sway` are parts of the page's width, `delay` is the wait in
    /// seconds before it starts, `speed` is page heights per second, `size` is in points.
    private struct Piece {
        let x: Double
        let delay: Double
        let speed: Double
        let sway: Double
        let phase: Double
        let size: Double
        let color: Int
        let isRound: Bool
    }

    /// Orange and green are the app's own colours; yellow, pink and white make it look like paper.
    /// No red: red means "delete" everywhere in the app.
    private static let colors: [Color] = [
        Theme.accent,
        Theme.good,
        Color(red: 1.0, green: 0.86, blue: 0.1),
        Color(red: 1.0, green: 0.45, blue: 0.6),
        Color.white
    ]

    private static let pieces: [Piece] = {
        var dice: CelebrationDice = CelebrationDice(state: 20261212)
        var list: [Piece] = []
        for _ in 0..<70 {
            let x: Double = dice.next()
            let delay: Double = dice.next() * 0.9
            let speed: Double = 0.38 + dice.next() * 0.3
            let sway: Double = 0.02 + dice.next() * 0.04
            let phase: Double = dice.next() * 6.28
            let size: Double = 8 + dice.next() * 8
            let pick: Double = dice.next() * 5
            let color: Int = Int(pick) % 5
            let isRound: Bool = dice.next() > 0.6
            list.append(Piece(x: x, delay: delay, speed: speed, sway: sway, phase: phase, size: size,
                              color: color, isRound: isRound))
        }
        return list
    }()

    /// When the paper started to fall. Kept for as long as the view stays on the page.
    @State private var startedAt: Date = Date()

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let elapsed: Double = timeline.date.timeIntervalSince(startedAt)
                let width: Double = Double(size.width)
                let height: Double = Double(size.height)
                for piece in CelebrationView.pieces {
                    let age: Double = elapsed - piece.delay
                    if age < 0 { continue }
                    // Each piece starts just above the page and is gone for good just below it:
                    // the paper falls once and never starts again.
                    let fallen: Double = age * piece.speed * (height + 40)
                    let y: Double = fallen - 20
                    if y > height + 20 { continue }
                    let angle: Double = age * 3 + piece.phase
                    let swing: Double = sin(angle) * piece.sway
                    let x: Double = (piece.x + swing) * width
                    let side: Double = piece.size
                    let tall: Double = piece.isRound ? side : side * 0.6
                    let rect: CGRect = CGRect(x: x - side / 2, y: y - side / 2, width: side, height: tall)
                    let shape: Path = piece.isRound ? Path(ellipseIn: rect) : Path(rect)
                    let paint: Color = CelebrationView.colors[piece.color]
                    context.fill(shape, with: .color(paint))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
