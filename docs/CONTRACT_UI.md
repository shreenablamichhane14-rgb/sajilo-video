# Sajilo Video: screens contract

Read `docs/CONTRACT_ENGINE.md` first: its "Ground rules" apply to you too (no compiler here, iOS 16.0 APIs
only, Swift 5 mode, Apple frameworks only, write only your own files, unique top-level type names, no git).
Its "Engine API" section lists the engine calls you may use (`Thumbnailer`, `MediaProbe`, `VideoExporter`, ...).

Then read these finished files completely. They are the code you build on, do not change them:
- `ios/Sources/Core/Models.swift`           Project, Clip, TextOverlay, MusicTrack, VoiceOver, TimelineLayout, BuiltInMusic
- `ios/Sources/UI/Theme.swift`              colours, fonts, BigButton, ToolButton, ChoiceChip, RoundIconButton, StepSlider, PanelScaffold, LoadingOverlay, Haptics, TimeText
- `ios/Sources/App/AppSettings.swift`       language and `T(english, nepali)`
- `ios/Sources/App/EditorViewModel.swift`   EditorViewModel, EditorTool, PlaybackClock
- `ios/Sources/Store/ProjectStore.swift`    ProjectStore
- `ios/Sources/App/SajiloApp.swift`         app entry, AppRouter, RootView, SampleSeeder

## Who uses this app
A grandmother who has never edited a video. Her child is building it for her. She either records a
video or picks videos and photos from her gallery, makes a few simple changes, and saves it to Photos to
share with family. If she is ever unsure what to press, the app has failed. So:

1. Big and calm. Use only `Theme` fonts and colours. Nothing that can be tapped is under 60 points tall.
   Leave air between controls so a shaky finger cannot hit the wrong one.
2. Words, not riddles. Every icon has a word with it. Use everyday words, never editor jargon
   ("Shorten" not "Trim", "Cut in two" not "Split", "Look" not "Filter"/"LUT").
3. Nothing hidden. No long-press, no swipe-to-delete, no pinch, no double tap, no context menus.
   Everything is a visible button. Dragging is allowed only where a plus / minus button does the same job.
4. Nothing scary. Every change shows at once in the preview and can be undone with the Undo button, so
   panels need no Cancel. Deleting asks first, in one plain sentence with two big answers.
5. One line of help at the top of each panel (`PanelScaffold(hint:)`) saying what to do in plain words.
6. Two languages. EVERY visible string goes through `T("English", "नेपाली")`. Nepali: simple, warm,
   everyday spoken words in Devanagari with polite "-नुहोस्" forms, the way one would explain it to one's
   mother; keep words she already uses for the phone ("भिडियो", "फोटो", "सेभ"). Numbers stay as 0-9.
   The glossary (2026-12-12, after the wording review: one thing has one word on every screen):
   Undo फिर्ता; Redo फेरि; Play चलाउनुहोस्; Stop रोक्नुहोस्; Listen सुन्नुहोस्; Done भयो; Finished सकियो;
   Back फर्कनुहोस्; Close बन्द गर्नुहोस्; OK हुन्छ; Try again फेरि गर्नुहोस्; Save सेभ; Share पठाउनुहोस्;
   Photos ग्यालरी; Record a video भिडियो खिच्नुहोस्; record a voice रेकर्ड, a take रेकर्डिङ; Add थप्नुहोस्;
   Choose छान्नुहोस्; Press थिच्नुहोस्; Drag तान्नुहोस्; Move सार्नुहोस्; one piece of the video टुक्रा
   (never भिडियो, which is the whole saved video); part भाग; whole video पूरै भिडियो;
   Delete (a piece, a recording, a saved video) मेट्नुहोस्; Remove (text, sticker, sound, music) हटाउनुहोस्;
   earlier अघि or पहिले; later पछि (time is never अगाडि / पछाडि); behind the picture पछाडि;
   Music गीत; tune धुन; Sound आवाज; My voice मेरो आवाज; loudness आवाज कति ठूलो; Text अक्षर;
   the picture of the video तस्बिर; a sticker or tile picture चित्र; a slider is "सेतो डल्लो" (what she sees);
   seconds सेकेन्ड (written out); Styles सजावट; Start सुरु; End अन्त्य; More अरू; Less कम; More (amount) बढी;
   पर्दा only in हरियो पर्दा. Things said about Undo never use the word फेरि (that is the Redo button).
   Colour rule: solid red only on a "Yes, delete" answer; a delete that asks first or that Undo takes back is
   `QuietDangerButton` (grey with red words). Green means done: Done, Save, Finished. Red or orange or green
   buttons carry black words (`Theme.onAccent`), red words on dark use `Theme.dangerText`.
7. No dead ends: slow work shows `LoadingOverlay` with words; a failure says what happened and what to press.

