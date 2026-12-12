import CoreGraphics
import Foundation
import UIKit

// Sajilo Video: the automatic edit behind "Just make it nice" and behind the ready-made styles of the
// "What is this video for?" question. It puts the style on the video, looks at one still of every clip
// and corrects light and colour gently, and picks a shape that suits clips which do not all stand the
// same way. It never removes, reorders or trims a clip.

enum AutoDirector {

    // MARK: - Public

    /// Gentle corrections (each -1...1) from looking at one still of the clip. Zeros when the picture is already fine.
    static func suggestAdjustments(for clip: Clip, mediaFolder: URL) async -> (brightness: Double, contrast: Double, saturation: Double) {
        let nothing: (brightness: Double, contrast: Double, saturation: Double) = (brightness: 0, contrast: 0, saturation: 0)

        // A video is judged by the middle of the part that is used. A photo is the photo.
        var moment: Double? = nil
        if clip.kind == ClipKind.video {
            moment = (clip.trimStart + clip.trimEnd) / 2
        }
        // 320 pixels is the still the film strip holds already, so a photo is not decoded a second
        // time (`measure` shrinks it to 48 x 48 anyway). For judging light any frame of a video
        // within a second is as good as the exact one, and much quicker to get.
        guard let picture = await Thumbnailer.image(for: clip, mediaFolder: mediaFolder, sourceTime: moment,
                                                    maxPixel: 320, tolerance: 1.0),
              let pixels = picture.cgImage,
              let measured = AutoDirector.measure(pixels) else {
            return nothing
        }

        // Too dark gets lighter (and too bright a little darker), a flat picture gets more contrast,
        // a pale one more colour. Never the other way round for contrast and colour.
        let brightness = AutoDirector.gentle((0.47 - measured.luma) * 1.2, low: -0.25, high: 0.35)
        let contrast = AutoDirector.gentle((0.20 - measured.spread) * 1.5, low: 0, high: 0.3)
        let saturation = AutoDirector.gentle((0.30 - measured.saturation) * 1.0, low: 0, high: 0.3)
        return (brightness: brightness, contrast: contrast, saturation: saturation)
    }

    /// The whole automatic edit. Never throws, never removes, reorders or trims a clip.
    static func makeBeautiful(_ project: Project, template: VideoTemplate?, mediaFolder: URL) async -> Project {
        // 1. The style she chose, or the plain nice look.
        var result = await AutoDirector.styled(project, template: template)

        // 2. Light and colour, for every clip she has not corrected herself. Four clips are looked at
        //    at the same time; each answer carries the place of its clip, so the order they finish in
        //    does not matter.
        let clipsNow: [Clip] = result.clips
        let waiting: [Int] = clipsNow.indices.filter { !clipsNow[$0].hasAdjustments }
        var position = 0
        while position < waiting.count {
            let upper = min(position + 4, waiting.count)
            let batch: [Int] = Array(waiting[position..<upper])
            position = upper
            let found: [(Int, Double, Double, Double)] = await withTaskGroup(
                of: (Int, Double, Double, Double).self,
                returning: [(Int, Double, Double, Double)].self
            ) { group in
                for index in batch {
                    let clip: Clip = clipsNow[index]
                    group.addTask {
                        let suggested = await AutoDirector.suggestAdjustments(for: clip, mediaFolder: mediaFolder)
                        return (index, suggested.brightness, suggested.contrast, suggested.saturation)
                    }
                }
                var all: [(Int, Double, Double, Double)] = []
                for await item in group {
                    all.append(item)
                }
                return all
            }
            for item in found {
                result.clips[item.0].brightness = item.1
                result.clips[item.0].contrast = item.2
                result.clips[item.0].saturation = item.3
            }
        }

        // 3. The shape, when she has not chosen one and the clips do not all stand the same way.
        if let shape = AutoDirector.shapeForMixedClips(result) {
            result.canvas = shape
            result.background = CanvasBackground.blur
            if template != nil {
                // The style's small stickers sit by the corners of the picture, and the picture has a
                // new shape now. The same style once more puts them right and changes nothing else.
                result = await AutoDirector.styled(result, template: template)
            }
        }

        result.startOfferDone = true
        return result
    }

    // MARK: - The style

