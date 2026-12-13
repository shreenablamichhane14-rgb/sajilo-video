# Sajilo Video: engine contract

Sajilo Video is an iPhone video editor for an older person: record or pick videos and photos, make
simple edits with very large buttons, save the result. Several agents write it at the same time.
This file fixes the names and behaviour that the parts share. Follow the signatures exactly:
other files are being written against them right now and nobody can compile locally.

## Ground rules (every agent)
- There is NO Swift compiler on this PC. The only compiler is a GitHub macOS runner and every round
  trip costs about 8 minutes. So: write conservative, boring Swift. Before you finish, re-read every
  file you wrote and check each call against this contract, against `ios/Sources/Core/Models.swift`
  and against the real Apple API signature. Prefer an API you are sure of over a clever one.
- Swift 5 language mode (`SWIFT_VERSION 5.0`), Xcode 26 SDK, deployment target **iOS 16.0**.
  Use only APIs available on iOS 16.0 (no `@Observable`, no `ContentUnavailableView`, no two-parameter
  `onChange`, no `AVAssetExportSession.export(to:as:)`, no iOS 17+ symbols). Deprecation warnings are fine.
- Apple frameworks only. No Swift packages, no CocoaPods.
- Write only the files you were given. Do not edit `Models.swift` or another agent's files; if a
  contract point is impossible, do the nearest sensible thing and say so in your final report.
- No git commands, no network pushes. Do not start the simulator (there is none).
- No personal names, emails, phone identifiers or home paths in any file (the repo may go public).
- No em-dashes and no en-dashes in comments or strings. No emojis in code comments.
- Everything is one app module named `Sajilo`. Top-level type names must be unique across the app,
  so keep helper types `private` / `fileprivate` or prefix them with your area.

## Folder layout
```
ios/project.yml                 XcodeGen spec (every file under ios/Sources is compiled or bundled)
ios/Sources/Core/               Models.swift (data model + timeline maths), BuiltInMusicCatalog.swift
ios/Sources/Engine/             rendering, export, thumbnails, media probing   (engine agents)
ios/Sources/App/, Store/, UI/   app shell, saving, screens                      (other agents)
ios/Sources/Resources/          carrier.mp4, tune_*.m4a, sample_* test media, Assets.xcassets
ios/Tests/                      unit tests, hosted in the app, run on the iOS simulator in CI
ios/UITests/                    XCUITest smoke test
```
Resources are copied flat into the app bundle: find them with
`Bundle.main.url(forResource: "carrier", withExtension: "mp4")`.

## Data model
Read `ios/Sources/Core/Models.swift` first. Important points:
- `Project.clips` in order; a `Clip` is a `.video` (trimmed by `trimStart`/`trimEnd`, played at `speed`)
  or a `.photo` (shown for `photoDuration` seconds). `Clip.playDuration` is its length in the result.
- `TimelineLayout(project:)` is the ONLY place that decides when each clip starts, how long the
  transitions are (`transitionIn` / `transitionOut`, 0 when there is none) and the total length.
  Transitions overlap neighbours: clip i+1 starts `transitionOut` seconds before clip i ends.
  The engine must place clips exactly at `segment.start` and never recompute this itself.
- Media files live in one folder per project. Every engine call gets that folder as `mediaFolder: URL`;
  a clip's file is `mediaFolder.appendingPathComponent(clip.fileName)`.
- `MusicTrack` is either `builtInID` (resolve with `BuiltInMusic.url(forID:)`) or `fileName` in the media folder.

## Engine API (exact)

