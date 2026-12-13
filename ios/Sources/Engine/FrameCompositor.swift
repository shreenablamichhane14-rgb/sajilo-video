import AVFoundation
import CoreImage
import CoreVideo
import ImageIO

// The custom video compositor and the instruction it reads. One render path for the live preview and
// for the export. The instruction is an immutable snapshot, so the compositor never touches the
// Project or the main thread.

// MARK: - Snapshot types

enum RenderLayerKind {
    /// A video clip: the frame comes from the source track.
    case video
    /// A photo: the track only carries the black carrier, the picture comes from `photo`.
    case photo
    /// A clip that could not be used: its time is kept, the background colour is drawn.
    case placeholder
}

/// A photo of the project. The pixels are decoded upright (EXIF applied) and downscaled when a frame
/// first needs them, or a little earlier by `warm()`, then kept in a small shared cache, so a project
/// with very many photos does not hold every one of them in memory at the same time.
final class RenderPhotoSource {
    let url: URL
    /// Longest side of the decoded picture in pixels.
    let maxPixel: Int

    /// Guards `failed` and `warmAsked`. Held for an instant only, never while a picture is decoded.
    private let lock = NSLock()
    private var failed = false
    private var warmAsked = false

    private static let cache: NSCache<NSString, CIImage> = {
        let cache = NSCache<NSString, CIImage>()
        cache.totalCostLimit = 128 * 1024 * 1024
        return cache
    }()

    /// Photos are decoded ahead here, one after the other, away from the render queue.
    private static let warmQueue = DispatchQueue(label: "sajilo.engine.photo.warm", qos: .userInitiated)

    /// One lock for each picture and size (the cache key), shared by every source of that file: whoever
    /// comes second waits for the decode that is running and then finds the picture in the cache.
    private static let decodeTableLock = NSLock()
    private static var decodeLocks: [String: NSLock] = [:]

    private static func decodeLock(for name: String) -> NSLock {
        decodeTableLock.lock()
        defer { decodeTableLock.unlock() }
        if let known = decodeLocks[name] { return known }
        // A lock that is in use stays alive with its user; only this table forgets it.
        if decodeLocks.count >= 256 { decodeLocks.removeAll() }
        let made = NSLock()
        decodeLocks[name] = made
        return made
    }

    /// nil when the file is not a readable picture.
    init?(url: URL, maxPixel: CGFloat) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        self.url = url
        self.maxPixel = max(Int(maxPixel.rounded()), 64)
    }

    /// Starts decoding the picture on the warm queue, once, so that it is ready when its first frame
    /// comes. Returns at once. Changes nothing about the picture itself.
    func warm() {
        lock.lock()
        let skip = warmAsked || failed
        warmAsked = true
        lock.unlock()
        if skip { return }
        RenderPhotoSource.warmQueue.async {
            autoreleasepool {
                _ = self.image()
            }
        }
    }

    /// The upright picture with its origin at zero. nil when it cannot be decoded.
    /// Safe from the render queue and the warm queue at the same time: the lock order is always the
    /// picture's decode lock first, then `lock` for an instant, and `warm()` never takes the decode lock.
    func image() -> CIImage? {
        let name = "\(maxPixel)|\(url.path)"
        let key = name as NSString
        if let hit = RenderPhotoSource.cache.object(forKey: key) { return hit }

        lock.lock()
        let knownBad = failed
        lock.unlock()
        if knownBad { return nil }

        // A frame that needs the photo while it is being warmed waits here for that decode and does
        // not start a second one.
        let decoding = RenderPhotoSource.decodeLock(for: name)
        decoding.lock()
        defer { decoding.unlock() }
        if let hit = RenderPhotoSource.cache.object(forKey: key) { return hit }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            lock.lock()
            failed = true
            lock.unlock()
            return nil
        }
        let picture = CIImage(cgImage: cgImage)
        RenderPhotoSource.cache.setObject(picture, forKey: key, cost: cgImage.bytesPerRow * cgImage.height)
        return picture
    }
}

