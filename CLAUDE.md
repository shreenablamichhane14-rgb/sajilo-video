# Sajilo Video

## Overview
An iPhone video editor for an older person who has never edited a video ("sajilo" is Nepali for "easy").
She records a video or picks videos and photos from her gallery, answers one question ("What is this video
for?"), and the phone makes the video: look, music, title, soft changes between clips. Everything can then be
changed with very large buttons, in English or Nepali, and saved to Photos with one tap. Native SwiftUI +
AVFoundation, no packages, no account, nothing leaves the phone (the only network use is the optional "More
music" download).

Machine- and person-specific notes (which phone, which Apple ID keys, the install record) are in
`CLAUDE.local.md`, which is gitignored. The repo is PUBLIC: no names, e-mails, Apple IDs, device numbers, team
ids or home paths in any committed file, and never commit `build_artifacts/` (its install screenshots show them).

## Current State (2026-12-13)
- Version 1.6 (build 8) on `main` since 2026-12-13: CI run 49110183329 passed all 187 unit tests and the
  walk-through (English; Nepali passed on build 7, run 49109174023). Build 8 is on her phone since 2026-12-13 19:09 (iloader "Import IPA", in place, 25 s). The history from 1.0 is under "Recent Changes".
- New in 1.6 (his asks that day: real filters and templates "like capcut", better green screen, audio, fun
  sounds and effects, and "an engine to further polish the given video quality"): twelve real colour grades
  with a strength control (`LookGrades`, `LookRenderer`); a new Effects tool with moving effects drawn into
  the picture (confetti, hearts, balloons, glow, old film and more; `EffectRenderer`, `EffectParticles`,
  `VisualEffectsPanel`); green screen with spill removal, edge cleaning, drawn backdrops and "Keep only the
  person" without a green screen (Vision, `PersonCutout`, `ChromaBackdropArt`); music start, soft start and
  end, louder or later fun sounds, ten new fun sounds; moving texts and stickers; three new styles (Love,
  Memories, Party) with picture tiles; the polish engine (`PolishRenderer`: measures each file once, then
  corrects light, haze and colour and sharpens; on for new videos, off for videos saved before 1.6, a choice
  in Magic). The contract for all of it: `docs/CONTRACT_16.md`.
- What is in it: record (the system camera) or pick from Photos (up to 60, fetched three at a time, with a
  Stop button after a long iCloud wait); a one-time welcome page that asks for the language; the "What is this
  video for?" start with nine templates and "Just make it nice" (`AutoDirector`), last time's style first;
  Styles; Magic; Shorten; Cut; delete, copy, reorder; speed; clip sound; looks; light and colour; turn,
  mirror, fit or fill; text in six styles; emoji stickers; music (five bundled tunes, the sound of another
  video, a file from Files, "More music": 48 free songs by mood); fun sounds (14, with "Add sounds for me");
  voice-over (a counted 3, 2, 1 with ticks, silent video while recording, other sounds turned down while she
  talks); shape with blurred, black or white edges; blends; green screen; undo and redo; autosave; one-tap
  save to Photos at 1080p with a tune, falling paper and a line of praise, Share, and a quick 720p copy.
- How it was checked is in "Recent Changes" for each version. In short: the unit tests (engine with real
  exports, timeline, templates, robustness, the kept sources, stills, the smaller copy) and the tap-through of
  every screen run on the simulator in CI, in English and in Nepali; the same tap-through can run on the real
  phone (`tools/phone_test.py`). Since 2026-12-13 it can also run in parts (`walk`, step 3 of the build
  loop below): a change to one tool is walked in about 3 minutes on CI instead of 17.
- Not verified by anything automatic: the camera, the Photos picker, the microphone, "More music" downloads
  (no network in tests), behaviour with long 4K HDR clips, the welcome page (the test skips it on purpose).
- The 7-day signature: since 2026-12-12 the phone renews the app by itself through SideStore. A Shortcuts
  automation runs the renewal at every charger plug and unplug, proven that afternoon with the phone locked
  and the cable out, and seen on a later day (2026-12-13 15:43). Since the evening of 2026-12-13 it runs
  without the "All apps have been refreshed." card (Known Issue 1; the set-up is `docs/RENEWAL_SETUP.md`).

## Architecture / Key Files
| Path | Purpose |
|---|---|
| `docs/CONTRACT_ENGINE.md`, `docs/CONTRACT_UI.md` | The contracts every part was written against: names, signatures, rendering rules, the rules for an elder-friendly screen, every accessibility identifier. Rule 6 of the UI contract is the Nepali glossary and the colour rules |
| `docs/FRICTION_REVIEW.md`, `docs/POLISH_REVIEW.md` | The two reviews: 24 findings (all fixed in 1.1) and 62 findings (1.2 to 1.5, see "Known Issues" for the three not built). Each finding has the proof and the fix that was planned |
| `docs/RENEWAL_SETUP.md` | The 20-minute set-up that makes the phone renew the free signature by itself (SideStore, WireGuard, the pairing file, the charger automation), what was proven, what a renewal needs from the helper server, the traps, and what to do when it stops |
| `ios/project.yml` | XcodeGen spec: app `Sajilo` (bundle `com.shreehub.sajilo`, iOS 16.0, portrait, dark), unit tests, UI tests. The version is written twice here (Info.plist values and build settings): change both |
| `ios/Sources/Core/Models.swift` | The data model (Project, Clip, TextOverlay, MusicTrack, SoundEffect, ChromaKey) and `TimelineLayout`, the one place that decides timing. Decoding is tolerant: an old project must always open |
| `ios/Sources/Core/Templates.swift`, `BuiltInMusicCatalog.swift`, `BuiltInSoundCatalog.swift` | Templates and the lists of bundled tunes and sounds |
| `ios/Sources/Engine/` | `CompositionBuilder` (project to AVComposition + instructions + audio mix; keeps opened files between builds), `FrameCompositor` (the custom video compositor: one render path for preview and export), `LookRenderer`, `OverlayRenderer` (drawn texts are kept between builds), `ChromaKeyRenderer`, `VideoExporter` (`export`, and `shrink` for the smaller copy), `MediaProbe`, `Thumbnailer` (stills, and the covers kept beside each project), `AutoDirector` |
| `ios/Sources/Engine/LookGrades.swift`, `EffectRenderer.swift`, `EffectParticles.swift`, `PersonCutout.swift`, `ChromaBackdropArt.swift`, `PolishRenderer.swift` | New in 1.6 (`docs/CONTRACT_16.md`): the twelve colour grades that `LookRenderer` draws, the moving effects and their particles, the person cut-out without a green screen (Vision), the drawn green-screen backgrounds, and the polish engine (measures each file once, then corrects light, haze and colour and sharpens) |
| `ios/Sources/UI/Panels/Clip/VisualEffectsPanel.swift` | The Effects tool (1.6) |
| `ios/UITests/HandsUITests.swift` | Taps and reads the app on command from the PC (skipped unless started with HANDS=1) |
| `ios/Sources/App/` | `SajiloApp` (entry, router, root view, sample seeding for the UI test, the `-keepAwake` switch), `EditorViewModel` (player, undo, autosave; every change goes through `apply`; one preview build at a time, never thrown away), `AppSettings` (`T(english, nepali)`, `needsWelcome`) |
| `ios/Sources/Store/` | `ProjectStore` (Documents/Projects/<id>/project.json + media + cover.jpg, not in the phone backup), `MusicLibrary` (downloaded songs in Caches/Music) |
| `ios/Sources/UI/` | `Theme.swift` (the only colours, fonts and controls, `StayAwake`, `LoadingOverlay`), `Home/` (with `WelcomeView`), `Editor/` (with `StartOfferView`), `Panels/` (one file per tool), `Export/` (with `CelebrationView`) |
| `ios/Sources/Resources/` | App icon, launch colour and logo, `carrier.mp4` (black frames that carry photos), tunes, fun sounds, `music_library.json`, the small sample files the tests use |
| `ios/Tests/`, `ios/UITests/` | Unit tests hosted in the app and the tap-through smoke test that photographs every screen. The smoke test finds controls only by accessibility identifier |
| `.github/workflows/ios-build.yml` | Jobs `build` (unsigned IPA), `test` (simulator: unit tests + smoke test) and `runner` (the unsigned test runner for a real iPhone) |
| `tools/ci.py` | Waits for a run, prints compiler errors and failed tests, downloads the IPA, logs and screenshots into `build_artifacts/<run>/` (not the runner: see below) |
| `tools/sideload.py` | Drives Sideloadly on Windows to install an IPA over USB. Not for an Apple ID that SideStore signs with (Known Issue 1): Sideloadly would have to revoke its one certificate |
| `tools/phone_test.py` | Runs the tap-through on the real iPhone over USB and pulls its screenshots |
| `tools/expiry.py` | Reads from the phone when the free signature ends (exit 1 when under 48 hours are left) |
| `tools/phone_pairing.py` | Makes the one-time remote pairing file an on-phone renewal tool needs (Known Issue 1), and with `--check-network` tries that pairing over the phone's network port. Conversion and failure paths are tested; SideStore accepted its file on the phone on 2026-12-12, `--check-network` has not been tried against a phone |
| `tools/make_media.sh`, `make_icon.py`, `make_sfx.py` | How the bundled media, the icon and the launch logo were made |
| `CREDITS.md` | Licences of the bundled and downloadable music and sounds (Creative Commons Attribution needs them shown; the app shows them under Help) |

## Build and install loop
There is no Swift compiler on the maintainer's PC: CI is the compiler. The repo is public, so macOS minutes are free.
1. Edit under `ios/`, commit, push to `main`. A push runs `build`, `runner` and `test`; a commit message with
   `[build only]` skips `test`.
2. `python tools/ci.py --branch main` (or `--run <id>`) waits, prints errors, downloads artifacts. The test
   runner is fetched by hand: `gh run download <run> -n SajiloUITests-Runner-ipa -D build_artifacts/<run>/SajiloUITests-Runner-ipa`.
3. More walk-throughs: `gh workflow run ios-build -f tests=true -f test_runner=macos-26-intel -f ui_language=ne`
   (`ui_language` is `en` or `ne`). The concurrency group is the branch plus runner plus language, with
   cancel-in-progress: a second dispatch with the same runner and language cancels the first.
   A part of the walk-through only: `-f walk=visual,greenScreen` opens only those tools (the names in
   `wants(_:)` of `ios/UITests/SmokeUITests.swift`); the start (Home, editor, the offer) and the end
   (undo, redo, save, Home) always run. `walk=base` opens no tool, `walk=none` runs the unit tests only.
   On the phone the same with `tools/phone_test.py --walk visual,greenScreen`. A push to `main` always
   walks everything. The maintainer's laptop has a private tool that does build, install and this short
   walk in one command (see `CLAUDE.local.md`).
4. Install. On a phone that renews itself (SideStore, Known Issue 1) a new build goes in through SideStore:
   copy the IPA into SideStore's folder and choose it under My Apps > +, or use iloader's "Import IPA" on the
   PC. On any other phone `python tools/sideload.py --ipa build_artifacts/<run>/SajiloVideo-ipa/SajiloVideo.ipa`
   installs over USB with Sideloadly; it says INSTALLED only when the phone's own app list shows a new
   install, and prints the version it read back. The same bundle id keeps her videos across installs.
   `python tools/expiry.py` shows when the signature ends.
5. On the phone itself: install the runner IPA of the same run the same way (a free Apple ID carries three
   sideloaded apps at a time: SideStore, the app and the runner are three), open a tunnel in an elevated shell
   (`python -m pymobiledevice3 lockdown start-tunnel --script-mode` prints host and port), then
   `python tools/phone_test.py --rsd <host> <port> --keep-awake` (add `--language ne`). The iPhone must be
   unlocked: a locked iPhone refuses every remote launch. The test uses its own "Sample" video, never asks
   Photos, and leaves no setting behind. The runner is an app with its own icon: remove it from the phone
   after the tests (`python -m pymobiledevice3 apps uninstall <its bundle id>`).

CI runners, as measured:
- `build` on `macos-26-intel` starts at once and takes 1.5 to 5.5 minutes.
- `test` on `macos-latest` (Apple silicon) is fast (unit tests under a minute, the whole job 12 to 15 minutes
  up to 1.5) but sometimes waits for a free runner. Since 1.6 its test step takes 28 to 33 minutes with the
  whole walk-through (runs 49110183329, 49115337573), after 3 minutes to start a simulator.
- `test` on `macos-26-intel` starts at once but is about three times slower (the walk-through alone 20 minutes).

## Rules for every future update
- Saved projects must survive: add model fields as Optionals or with a default in the tolerant `init(from:)`, never rename or remove one.
- Swift 5 mode, iOS 16.0 APIs only, Apple frameworks only.
- Every visible string through `T(english, nepali)`, in the words of the glossary (UI contract, rule 6); every control from `Theme.swift`, at least 60 points tall, with a word; nothing hidden behind a gesture; every control keeps its accessibility identifier.
- The automated test also runs on her real phone: when `SampleSeeder.isUITest` is true the app writes no UserDefaults that the real app reads, never asks Photos and plays no sound of its own.
- The screen is kept on only through `StayAwake` (Theme.swift). Never set `isIdleTimerDisabled` anywhere else.
- A track only holds its asset weakly: anything that inserts an `AVAssetTrack` into a composition must keep the `AVAsset` alive (this cost the first test run: every insert failed with -12780).
- Saving refuses only a clip whose file is really gone (`RenderOptions.failOnMissing`); the preview stays forgiving.
- In the UI test never tap a tool right after dragging the tool row: a row that is still gliding swallows the tap. A control in a sideways row inside a panel is brought into view by `revealInPanel`.
- Plain English in docs, no em-dashes, no emojis in code comments.

## Recent Changes
- 2026-12-13 (evening), the walk-through in parts (test code and the workflow only, the app is unchanged):
  `ios-build` takes a `walk` input, read by `wants(_:)` in `ios/UITests/SmokeUITests.swift`: `all`,
  `base` (the start and the end only), `none`, or tool names such as `visual,greenScreen`. The start
  (Home, Help, the editor, the offer) and the end (undo, redo, save, Home) always run. The first proof
  failed (run 49120812476): visual and greenScreen were "scrolled out of sight", because the walk's
  `reveal()` dragged the tool row from its leftmost visible button, so each drag left the screen at
  once (the whole walk never needed it: closing a tool recentres the row on it). `0ba916b` starts the
  drags inside what shows, with the row's More button as the fallback. The second proof (run 49124702970)
  passed both tools and the end, but the simulator swallowed the tap on Help once: Home stayed for 20 s
  with no sheet. `ac3ea8f` taps once more after 6 quiet seconds; a Help that never opens still fails.
  Proofs afterwards: the whole walk in Nepali on `0ba916b` passed (run 49125645987: 187 unit tests, the
  walk-through 1011 s); `walk=base` on `ac3ea8f` passed (run 49127931329: 187 unit tests, the walk-through
  181 s, Help opened at the first tap). So a change to one tool is checked in about 3 minutes of
  walk-through instead of 17. Merged into `main` (`6150da6`); its full run passed (run 49130006366:
  187 unit tests, the whole walk-through 965 s, 31 minutes in all).
- 2026-12-13, 1.6 "real looks and effects" (build 8, on `main` as `295c935`; installed on her phone 19:09): his asks, in his words: improve "the
  chromakey, audio, sound effects features and effects more", "capcut has awesome filter/templates not just
  the booring text overlay that you call filter in the app", "an engine to further polish the given video
  quality in the end", and stop the "all apps have been refreshed" pop-up. Built by parallel agents against
  `docs/CONTRACT_16.md` (looks, effects drawing, particles, the Effects panel, audio, green screen, sounds,
  styles, moving texts, walk-through), the polish engine by hand. First CI run (49106794541): the app and
  every test compiled after one fix (`MusicTrack` clashes with AudioToolbox's type of that name in a test
  file that imports AVFoundation: write `Sajilo.MusicTrack`); 182 of 186 unit tests and the whole
  walk-through passed in English (the walk-through now takes 17 minutes on Apple silicon, it was 10). The
  two failed tests measured outlines that Core Image keeps on whole pixels (fixed in the tests, build 8).
  Also in build 8: a style now knows its look from before 1.6 (`VideoTemplate.earlierLooks`), so on her
  older videos changing or removing a style no longer leaves the old look behind. The hands test for the
  laptop (`ios/UITests/HandsUITests.swift`, skipped unless HANDS=1) came in from the `hands` branch.
  Build 8 passed all 187 unit tests and the walk-through in CI (run 49110183329); the Nepali walk-through
  passed on build 7 (run 49109174023). Afterwards (`a7b2c9d`): the walk-through deleted its whole pictures
  folder at its start, which threw away the gallery pictures the unit tests had written there in the
  same run (looks, effects, green screen, polish); now it clears only its own old `ui-` pictures.
  On her phone the same evening: build 8 installed in place with iloader (25 s), then the walk-through
  PASSED there in 607 s with all 63 pictures (10 minutes; 17 on the CI simulator). `tools/phone_test.py`
  had counted the skipped hands test as a failure; it now counts skipped cases apart. Her phone shows
  larger text than the simulator, so "Save video" stands on two lines there, still readable.
  CI run 49115337573 (`a7b2c9d`): 187 unit tests and the walk-through passed, and the artifact now holds
  221 pictures, among them `gallery-look-*` (every look), `gallery-effect-*`, `gallery-green-*` and
  `gallery-polish-*` (off and on). Looked at by eye that evening: each look is its own grade; the polish
  brightens a dark clip, clears a hazy one and leaves a good one as it is; the effects and backdrops draw
  as meant. Comic is a heavy stylisation (colour areas become outlined white): fine for a comic effect.
- 2026-12-12, afternoon: the renewal now starts by itself. A Shortcuts automation (Charger, connected and
  disconnected, Run Immediately, "Refresh All Apps") renewed both apps when the cable was pulled, and again
  with the phone locked and the cable out (5.7 s); a start of SideStore from nothing on replug took 15.3 s.
  The Shortcuts app was not on the phone and had to be installed first. WireGuard's On-Demand Activation is
  on. Read in the source: what a renewal needs from the helper server (`docs/RENEWAL_SETUP.md`, "The helper
  server"); the earlier advice to switch servers by hand was wrong and is taken out. Still to be seen: a
  renewal on a later day. Also fixed: `tools/sideload.py` watched the phone only for this app's bundle id,
  so it said NOT INSTALLED when it had installed another app (SideStore, that morning); it now reads the
  bundle id from the IPA it installs (checked offline against a canned phone, not run with Sideloadly since).
- 2026-12-12, midday: the phone renews by itself (Known Issue 1, `docs/RENEWAL_SETUP.md`). SideStore was put
  on with its own installer (iloader), the official WireGuard app with SideStore's built-in proxy carries the
  loopback tunnel on iOS 26.6, and the pairing file from `tools/phone_pairing.py` was accepted. SideStore
  installed the app in place and "Refresh All" renewed both apps with the cable out in four seconds. Not
  yet seen: the daily automation with the phone locked, and a renewal on a later day.
- 2026-12-12: the 7 days were looked into (Known Issue 1). `tools/expiry.py` reads the real end date from
  the phone; Sideloadly's background helper was seen to renew the app by itself over the cable (forced once:
  eight minutes, no window, no password); `tools/sideload.py` now prints the version it read back from the
  phone beside INSTALLED. For renewal on the phone itself `tools/phone_pairing.py` was written and the
  route was read through in SideStore's source; nothing of it is on the phone yet.
- 2026-12-12, 1.5 "delights and finish" (`72a96ca`): the Home page carries the app's sign and greets her by
  the time of day with the number of videos she has made; when a video is saved, paper falls once, the tick
  pops in and a line of praise stands above the title; every second photo steps back instead of coming
  closer; a style's opening and closing words stand on a soft dark veil and are larger on a wide video.
  Checked: 96 unit tests and the walk-through in CI, in English (run 48921392684) and in Nepali (run
  48921439779), and the walk-through on the real phone in both languages, no failure anywhere.
- 2026-12-12, 1.4 "fast and smooth" (`3e8b1bd`; run 48919063070: 93 unit tests and the walk-through
  passed): the picture follows a slider or a dragged text (a started
  preview build is never thrown away, a change of look is swapped in place); opened files and drawn texts are
  kept between builds and the next photos are decoded ahead; covers of "My videos" are kept beside each
  project; clip pictures no longer flash grey; three items are fetched at a time; the smaller copy is made
  from the finished file; the wait wheel shows only after 0.4 s of real waiting; a one-time welcome page asks
  for the language; last time's style comes first.
- 2026-12-12, 1.3 "never leaves her stuck" (`32565a3`): a Stop button and an iCloud line after 20 s of waiting
  for picked items, and what already came in is kept; the room on the phone is checked before a save, and a
  full phone gets its own words; a save that the lock button or another app stopped starts again by itself; a
  finished file that Photos did not take is remembered; a clip whose file is gone stops the save with words
  that say what to do; the screen stays on for five minutes after every press; a second touch right after a
  panel opens is ignored for 0.4 s; a line on the preview when the phone's volume is nearly off; the player
  stops after a call or pulled-out earphones; a counted 3, 2, 1 before a voice recording; a tune when a save
  is finished; projects are no longer in the phone backup and downloaded songs live in Caches; a launch
  screen with the app's colour and sign; each Home card says how much room its video takes.
- 2026-12-12, 1.2 "reads right and looks finished" (`a5d56db`): the Nepali wording was gone through against
  one glossary; solid red only on "Yes, delete"; panel edges, tool tiles, slider tracks and disabled buttons
  were made readable; the first Nepali walk-throughs were photographed.
- 2026-12-12: the repo was made public (free macOS minutes); `tools/phone_test.py` and the `runner` job were
  added so the tap-through can run on the real iPhone.
- 2026-12-11, night, 1.1 (`adc89dc`): a friction review (`docs/FRICTION_REVIEW.md`) gave 24 findings and all
  were fixed: music is quiet under videos with speech; "Finished" goes Home; saving an unchanged video again
  shows the saved page at once; Cancel while saving says the video was not saved; Add is always visible
  beside the film strip; Delete sits beside Cut; "Remove everything before / after here" really removes the
  other clips too; a new take replaces the old one; the mixer (not the project) turns the other sounds down
  only while she talks; typing a caption is one Undo step; fun sounds are never cut off at the end; items
  that could not be loaded are named; Nepali words match the buttons.
- 2026-12-11, night, 1.0 (`4225918`): the first full build passed the whole smoke test on the Intel runner:
  67 unit tests and the tap-through of every screen (run 48818764666).
- 2026-12-11: project created and built in one evening by parallel agents against the two contracts. After
  the owner's first hands-on use the same evening: one-tap saving, the reworked voice-over, recordings also
  saved to Photos, "Remove everything before / after here", green screen, fun sounds, templates, the "do it
  for me" start, the "More music" library.

## Known Issues / Next Steps
1. The free signature runs out 7 days after each install or renewal (`python tools/expiry.py` reads the end
   date from the phone). The owner's rules, 2026-12-12: no paid routes, and the phone itself must renew,
   because the maintainer's PC will not be there for it. Where that stands (the set-up step by step, its
   traps, and what to do when it stops: `docs/RENEWAL_SETUP.md`):
   - PROVEN on 2026-12-12: the phone renews by itself. SideStore (the nightly of 2026-10-27, `cd260851`),
     signed in with the free Apple ID, installed the app in place, and "Refresh All" renewed the app and
     SideStore with the cable out, in four seconds. The official WireGuard app with SideStore's built-in
     proxy carries the loopback tunnel on iOS 26.6, and the pairing file from `tools/phone_pairing.py`
     was accepted (the failure reported in SideStore issue 1816 did not happen).
   - PROVEN the same afternoon: a Shortcuts automation (trigger Charger, both "Is Connected" and "Is
     Disconnected", Run Immediately, action "Refresh All Apps") renews both apps in the background at
     every plug and unplug: 12.6 s with the cable out, 13.7 s on replug, then 5.7 s with the phone locked
     (the lock was recorded from the PC four seconds before the pull) and the cable out, and 15.3 s when
     SideStore had to start from nothing. The Shortcuts app had to be installed from the App Store first:
     it was not on the phone. WireGuard's On-Demand Activation is on (read from its screen).
   - SEEN 2026-12-13: a renewal on a later day that nobody pressed for. The charger automation renewed
     both apps at 15:43 (SideStore's log, `BackgroundRefreshAppsOperation`, 4.6 s). One try earlier that
     day had failed ("Failed to Refresh Apps, The network connection was lost"), which the design allows.
   - FIXED 2026-12-13: the card "All apps have been refreshed." that stayed on her screen after every
     renewal until Done was tapped (his complaint). It is the action's own answer, shown because the
     action's hidden "Show When Run" was on; the automation now runs an action with it off, put in from
     the PC through the phone's clipboard (`docs/RENEWAL_SETUP.md`, "Step 9"). Proven by a test
     automation with the same action: renewal SUCCESS, no card. SideStore's own notification after a
     FAILED renewal still shows, on purpose.
   - To look at on the same later day: every renewal leaves the old signing profile on the phone
     (SideStore's refresh installs the new one and removes nothing; 29 were there after the first day,
     the oldest made 2026-12-11 14:46 UTC, each valid 7 days). Whether iOS clears expired ones by itself
     is not known. If that oldest one is still listed after 2026-12-18 14:46 UTC, they pile up, and with
     the charger automation that would be thousands in a year: then let the automation fire once a day
     only, or remove expired ones from a PC (`python -m pymobiledevice3 provision remove <uuid>`).
   - Nothing on the phone can move the date itself: it sits inside the profile Apple signed, so the app
     will always say "7 days". An expired app keeps its videos and installing over it brings them back.
     Deleting the app icon is the only thing that loses them.
   - One free Apple ID holds exactly one development certificate (Apple error 7460). iloader on the PC
     made it and SideStore on the phone carries the same one. So `tools/sideload.py` (Sideloadly) must
     not be used for this Apple ID any more: it would have to revoke that certificate. Sideloadly's
     automatic renewal was switched off for this Apple ID. A new build is signed on the phone through
     SideStore, or on the PC with iloader's "Import IPA".
   - Renewal now depends on: WireGuard's tunnel being on (On-Demand keeps it on); SideStore's helper
     ("anisette") server answering within 15 seconds at that moment; Apple accepting the stored sign-in
     without a new code; the automation firing; SideStore, WireGuard and Shortcuts staying on the phone.
     The helper server is the weak part: it was slow or silent at times that day, the 21 other servers on
     SideStore's list are no proven fallback (the phone's stored sign-in identity may only work on the
     server that made it), and a background run has 27 seconds in all. A failed try costs nothing: the
     next plug or unplug tries again, and seven days of failed tries must pass before the app stops
     opening.
   - This nightly shows a block "DIAGNOSTICS > Developer Options" at the end of SideStore's Settings (it
     switches it on at every start). Nobody should tap anything there.
   - If both SideStore and the app have run out: a PC with iloader is needed once (sign in, install
     SideStore, install the app through it). If the phone can never be made to renew reliably: a small
     always-on computer near the phone could do it over Wi-Fi (not built), or a web app, which never
     expires but would be another program.
2. Not built from the polish review: 52 (the phone's Larger Text setting for the reading lines), 55 (VoiceOver
   names for choices and sliders), 60 (falling paper and flowers inside the birthday and festival videos).
3. A video that got a voice-over with the build of the first evening has its clips at 0.25 and its music at
   0.15 stored in the project; with the mixer ducking of the later builds those are turned down twice under
   her voice. The Sound and Music sliders fix it; nothing migrates them.
4. The Cut buttons do not shift texts, voice-overs or fun sounds on the timeline; only a style's closing words follow.
5. If she deletes a saved video from Photos herself and presses Save on the unchanged project, the app still
   says it is in the gallery (Share works; any real edit saves normally).
6. A preview build that never ends would freeze the preview until she leaves the editor (since 1.4 a build is
   not thrown away). No such build has been seen; a time limit would be the fix.
7. Ideas not built: automatic
   captions (Apple's speech recognition has no Nepali).
8. `HelpView` credits the "More music" author in one line, not per song (each song's credit is in the JSON).
9. Not yet seen on real material (1.6): "No cloth: the phone finds the person" has never had a real person
   in front of it (the walk-through's video is colour bars), and the looks and the polish engine were
   judged on the tests' pictures only, not on her own videos. Try both once on a real video. For one video
   the polish goes off in Magic ("No, leave it as it is").

## Credentials / Config
No API keys. The sideload Apple IDs and passwords live in `~/.env` on the maintainer's PC (keys named in `CLAUDE.local.md`), never in the repo.
