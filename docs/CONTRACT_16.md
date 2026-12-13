# Sajilo Video 1.6: contract for the parts built in parallel

Version 1.6 makes the picture side of the app richer: real colour grades, moving effects, styles that
visibly change the video, a cleaner green screen that also works without a cloth, moving texts, and more
control over music and fun sounds. Several agents write it at the same time. This file fixes the names
they share. Read it completely, then `docs/CONTRACT_ENGINE.md` ("Ground rules") and, for a screen,
`docs/CONTRACT_UI.md` (the rules 1 to 7, the glossary in rule 6, "Swift rules that bite").

## Ground rules (every agent)
- There is NO Swift compiler here. CI is the compiler and a round trip costs minutes. Write conservative,
  boring Swift 5 with explicit types. iOS 16.0 APIs only, Apple frameworks only. Before you finish,
  re-read every file you wrote line by line and check each call against the real declaration in this
  repo and against the real Apple API.
- Write ONLY the files in your own list. The groundwork below is finished: do not edit `Models.swift`,
  `EditorViewModel.swift`, `FrameCompositor.swift`, `EditorToolbar.swift`, `ToolPanelHost.swift`,
  `EditorScreen.swift`, `TransitionPanel.swift` or `project.yml`. If you need a change in a file that is
  not yours, do the nearest sensible thing in your own files and say so in your report.
- No git commands. No pushes. No simulator. Nothing is installed on this PC.
- One app module: top-level type names must be unique. Keep helpers `private` / `fileprivate`, or give
  them a prefix of your area.
- The repo is PUBLIC: no names of people, e-mails, device numbers or home paths in any file.
- No em-dashes and no en-dashes anywhere. No emojis in comments (an emoji inside a string literal is fine
  where the feature shows one).
- Saved videos must open in every later version: the new model fields exist already (see below), all with
  defaults. Never rename or remove a field.
- Every change to the project goes through `vm.apply` or its helpers (`updateCurrentClip`, `updateClip`,
  `updateAllClips`, `updateOverlay`, `updateMusic`, ...). Sliders pass a `coalesce:` key.
- Every visible string goes through `T("English", "नेपाली")`, in the words of the glossary. Only `Theme`
  controls, colours and fonts. Nothing that can be tapped is under 60 points tall. A word with every icon.
  Nothing behind a long press, a swipe or a pinch. Every control gets the accessibility identifier named
  here: the automated walk-through finds controls ONLY by identifier. Every identifier that exists today
  stays, with the same behaviour.
- When `SampleSeeder.isUITest` is true the app writes no UserDefaults the real app reads, never asks
  Photos and plays no sound of its own.
- Core Image filter names and input keys are strings: a wrong name or key raises an exception AT RUN TIME
  (the app closes). Use only filters and keys you are sure exist on iOS 16, spelled exactly, and make a
  unit test touch every case of every enum you draw, so CI catches a bad one before a phone does.
- The compositor calls the engine on its own queue, for the preview and for the export at the same time
  if need be: engine code is thread-safe (a lock around any shared cache), uses no UIKit, keeps no state
  from one frame to the next, and is a pure function of its inputs (the preview and the saved video must
  be the same picture). No `Double.random`, no clock.
- Tests: `ios/Tests/`, hosted in the app (`@testable import Sajilo`), run on the simulator. Honest, not
  flaky, quick (a few seconds per file). When the environment variable `SHOTS_DIR` is set, write the
  pictures a person should look at as JPEG into it (see `saveShot` in `EngineTests.swift` and
  `ExtrasTests.swift` for the pattern); name them `gallery-<area>-<name>.jpg`.

## What the groundwork already holds (read `ios/Sources/Core/Models.swift`)
```swift
enum FilterKind { none, vivid, bright, warm, cool, vintage, sepia, mono, noir, fade, chrome,          // as before
                  cinema, golden, sunset, rose, pastel, forest, moonlight, film, drama, dream, festive, retro }  // new
enum TransitionStyle { none, dissolve, fadeBlack, slide, flash, zoom }       // flash and zoom are new and already drawn
enum EffectKind { none,
                  sparkles, hearts, confetti, petals, snow, bokeh, balloons, fireworks, bubbles, butterflies,   // hasParticles == true
                  lightLeak, glow, oldFilm, vhs, pulse, slowZoom, comic, cinemaBars }                           // hasParticles == false
enum OverlayMotion { none, pop, rise, drop, float, pulse, swing }
enum ChromaMode { color, person }
enum ChromaBackdropColor { black, white, blue, pink, sky, sunset, studio, stage, garden, blur }
struct Clip        { ... var filterStrength: Double /* 0...1, default 1 */; var effect: EffectKind /* default .none */ }
struct ChromaKey   { ... var mode: ChromaMode /* default .color */; var edge: Double /* 0...1, default ChromaKey.defaultEdge = 0.3 */ }
struct TextOverlay { ... var motion: OverlayMotion /* default .none, last parameter of its init */ }
struct MusicTrack  { ... var fadeIn: Double /* seconds, default 0 */; var fadeOut: Double /* seconds, default MusicTrack.defaultFadeOut = 1.5 */ }
```
All are `String` enums that are `Codable, CaseIterable, Identifiable`. `Project.sanitize()` clamps
`filterStrength` and `edge` to 0...1 and the two fades to 0...10.

