# Sajilo Video

## Overview
An iPhone video editor for an older person who has never edited a video ("sajilo" is Nepali for "easy").
She records a video or picks videos and photos from her gallery, answers one question ("What is this video
for?"), and the phone makes the video: look, music, title, soft changes between clips. Everything can then be
changed with very large buttons, in English or Nepali, and saved to Photos. Native SwiftUI + AVFoundation, no
packages, no account, nothing leaves the phone (the only network use is the optional "More music" download).

Machine- and person-specific notes (which phone, which Apple ID keys) are in `CLAUDE.local.md`, which is
gitignored. Keep names, emails and device identifiers out of every committed file: the repo may go public.

## Current State (2026-12-11)
- Version 1.0 (build 1). See "Recent Changes" for what was verified and how.
- Features: record (system camera) or pick from Photos; ready-made templates and a "do it for me" start;
  shorten, cut in two, delete, copy, reorder; speed; clip sound; looks (filters); light and colour;
  turn, mirror, fit or fill; text with six styles; emoji stickers; music (five built-in tunes, the sound of
  another video, a file, the "More music" library); fun sounds with an automatic placement; voice-over;
  shape (original, 9:16, 1:1, 16:9, 4:5) with blurred, black or white edges; blends between clips;
  green screen with automatic colour finding and a photo, video or colour behind; undo and redo; autosave;
  export at 1080p or 720p to Photos with Share.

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
| `ios/Sources/UI/` | `Theme.swift` (the only colours, fonts and controls), `Home/`, `Editor/`, `Panels/` (one file per tool), `Export/` |
| `ios/Sources/Resources/` | App icon, `carrier.mp4` (black frames that carry photos), tunes, fun sounds, the small sample files the tests use |
| `ios/Tests/`, `ios/UITests/` | Unit tests hosted in the app (timeline, engine with real exports, chroma key, templates) and the tap-through smoke test that photographs every screen |
| `.github/workflows/ios-build.yml` | `build` (unsigned IPA, Intel runner) and `test` (simulator: unit tests + smoke test; skipped when the commit message has `[build only]`) |
| `tools/ci.py` | Waits for a run, prints compiler errors and failed tests, downloads the IPA, logs and screenshots into `build_artifacts/<run>/` |
| `tools/sideload.py` | Drives Sideloadly on Windows to install an IPA over USB |
| `tools/make_media.sh`, `make_icon.py`, `make_sfx.py` | How the bundled media were made |
| `CREDITS.md` | Licences of the bundled and downloadable music and sounds (Creative Commons Attribution needs them shown; the app shows them under Help) |

## Build and install loop
There is no Swift compiler on the maintainer's PC: CI is the compiler.
1. Edit under `ios/`, commit, push to `main` (or push a branch and `gh workflow run ios-build --ref <branch> -f tests=false` for a compile-only check).
2. `python tools/ci.py --branch main` waits, prints errors, downloads artifacts.
3. `python tools/sideload.py --ipa build_artifacts/<run>/SajiloVideo-ipa/SajiloVideo.ipa --apple-id <id>` installs over USB.
   A free Apple ID signature lasts 7 days; the same bundle id keeps her videos across re-installs.

## Rules for every future update
- Saved projects must survive: add model fields with a default in the tolerant `init(from:)`, never rename or remove one.
- Swift 5 mode, iOS 16.0 APIs only, Apple frameworks only.
- Every visible string through `T(english, nepali)`; every control from `Theme.swift`, at least 60 points tall, with a word; nothing hidden behind a gesture; every control keeps its accessibility identifier (the smoke test finds controls only by identifier).
- A track only holds its asset weakly: anything that inserts an `AVAssetTrack` into a composition must keep the `AVAsset` alive (this cost the first test run).
- Plain English in docs, no em-dashes, no emojis in code comments.

## Recent Changes
- 2026-12-11: project created and built in one evening by parallel agents against the two contracts. First CI compile of the engine and of the whole UI passed without a compiler error. See `CLAUDE.local.md` for the install record.

## Known Issues / Next Steps
See the end of the 2026-12-11 entry in `CLAUDE.local.md` until this list is filled from the first use on the phone.

## Credentials / Config
No API keys. The sideload Apple IDs and passwords live in `~/.env` on the maintainer's PC (keys named in `CLAUDE.local.md`), never in the repo.