```swift
import AVFoundation
import UIKit

struct RenderOptions {
    /// Pixels of the picture's shorter side.
    var shortSide: CGFloat
    var fps: Int32
    static let preview = RenderOptions(shortSide: 540, fps: 30)
    static func export(_ quality: ExportQuality) -> RenderOptions   // shortSide = quality.shortSide, fps 30
}

enum EngineError: LocalizedError {
    case emptyProject
    case missingMedia(String)      // file name
    case exportFailed(String)
    case cancelled
}

final class BuiltComposition {
    let composition: AVComposition
    let videoComposition: AVVideoComposition
    let audioMix: AVAudioMix?
    let layout: TimelineLayout
    let duration: Double           // seconds of the finished video
    let renderSize: CGSize
    let structureKey: String
    /// A fresh player item for this composition with videoComposition, audioMix and
    /// audioTimePitchAlgorithm (.spectral) already set.
    func makePlayerItem() -> AVPlayerItem
}

enum CompositionBuilder {
    /// Builds everything needed to play or export the project. Throws `EngineError.emptyProject`
    /// when there are no clips. A clip whose file is missing is skipped only if others remain;
    /// when none remain throw `missingMedia`.
    static func build(project: Project, mediaFolder: URL, options: RenderOptions) async throws -> BuiltComposition

    /// A string that changes exactly when the AVComposition's tracks or timing would change:
    /// clip order, file names, kind, trim, speed, photo durations, transition style, canvas format,
    /// music (source, startOffset, loops) and voice-overs (file, start, duration).
    /// It must NOT change for: filter, adjustments, rotation, mirror, fill, background, overlays, volumes.
    /// Pure, synchronous, cheap. `BuiltComposition.structureKey` holds the same value.
    static func structureKey(for project: Project) -> String
}

enum VideoExporter {
    /// Renders the project into an .mp4 at `outputURL` (an existing file is replaced).
    /// `progress` gets 0...1. Honour Task cancellation (cancel the export session, throw `EngineError.cancelled`).
    static func export(project: Project, mediaFolder: URL, quality: ExportQuality, to outputURL: URL,
                       progress: @escaping @MainActor (Double) -> Void) async throws
}

enum MediaProbe {
    /// Describes a video file that is already in the media folder: duration, upright size
    /// (naturalSize with preferredTransform applied), hasAudio. Throws when it has no video track.
    static func videoClip(fileName: String, mediaFolder: URL) async throws -> Clip
    /// Describes a photo file (JPEG, HEIC, PNG) that is already in the media folder (upright size, EXIF applied).
    static func photoClip(fileName: String, mediaFolder: URL) throws -> Clip
    /// Seconds of any audio or video file. 0 when it cannot be read.
    static func duration(of url: URL) async -> Double
    /// Writes the sound of a video (or audio) file into an .m4a at `outputURL`. Throws when there is no sound.
    static func extractAudio(from sourceURL: URL, to outputURL: URL) async throws
}

enum Thumbnailer {
    /// Upright still picture of a clip. Video: at `sourceTime` seconds of the file (nil = its trimStart).
    /// Photo: the photo. Longest side at most `maxPixel`. Memory cached. nil when unreadable.
    static func image(for clip: Clip, mediaFolder: URL, sourceTime: Double? = nil, maxPixel: CGFloat = 320) async -> UIImage?
    /// `count` stills spread evenly over the WHOLE video file (for the trim strip). A photo: the same picture `count` times.
    static func strip(for clip: Clip, mediaFolder: URL, count: Int, maxPixel: CGFloat = 160) async -> [UIImage]
    /// The picture with a filter applied, for the filter chooser tiles. Returns the input when it fails.
    static func apply(filter: FilterKind, to image: UIImage) -> UIImage
    /// One finished frame of the whole project (all effects) at a time of the result. For project covers.
    static func projectFrame(project: Project, mediaFolder: URL, at time: Double, shortSide: CGFloat = 360) async -> UIImage?
}

/// The look of a clip as Core Image work. Shared by the compositor and the thumbnailer.
enum LookRenderer {
    /// Filter first, then the four adjustments. Must return an image with the same extent as the input.
    static func apply(filter: FilterKind, brightness: Double, contrast: Double, saturation: Double, warmth: Double,
                      to image: CIImage) -> CIImage
    static func apply(clip: Clip, to image: CIImage) -> CIImage     // convenience: the clip's own values
    /// One shared CIContext for the whole engine.
    static let context: CIContext
}
```

