import AVFoundation
import UIKit

// Shared types of the render core: options, errors, the built composition and the one time helper.

struct RenderOptions {
    /// Pixels of the picture's shorter side.
    var shortSide: CGFloat
    var fps: Int32
    /// true: a clip whose file is gone or cannot be read stops the build with `EngineError.missingMedia`.
    /// false: its time stays in the video as plain background. The preview is forgiving, saving is not,
    /// so a video with a hole is never saved without a word.
    var failOnMissing: Bool = false

    static let preview = RenderOptions(shortSide: 540, fps: 30)

    static func export(_ quality: ExportQuality) -> RenderOptions {
        return RenderOptions(shortSide: quality.shortSide, fps: 30, failOnMissing: true)
    }
}

enum EngineError: LocalizedError {
    case emptyProject
    case missingMedia(String)      // file name
    case exportFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .emptyProject:
            return "There is nothing in this video yet."
        case .missingMedia(let name):
            return "A file of this video could not be found: \(name)"
        case .exportFailed(let reason):
            return "The video could not be saved. \(reason)"
        case .cancelled:
            return "Saving was stopped."
        }
    }
}

/// Everything needed to play or export one project.
final class BuiltComposition {
    let composition: AVComposition
    let videoComposition: AVVideoComposition
    let audioMix: AVAudioMix?
    let layout: TimelineLayout
    /// Seconds of the finished video.
    let duration: Double
    let renderSize: CGSize
    let structureKey: String

    init(composition: AVComposition, videoComposition: AVVideoComposition, audioMix: AVAudioMix?,
         layout: TimelineLayout, duration: Double, renderSize: CGSize, structureKey: String) {
        self.composition = composition
        self.videoComposition = videoComposition
        self.audioMix = audioMix
        self.layout = layout
        self.duration = duration
        self.renderSize = renderSize
        self.structureKey = structureKey
    }

    /// A fresh player item for this composition with videoComposition, audioMix and
    /// audioTimePitchAlgorithm (.spectral) already set.
    func makePlayerItem() -> AVPlayerItem {
        let item = AVPlayerItem(asset: composition)
        item.videoComposition = videoComposition
        item.audioMix = audioMix
        item.audioTimePitchAlgorithm = .spectral
        return item
    }
}

/// The ONE conversion between seconds and timeline time. Timeline times are whole ticks of 1/600 s,
/// so neighbouring instructions and clips share identical boundaries.
enum RenderTime {
    static let scale: CMTimeScale = 600

    static func ticks(_ seconds: Double) -> Int64 {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int64((seconds * 600).rounded())
    }

    static func time(_ seconds: Double) -> CMTime {
        return CMTime(value: ticks(seconds), timescale: scale)
    }

    static func time(ticks: Int64) -> CMTime {
        return CMTime(value: ticks, timescale: scale)
    }

    static func range(fromTicks start: Int64, toTicks end: Int64) -> CMTimeRange {
        return CMTimeRange(start: time(ticks: start), duration: time(ticks: max(end - start, 0)))
    }

    static func seconds(ticks: Int64) -> Double {
        return Double(ticks) / 600.0
    }
}

enum RenderMath {
    /// `value` held between `low` and `high`. `fallback` when it is not a number.
    static func clamp(_ value: Double, _ low: Double, _ high: Double, fallback: Double) -> Double {
        if !value.isFinite { return fallback }
        if value < low { return low }
        if value > high { return high }
        return value
    }
}

/// The colour space of every frame that enters or leaves the compositor (SDR Rec. 709).
enum RenderColor {
    static let space: CGColorSpace = CGColorSpace(name: CGColorSpace.itur_709) ?? CGColorSpaceCreateDeviceRGB()
}
