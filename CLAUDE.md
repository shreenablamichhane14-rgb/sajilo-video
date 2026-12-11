# Sajilo Video

## Overview
An iPhone video editor for an older person who has never edited a video ("sajilo" is Nepali for "easy").
She records a video or picks videos and photos from her gallery, answers one question ("What is this video
for?"), and the phone makes the video: look, music, title, soft changes between clips. Everything can then be
changed with very large buttons, in English or Nepali, and saved to Photos with one tap. Native SwiftUI +
AVFoundation, no packages, no account, nothing leaves the phone (the only network use is the optional "More
music" download).

Machine- and person-specific notes (which phone, which Apple ID keys, the install record) are in
`CLAUDE.local.md`, which is gitignored. Keep names, emails and device identifiers out of every committed file:
the repo may go public.

## Current State (2026-12-11)
- Version 1.0 (build 1), commit `4225918` on `main` is the first full app. It is installed on the phone it was
  made for and has been used there (pick from Photos, record, edit, save to Photos: the phone's log showed the
  export finishing and the write into Photos succeeding).
- What is in it: record (the system camera) or pick from Photos; the "What is this video for?" start with nine
  templates (birthday, festival, family, trip, prayer, wedding, baby, food, simple) and "Just make it nice"
  (`AutoDirector`: per-clip light and colour correction from a still, canvas choice, music, soft blends);
  Styles; Magic; Shorten (trim strip with plus and minus); Cut ("Remove everything before here", "after here",
  or cut in two); delete, copy, reorder; speed; clip sound; looks; light and colour; turn, mirror, fit or fill;
  text in six styles; emoji stickers; music (five bundled tunes, the sound of another video, a file from Files,
  "More music": 48 free songs by mood downloaded on demand); fun sounds (14, with "Add sounds for me");
  voice-over (countdown, silent video while recording, the other sounds turned down automatically); shape
  (original, 9:16, 1:1, 16:9, 4:5) with blurred, black or white edges; blends between clips; green screen
  (automatic colour finding, a photo, a video or a colour behind); undo and redo; autosave; one-tap save to
  Photos at 1080p with Share and an optional 720p copy.
- Verified on CI (simulator): 36 engine tests green on the first full run (real exports at 1080x1920 and
  1280x720, pictures upright, every feature in one project) and the tap-through reaching "Your video is
  ready". See "Recent Changes" for what each later piece was verified by.
- Not verified by anything automatic: the camera, the Photos picker, the microphone, "More music" downloads
  (no network in tests), behaviour with long 4K HDR clips. These have only the owner's hands-on use.

## Architecture / Key Files
| Path | Purpose |
|---|---|
| `docs/CONTRACT_ENGINE.md`, `docs/CONTRACT_UI.md` | The contracts every part was written against: names, signatures, rendering rules, the rules for an elder-friendly screen, every accessibility identifier |
| `ios/project.yml` | XcodeGen spec: app `Sajilo` (bundle `com.shreehub.sajilo`, iOS 16.0, portrait, dark), unit tests, UI tests |
| `ios/Sources/Core/Models.swift` | The data model (Project, Clip, TextOverlay, MusicTrack, SoundEffect, ChromaKey) and `TimelineLayout`, the one place that decides timing. Decoding is tolerant: an old project must always open |
| `ios/Sources/Core/Templates.swift`, `BuiltInMusicCatalog.swift`, `BuiltInSoundCatalog.swift` | Templates and the lists of bundled tunes and sounds |
| `ios/Sources/Engine/` | `CompositionBuilder` (project to AVComposition + instructions + audio mix), `FrameCompositor` (the custom video compositor: one render path for preview and export), `LookRenderer`, `OverlayRenderer`, `ChromaKeyRenderer`, `VideoExporter`, `MediaProbe`, `Thumbnailer`, `AutoDirector` |
| `ios/Sources/App/` | `SajiloApp` (entry, router, root view, sample seeding for the UI test), `EditorViewModel` (player, undo, autosave; every change goes through `apply`), `AppSettings` (`T(english, nepali)`) |
| `ios/Sources/Store/` | `ProjectStore` (Documents/Projects/<id>/project.json + media), `MusicLibrary` (downloaded songs in Documents/Music) |
| `ios/Sources/UI/` | `Theme.swift` (the only colours, fonts and controls), `Home/`, `Editor/` (with `StartOfferView`), `Panels/` (one file per tool), `Export/` |
| `ios/Sources/Resources/` | App icon, `carrier.mp4` (black frames that carry photos), tunes, fun sounds, `music_library.json`, the small sample files the tests use |
| `ios/Tests/`, `ios/UITests/` | Unit tests hosted in the app (timeline, engine with real exports, chroma key, extras, templates, music library) and the tap-through smoke test that photographs every screen |
| `.github/workflows/ios-build.yml` | `build` (unsigned IPA, Intel runner) and `test` (simulator: unit tests + smoke test; skipped when the commit message has `[build only]`; `test_runner` input chooses the runner) |
| `tools/ci.py` | Waits for a run, prints compiler errors and failed tests, downloads the IPA, logs and screenshots into `build_artifacts/<run>/` |
| `tools/sideload.py` | Drives Sideloadly on Windows to install an IPA over USB |
| `tools/make_media.sh`, `make_icon.py`, `make_sfx.py` | How the bundled media were made |
| `CREDITS.md` | Licences of the bundled and downloadable music and sounds (Creative Commons Attribution needs them shown; the app shows them under Help) |

## Build and install loop
There is no Swift compiler on the maintainer's PC: CI is the compiler.
1. Edit under `ios/`, commit, push to `main`. For a compile-only check without touching `main`: push a branch
   and `gh workflow run ios-build --ref <branch> -f tests=false -f test_runner=compile-only` (about 4 minutes).
2. `python tools/ci.py --branch main` (or `--run <id>`) waits, prints errors, downloads artifacts.
3. `python tools/sideload.py --ipa build_artifacts/<run>/SajiloVideo-ipa/SajiloVideo.ipa` installs over USB.
   A free Apple ID signature lasts 7 days; the same bundle id keeps her videos across re-installs.

CI runners, as measured on 2026-12-11:
- `build` on `macos-26-intel` starts at once and takes 1.5 to 5.5 minutes.
- `test` on `macos-latest` (Apple silicon) is fast (unit tests 18 s, the whole job about 12 minutes with the
  walk-through) but GitHub often has no free runner: one job waited 3.5 minutes, the next was cancelled after
  15 minutes in the queue. Queued time costs nothing.
- `test` on `macos-26-intel` (`-f test_runner=macos-26-intel`) starts at once but is about four times slower
  (simulator boot around 10 minutes, unit tests 79 s, exports 25 s each). Start both and take the first.
- The repo is private: macOS minutes count ten times against the monthly allowance. About 80 real macOS
  minutes went into the first evening.

## Rules for every future update
- Saved projects must survive: add model fields with a default in the tolerant `init(from:)`, never rename or remove one.
- Swift 5 mode, iOS 16.0 APIs only, Apple frameworks only.
- Every visible string through `T(english, nepali)`; every control from `Theme.swift`, at least 60 points tall, with a word; nothing hidden behind a gesture; every control keeps its accessibility identifier (the smoke test finds controls only by identifier).
- A track only holds its asset weakly: anything that inserts an `AVAssetTrack` into a composition must keep the `AVAsset` alive (this cost the first test run: every insert failed with -12780).
- In the UI test never tap a tool right after dragging the tool row: a row that is still gliding swallows the tap (ten false "panel did not open" failures in the first walk-through).
- Plain English in docs, no em-dashes, no emojis in code comments.

## Recent Changes
- 2026-12-11, night: a friction review (three reviewers walking the code and the simulator screenshots as she
  would use it, `docs/FRICTION_REVIEW.md`) gave 24 findings and all were fixed: music is quiet under videos with
  speech; "Finished" goes Home; saving an unchanged video again shows the saved page at once (no second export,
  no second copy in the gallery); Cancel while saving says the video was not saved; Add is always visible beside
  the film strip; Delete sits beside Cut; the film strip stays visible above an open clip tool on tall phones;
  "Remove everything before / after here" now really removes the other clips too; "Use for all photos"; a
  style's closing words follow the end of the video; a new take replaces the old one; the mixer (not the
  project) turns the other sounds down only while she talks; Home and Save end a running recording first;
  typing a caption is one Undo step; Green screen changes nothing when it finds no plain colour; fun sounds are
  never cut off at the end; items that could not be loaded are named; Nepali words match the buttons.
- 2026-12-11, night: the first full build on `main` (`4225918`) passed the whole smoke test on the Intel runner:
  67 unit tests and the tap-through of every screen (run 48818764666, 83 screenshots and exported videos).
- 2026-12-11, late evening: after the owner's first hands-on use ("its good but it needs further improvements,
  like voice layover and saving in gallery"): saving is one tap (no quality question, "See it in Photos",
  optional smaller copy), the voice-over was reworked (see Current State), recordings made in the app are also
  saved to Photos, the Cut tool got "Remove everything before / after here", the tool row keeps its place.