File ownership inside `ios/Sources/Engine/`:
- render core agent: `RenderTypes.swift` (RenderOptions, EngineError, BuiltComposition), `CompositionBuilder.swift`,
  `FrameCompositor.swift`, `LookRenderer.swift`, `OverlayRenderer.swift`.
- media agent: `VideoExporter.swift`, `MediaProbe.swift`, `Thumbnailer.swift`, and the unit tests `ios/Tests/*.swift`.

## How a frame is made (render core)
One render path for the live preview and for the export: an `AVMutableComposition` plus an
`AVMutableVideoComposition` whose `customVideoCompositorClass` is `FrameCompositor`
(`AVVideoCompositing`), with our own instruction class carrying everything a frame needs as an
immutable snapshot (so the compositor never touches the Project or the main thread).

Tracks (fixed persistent track IDs): video A = 1, video B = 2 (clips alternate, clip index even = A);
clip audio A = 3, B = 4 (same alternation); music = 5; voice-overs = 6 and up (one track is enough
when they do not overlap, otherwise use more).

- Times: convert seconds with ONE helper, `CMTime(value: Int64((seconds * 600).rounded()), timescale: 600)`,
  so neighbouring instructions share identical boundaries. Instructions must tile the whole duration with no
  gap and no overlap, and the last one must reach `composition.duration`. `frameDuration = 1/fps`.
- Clip placement in the tracks: clip i goes at `layout.segments[i].start` for `playDuration`. A video clip:
  insert `trimStart ..< trimEnd` of its video track (and its audio track when `hasAudio`), then
  `scaleTimeRange` to `playDuration` when `speed != 1`. A photo clip: insert `0 ..< photoDuration` of the
  bundled black `carrier.mp4` (60 s long, so no scaling is needed) only so that the timeline has frames there;
  the compositor ignores the carrier frame and draws the photo.
- Photo pixels: load once at build time as an upright `CIImage` (EXIF orientation applied), downscaled so the
  longest side is at most 2 * the render's longest side, and keep it in the instruction.
- Orientation of a video frame: the compositor gets the raw frame (no transform applied). Make it upright with
  pure affine maths from the source track's `preferredTransform` and `naturalSize` (the transform is defined in a
  y-down space, Core Image is y-up):
  `flipSrc = scale(1,-1) then translate(0, naturalH)`; `rect = CGRect(natural).applying(preferred)`;
  `normalize = translate(-rect.minX, -rect.minY)`; `flipOut = scale(1,-1) then translate(0, rect.height)`;
  upright = image.transformed(by: flipSrc . preferred . normalize . flipOut) (applied left to right).
- Then, per clip: the user's `rotation` (quarter turns CLOCKWISE as seen on screen), `mirrored` (left-right flip),
  the look (`LookRenderer.apply(clip:to:)`), then scale to the canvas: `fill == false` scale = min(cw/w, ch/h)
  (whole picture visible), `fill == true` scale = max(...) (cropped), centred.
- Background behind a picture that does not cover the canvas: `.black`, `.white`, or `.blur` = the same frame
  scaled to cover the canvas, Gaussian blur radius about 4 percent of the shorter side (clamp the edges first),
  darkened about 25 percent. Skip the background work when the picture covers the canvas.
- Photos get a slow zoom: scale 1.00 at the start to 1.06 at the end of their time, about the centre.
  Since 1.5 every second photo of a video goes the other way, 1.06 to 1.00. The builder numbers the photos
  from 0 in their order (`RenderLayer.photoIndex`, videos are not counted), so a row of photos does not
  repeat one move, and a photo cut in two keeps its scale at the cut.
- Since 1.5 the opening and closing words of a style stand on a soft dark veil: black at 0.32 at most,
  coming and going over 0.8 s, drawn under every text and sticker (`RenderOverlay.dims`, `veil(at:)`).
  Only a text with `fromTemplate` that shows for at most 6 s asks for it (`OverlayRenderer.veilLongestSeconds`):
  her own texts, stickers and words set to the whole video never darken the picture.