    /// The project with the style on it, or with the plain nice look when there is no style.
    /// On the main actor because the words and the name of the tune follow the language of the app.
    @MainActor
    private static func styled(_ project: Project, template: VideoTemplate?) -> Project {
        var result = project
        if let chosen = template {
            chosen.apply(to: &result)
        } else {
            AutoDirector.applyPlainLook(to: &result)
        }
        return result
    }

    /// What the Magic button does: richer colours on clips that have no look yet, a soft fade when the
    /// clips change straight, and the first tune that ships with the app when there is no music.
    /// The look and the tune are the ones a ready-made style may replace later (`VideoTemplate.plainLook`).
    @MainActor
    private static func applyPlainLook(to project: inout Project) {
        for index in project.clips.indices where project.clips[index].filter == FilterKind.none {
            project.clips[index].filter = VideoTemplate.plainLook
        }
        if project.transition == TransitionStyle.none {
            project.transition = TransitionStyle.dissolve
        }
        if project.music == nil, let wanted = VideoTemplate.plainTuneID, let tune = BuiltInMusic.tune(id: wanted) {
            // Quiet when people talk in the video, the usual loudness on photos.
            let level = VideoTemplate.musicLevel(VideoTemplate.plainMusicVolume, for: project)
            project.music = MusicTrack(builtInID: tune.id, title: T(tune.titleEN, tune.titleNE), volume: level)
        }
    }

    // MARK: - The shape

    /// The shape for a video whose clips do not all stand the same way: upright when most of the play
    /// time is upright, otherwise wide. nil when she chose a shape already, or when the clips agree.
    private static func shapeForMixedClips(_ project: Project) -> CanvasFormat? {
        guard project.canvas == CanvasFormat.original else { return nil }
        var uprightSeconds: Double = 0
        var lyingSeconds: Double = 0
        var uprightCount = 0
        var lyingCount = 0
        for clip in project.clips {
            let size = clip.rotatedSize
            if size.width <= 0 || size.height <= 0 { continue }
            let ratio = Double(size.width) / Double(size.height)
            if ratio < 0.9 {
                uprightCount += 1
                uprightSeconds += clip.playDuration
            } else if ratio > 1.1 {
                lyingCount += 1
                lyingSeconds += clip.playDuration
            }
        }
        guard uprightCount > 0, lyingCount > 0 else { return nil }
        return uprightSeconds > lyingSeconds ? CanvasFormat.vertical : CanvasFormat.wide
    }

    // MARK: - Looking at a picture

    /// Mean brightness (Rec. 709 luma, 0...1), how far the brightness spreads around that mean (its
    /// standard deviation) and the mean strength of colour (0...1), measured on a small copy of the picture.
    private static func measure(_ image: CGImage) -> (luma: Double, spread: Double, saturation: Double)? {
        let side = 48
        let count = side * side
        var bytes = [UInt8](repeating: 0, count: count * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let drawn = bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var lumaSum: Double = 0
        var lumaSquares: Double = 0
        var saturationSum: Double = 0
        var offset = 0
        while offset < count * 4 {
            let red: Double = Double(bytes[offset]) / 255.0
            let green: Double = Double(bytes[offset + 1]) / 255.0
            let blue: Double = Double(bytes[offset + 2]) / 255.0
            let luma: Double = 0.2126 * red + 0.7152 * green + 0.0722 * blue
            lumaSum += luma
            lumaSquares += luma * luma
            let strongest: Double = max(red, max(green, blue))
            let weakest: Double = min(red, min(green, blue))
            if strongest > 0 {
                saturationSum += (strongest - weakest) / strongest
            }
            offset += 4
        }
        let pixels = Double(count)
        let mean = lumaSum / pixels
        let variance = max(lumaSquares / pixels - mean * mean, 0)
        return (luma: mean, spread: variance.squareRoot(), saturation: saturationSum / pixels)
    }

    /// The value held between `low` and `high`. A change too small to see becomes none at all.
    private static func gentle(_ value: Double, low: Double, high: Double) -> Double {
        guard value.isFinite else { return 0 }
        let held = min(max(value, low), high)
        if abs(held) < 0.04 { return 0 }
        return (held * 100).rounded() / 100
    }
}