`EditorTool.visual` is the new tool "Effects" / "इफेक्ट" (`tool.visual`, after Look in the tool row);
`ToolPanelHost` shows `VisualEffectsPanel(vm:)` for it. `EditorTool.effects` is still the fun sounds tool.

`FrameCompositor` already calls these, exactly so. Each must exist with exactly this signature:
```swift
// EffectRenderer.swift
enum EffectRenderer {
    /// `picture` is one clip already drawn onto the whole canvas: opaque, its extent is `canvasRect`
    /// (origin zero). Returns that picture with the effect, same rectangle. `time` is the second of the
    /// finished video; the clip shows from `clipStart` for `clipDuration` seconds. Never fails: a problem
    /// gives the picture back unchanged.
    static func apply(_ effect: EffectKind, to picture: CIImage, canvasRect: CGRect, time: Double,
                      clipStart: Double, clipDuration: Double) -> CIImage
    /// A moment at which the effect looks typical, for the still on its button.
    static func posterTime(for effect: EffectKind) -> Double
}
// EffectParticles.swift
enum EffectParticles {
    /// The moving things of `effect` at `time` as a see-through picture (premultiplied alpha) whose
    /// extent is exactly `canvasRect`, or nil when this effect has none (`hasParticles == false`).
    static func layer(for effect: EffectKind, canvasRect: CGRect, time: Double) -> CIImage?
    static func posterTime(for effect: EffectKind) -> Double
}
// ChromaKeyRenderer.swift
enum ChromaKeyRenderer {
    static func removeColor(from image: CIImage, hue: Double, strength: Double,
                            edge: Double = ChromaKey.defaultEdge) -> CIImage      // the three-argument call must still compile
    /// What the compositor calls. `.color`: removeColor with the key's hue, strength and edge.
    /// `.person`: `PersonCutout.cutOut`. Same extent as the input, premultiplied alpha.
    static func cutOut(_ image: CIImage, key: ChromaKey) -> CIImage
    static func detectHue(in image: UIImage) -> Double?                           // as before
}
// PersonCutout.swift
enum PersonCutout {
    /// Everything but the people becomes see-through. The picture UNCHANGED when the phone cannot do it.
    static func cutOut(_ image: CIImage, edge: Double) -> CIImage
}
// ChromaBackdropArt.swift
enum ChromaBackdropArt {
    /// The plain colour or ready-made picture behind a green-screen clip: opaque, exactly `canvasRect`.
    /// `.blur` is drawn by the compositor from the clip's own picture; here it gives black.
    static func image(for color: ChromaBackdropColor, canvasRect: CGRect) -> CIImage
}
// OverlayRenderer.swift
struct RenderOverlay {
    ...                                   // as before
    var motion: OverlayMotion = .none     // new, filled by renderAll from TextOverlay.motion
    /// `image` as it stands at `time` (seconds of the finished video): moved, turned or scaled by `motion`.
    /// For `.none` it returns `image` itself.
    func placed(at time: Double) -> CIImage
}
// LookRenderer.swift
enum LookRenderer {
    static func apply(filter: FilterKind, brightness: Double, contrast: Double, saturation: Double, warmth: Double,
                      strength: Double = 1, to image: CIImage) -> CIImage         // existing calls without strength must still compile
    static func apply(clip: Clip, to image: CIImage) -> CIImage                   // uses clip.filterStrength
    static let context: CIContext                                                 // as before
}
```
`CompositionBuilder.structureKey` must NOT change for any new look value: effect, look strength, text
motion, chroma mode or edge, backdrop colour, music fades. Those are swapped into the running preview
in place.