- Since 1.5 a style writes its words at 0.12 of the shorter side on a wide picture (wider than 6:5) and at
  0.085 otherwise (`VideoTemplate.wideWordsSize`, `wordsSize`). Words already on a video keep their size.
- Transitions, for progress p from 0 to 1 over the overlap (outgoing clip A, incoming clip B, both fully
  rendered onto the canvas first): `.dissolve` mix A to B; `.fadeBlack` A fades to black until p = 0.5, then B
  fades in from black; `.slide` B pushes in from the right while A leaves to the left.
- Overlays (`Project.overlays`) are drawn last, over everything, including during transitions. Pre-render each
  overlay ONCE at build time into a transparent `CIImage` (UIKit drawing with `UIGraphicsImageRenderer`,
  `NSAttributedString`, at render resolution, on the main actor) and keep it in the instructions.
  Geometry: font size = `overlay.size * min(canvasW, canvasH)`; text is centred, wraps at 88 percent of the
  canvas width, block centre at (`x * canvasW`, `y * canvasH`) with y measured from the TOP, then nudged so
  the block stays fully inside the canvas. Visible while `overlay.isVisible(at:total:)`, with a 0.2 s fade in
  and out (no fade at the very start or end of the video). Styles: see `TextStyle` in Models.swift (plain,
  outline, boxed, yellow, banner, elegant); `.sticker` overlays are a single emoji drawn plain, no decoration.
  Nepali (Devanagari) text must render: use system fonts (`UIFont.systemFont`, `UIFont(descriptor:)` serif
  design for elegant), never a named Latin-only font.
- Look values (`LookRenderer`): filters use built-in Core Image filters, for example vivid = CIVibrance +
  slight contrast, bright = exposure up a little, warm / cool = CITemperatureAndTint, vintage =
  CIPhotoEffectInstant, sepia = CISepiaTone about 0.8, mono = CIPhotoEffectMono, noir = CIPhotoEffectNoir,
  fade = CIPhotoEffectFade, chrome = CIPhotoEffectChrome. Adjustments (each -1...1): brightness to
  CIColorControls inputBrightness = v * 0.3; contrast to inputContrast = 1 + v * 0.5; saturation to
  inputSaturation = 1 + v; warmth to CITemperatureAndTint (v = 1 clearly warmer, v = -1 clearly cooler).
  Always crop the result back to the input extent.
- Colour: SDR Rec. 709. Set the video composition's colorPrimaries / colorTransferFunction / colorYCbCrMatrix
  to the ITU-R 709 constants. Do not implement `supportsHDRSourceFrames` or `supportsWideColorSourceFrames`,
  so AVFoundation hands HDR iPhone video to the compositor already converted. Ask for
  `kCVPixelFormatType_32BGRA` source and output buffers.
- Sound: clip volume = `clip.volume` (0 is silent, photos have none); across a transition the outgoing clip
  ramps down and the incoming one ramps up over the overlap. Music plays from 0 with `startOffset` skipped,
  repeats to the end when `loops`, at `music.volume`, and fades out over the last 1.5 s. Voice-overs play at
  their `start` at their `volume`. Speed changes keep the pitch (`.spectral`).
- The compositor must be safe when a source frame is missing (draw the background colour, never crash),
  must finish every request exactly once, and must honour `cancelAllPendingVideoCompositionRequests`.

## Addendum: green screen and fun sounds (added after the first engine pass had started)
`Models.swift` gained `Clip.chroma: ChromaKey?`, `Project.soundEffects: [SoundEffect]` and `BuiltInSounds`.
The first engine pass does not know about them; a second pass adds them to the builder and the compositor.