## Swift rules that bite (read twice)
- Views observe the view model with `@ObservedObject var vm: EditorViewModel`. The live playhead is NOT
  published by the view model: a view that shows the time must hold `@ObservedObject var clock: PlaybackClock`
  (pass `vm.clock`). Put such views in their own small `struct` so the rest does not redraw 20 times a second.
- Change the project ONLY through `vm.apply`, `vm.updateCurrentClip`, `vm.updateClip`, `vm.updateAllClips`,
  `vm.updateOverlay`, `vm.updateMusic` and the other helpers. Sliders and drags pass a `coalesce:` key so
  one drag is one Undo step. For a slider use a `Binding(get:set:)` that reads from `vm.project` and writes
  through the helper. Changes that alter timing (trim, speed, photo seconds) rebuild the player, so send them
  when a drag ENDS or from buttons, not on every drag tick.
- A closure handed to a system API that calls back later (AVFoundation completion handlers, NotificationCenter,
  Timer, DispatchQueue, PHPhotoLibrary, UIKit delegates on other queues) must hop with
  `Task { @MainActor in ... }` before touching the view model or view state.
- iOS 16.0 only: `onChange(of:) { newValue in }` (one parameter), `NavigationStack`, `PhotosPicker`,
  `ShareLink`, `.presentationDetents`, `.scrollIndicators(.hidden)` are fine. `@Observable`,
  `ContentUnavailableView`, `.onChange` with two parameters, `.symbolEffect`, `.scrollPosition`,
  `.containerRelativeFrame`, `.sensoryFeedback`, `.scrollTargetBehavior` do not exist on iOS 16: do not use them.
- SF Symbols: only names that exist since iOS 14/15 (for example scissors, wand.and.stars, textformat,
  music.note, camera.filters, speedometer, speaker.wave.2.fill, speaker.slash.fill, face.smiling,
  slider.horizontal.3, rotate.right, aspectratio, square.on.square, mic.fill, arrow.left.arrow.right, trash,
  plus, minus, play.fill, pause.fill, arrow.uturn.backward, arrow.uturn.forward, square.and.arrow.down,
  square.and.arrow.up, house.fill, checkmark, xmark, photo.on.rectangle, video.fill, questionmark.circle,
  globe, chevron.left, chevron.right, tortoise.fill, hare.fill, sparkles, timer, stop.fill, arrow.left,
  arrow.right, crop, bell.fill, person.crop.rectangle.fill, sun.max.fill, circle.lefthalf.filled, drop.fill, thermometer). A wrong name compiles
  but shows nothing.
- Give every control the accessibility identifier listed below (`id:` parameter of the Theme controls, or
  `.accessibilityIdentifier`). The automated smoke test finds controls ONLY by these identifiers.
- The app is portrait only, dark, iPhone only. Lay out for a 375 point wide screen and up; test your layout
  in your head at 375 x 667 (small) and 430 x 932 (large). Long Nepali strings must wrap or shrink
  (`.minimumScaleFactor`, `.lineLimit(2)`), never truncate to "...".

## The pieces and who writes them

Every panel is `struct <Name>Panel: View` with exactly `init(vm: EditorViewModel)`, built inside
`PanelScaffold(title:hint:onDone:)` whose `onDone` calls `vm.closeTool()`. A panel is shown under the
preview in a box about 300 to 360 points tall and as wide as the screen; put anything taller in a
vertical `ScrollView`. The preview above it stays visible and live.
The clip tools work on `vm.currentClip` (the clip under the playhead); it can be nil (show one line of text).