- 2026-12-11, evening: added while it was being built, at the owner's word: green screen and fun sounds with
  automatic options, templates, the "do it for me" start, the "More music" library.
- 2026-12-11: project created and built in one evening by parallel agents against the two contracts. The
  engine, then the whole UI (51 files, about 10,800 lines), compiled on the first CI run. The one engine bug
  the tests found: assets released before their tracks were inserted.

## Known Issues / Next Steps
1. The free signature runs out 7 days after each install (first install 2026-12-11). A paid developer account
   would make it a year.
2. A video that got a voice-over with the build of the early evening has its clips at 0.25 and its music at
   0.15 stored in the project; with the mixer ducking of the later build those are turned down twice under her
   voice. The Sound and Music sliders fix it; nothing migrates them.
3. The Cut buttons do not shift texts, voice-overs or fun sounds on the timeline; only a style's closing words follow.
4. If she deletes a saved video from Photos herself and presses Save on the unchanged project, the app still
   says it is in the gallery (Share works; any real edit saves normally).
5. "More music" files are 2.6 to 12 MB each and are never cleaned up automatically.
6. Ideas not built: cutting a person out without a green screen (Vision person segmentation), falling effects
   (confetti, hearts), automatic captions (Apple's speech recognition has no Nepali).
7. `HelpView` credits the "More music" author in one line, not per song (each song's credit is in the JSON).

## Credentials / Config
No API keys. The sideload Apple IDs and passwords live in `~/.env` on the maintainer's PC (keys named in `CLAUDE.local.md`), never in the repo.