New file `ios/Sources/Engine/ChromaKeyRenderer.swift` (its own agent, no dependency on the other engine files):
```swift
enum ChromaKeyRenderer {
    /// Makes the key colour see-through (premultiplied alpha), with a soft edge. Greys, white, black and skin
    /// tones stay. The result has the same extent as the input. `hue` 0...1, `strength` 0...1.
    static func removeColor(from image: CIImage, hue: Double, strength: Double) -> CIImage
    /// Finds the plain background colour of a picture from its border area: a hue 0...1, or nil when the border
    /// is not mostly one strong colour.
    static func detectHue(in image: UIImage) -> Double?
}
```
Rules for the second pass:
- A clip with `chroma != nil`: after orientation, rotation, mirror and look its key colour is removed
  (`ChromaKeyRenderer.removeColor`), then it is placed by the usual fit / fill rule. BEHIND it, covering the whole
  canvas (scaled to fill, centred) comes its backdrop: the photo `backdropFileName` (loaded once at build time
  like a photo clip), or the video `backdropFileName` (see below), or the plain `backdropColor` (black, white,
  blue = sRGB 0.16 0.45 0.9, pink = sRGB 1.0 0.6 0.75). The project background is not used for such a clip.
  A missing backdrop file falls back to the colour.
- Backdrop videos are picture only (no sound), on their own video tracks: persistent track ID 7 for clips with an
  even index, 8 for an odd index. The backdrop plays at normal speed from its beginning for the clip's play time
  and starts again when it is shorter (insert it repeatedly). Its frames need the same upright orientation maths.
- Fun sounds: every `SoundEffect` whose `BuiltInSounds.url(forID:)` exists plays its whole file from `start`
  (cut at the end of the video) at `volume`, on audio tracks with persistent IDs from 20 up (two sounds that
  overlap in time go on different tracks; reuse a track once it is free). Voice-overs use IDs 6 and 9 to 19.
- `structureKey` additionally changes with: each clip's backdrop VIDEO file name (or none) and every fun sound's
  id and start. It does not change for hue, strength, a backdrop photo or a backdrop colour.
- Test media for it: `sample_green.mp4` (640x360, 3 s: flat bright green with a solid red square in the middle).

## Test media in the app bundle (made by the assets agent)
- `carrier.mp4`: black, 64x64, 60 s, 10 fps, H.264, no audio.
- `sample_landscape.mp4`: 640x360, 4 s, 30 fps, H.264 + AAC 440 Hz tone, moving test pattern, the word TOP near the top.
- `sample_portrait.mov`: stored as 640x360 with a 90 degree rotation tag like an iPhone portrait recording, so it
  DISPLAYS as 360x640; 3 s, AAC 660 Hz tone; the word TOP is near the top when shown upright.
- `sample_photo.jpg`: 1200x900 with the word PHOTO, no EXIF orientation.
- `sample_photo_exif6.jpg`: stored as 1200x900 pixels with EXIF Orientation 6 (the way an iPhone stores a
  portrait photo), so it DISPLAYS as 900x1200 with the words PHOTO TOP upright near the top.
  `MediaProbe.photoClip` must report 900x1200 for it and the renderer must draw it upright.

## Unit tests (media agent, `ios/Tests/`)
Hosted in the app (`@testable import Sajilo`), run on the simulator. They are the smoke test of the engine,
so they must be honest and not flaky:
- timeline maths (starts, overlaps, continuity after a split, index(at:)).
- probe: the portrait sample reports 360x640 and audio; the photo reports 1200x900.
- build + `AVVideoComposition.isValid(for:timeRange:validationDelegate:)` for a project that uses every feature.
- a real export (2 videos + 1 photo, a filter, an adjustment, rotation, text + sticker overlay, music, a
  transition, speed 2x on one clip): the file exists, its duration matches `layout.total` within 0.15 s, it has
  a video and an audio track, its size equals `project.renderSize(shortSide:)`, and a decoded frame from the
  middle is not a flat colour. One export per canvas shape is enough (keep total test time under about 90 s).
- when the environment variable `SHOTS_DIR` is set, also write a few decoded frames as JPEG
  (`engine-<name>.jpg`) and the exported .mp4 files there, so a person can look at them after the CI run.