### A. Home and getting media in  (`ios/Sources/UI/Home/`)
- `HomeView.swift`: `struct HomeView: View` (no parameters; `@EnvironmentObject` ProjectStore, AppRouter, AppSettings).
  Top: the name "Sajilo Video", a language button `home.language` (shows the OTHER language's name, "नेपाली" or
  "English", and switches `settings.language`), a help button `home.help` that opens `HelpView` as a sheet.
  Then two very large buttons that fill the width: "Record a video" `home.record` and "Choose from Photos"
  `home.pick`. Then "My videos": one big card per project in `store.projects` (cover picture from
  `Thumbnailer.projectFrame`, name, length, clip count), the whole card opens it (`home.project.<index>`,
  index from 0) and each card has a visible "Delete" button `home.project.<index>.delete` that asks first.
  Record: when `CameraPicker.isAvailable` is false say kindly that this phone has no camera. A new recording
  or a new pick creates a project with `store.createProject()`, imports with `MediaImporter`, sets
  `project.clips`, `store.save(project)`, then `router.open(project.id)`. If nothing could be imported delete
  the empty project again and say so. While importing show `LoadingOverlay` ("Getting your videos ready 2 of 5").
  After 20 seconds of waiting for picked items the overlay adds a line about iCloud and a "Stop" button
  `loading.stop`: what already came in is kept and opens, with nothing in yet the new video is removed again
  (since 1.3). Up to 60 items can be picked. Each card also says how much room the video takes on the phone.
  Since 1.4 a card comes up with its picture: the cover is kept beside the project (`cover.jpg` in the
  project's own folder, `Thumbnailer.keptCover`, `coverIsCurrent`, `keepCover`) and is made again only after
  the video was changed. Since 1.5 the header shows the app's sign (`Image("LaunchLogo")`) and a greeting
  `home.greeting` (time of day, and how many videos she has made); the empty state has an icon.
- `WelcomeView.swift` (since 1.4): shown once by `RootView` while `AppSettings.needsWelcome` is true (no
  language stored yet; never in the automated test and never with a `-language` launch argument). Two very
  large buttons, "नेपाली" `welcome.nepali` and "English" `welcome.english`, call `settings.choose(_:)`. This
  is the one page whose words do not go through `T`: no language is chosen yet, so both are shown.
- `MediaImporter.swift` (exact API, other agents call it; since 1.3 `importPicked` also takes
  `onEach: ((Clip) -> Void)?` and fills `arrived`; since 1.4 it fetches three items at a time, and both the
  returned array and `arrived` keep the picked order):
  ```swift
  struct ImportedSound { let fileName: String; let duration: Double; let title: String }

  @MainActor final class MediaImporter: ObservableObject {
      @Published private(set) var isWorking: Bool
      @Published private(set) var done: Int
      @Published private(set) var total: Int
      init()
      /// Copies picked videos and photos into the project's media folder (ProjectStore.newMediaFile) and
      /// describes them with MediaProbe. Keeps the picked order. Items that fail are skipped.
      func importPicked(_ items: [PhotosPickerItem], projectID: UUID) async -> [Clip]
      /// Moves a just-recorded video file into the media folder. Empty array when it fails.
      func importRecording(at url: URL, projectID: UUID) async -> [Clip]
      /// Copies a sound file chosen in the Files app (security-scoped URL) into the media folder.
      func importAudioFile(at url: URL, projectID: UUID) async -> ImportedSound?
      /// Takes the sound out of a video picked from Photos (MediaProbe.extractAudio) into the media folder.
      func importSound(fromVideo item: PhotosPickerItem, projectID: UUID) async -> ImportedSound?
  }
  ```
  Videos from the picker: a `Transferable` struct with `FileRepresentation(contentType: .movie)` whose
  `importing:` closure copies `received.file` to a temporary file and returns it (the received file is deleted
  when the closure returns). Photos: `item.loadTransferable(type: Data.self)` written with the extension from
  `item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"`. An item is a video when one of its
  `supportedContentTypes` conforms to `.movie`. Use `PhotosPicker(selection:maxSelectionCount:selectionBehavior:matching:preferredItemEncoding:)`
  with `.ordered`, `.any(of: [.videos, .images])` and `.current` (no re-encoding, much faster).
- `CameraPicker.swift`: `struct CameraPicker: UIViewControllerRepresentable` with `init(onFinish: @escaping (URL?) -> Void)`
  and `static var isAvailable: Bool`. A `UIImagePickerController` with `sourceType = .camera`,
  `mediaTypes = ["public.movie"]`, `cameraCaptureMode = .video`, `videoQuality = .typeHigh`; present it with
  `.fullScreenCover` and `.ignoresSafeArea()`. `onFinish(nil)` on cancel.
- `AddMediaSheet.swift`: `struct AddMediaSheet: View` with `init(projectID: UUID, onDone: @escaping ([Clip]) -> Void)`.
  Shown by the editor to add more: a title, two big buttons "Record a video" `add.record` and "Choose from
  Photos" `add.pick`, and "Cancel" `add.cancel`. It imports (with `LoadingOverlay`) and calls `onDone(clips)`
  once (`[]` on cancel); the editor dismisses it.
- `HelpView.swift`: `struct HelpView: View` (no parameters; has its own big "Close" button `help.close`). "How to
  make a video" in five short numbered steps with big icons, then "About": the app's version and the credits of
  the built-in music (`BuiltInMusic.all`, title and `credit`; the licence requires this).

### B. The editor screen  (`ios/Sources/UI/Editor/`)
- `EditorScreen.swift`: `struct EditorScreen: View` with exactly `init(project: Project)` and
  `@StateObject private var vm: EditorViewModel` created as
  `_vm = StateObject(wrappedValue: EditorViewModel(project: project))` (pass the expression itself: it is an
  autoclosure and must run only once). `@EnvironmentObject` AppRouter.
  From the top: a bar with "Home" `editor.back` (calls `vm.shutdown()` then `router.closeEditor()`), "Undo"
  `editor.undo`, "Redo" `editor.redo` (greyed out when nothing to undo / redo) and a green "Save video"
  `editor.save`; the preview, as large as the space allows, with the finished video's aspect
  (`vm.renderSize`) on black, tap = play / pause, identifier `editor.preview`, a small spinner while
  `vm.isBuilding` (since 1.4 only after 0.4 s in which no new picture came, and a preview build that has
  started is never thrown away: a change of look is swapped into the player in place, so the picture follows
  a slider while the finger moves); a transport row with a big play / pause button `editor.play`, the time as "0:04 / 0:32"
  and a time slider `editor.scrubber` (`vm.beginScrub()`, `vm.scrub(to:)`, `vm.endScrub()`).
  Under that, when `vm.activeTool == nil`: the film strip and the tool row. Otherwise: the open panel
  (`ToolPanelHost`), which takes the film strip's and tool row's place.
  A project without clips shows one big "Add a video" button `editor.addFirst` instead of preview and tools.
  It presents `AddMediaSheet` (from `editor.add`, then `vm.appendClips`), `ExportFlowView` as a
  `.fullScreenCover` (from `editor.save`, after `vm.pause()`), and an alert for `vm.errorMessage`.
  When the app goes to the background: `vm.pause()` and `vm.saveNow()`.
- `PlayerSurface.swift`: a `UIViewRepresentable` over an `AVPlayerLayer` (`videoGravity = .resizeAspect`) for
  `vm.player`. While the text or sticker panel is open and `vm.selectedOverlayID` is set, dragging on the
  preview moves that overlay (`vm.updateOverlay(id, coalesce: "overlay.move") { $0.x = ...; $0.y = ... }`
  with x and y as fractions of the video picture, y from the top).
- `FilmstripView.swift`: a horizontal row of large clip cards (about 76 points high, picture from
  `Thumbnailer.image`, the clip's length on it, a small photo or video icon), identifier `clip.<index>`; the
  clip under the playhead (`vm.currentClipID`) has a thick orange border and the row scrolls to keep it
  visible; tapping a card calls `vm.selectClip`. At the end a big plus card "Add" `editor.add`.
- `EditorToolbar.swift`: one horizontally scrolling row of `ToolButton`s, identifiers `tool.<EditorTool rawValue>`,
  in this order and with these words, then a red "Delete" `tool.delete` (asks first, then `vm.deleteClip`):
  magic "Magic"/"जादु" wand.and.stars; trim "Shorten"/"छोटो" timer; split "Cut"/"काट्ने" scissors;
  text "Text"/"अक्षर" textformat; music "Music"/"गीत" music.note; effects "Fun sounds"/"रमाइलो आवाज" bell.fill; filter "Look"/"रङ" camera.filters;
  speed "Speed"/"गति" speedometer; volume "Sound"/"आवाज" speaker.wave.2.fill; sticker "Sticker"/"स्टिकर"
  face.smiling; adjust "Light"/"उज्यालो" sun.max.fill; rotate "Turn"/"घुमाउने" rotate.right;
  format "Shape"/"आकार" aspectratio; transition "Blend"/"मिसाउने" square.on.square; greenScreen "Green screen"/"हरियो पर्दा" person.crop.rectangle.fill; voice "My voice"/"मेरो आवाज"
  mic.fill; arrange "Order"/"अघि पछि" arrow.left.arrow.right. A button opens its panel with `vm.openTool(_:)`.
  Show a hint that the row scrolls (the last visible button is cut off on purpose, or a small arrow).
- `ToolPanelHost.swift`: `struct ToolPanelHost: View` with `init(vm: EditorViewModel, tool: EditorTool)`: a
  `switch` over every `EditorTool` returning the panel views named in C, D, E and G below (`.effects` is `EffectsPanel`, `.greenScreen` is `GreenScreenPanel`).

### C. Panels for one clip  (`ios/Sources/UI/Panels/Clip/`), one file each
- `TrimPanel` "Shorten": a strip of stills of the WHOLE clip (`Thumbnailer.strip`) with the kept part bright
  and the cut parts dark, two big handles that can be dragged, and under it for each end a row "Start: 0:02.5"
  with minus / plus buttons that move it by 0.5 s: `trim.start.minus`, `trim.start.plus`, `trim.end.minus`,
  `trim.end.plus`. A "Play this part" button `trim.play` (`vm.play(from:to:)` over the clip's segment).
  Shows the new length. For a photo it instead asks "How long should this photo stay?" with choices
  2, 3, 4, 5, 8 seconds: `photo.seconds.2` ... `photo.seconds.8`.
- `SplitPanel` "Cut": at the place of the slider three big buttons: "Remove everything before here"
  `split.removeBefore` and "Remove everything after here" `split.removeAfter`
  (`vm.removePartOfCurrentClip(beforePlayhead:)`), and "Only cut in two here" `split.cut`
  (`vm.splitAtPlayhead()`). Too close to the clip's edge: a kind line. Added after the first real use: taking
  the start or the end off is what she wants nine times out of ten, and it needs no handles.
- `SpeedPanel` "Speed": four big choices `speed.slow` (0.5), `speed.normal` (1), `speed.fast` (1.5),
  `speed.faster` (2) with tortoise / hare icons; says the new length.
- `VolumePanel` "Sound": a `StepSlider` `volume.slider` for this clip's sound (0 to 200 percent), a big
  "No sound" toggle button `volume.mute`, and "Same for all clips" `volume.all`.
- `FilterPanel` "Look": a horizontally scrolling row of large tiles (about 84 x 110), each a small still of
  the current clip with that look (`Thumbnailer.image` then `Thumbnailer.apply(filter:to:)`, made off the main
  thread once per clip) and its name: `filter.<FilterKind rawValue>`; the chosen one has an orange border;
  "Use for all clips" `filter.all`.
- `AdjustPanel` "Light and colour": four `StepSlider`s from -1 to 1: `adjust.brightness`, `adjust.contrast`,
  `adjust.saturation` ("Colour"), `adjust.warmth` ("Warm / cool"), and "Back to normal" `adjust.reset`.
- `RotatePanel` "Turn": "Turn" `rotate.turn` (a quarter turn clockwise), "Mirror" `rotate.mirror`, and two
  choices "Show all of it" `rotate.fit` / "Fill the screen" `rotate.fill`.
- `ArrangePanel` "Order": "Move earlier" `arrange.earlier`, "Move later" `arrange.later`, "Make a copy"
  `arrange.copy`, "Delete this clip" `arrange.delete` (asks first); says "Clip 2 of 5".

### D. Panels for the whole video  (`ios/Sources/UI/Panels/Project/`), one file each
- `TextPanel` "Text": lists the texts already on the video (`text.item.<index>`, tap to choose) and a big
  "Add text" `text.add` (adds a `TextOverlay` starting at 0 for the whole video and selects it). For the chosen
  text: a large text field `text.field`, the six styles as tiles `text.style.<TextStyle rawValue>`, position
  buttons "Top" `text.pos.top` (y 0.14) / "Middle" `text.pos.middle` (0.5) / "Bottom" `text.pos.bottom` (0.84) plus
  the line "or drag it on the video", size `text.size.minus` / `text.size.plus`, when: "Whole video"
  `text.when.whole` (start 0, duration nil) / "Only this clip" `text.when.clip` (the current segment's start and
  duration), and "Delete this text" `text.delete`. Only overlays with `kind == .text`.
- `StickerPanel` "Sticker": a grid of large emoji buttons (about 40 well-chosen ones: hearts, flowers, faces,
  celebration, namaste, diya lamp, cake ...), `sticker.<index>`; tapping one adds a `.sticker` overlay
  (size 0.2, centre) and selects it; for the selected sticker: bigger / smaller `sticker.size.plus` /
  `sticker.size.minus`, "Only this clip" / "Whole video" as in text, "Delete" `sticker.delete`.
- `FormatPanel` "Shape": five big cards with a drawn outline of the shape and where it is used: `format.original`
  "As recorded", `format.vertical` "Tall (TikTok, Reels)", `format.square` "Square", `format.wide` "Wide (TV,
  YouTube)", `format.portrait45` "Facebook, Instagram"; and the edge filling: `format.bg.blur` "Soft",
  `format.bg.black` "Black", `format.bg.white` "White".
- `TransitionPanel` "Blend": how one clip changes into the next: `transition.none` "Straight",
  `transition.dissolve` "Soft fade", `transition.fadeBlack` "Through black", `transition.slide` "Slide"; with
  fewer than two clips say that it needs two clips. A "Show me" button `transition.play` plays across the first join.
- `MagicPanel` "Magic": one very large button "Make it beautiful" `magic.apply` and three lines saying what it
  does. In ONE `vm.apply`: every clip gets the `vivid` look when it has none, the transition becomes `dissolve`
  when it is `none`, and when there is no music the first tune of `BuiltInMusic.all` is added at volume 0.35.
  Then it says "Done. Press Undo at the top if you do not like it."

### E. Sound panels  (`ios/Sources/UI/Panels/Sound/`)
- `MusicPanel.swift` "Music": the built-in tunes as big rows (`music.tune.<tune id>`) with a play / stop
  preview button each (`music.preview.<tune id>`, an `AVAudioPlayer`; pause the video first with `vm.pause()`
  and stop the preview when the panel closes or disappears), "Use the sound of one of my videos"
  `music.fromVideo` (a `PhotosPicker` for one video, then `MediaImporter.importSound(fromVideo:projectID:)`),
  "Choose a song from Files" `music.fromFiles` (`.fileImporter` for `.audio`, then
  `MediaImporter.importAudioFile`), and when music is set: its name, a `StepSlider` `music.volume`, and "Remove
  music" `music.remove`. Choosing a tune calls `vm.setMusic(MusicTrack(builtInID: ..., title: ...))`.
- `VoicePanel.swift` "My voice". Changed after the first try on a real phone (2026-12-11).
  Two start buttons: a very large "Talk over the whole video" `voice.record` (goes to the beginning first) and a
  quieter "Talk from 0:05" `voice.recordHere` (from the playhead). Then a 3, 2, 1 countdown `voice.countdown`,
  then recording with a big red time and a large "Stop" `voice.stop`. While she records the video plays SILENT
  (`vm.player.isMuted`), so the microphone hears only her; it ends at Stop or at the end of the video and the take
  is kept by itself (a new take replaces an older one at the same place). The `VoiceOver` is added at volume 1.5
  and nothing else in the project changes: the MIXER (`CompositionBuilder`) turns the clip sound to a quarter and
  the music to a third only for the seconds she talks, with 0.3 s slopes. The stretch is then played back to
  her. Home and Save video end a running recording first (`vm.beforeLeaving`). One slider `voice.volume` sets the loudness of all recordings; the list keeps Listen `voice.play.<index>` and
  Delete `voice.delete.<index>` (asks first). Recording uses `AVAudioRecorder` (AAC .m4a into a
  `ProjectStore.shared.newMediaFile`), the session `.playAndRecord` with `.defaultToSpeaker`, and
  `vm.configureAudioSession()` afterwards. No microphone (the simulator) or a refusal: a kind line, never a crash.

### F. Saving the finished video  (`ios/Sources/UI/Export/`)
Changed after the first try on a real phone (2026-12-11): one tap, no choices.
- `ExportFlowView.swift`: `struct ExportFlowView: View` with
  `init(vm: EditorViewModel, onClose: @escaping () -> Void, onFinished: @escaping () -> Void)` ("Finished" calls
  `onFinished` and the editor then goes Home; a video that was already saved unchanged shows the saved page at once,
  with no second export and no second copy in the gallery). It starts making the video in best quality the moment it appears: a large percentage, "Please keep the app
  open", "Cancel" `export.cancel`. When the file is made it goes into Photos and the finished page shows a tick,
  the title with identifier `export.success`, the length, "See it in Photos" `export.openPhotos`, "Share"
  `export.share`, "Finished" `export.done` and a quiet "Make a smaller copy for sending" `export.small`
  (720p, also into Photos, line `export.smallDone`). If Photos refuses: "Allow it in Settings" `export.settings`
  and "Try again" `export.saveAgain` (no new export). A failed export: `export.failed`, `export.retry`,
  `export.close`. In the UI test (`SampleSeeder.isUITest`) Photos is never asked.
  Since 1.3: the room on the phone is checked before the wait; a clip whose file is lost stops the save with
  words that say which box to delete (`RenderOptions.failOnMissing`, the preview stays forgiving); work that
  the lock button or another app stopped starts again by itself when she is back; a finished file that Photos
  did not take is remembered, so the next Save only asks Photos again; a short tune plays when the video
  itself is saved. The screen stays on through `StayAwake` (Theme.swift): `hold()` and `letGo()` around slow
  work, and every button press keeps it on for five more minutes. Never set `isIdleTimerDisabled` directly.
  Since 1.4: the smaller copy is made from the finished file (`VideoExporter.shrink`, shorter side 720), not
  from the project again; only when that file is gone is the video made a second time.
  Since 1.5: when a new video was really made, coloured paper falls once over the saved page
  (`CelebrationView`, about four seconds, takes no touches), the tick pops in and a line of praise
  `export.praise` stands above the title. Not for the smaller copy and not on the already-saved shortcut.
  Paper and praise come only when the video reached Photos (in the automated test: stayed in the app);
  when Photos did not take it, the page first asks her to act. The tune never plays in the automated test.
  The tune stays the one of 1.3: there is no second sound.
- `PhotoSaver.swift`: `save(videoAt:) async -> Bool` and `isRefused() -> Bool`. Videos recorded with the in-app
  camera are also saved to Photos right after recording (Home and AddMediaSheet).

### G. Green screen and fun sounds  (`ios/Sources/UI/Panels/Extra/`)
Models.swift has `Clip.chroma: ChromaKey?`, `Project.soundEffects: [SoundEffect]`, `BuiltInSounds` (the fun sounds
that ship with the app; the list is filled in by another agent, so never assume a particular count; the ids
`whoosh`, `pop`, `applause` and `tada` are promised). The engine offers:
```swift
enum ChromaKeyRenderer {
    /// Finds the plain background colour of a picture from its border: a hue 0...1, or nil when the border is not one strong colour.
    static func detectHue(in image: UIImage) -> Double?
}
```
- `GreenScreenPanel.swift` "Green screen" / "हरियो पर्दा", for `vm.currentClip`.
  Off (`clip.chroma == nil`): one sentence, "If this video has a plain green or blue background I can take it
  away and show your own photo or video behind it", and a very large "Take the background away" button `green.on`.
  It finds the colour by itself: a still from `Thumbnailer.image(for:mediaFolder:sourceTime:maxPixel:)`, then
  `ChromaKeyRenderer.detectHue(in:)` off the main thread; nil means use `ChromaKey.greenHue` and say "I could not
  find one plain colour, so I chose green". Then `vm.updateCurrentClip { $0.chroma = ChromaKey(hue: ...) }`.
  On: "Colour to take away": `green.auto` "Find it for me", `green.color.green` "Green", `green.color.blue` "Blue";
  a `StepSlider` `green.strength` "How much to take away" (0 to 1, step 0.1, coalesce key); "What to show behind":
  a big `green.pick` "Choose a photo or video" (a `PhotosPicker` for ONE item, `.any(of: [.images, .videos])`,
  imported with `MediaImporter.importPicked([item], projectID:)`; take the first returned clip's `fileName` and
  `kind == .video` into `backdropFileName` / `backdropIsVideo`), and plain colours `green.bg.black`, `green.bg.white`,
  `green.bg.blue`, `green.bg.pink` (choosing a colour clears `backdropFileName`); and "Turn it off" `green.off`.
- `EffectsPanel.swift` "Fun sounds" / "रमाइलो आवाज".
  A grid of big sound buttons, each with the sound's emoji (`symbol`) and name, `sfx.<sound id>`: tapping one
  plays it (an `AVAudioPlayer`, after `vm.pause()`) and marks it as chosen (orange border). A very large
  "Put it here" button `sfx.add` adds the chosen sound at the playhead (`vm.addSoundEffect(SoundEffect(soundID:start:))`)
  with a line "It will play at 0:05, where the slider is now" (that line needs the live clock, so its own small view).
  "Add sounds for me" `sfx.auto`, the one-tap automatic choice. In ONE `vm.apply`: a `whoosh` 0.15 s before every
  join of two clips that do not continue each other (`TimelineLayout.isContinuous`), and a `pop` where each text
  or sticker appears if that is after 0.2 s; skip a place that already has the same sound within 0.3 s; use only
  ids that exist in `BuiltInSounds`. Then say how many sounds were added and that Undo takes them away.
  "Sounds on this video": the placed sounds in time order, each "👏 Applause at 0:05" (tapping moves the playhead
  there) with a "Delete" button `sfx.delete.<index>`. One `StepSlider` `sfx.volume` "How loud" for all of them
  (`vm.updateSoundEffects(coalesce: "sfx.volume") { $0.volume = v }`). Stop any preview when the panel goes away.

## Final check before you report
Re-read your files for: every string through `T`, every control with its identifier, no iOS 17 API, no
`self` use before all properties are set in an `init`, `@escaping` on stored closures, `import PhotosUI` /
`AVFoundation` / `Photos` / `UniformTypeIdentifiers` where needed, every `switch` exhaustive, every view body
returning one view, bindings with `$`, no unused non-optional results that need `_ =`.

## 1.6
Version 1.6 makes the picture side richer. Its parts were built against `docs/CONTRACT_16.md`, which holds the
engine signatures and who wrote what. This section lists what the screens and the walk-through rely on.
Every identifier from before 1.6 stays, with the same behaviour.

### The new tool
- `visual` "Effects" / "इफेक्ट", symbol `burst.fill`, in the tool row right after Look (`tool.visual`).
  `ToolPanelHost` shows `VisualEffectsPanel(vm:)` (`ios/Sources/UI/Panels/Clip/VisualEffectsPanel.swift`) for it.
  It is a clip tool: it works on the clip under the playhead. A grid in a vertical `ScrollView`, three tiles in a
  row, each the clip's picture with that effect and its name; a tap puts the effect on the clip and plays that
  clip from its start, so she sees it move. `effects` stays the fun sounds tool ("Fun sounds" / "रमाइलो आवाज").

### New identifiers
- Look (`FilterPanel`): the looks are now a grid in a vertical `ScrollView`, three in a row, each tile her own
  clip's picture in that look. `filter.<FilterKind rawValue>` for every look: `filter.none` first, then the new
  grades `filter.cinema`, `filter.golden`, `filter.sunset`, `filter.rose`, `filter.pastel`, `filter.forest`,
  `filter.moonlight`, `filter.film`, `filter.drama`, `filter.dream`, `filter.festive`, `filter.retro`, then the
  older looks. Under the grid, whenever the clip's look is not `none`: the `StepSlider` "How strong"
  `filter.strength` (`filter.strength.minus`, `filter.strength.plus`), 0 to 100 percent in steps of 5.
  `filter.all` ("Use for all clips") copies the look and its strength to every clip.
- Effects (`VisualEffectsPanel`): `visual.<EffectKind rawValue>` for every effect: `visual.none` first, then
  `visual.sparkles`, `visual.hearts`, `visual.confetti`, `visual.petals`, `visual.snow`, `visual.bokeh`,
  `visual.balloons`, `visual.fireworks`, `visual.bubbles`, `visual.butterflies`, `visual.lightLeak`,
  `visual.glow`, `visual.oldFilm`, `visual.vhs`, `visual.pulse`, `visual.slowZoom`, `visual.comic`,
  `visual.cinemaBars`. `visual.all` ("Use for all clips") is always under the grid.
- Green screen (`GreenScreenPanel`), whenever the green screen is on: the two choices `green.mode.color` (a cloth
  or wall of one colour) and `green.mode.person` (no cloth: the phone finds the person); the `StepSlider` "Clean
  the edge" `green.edge` (`green.edge.minus`, `green.edge.plus`); a backdrop choice `green.bg.<ChromaBackdropColor
  rawValue>` for every backdrop: `green.bg.black`, `green.bg.white`, `green.bg.blue` and `green.bg.pink` as
  before, and new `green.bg.sky`, `green.bg.sunset`, `green.bg.studio`, `green.bg.stage`, `green.bg.garden` and
  `green.bg.blur` (only in person mode). In person mode `green.auto`, `green.color.*` and `green.strength` are hidden.
- Music (`MusicPanel`), in the card of the song in use: "Where the song starts" with `music.start.minus` and
  `music.start.plus` (5 seconds a press) and the place as text `music.start.value`; `music.softStart` (the song
  comes in softly over 2 seconds, or at once).
- Fun sounds (`EffectsPanel`): the card of every placed sound, `sfx.item.<index>`, gets four buttons:
  `sfx.earlier.<index>` and `sfx.later.<index>` (half a second a press), `sfx.quieter.<index>` and
  `sfx.louder.<index>` (one tenth a press). `sfx.delete.<index>` and the slider `sfx.volume` (all sounds at
  once) stay.
- Text (`TextPanel`): for the chosen text a row "How it moves", `text.motion.<OverlayMotion rawValue>` for every
  way: `text.motion.none`, `text.motion.pop`, `text.motion.rise`, `text.motion.drop`, `text.motion.float`,
  `text.motion.pulse`, `text.motion.swing`. Sticker panel: the same row for the chosen sticker,
  `sticker.motion.<OverlayMotion rawValue>`.
- Blend (`TransitionPanel`): `transition.flash` (a flash of white light) and `transition.zoom` (the picture comes
  closer).
- Styles: every style keeps `template.<id>` and `offer.template.<id>`; the new styles are `love`, `memories` and
  `party` (`template.love`, `template.memories`, `template.party`, and the same with `offer.template.`).
- Magic (`MagicPanel`): a card "Clear, bright picture" with two choices, `magic.polish.on` ("Yes, make it clear")
  and `magic.polish.off` ("No, leave it as it is"). They switch `Project.polish`, the polish engine
  (`PolishRenderer`), which is on for a new video.

### Glossary
Rule 6 gains one word: Effects इफेक्ट, the moving effects of a clip (the tool `visual`). The fun sounds keep
their own words, रमाइलो आवाज.

### The walk-through
`ios/UITests/SmokeUITests.swift` uses the new controls in the place of each tool: Magic switches the clear picture
off for one picture and on again before "Make it beautiful"; Text chooses `text.motion.pop`; Music moves the start
of the song and starts it softly; Fun sounds makes the first placed sound louder and later; Look chooses
`filter.cinema` and makes it less strong; Effects puts falling paper on the clip, then glow, then falling paper on
every clip, so the video saved at the end carries an effect; Sticker chooses `sticker.motion.float`; Blend tries
flash and ends on zoom; Green screen cleans the edge, puts the sunset behind, tries the person cut-out and goes
back to colour. Two rules came with these steps:
- A control lower down in a panel is brought well into view before it is tapped (`revealWellInPanel`): its
  middle must be clear of the panel's title and help line and of the soft lower edge and the home bar, or the
  tap does nothing. In the grids of Look and Effects the plain `revealInPanel` is not enough.
- Many of the new choices play part of the video so she sees or hears the change, and closing a panel does not
  stop it. The clip tools work on the clip under the playhead, so the walk puts the playhead back on clip 1
  (`backToClip`) before Look, Speed and Light, where it always was before 1.6.