/// The picture behind a green-screen clip: a photo, or a video on its own composition track.
/// The plain colour (and the key colour itself) come from the clip's `chroma`.
struct RenderBackdrop {
    /// A backdrop photo. nil when the backdrop is a video.
    let photo: RenderPhotoSource?
    /// The composition track that carries a backdrop video, or kCMPersistentTrackID_Invalid for a photo.
    let trackID: CMPersistentTrackID
    /// Size of the raw backdrop video frame the upright transform was made for.
    let naturalSize: CGSize
    /// Turns the raw backdrop video frame (Core Image coordinates) upright, with its origin at zero.
    let uprightTransform: CGAffineTransform
}

/// One clip as the compositor needs it.
struct RenderLayer {
    /// The composition track that carries this clip.
    let trackID: CMPersistentTrackID
    let kind: RenderLayerKind
    /// Size of the raw video frame the upright transform was made for.
    let naturalSize: CGSize
    /// Turns the raw frame (Core Image coordinates) upright, with its origin at zero.
    let uprightTransform: CGAffineTransform
    let uprightSize: CGSize
    /// The clip's own values: rotation, mirror, fill, look, green screen.
    let clip: Clip
    let photo: RenderPhotoSource?
    /// Where the clip sits in the finished video, in seconds.
    let start: Double
    let duration: Double
    /// Green screen only: the photo or video behind the clip. nil = the plain colour of `clip.chroma`.
    var backdrop: RenderBackdrop? = nil
    /// Photos only: which photo of the video this is, counted from 0. Every second one zooms the other way.
    var photoIndex: Int = 0
    /// The polish engine: what this clip needs to look its best, measured once for its file
    /// (`PolishAnalyser`). nil = the project's polish is off. A clip that could not be measured
    /// carries `PolishTuning.plain`: its colours stay, it is only finished.
    var polish: PolishTuning? = nil

    /// Pure affine maths from a track's preferredTransform (defined in a y-down space) to Core Image (y-up).
    static func upright(naturalSize: CGSize, preferredTransform: CGAffineTransform) -> (transform: CGAffineTransform, size: CGSize) {
        let flipSource = CGAffineTransform(scaleX: 1, y: -1)
            .concatenating(CGAffineTransform(translationX: 0, y: naturalSize.height))
        let rect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let normalize = CGAffineTransform(translationX: -rect.minX, y: -rect.minY)
        let flipOut = CGAffineTransform(scaleX: 1, y: -1)
            .concatenating(CGAffineTransform(translationX: 0, y: rect.height))
        let transform = flipSource
            .concatenating(preferredTransform)
            .concatenating(normalize)
            .concatenating(flipOut)
        return (transform, CGSize(width: rect.width, height: rect.height))
    }
}

// MARK: - Instruction

/// Everything one stretch of the video needs, as an immutable snapshot.
final class RenderInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    let timeRange: CMTimeRange
    let enablePostProcessing: Bool = false
    let containsTweening: Bool = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid

    /// One layer normally. Two during a transition: [0] is the outgoing clip, [1] the incoming one,
    /// and the transition runs over exactly this instruction's time range. None: only the background.
    /// A green-screen layer with a backdrop video also asks for the frames of that video's track.
    let layers: [RenderLayer]
    let transition: TransitionStyle
    let canvas: CGSize
    let background: CanvasBackground
    let overlays: [RenderOverlay]
    /// Seconds of the whole finished video.
    let total: Double
    /// The photos of the stretches that come next. They are not drawn here: the compositor only asks
    /// them to decode ahead, so the first frame that shows them does not have to wait.
    let upcoming: [RenderPhotoSource]

    init(timeRange: CMTimeRange, layers: [RenderLayer], transition: TransitionStyle, canvas: CGSize,
         background: CanvasBackground, overlays: [RenderOverlay], total: Double,
         upcoming: [RenderPhotoSource] = []) {
        self.timeRange = timeRange
        self.layers = layers
        self.transition = transition
        self.canvas = canvas
        self.background = background
        self.overlays = overlays
        self.total = total
        self.upcoming = upcoming

        // The tracks whose frames this stretch needs: each clip's own, and the backdrop video of a
        // green-screen clip.
        var wanted: [CMPersistentTrackID] = []
        for layer in layers {
            wanted.append(layer.trackID)
            if let backdrop = layer.backdrop {
                wanted.append(backdrop.trackID)
            }
        }
        var seen: [CMPersistentTrackID] = []
        var ids: [NSValue] = []
        for id in wanted {
            if id == kCMPersistentTrackID_Invalid || seen.contains(id) { continue }
            seen.append(id)
            ids.append(NSNumber(value: Int32(id)) as NSValue)
        }
        self.requiredSourceTrackIDs = ids
        super.init()
    }
}