- print the output file size and pixel size of each export with a `SAJILO-TEST:` prefix.

## Addendum: 1.6, the richer picture (2026-12-13)
The exact names the parts of 1.6 were written against are in `docs/CONTRACT_16.md`. What a frame is now, in order:
1. The clip's upright picture, the owner's rotation and mirror (as before).
2. Green screen (`ChromaKeyRenderer.cutOut`): `ChromaKey.mode` is `color` (one plain colour, now with spill
   removal and a cleaned edge, `ChromaKey.edge`) or `person` (`PersonCutout`: Vision finds the people, no cloth
   needed; the picture comes back unchanged when the phone cannot do it). The backdrop is a picture or video of
   her own, one of the plain colours or ready-made pictures (`ChromaBackdropArt`), or, for `blur`, the clip's
   own picture blurred.
3. The polish engine's correction (`PolishRenderer.correct`), when `Project.polish` is on.
4. The look (`LookRenderer.apply`): the eleven older looks or one of twelve colour grades (`LookGrades`, a
   colour cube each), mixed with the untouched picture by `Clip.filterStrength`; then the four adjustments.
5. Scaled to its place on the canvas (as before).
6. The polish engine's finishing (`PolishRenderer.finish`): a dark clip is cleaned of some noise, every clip
   is sharpened a little. It is done to the picture alone, at the size it is shown, and only then is the
   project background put behind it (sharpened together with black edges, the border of the picture would
   get a bright hairline). A green-screen clip is finished together with its backdrop, which fills the canvas.
7. The clip's moving effect (`EffectRenderer.apply`, `Clip.effect`): falling or rising things
   (`EffectParticles`, drawn for each frame from the time alone) or a change of the picture itself.
8. Two clips in a transition are blended (`TransitionStyle` gained `flash` and `zoom`).
9. The veil, then texts and stickers, each where its `TextOverlay.motion` puts it at this moment
   (`RenderOverlay.placed(at:)`).

The polish engine (`ios/Sources/Engine/PolishRenderer.swift`):
- `PolishAnalyser.tunings(for:mediaFolder:)` measures each FILE once (a photo itself, a video at 15, 50 and
  85 percent of the whole file, 96 pixels on the longer side) and remembers the answer for as long as the app
  runs. Measuring the file, not the part in use, means trimming or cutting never changes how a clip looks.
- `PolishRenderer.tuning(from:)` turns the measurement into six numbers (`PolishTuning`): black point, white
  point, gamma, S-curve, vibrance, and how dim the clip is. The limits are deliberate: whites are stretched 60
  percent of the way and never by more than a quarter, the middle is lifted less the more deep shadow and
  spread the picture has (a night street or a sunset stays dark), a picture that is nearly grey by nature gets
  little extra colour, and the colour of the light is never changed (a guess at it took the warmth out of
  skin and yellow cloth in three of twelve test photographs).
- `PolishRenderer.corrected(red:green:blue:tuning:)` is the pure function; `correct` bakes it into a 32-cube.
  Above the white point the picture rolls off along a parabola that lands exactly on white: nothing is cut.
- `CompositionBuilder.build` puts each clip's tuning into its `RenderLayer.polish` when `Project.polish` is on.
  `structureKey` does not change with it.
- A project made in code starts with `polish` false, and a saved video from before 1.6 decodes as false, so
  old videos look as they did. `ProjectStore.createProject` switches it on for a new video. The switch is in
  the Magic tool (`magic.polish.on`, `magic.polish.off`); "Make it beautiful" switches it on too.
- The numbers were tuned with a numpy prototype on twelve public domain photographs and on damaged copies
  of four of them (darkened, hazed, dulled): `PolishTests` holds a few of its results, so the Swift code and
  the prototype cannot drift apart unnoticed.

`structureKey` does NOT change for: a clip's effect, look strength, a text's motion, the green screen's mode,
edge or backdrop colour, the music's fades, or `Project.polish`.