## Who writes what
| Part | Files (yours alone) |
|---|---|
| Looks | `Engine/LookRenderer.swift`, new `Engine/LookGrades.swift`, `UI/Panels/Clip/FilterPanel.swift`, new `Tests/LookTests.swift` |
| Picture effects | new `Engine/EffectRenderer.swift`, new `Tests/EffectTests.swift` |
| Moving things | new `Engine/EffectParticles.swift`, new `Tests/ParticleTests.swift` |
| Effects screen | new `UI/Panels/Clip/VisualEffectsPanel.swift` |
| Green screen | `Engine/ChromaKeyRenderer.swift`, new `Engine/PersonCutout.swift`, new `Engine/ChromaBackdropArt.swift`, `UI/Panels/Extra/GreenScreenPanel.swift`, `Tests/ChromaKeyTests.swift` |
| Sound | `Engine/CompositionBuilder.swift`, `UI/Panels/Sound/MusicPanel.swift`, `UI/Panels/Extra/EffectsPanel.swift`, new `Tests/AudioFadeTests.swift` |
| New fun sounds | `tools/make_sfx.py`, new `ios/Sources/Resources/sfx_*.m4a`, `Core/BuiltInSoundCatalog.swift`, `CREDITS.md`, `tools/make_media.sh` |
| Styles | `Core/Templates.swift`, `UI/Panels/Project/TemplatePanel.swift`, `UI/Editor/StartOfferView.swift`, `Engine/AutoDirector.swift`, `Tests/TemplateTests.swift`, `Tests/DelightTests.swift` |
| Moving texts | `Engine/OverlayRenderer.swift`, `UI/Panels/Project/TextPanel.swift`, the sticker panel file, new `Tests/OverlayMotionTests.swift` |
| Walk-through and words | `ios/UITests/SmokeUITests.swift`, `docs/CONTRACT_UI.md`, the Help screen file |

(Paths are under `ios/Sources/` and `ios/Tests/` unless they start with another folder.)
`TemplatePreview.playFromStart(vm)` in `TemplatePanel.swift` keeps its name and meaning: other panels call it.

## New controls and their identifiers
The walk-through is written at the same time as the screens, from this list. Build exactly these.

Look (`FilterPanel`): the looks are a grid in a vertical `ScrollView` (three in a row), each tile her own
clip's picture in that look with its name under it, `filter.<raw>` for every `FilterKind` (`filter.none`
first, then the new grades, then the older looks). Under the grid, visible whenever the clip's look is not
`none`: a `StepSlider` "How strong" with id `filter.strength` (so `filter.strength.minus` and
`filter.strength.plus`), 0 to 100 percent in steps of 5. `filter.all` ("Use for all clips") copies the look
and its strength to every clip.

Effects (`VisualEffectsPanel`, tool `visual`): a grid in a vertical `ScrollView` (three in a row), each tile
the clip's picture with the effect on it and its name, `visual.<raw>` for every `EffectKind`
(`visual.none` first). A tap sets the effect on the clip under the playhead and plays that clip from its
start, so she sees it move. `visual.all` ("Use for all clips") is always visible under the grid.

Green screen (`GreenScreenPanel`): everything as before, plus, visible whenever the green screen is on:
two choices `green.mode.color` and `green.mode.person` (a cloth or wall of one colour, or no cloth: the
phone finds the person); a `StepSlider` "Clean the edge" with id `green.edge` (`green.edge.minus`,
`green.edge.plus`); a backdrop choice `green.bg.<raw>` for every `ChromaBackdropColor` (`green.bg.blur`
only in person mode). In person mode the colour controls (`green.auto`, `green.color.*`,
`green.strength`) are hidden.

Music (`MusicPanel`), in the card of the song in use: "Where the song starts" with two buttons
`music.start.minus` and `music.start.plus` (5 seconds a press) and the place as text `music.start.value`;
a choice `music.softStart` (the song comes in softly over 2 seconds, or at once).

Fun sounds (`EffectsPanel`): every placed sound `sfx.item.<i>` gets four buttons: `sfx.earlier.<i>` and
`sfx.later.<i>` (half a second a press), `sfx.quieter.<i>` and `sfx.louder.<i>` (one tenth a press).
`sfx.delete.<i>` and the slider `sfx.volume` (all sounds at once) stay.

Text (`TextPanel`): for the chosen text a row "How it moves" with `text.motion.<raw>` for every
`OverlayMotion`. Sticker panel: the same for the chosen sticker, `sticker.motion.<raw>`.

Blend: `transition.flash` and `transition.zoom` exist already.

Styles: every style keeps `template.<id>` and `offer.template.<id>`; the new styles are `love`,
`memories` and `party`. Added after the first build (build 8): `VideoTemplate.earlierLooks` holds the
look each style gave before 1.6, and `isOwnLook` counts it as the style's own, so changing or removing a
style on a video saved before 1.6 also replaces that old look. A look she chose herself still stays.

Magic (`MagicPanel`, written by the maintainer while the parts were being built, do not change it): a
card "Clear, bright picture" with two choices, `magic.polish.on` ("Yes, make it clear") and
`magic.polish.off` ("No, leave it as it is"). They switch `Project.polish`, the polish engine
(`ios/Sources/Engine/PolishRenderer.swift`, also the maintainer's: every clip is measured once, a dark,
hazy or dull one is corrected, every frame is sharpened a little). A new video has it on, the test's
sample video too. The walk-through taps `magic.polish.off`, photographs the Magic panel, then taps
`magic.polish.on` again, before it goes on to `magic.apply`. No other part reads or writes `Project.polish`.

## Report
End with: the files you wrote or changed, what each new thing does in one line, every identifier you
added, anything in this contract you could not follow and what you did instead, and every place where
you are not sure the code compiles or behaves (file and line), so it can be looked at before CI.