// MARK: - Compositor

final class FrameCompositor: NSObject, AVVideoCompositing {

    private let renderQueue = DispatchQueue(label: "sajilo.engine.framecompositor.render")
    private let stateLock = NSLock()
    /// Raised by every cancel. A request that was queued under an older number is not rendered.
    private var cancelGeneration: Int = 0

    var sourcePixelBufferAttributes: [String: Any]? {
        return [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
    }

    var requiredPixelBufferAttributesForRenderContext: [String: Any] {
        return [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
    }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {
        // Nothing is kept from the render context: every request brings its own.
    }

    func startRequest(_ asyncVideoCompositionRequest: AVAsynchronousVideoCompositionRequest) {
        let request = asyncVideoCompositionRequest
        let ticket = currentGeneration()
        renderQueue.async { [weak self] in
            guard let compositor = self else {
                request.finishCancelledRequest()
                return
            }
            if compositor.currentGeneration() != ticket {
                request.finishCancelledRequest()
                return
            }
            autoreleasepool {
                compositor.render(request)
            }
        }
    }

    func cancelAllPendingVideoCompositionRequests() {
        stateLock.lock()
        cancelGeneration += 1
        stateLock.unlock()
    }

    private func currentGeneration() -> Int {
        stateLock.lock()
        let value = cancelGeneration
        stateLock.unlock()
        return value
    }

    /// Ends the request exactly once: with a frame, or with an error when there is no buffer to draw into.
    private func render(_ request: AVAsynchronousVideoCompositionRequest) {
        guard let buffer = request.renderContext.newPixelBuffer() else {
            request.finish(with: EngineError.exportFailed("No picture buffer for a frame."))
            return
        }
        let outSize = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
        let outRect = CGRect(origin: .zero, size: outSize)
        let base = CIImage(color: FrameCompositor.blackColor).cropped(to: outRect)

        var frame = base
        if let instruction = request.videoCompositionInstruction as? RenderInstruction {
            // The photos that come next start decoding now, on their own queue. Asking again is free.
            for photo in instruction.upcoming {
                photo.warm()
            }
            let seconds = request.compositionTime.seconds
            var composed = FrameCompositor.compose(instruction, time: seconds.isFinite ? seconds : 0) { trackID in
                return request.sourceFrame(byTrackID: trackID)
            }
            let canvas = instruction.canvas
            let widthOff: CGFloat = abs(canvas.width - outSize.width)
            let heightOff: CGFloat = abs(canvas.height - outSize.height)
            if canvas.width > 0, canvas.height > 0, max(widthOff, heightOff) > 0.5 {
                // The render context asks for another size than the canvas: scale the finished picture.
                composed = composed.transformed(by: CGAffineTransform(scaleX: outSize.width / canvas.width,
                                                                      y: outSize.height / canvas.height))
            }
            // Always over an opaque full-canvas base, so the output has no transparent pixels.
            frame = composed.cropped(to: outRect).composited(over: base)
        }

        LookRenderer.context.render(frame, to: buffer, bounds: outRect, colorSpace: RenderColor.space)
        request.finish(withComposedVideoFrame: buffer)
    }

    // MARK: - One frame

    private static let blackColor = CIColor(red: 0, green: 0, blue: 0)
    private static let whiteColor = CIColor(red: 1, green: 1, blue: 1)

    /// The finished picture for `time` (seconds of the finished video) on a canvas of `instruction.canvas`
    /// pixels. `sourceFrame` hands out the raw frame of a track, or nil when there is none.
    static func compose(_ instruction: RenderInstruction, time: Double,
                        sourceFrame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        let canvasRect = CGRect(origin: .zero, size: instruction.canvas)
        let black = CIImage(color: blackColor).cropped(to: canvasRect)
        let layers = instruction.layers
        var picture: CIImage

        if layers.count >= 2 {
            let outgoing = canvasImage(layers[0], instruction: instruction, time: time, sourceFrame: sourceFrame)
            let incoming = canvasImage(layers[1], instruction: instruction, time: time, sourceFrame: sourceFrame)
            let startSeconds = instruction.timeRange.start.seconds
            let length = instruction.timeRange.duration.seconds
            var progress = 1.0
            if length.isFinite, length > 0, startSeconds.isFinite {
                progress = (time - startSeconds) / length
            }
            progress = min(max(progress, 0), 1)

            switch instruction.transition {
            case .none, .dissolve:
                picture = faded(incoming, alpha: progress).composited(over: outgoing)
            case .fadeBlack:
                if progress < 0.5 {
                    picture = faded(outgoing, alpha: 1 - progress * 2).composited(over: black)
                } else {
                    picture = faded(incoming, alpha: progress * 2 - 1).composited(over: black)
                }
            case .slide:
                // The incoming picture pushes in from the right while the outgoing one leaves to the left.
                let eased = progress * progress * (3 - 2 * progress)
                let shift = (CGFloat(eased) * canvasRect.width).rounded()
                let leaving = outgoing.transformed(by: CGAffineTransform(translationX: -shift, y: 0))
                let arriving = incoming.transformed(by: CGAffineTransform(translationX: canvasRect.width - shift, y: 0))
                picture = arriving.composited(over: leaving).cropped(to: canvasRect).composited(over: black)
            case .flash:
                // A flash of white light, like a camera: the outgoing picture burns out into white and
                // the incoming one comes out of the light.
                let white = CIImage(color: whiteColor).cropped(to: canvasRect)
                if progress < 0.5 {
                    let rising = progress * 2
                    picture = faded(white, alpha: rising * rising).composited(over: outgoing)
                } else {
                    let falling = (1 - progress) * 2
                    picture = faded(white, alpha: falling * falling).composited(over: incoming)
                }
            case .zoom:
                // The outgoing picture comes closer and melts away while the incoming one, a little
                // closer at first, settles into its place.
                let eased = progress * progress * (3 - 2 * progress)
                let leaving = zoomed(outgoing, scale: 1 + 0.6 * eased, canvasRect: canvasRect)
                let arriving = zoomed(incoming, scale: 1.25 - 0.25 * eased, canvasRect: canvasRect)
                picture = faded(leaving, alpha: 1 - eased).composited(over: arriving)
            }
        } else if let only = layers.first {
            picture = canvasImage(only, instruction: instruction, time: time, sourceFrame: sourceFrame)
        } else {
            picture = flatBackground(instruction.background, canvasRect: canvasRect)
        }

        // The opening and closing words of a style stand on a soft dark veil, so they can be read on
        // any picture. The veil lies under every text and sticker. Her own texts never dim the picture.
        var veil: Double = 0
        for overlay in instruction.overlays where overlay.dims {
            veil = max(veil, overlay.veil(at: time))
        }
        if veil > 0.003 {
            picture = faded(black, alpha: 0.32 * veil).composited(over: picture)
        }

        // Overlays last, over everything, including during transitions. A text or sticker that moves
        // (`TextOverlay.motion`) is drawn where it stands at this moment.
        for overlay in instruction.overlays {
            let alpha = overlay.opacity(at: time)
            if alpha <= 0.003 { continue }
            picture = faded(overlay.placed(at: time), alpha: alpha).composited(over: picture)
        }

        return picture.cropped(to: canvasRect).composited(over: black)
    }

    /// One clip drawn onto the whole canvas, with its moving effect over it: opaque, exactly the canvas
    /// rectangle. The effect lies over the clip's whole canvas (the picture and what is behind it), so in
    /// a transition each clip brings its own effect and the two are blended like the pictures.
    private static func canvasImage(_ layer: RenderLayer, instruction: RenderInstruction, time: Double,
                                    sourceFrame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        let plain = plainCanvasImage(layer, instruction: instruction, time: time, sourceFrame: sourceFrame)
        if layer.kind == .placeholder { return plain }
        let canvasRect = CGRect(origin: .zero, size: instruction.canvas)
        guard canvasRect.width >= 1, canvasRect.height >= 1 else { return plain }
        let effect = layer.clip.effect
        if effect == EffectKind.none { return plain }
        let made = EffectRenderer.apply(effect, to: plain, canvasRect: canvasRect, time: time,
                                        clipStart: layer.start, clipDuration: layer.duration)
        // Whatever the effect did, the compositor gets an opaque picture of exactly the canvas.
        return made.cropped(to: canvasRect).composited(over: plain)
    }

    /// One clip drawn onto the whole canvas, without its effect: opaque, exactly the canvas rectangle.
    /// The polish engine (`layer.polish`) works in two places here: the correction of what the camera got
    /// wrong before the look, and the finishing (a little sharper, a dark clip a little cleaner) on the
    /// picture at its final size. So the effect that is laid over this picture is never sharpened.
    private static func plainCanvasImage(_ layer: RenderLayer, instruction: RenderInstruction, time: Double,
                                         sourceFrame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        let canvasRect = CGRect(origin: .zero, size: instruction.canvas)
        let flat = flatBackground(instruction.background, canvasRect: canvasRect)
        guard canvasRect.width >= 1, canvasRect.height >= 1 else { return flat }

        // A green-screen clip brings its own backdrop. It covers the whole canvas and takes the place
        // of the project background for this clip.
        var chroma: ChromaKey?
        var backdrop: CIImage?
        if layer.kind != .placeholder, let key = layer.clip.chroma {
            chroma = key
            backdrop = backdropImage(layer.backdrop, color: key.backdropColor, canvasRect: canvasRect,
                                     sourceFrame: sourceFrame)
        }
        // What is drawn when the clip itself has no picture right now.
        let empty: CIImage = backdrop ?? flat

        // 1. The upright picture with its origin at zero.
        var source: CIImage?
        switch layer.kind {
        case .video:
            if let buffer = sourceFrame(layer.trackID) {
                source = uprightFrame(buffer, naturalSize: layer.naturalSize, transform: layer.uprightTransform)
            }
        case .photo:
            if let photo = layer.photo?.image() {
                source = atOrigin(photo)
            }
        case .placeholder:
            source = nil
        }
        guard var image = source else { return empty }

        // 2. The user's rotation (quarter turns clockwise as seen on screen), then the mirror.
        image = rotated(image, quarterTurns: layer.clip.rotation)
        if layer.clip.mirrored {
            let width = image.extent.width
            image = image.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: width, ty: 0))
        }
        image = atOrigin(image)

        // 3. The green screen first (the key colour, or everything but the people, becomes see-through),
        // then the look, so that a black-and-white or old-photo look cannot hide the colour from the key.
        if let key = chroma {
            if key.backdropColor == ChromaBackdropColor.blur && layer.backdrop == nil {
                // "My own room, blurred": the backdrop is this clip's own picture before the cut, with
                // the same correction and the same look as the person who stands in front of it.
                var room = image
                if let tuning = layer.polish {
                    room = PolishRenderer.correct(room, tuning: tuning)
                }
                room = LookRenderer.apply(clip: layer.clip, to: room)
                backdrop = blurredBackground(from: room, canvasRect: canvasRect).composited(over: flat)
            }
            image = ChromaKeyRenderer.cutOut(image, key: key)
        }
        // The polish engine corrects what the camera got wrong (dark, hazy, dull) before the look, the
        // way a picture is first set right and then given its style.
        if let tuning = layer.polish {
            image = PolishRenderer.correct(image, tuning: tuning)
        }
        image = LookRenderer.apply(clip: layer.clip, to: image)

        let extent = image.extent
        guard !extent.isInfinite, !extent.isNull, extent.width >= 1, extent.height >= 1 else { return empty }
        let width = extent.width
        let height = extent.height
        let canvasW = canvasRect.width
        let canvasH = canvasRect.height

        // 4. Scale to the canvas, centred. Photos get a slow zoom about the centre.
        let fitScale = min(canvasW / width, canvasH / height)
        let coverScale = max(canvasW / width, canvasH / height)
        // When the shapes are all but equal, fill the canvas so no hairline of background shows.
        let nearlySameShape = coverScale / fitScale < 1.01
        var scale = (layer.clip.fill || nearlySameShape) ? coverScale : fitScale
        if layer.kind == .photo {
            var progress = 0.0
            if layer.duration > 0 {
                progress = (time - layer.start) / layer.duration
            }
            progress = min(max(progress, 0), 1)
            // One photo comes closer, the next one steps back, so a row of photos does not repeat the
            // same move. The scale never goes under the starting scale, so no new background can show.
            let comesCloser: Bool = layer.photoIndex % 2 == 0
            let amount: Double = comesCloser ? progress : 1 - progress
            scale *= CGFloat(1.0 + 0.06 * amount)
        }
        let placedW = width * scale
        let placedH = height * scale
        let offsetX = (canvasW - placedW) / 2
        let offsetY = (canvasH - placedH) / 2
        var placed = image
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale)
                .concatenating(CGAffineTransform(translationX: offsetX, y: offsetY)))
            .cropped(to: canvasRect)

        // 5. Green screen: always over the clip's own backdrop, never the project background. The two
        // together fill the canvas, so the polish engine finishes them as one picture.
        if let ownBackdrop = backdrop {
            let whole = placed.composited(over: ownBackdrop)
            if let tuning = layer.polish {
                return PolishRenderer.finish(whole, canvasRect: canvasRect, tuning: tuning)
            }
            return whole
        }

        // The polish engine finishes the picture alone, at the size it is shown and before anything is
        // put behind it: sharpened together with black edges, its border would get a bright hairline.
        if let tuning = layer.polish {
            placed = PolishRenderer.finish(placed, canvasRect: canvasRect, tuning: tuning)
        }

        // 6. The background, only when the picture leaves part of the canvas free.
        let slack: CGFloat = 0.5
        let coversLeftAndBottom: Bool = offsetX <= slack && offsetY <= slack
        let rightEdge: CGFloat = offsetX + placedW
        let topEdge: CGFloat = offsetY + placedH
        let coversRightAndTop: Bool = rightEdge >= canvasW - slack && topEdge >= canvasH - slack
        if coversLeftAndBottom && coversRightAndTop {
            return placed.composited(over: flat)
        }
        let behind: CIImage
        switch instruction.background {
        case .black, .white:
            behind = flat
        case .blur:
            behind = blurredBackground(from: image, canvasRect: canvasRect).composited(over: flat)
        }
        return placed.composited(over: behind)
    }

    // MARK: - Green screen backdrop

    /// The backdrop of a green-screen clip: opaque, exactly the canvas rectangle. Its video frame or its
    /// photo scaled to cover the canvas, centred. The plain colour or ready-made picture
    /// (`ChromaBackdropArt`) when there is no picture, when its file is missing or when the video has no
    /// frame right now.
    private static func backdropImage(_ backdrop: RenderBackdrop?, color: ChromaBackdropColor, canvasRect: CGRect,
                                      sourceFrame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        let black = CIImage(color: blackColor).cropped(to: canvasRect)
        let plain = ChromaBackdropArt.image(for: color, canvasRect: canvasRect)
            .cropped(to: canvasRect)
            .composited(over: black)
        guard let known = backdrop else { return plain }

        var found: CIImage?
        if known.trackID != kCMPersistentTrackID_Invalid {
            if let buffer = sourceFrame(known.trackID) {
                found = uprightFrame(buffer, naturalSize: known.naturalSize, transform: known.uprightTransform)
            }
        } else if let photo = known.photo?.image() {
            found = atOrigin(photo)
        }
        guard let picture = found else { return plain }

        let extent = picture.extent
        guard !extent.isInfinite, !extent.isNull, extent.width >= 1, extent.height >= 1 else { return plain }
        let scale = max(canvasRect.width / extent.width, canvasRect.height / extent.height)
        let offsetX = (canvasRect.width - extent.width * scale) / 2
        let offsetY = (canvasRect.height - extent.height * scale) / 2
        // Clamped first, so the edge pixels are repeated and no hairline of the plain colour shows.
        let covering = picture
            .clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale)
                .concatenating(CGAffineTransform(translationX: offsetX, y: offsetY)))
            .cropped(to: canvasRect)
        return covering.composited(over: plain)
    }

    // MARK: - Small picture helpers

    /// A raw source frame turned upright, with its origin at zero. `natural` is the size the track
    /// reports and `transform` was made for. nil when the frame cannot be used.
    private static func uprightFrame(_ buffer: CVPixelBuffer, naturalSize natural: CGSize,
                                     transform: CGAffineTransform) -> CIImage? {
        var raw = CIImage(cvPixelBuffer: buffer, options: [CIImageOption.colorSpace: RenderColor.space])
        let rawExtent = raw.extent
        guard rawExtent.width >= 1, rawExtent.height >= 1, natural.width >= 1, natural.height >= 1 else {
            return nil
        }
        let widthOff: CGFloat = abs(rawExtent.width - natural.width)
        let heightOff: CGFloat = abs(rawExtent.height - natural.height)
        if max(widthOff, heightOff) > 0.5 {
            // The buffer is not the size the track reports (non-square pixels): stretch it first.
            raw = raw.transformed(by: CGAffineTransform(scaleX: natural.width / rawExtent.width,
                                                        y: natural.height / rawExtent.height))
        }
        return atOrigin(raw.transformed(by: transform))
    }

    private static func flatBackground(_ background: CanvasBackground, canvasRect: CGRect) -> CIImage {
        let color = background == .white ? whiteColor : blackColor
        return CIImage(color: color).cropped(to: canvasRect)
    }

    /// Moves the picture so that its extent starts at (0, 0).
    private static func atOrigin(_ image: CIImage) -> CIImage {
        let extent = image.extent
        if extent.isInfinite || extent.isNull { return image }
        if extent.minX == 0 && extent.minY == 0 { return image }
        return image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
    }

    /// Quarter turns clockwise as seen on screen. Exact matrices, so the edges stay on whole pixels.
    /// The input must have its origin at zero; so has the result.
    private static func rotated(_ image: CIImage, quarterTurns: Int) -> CIImage {
        let turns = ((quarterTurns % 4) + 4) % 4
        let width = image.extent.width
        let height = image.extent.height
        switch turns {
        case 1:
            // (x, y) to (y, width - x): the top left corner moves to the top right.
            return image.transformed(by: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: width))
        case 2:
            return image.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height))
        case 3:
            // (x, y) to (height - y, x): the top left corner moves to the bottom left.
            return image.transformed(by: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: height, ty: 0))
        default:
            return image
        }
    }

    /// The picture enlarged about the middle of the canvas and cut back to the canvas. `scale` is 1 or more.
    private static func zoomed(_ image: CIImage, scale: Double, canvasRect: CGRect) -> CIImage {
        let factor = CGFloat(max(scale, 1))
        if factor <= 1.0005 { return image }
        let midX = canvasRect.midX
        let midY = canvasRect.midY
        let transform = CGAffineTransform(translationX: -midX, y: -midY)
            .concatenating(CGAffineTransform(scaleX: factor, y: factor))
            .concatenating(CGAffineTransform(translationX: midX, y: midY))
        return image.transformed(by: transform).cropped(to: canvasRect)
    }

    /// The picture with its opacity multiplied by `alpha`.
    private static func faded(_ image: CIImage, alpha: Double) -> CIImage {
        if alpha >= 0.999 { return image }
        let value = CGFloat(max(alpha, 0))
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: value)
        ])
    }

    /// The same frame scaled to cover the canvas, blurred (about 4 percent of the shorter side) and
    /// darkened by a quarter. Worked out at a quarter of the size, which looks the same and costs far less.
    private static func blurredBackground(from image: CIImage, canvasRect: CGRect) -> CIImage {
        let width = image.extent.width
        let height = image.extent.height
        guard width >= 1, height >= 1 else {
            return CIImage(color: blackColor).cropped(to: canvasRect)
        }
        let shrink: CGFloat = 0.25
        let smallW = canvasRect.width * shrink
        let smallH = canvasRect.height * shrink
        // A little larger than needed, so the clamped edge pixels lie outside the canvas.
        let cover = max(smallW / width, smallH / height) * 1.04
        let offsetX = (smallW - width * cover) / 2
        let offsetY = (smallH - height * cover) / 2
        let small = image.transformed(by: CGAffineTransform(scaleX: cover, y: cover)
            .concatenating(CGAffineTransform(translationX: offsetX, y: offsetY)))
        let radius = Double(min(canvasRect.width, canvasRect.height) * 0.04 * shrink)
        let blurred = small
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
        let enlarged = blurred
            .transformed(by: CGAffineTransform(scaleX: 1 / shrink, y: 1 / shrink))
            .cropped(to: canvasRect)
        return enlarged.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.75, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0.75, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0.75, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)
        ]).cropped(to: canvasRect)
    }
}
