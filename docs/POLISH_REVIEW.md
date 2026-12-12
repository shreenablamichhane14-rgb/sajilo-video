# Polish review, 2026-12-12

After version 1.1 the owner asked: "this is good but could be best ... polish and smoke test until its version 1.5".
Six reviewers looked at the build through one lens each (look and layout, Nepali wording, robustness, speed and
smoothness, accessibility and reach, small delights). 62 findings, numbered [1] to [62], each with its fix.

Plan of the rounds:
- 1.2 "reads right and looks finished": 1, 2, 4, 5, 6, 7, 8, 9, 11, 12 to 21, 23, 47, 50, 51, 53, 54 (3 and 22: the walk-through also runs in Nepali)
- 1.3 "never leaves her stuck": 24 to 33, 44, 45, 46, 48, 49
- 1.4 "fast and smooth": 34 to 43
- 1.5 "delights and finish": 10, 52, 55, 56 to 62

```
######## look and layout (11)

[1] CONFUSES / small :: Every tool panel ends in a knife cut with 50 empty points under it, and nothing says the list goes on
   FILES: ios/Sources/UI/Theme.swift:341-345 (PanelScaffold); ios/Sources/UI/Editor/EditorScreen.swift:131-135; ios/Sources/UI/Panels/Clip/VolumePanel.swift:41
   SHE: In Styles, Fun sounds, Sticker, Shape, Blend, Light, Cut and Sound the last thing on screen is sliced straight through: half a line of words, half an orange button, the top of two round buttons. Below the slice the panel is empty. It looks broken, and she cannot tell that the list can be pushed up, because a cut picture and a finished page look the same.
   PROOF: Screenshots are 1206x2622 px = 402x874 pt. In ui-09, ui-13, ui-14, ui-20, ui-26, ui-28, ui-30, ui-34, ui-36, ui-42 the content stops at the same line, about 826 pt, and the card colour runs on empty to 874. Cause: EditorScreen.swift:133-134 clips the panel at the safe-area line (840) and PanelScaffold pads 16 pt inside it (Theme.swift:343), so 16 pt of padding plus the 34 pt home-indicator band stay empty under a hard clip. ui-09: the Family tile is cut through its second line of words. ui-14: the second orange button is cut in half. ui-26: 'Same for all clips' is cut although friction fix 23 said it was fully visible (the film strip was added above the panel afterwards).
   FIX: Theme.swift, PanelScaffold.body. Replace the lines
    content()
}
.padding(Theme.pad)
with
    content()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LinearGradient(colors: [Theme.card.opacity(0), Theme.card], startPoint: .top, endPoint: .bottom)
                .frame(height: Theme.pad)
                .allowsHitTesting(false)
        }
}
.padding([.top, .horizontal], Theme.pad)
(safeAreaInset is iOS 15). New behaviour: a panel that fits looks exactly as today (the 16 pt are still kept free under it). A panel that scrolls now shows its content 16 pt further down, and the last 16 pt fade softly into the panel colour instead of being sliced, which reads as 'there is more'. At the end of the list the last control still stops 16 pt above the edge. Worst case if a nested scroll view does not pick the inset up: it behaves like today's padding, so nothing can get worse. Second edit so that Sound fits without touching the fade on a 402x874 phone: VolumePanel.swift:41 change spacing: 14 to spacing: 10 (80 + 10 + 64 + 10 + 64 = 228 pt, the height that is free today). Check with one CI walk-through: ui-26 must show all of 'Same for all clips', ui-09 a soft lower edge.

[2] CONFUSES / small :: With a tool open, a tall phone video shrinks to a picture 84 points wide
   FILES: ios/Sources/UI/Editor/EditorScreen.swift:28-30, 133, 162-172
   SHE: Her own videos are filmed upright. When she opens Light, Turn or Green screen on one of them, the video she is supposed to judge is a strip about as wide as her thumb in the middle of a black bar, smaller than one tile of the Look row. She cannot see what the slider does to a face.
   PROOF: ui-38, ui-39, ui-42: tall (9:16) video, clip tool open: the picture is 249 px wide and 441 px high = 83 x 147 pt on a 402 pt wide screen. In ui-38 about 70 pt of the Green screen panel under the big button are empty at the same moment. Cause: EditorScreen.panelLimit gives every panel min(half, room, 400) and leaves the preview its minimum of 150 pt (line 167), whatever the panel needs; with the film strip above the panel: 778 - 68 - 124 - 92 - 150 = 344 pt of panel.
   FIX: EditorScreen.swift. 1) Add under clipTools:
    /// The tools where she judges the picture itself. Their panels scroll, so they can give room to a tall video.
    private static let pictureTools: [EditorTool] = [.adjust, .rotate, .greenScreen]
2) Change the signature to panelLimit(total: CGFloat, compact: Bool, strip: Bool, tool: EditorTool) and replace the line `let smallestPreview: CGFloat = compact ? 80 : 150` with
    let tall = vm.renderSize.height > vm.renderSize.width * 1.2
    let roomy = tall && EditorScreen.pictureTools.contains(tool)
    let smallestPreview: CGFloat = compact ? 80 : (roomy ? 210 : 150)
3) Line 133: pass tool: tool. New behaviour on her phone: in Light, Turn and Green screen a tall video is 118 x 210 pt (twice the area), the film strip stays, the panel is 284 pt. Nothing is lost: Light shows its first two sliders completely (2 x 80 + 16 = 176 of 184 pt free, as today the rest scrolls), Turn needs 184 pt, Green screen's start page about 180 pt. Wide videos and all other tools are unchanged. Look and Speed are left out on purpose: they have no vertical scroll view, so a shorter panel could cut their last line.

[3] LOOKS-UNFINISHED / small :: No screenshot of a Nepali screen exists: the language she reads has never been looked at
   FILES: .github/workflows/ios-build.yml:10-18 and :159; ios/UITests/SmokeUITests.swift:29-30
   SHE: Nepali words are longer and taller than the English ones. Where an English hint takes two lines hers may take three or four, a button label may shrink to 60 percent, and a panel that fits in English may lose its last button. Nobody has seen any of this yet, so every layout number in this review holds for English only.
   PROOF: All 46 screenshots in build_artifacts/fixes-48824462142/test-shots and build_artifacts/48818764666/test-shots are English. SmokeUITests.swift:29 reads the language from the environment (UI_LANGUAGE, default en), but the workflow's test step (ios-build.yml:159) passes only TEST_RUNNER_SHOTS_DIR, so the walk-through can only ever run in English.
   FIX: ios-build.yml: add a third input under workflow_dispatch.inputs:
      ui_language:
        description: "Language of the walk-through screenshots (en or ne)"
        type: string
        default: "en"
and change line 159 to
          TEST_RUNNER_SHOTS_DIR="$RUNNER_TEMP/shots" TEST_RUNNER_UI_LANGUAGE="${{ inputs.ui_language || 'en' }}" xcodebuild \
(xcodebuild hands TEST_RUNNER_ variables to the test with the prefix removed, as it already does for SHOTS_DIR). Then run once: gh workflow run ios-build --ref main -f tests=true -f ui_language=ne, fetch with tools/ci.py and look at every shot for shrunken or cut Devanagari before the 1.2 round is called done. No app code changes.

[4] CONFUSES / small :: The loudest thing in Music, Sticker, Text, My voice and Order is a solid red delete button
   FILES: ios/Sources/UI/Theme.swift (new control after BigButton, line 129); ios/Sources/UI/Panels/Sound/MusicPanel.swift:194; ios/Sources/UI/Panels/Project/StickerPanel.swift:106; ios/Sources/UI/Panels/Project/TextPanel.swift:246; ios/Sources/UI/Panels/Sound/VoicePanel.swift:831; ios/Sources/UI/Panels/Clip/ArrangePanel.swift:60
   SHE: She opens Music to choose a tune and the first thing that meets her eye is a full-width red slab 'Remove music', far heavier than the tunes she came for. The same red slab closes the Sticker, Text and Order panels. On Home, Delete is quiet: grey with red words. Red filled means 'danger, sure?' on the question cards and 'ordinary button' in the panels, so the colour teaches her nothing.
   PROOF: ui-17: 'Remove music' is the only filled colour block in the panel besides Done, directly under the loudness slider. ui-29 and ui-42: red filled 'Delete' at the fold of Sticker and Order. ui-01: the Home card's Delete is Theme.cardHi with Theme.danger words (HomeView.swift:453-469). All five panel buttons use BigButton(kind: .danger), the same style as the 'Yes, delete' answers (EditorScreen.swift:279, ArrangePanel.swift:78).
   FIX: Rule: solid red only on the 'Yes, delete' answer; a button that only asks, or that Undo takes back, is grey with red words like Home. Theme.swift, add after BigButton (do not add a case to BigButtonKind: GreenScreenPanel.swift:76-89 switches over it too):
/// A delete button that only asks first or can be undone: grey with red words.
struct QuietDangerButton: View {
    let title: String
    let icon: String?
    let id: String?
    let action: () -> Void

    init(_ title: String, icon: String? = "trash", id: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.id = id
        self.action = action
    }

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            HStack(spacing: 12) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 26, weight: .bold))
                }
                Text(title)
                    .font(Theme.buttonFont)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .foregroundColor(Theme.danger)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .axID(id)
    }
}
Then at the five places listed replace `BigButton(<title>, icon: "trash", kind: .danger, id: <id>` by `QuietDangerButton(<title>, icon: "trash", id: <id>` (music.remove, sticker.delete, text.delete, voice.delete.<index>, arrange.delete); the trailing closure or action: argument stays as it is. Identifiers are unchanged, so the smoke test still finds them. All 'Yes, delete' buttons stay solid red.

[5] CONFUSES / small :: On the saved page the button that means 'I am done' is the grey one
   FILES: ios/Sources/UI/Export/ExportFlowView.swift:334 and :358
   SHE: Everywhere else green with a tick means finished: the green Done of every panel, the green Save video. On the page that tells her the video is saved she gets a green 'See it in Photos', an orange 'Share', a grey 'Finished' with a tick, and an outlined fourth button: four looks in one column. The green one takes her out of the app into Photos, and the one that really ends the job is the dullest.
   PROOF: ExportFlowView.swift:334 export.openPhotos is kind .good, :339-356 Share is Theme.accent, :358 export.done is kind .secondary, :361 ExportQuietButton is outlined. ui-47 (older build, without the Photos button) already shows grey 'Finished' under orange 'Share'. PanelScaffold's Done (Theme.swift:327-337) and the editor's Save video (EditorScreen.swift:221) are Theme.good.
   FIX: ExportFlowView.swift line 334: change kind: .good to kind: .secondary. Line 358: change kind: .secondary to kind: .good. New look from the top: grey 'See it in Photos', orange 'Share' (the reason she made the video), green 'Finished' with its tick, outlined 'Make a smaller copy'. Green then means done on every screen of the app. Nothing else changes; 'Allow it in Settings' and the green 'Try again' on the refused and failed pages stay as they are.

[6] LOOKS-UNFINISHED / small :: Light and Order are cut off at 230 points with empty panel below, and Order's delete button is sliced in half
   FILES: ios/Sources/UI/Panels/Clip/AdjustPanel.swift:63; ios/Sources/UI/Panels/Clip/RotatePanel.swift:54; ios/Sources/UI/Panels/Clip/ArrangePanel.swift:57-67
   SHE: With one recorded video (the commonest case) she opens Light: the list of sliders is cut after two and a half sliders although about 43 points of empty panel lie under the cut. In Order the red 'Delete this clip' shows only its top half with a trash can and half a line of letters.
   PROOF: ui-42 and ui-43: 'Delete this clip' is cut through its words. Code: AdjustPanel.swift:63, RotatePanel.swift:54 and ArrangePanel.swift:67 still carry .frame(maxHeight: 230), the same cap friction fix 23 removed from the Sound panel. With a single clip there is no film strip (EditorScreen.showsStrip needs more than one clip), the panel is min(389, 436, 400) = 389 pt, and 389 - 16 - 72 - 12 - 16 = 273 pt are free for the list, of which the cap uses 230. Order's content is 29 + 12 + 64 + 12 + 64 + 12 + 64 = 257 pt, more than the 228 pt free when the strip shows.
   FIX: 1) Delete the line .frame(maxHeight: 230) in AdjustPanel.swift:63, RotatePanel.swift:54 and ArrangePanel.swift:67 (EditorScreen.swift:133 already limits and clips the panel; the other panels use a plain ScrollView). 2) ArrangePanel.swift lines 57-63: put the two last buttons on one line, like Move earlier and Move later above them:
                HStack(spacing: 10) {
                    BigButton(T("Make a copy", "अर्को उस्तै बनाउनुहोस्"), icon: "square.on.square", kind: .secondary, id: "arrange.copy") {
                        vm.duplicateClip(clip.id)
                    }
                    BigButton(T("Delete this clip", "यो टुक्रा मेटाउनुहोस्"), icon: "trash", kind: .danger, id: "arrange.delete") {
                        vm.pause()
                        asking = true
                    }
                }
(use QuietDangerButton here if the red-button finding is taken). New behaviour: Order is 29 + 12 + 64 + 12 + 64 = 181 pt tall, so both rows are completely on screen with the film strip above; Light and Turn use the whole panel.

[7] LOOKS-UNFINISHED / small :: Speed and Turn: two of four labels are shrunk and the two tiles of a pair are not the same height
   FILES: ios/Sources/UI/Panels/Clip/TrimPanel.swift:25-38 (ClipPanelTile)
   SHE: In Speed the words 'Slow' and 'Normal' are large and 'Fast' and 'Very fast' right under them are clearly smaller, as if they mattered less or were greyed. In Turn the tile 'Show all of it' is a little shorter than 'Fill the screen' beside it, so the pair looks crooked.
   PROOF: ui-24 and ui-25: 'Slow' and 'Normal' are about 20 pt type, 'Fast' and 'Very fast' about 15 pt, all four tiles 72 pt high. ui-32 and ui-33: the left tile spans 2092-2312, the right 2085-2318 (image px): 7 pt taller. Cause in ClipPanelTile: the icon has no fixed height (the hare and the crop sign are taller than the tortoise and the play triangle), and the text has minimumScaleFactor(0.6) without a fixed height, so when the column offers the row 72 pt the text gives way instead of the tile growing.
   FIX: TrimPanel.swift, ClipPanelTile.body: 1) line 27 becomes
                    Image(systemName: icon).font(.system(size: 26, weight: .bold)).frame(height: 30)
2) add one modifier to the Text after .minimumScaleFactor(0.6):
                    .fixedSize(horizontal: false, vertical: true)
3) line 38: change minHeight: 72 to minHeight: 76. New behaviour: every tile with one line of words is exactly 8 + 30 + 6 + 24 + 8 = 76 pt, the label is always full size (it still shrinks only when a word is too wide), and the two tiles of a pair match. Speed grows by 8 pt in all (196 pt, 228 are free); the photo seconds tiles in Shorten have no icon and only gain 4 pt of height.

[8] LOOKS-UNFINISHED / small :: The tool row shows an empty grey box between 'Shorten' and 'More'
   FILES: ios/Sources/UI/Editor/EditorToolbar.swift:82-84, 101-114, 161-163
   SHE: On the main editing screen, which she sees more than any other, the fourth tool is a blank grey stub with no picture and no word, squeezed against the More button. It looks like a button that failed to load, and it sits exactly where 'Cut' is.
   PROOF: ui-04, ui-05, ui-06: at x 903-978 of 1185 (image px) a grey block 86 pt high and about 26 pt wide with no icon. Layout: 402 - 8 - 56 (More) - 6 = 332 pt of row; 12 + 3 x (88 + 10) = 306, so 26 pt of the fourth 88 pt button show, and its icon sits at its centre (44 pt), out of sight.
   FIX: Let the row fade out at its right end, so a part-visible button reads as 'the row goes on' instead of a broken box. EditorToolbar.swift: 1) lines 82-84 become
                ScrollView(.horizontal, showsIndicators: false) {
                    toolRow
                }
                .mask {
                    HStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [Color.black, Color.black.opacity(0)], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 28)
                    }
                }
2) so that the last tool is not faded at the end of the row: in toolRow, after the second ForEach, add
            Color.clear.frame(width: 22, height: 1).id("tool.row.end")
3) in showMore replace proxy.scrollTo(ids[count - 1], anchor: .trailing) by proxy.scrollTo("tool.row.end", anchor: .trailing). New behaviour: at the start the 26 pt stub melts into the background; after a press of More a half-visible button fades at the right; at the end of the row 'Order' stands 32 pt clear of the fade. Frames and identifiers do not change, so the smoke test's on-screen rule (SmokeUITests.swift:69-81) is not touched.

[9] LOOKS-UNFINISHED / small :: A short piece is labelled '0:00' in the film strip
   FILES: ios/Sources/UI/Editor/FilmstripView.swift:119
   SHE: After she cuts a video in two or makes a piece faster, a card in the row of pictures says '0:00', as if the piece had no length or the cut had gone wrong. The Speed panel right under it says 'Length now: 0.7 s' for the same piece.
   PROOF: ui-25, ui-26, ui-27, ui-30 to ui-33: the selected card shows a camera sign and '0:00' while the panel text in ui-25 reads 'Length now: 0.7 s'. ui-38 to ui-43: the first card shows '0:00'. FilmstripView.swift:119 uses TimeText.clock, which rounds down to whole seconds (Theme.swift:41-44).
   FIX: FilmstripView.swift line 119: replace
            Text(TimeText.clock(clip.playDuration))
by
            Text(clip.playDuration < 1 ? TimeText.seconds(clip.playDuration) : TimeText.clock(clip.playDuration))
New behaviour: pieces shorter than one second read '0.7 s' (Nepali '0.7 से', TimeText.seconds already exists); everything from one second up reads '0:01', '0:04' as today. The badge keeps its size: both forms are five characters.

[10] LOOKS-UNFINISHED / medium :: The app opens on a bare black screen, and the first screen has no face of its own
   FILES: ios/project.yml:22; ios/Sources/Resources/Assets.xcassets (two new sets); ios/Sources/UI/Home/HomeView.swift:61-67 and 117-125
   SHE: She taps the orange icon and for a moment sees nothing at all, a black screen, then the dark home page with plain white words. A bought app shows its sign while it opens. With no videos yet, the lower half of Home is one grey sentence in a box that looks like a switched-off button.
   PROOF: project.yml:22 has UILaunchScreen: {} and UIUserInterfaceStyle Dark, so iOS draws its plain black launch screen; the first SwiftUI frame is Theme.bg (0.07, 0.075, 0.09), a visible step from black. HomeView.header is a Text only (ui-01, ui-48), and the empty state (HomeView.swift:117-125) is a dim sentence in a card with the same shape as the real video cards. Otherwise the empty Home is sound: title, two utility buttons, two very large start buttons and the sentence fit on one 874 pt screen with nothing cut.
   FIX: 1) New file ios/Sources/Resources/Assets.xcassets/LaunchBackground.colorset/Contents.json: a copy of AccentColor.colorset/Contents.json with red 0.070, green 0.075, blue 0.090. 2) New folder LaunchLogo.imageset with launch-logo.png, launch-logo@2x.png, launch-logo@3x.png (120, 240, 360 px) and Contents.json: {"images":[{"filename":"launch-logo.png","idiom":"universal","scale":"1x"},{"filename":"launch-logo@2x.png","idiom":"universal","scale":"2x"},{"filename":"launch-logo@3x.png","idiom":"universal","scale":"3x"}],"info":{"author":"xcode","version":1}}. Make the three files from the app icon with Pillow (add to tools/make_icon.py): for s in (1, 2, 3): side = 120 * s; im = Image.open(icon_1024).convert('RGBA').resize((side, side), Image.LANCZOS); mask = Image.new('L', (side, side), 0); ImageDraw.Draw(mask).rounded_rectangle((0, 0, side - 1, side - 1), radius=int(side * 0.225), fill=255); im.putalpha(mask); save. 3) project.yml line 22 becomes
        UILaunchScreen:
          UIColorName: LaunchBackground
          UIImageName: LaunchLogo
          UIImageRespectsSafeAreaInsets: true
New behaviour: the app opens on its own dark colour with the orange play sign in the middle, then Home appears with no colour jump. (iOS keeps an old launch picture until the app is removed or the phone restarted; a fresh install shows the new one.) 4) HomeView.header: wrap the title in HStack(spacing: 12) { Image("LaunchLogo").resizable().frame(width: 44, height: 44); Text(...) } so Home carries the same sign. 5) Empty state: put Image(systemName: "video.fill").font(.system(size: 28, weight: .bold)).foregroundColor(Theme.textDim) in an HStack(spacing: 12) before the sentence, so the box reads as a note and not as a dead button.

[11] NICE-TO-HAVE / small :: Three panels spend a third line on their hint, and the green Done sits at a different height from panel to panel
   FILES: ios/Sources/UI/Theme.swift:312 (PanelScaffold header); ios/Sources/UI/Panels/Clip/SplitPanel.swift:37; ios/Sources/UI/Panels/Extra/EffectsPanel.swift:74; ios/Sources/UI/Panels/Sound/VoicePanel.swift:223
   SHE: The green Done button is the way out of every panel, but in Cut, Fun sounds and My voice it hangs about 10 points lower than everywhere else, because the hint beside it runs to three lines in a column squeezed to a little over half the width. Those 21 points are missing below: in Cut the third button, 'Only cut in two here', is only a grey sliver at the bottom edge.
   PROOF: ui-13: hint 'Move the slider to the / place. Then press one of / the buttons.' on three lines, Done centred at y 1645 px against 1615 in ui-11 and ui-24; only the top edge of the third button shows at 2370-2430. ui-20 (Fun sounds) and ui-41 (My voice): three-line hints, Done at 1512 against 1482. PanelScaffold lays title and hint beside Done in HStack(alignment: .center) (Theme.swift:312).
   FIX: 1) Theme.swift:312: change HStack(alignment: .center, spacing: 12) to HStack(alignment: .top, spacing: 12). Done then starts at the same place in every panel whatever the hint's length. 2) Shorten the three English hints to two lines of at most about 24 letters each: SplitPanel.swift:37 "Move the slider to the place. Press a button."; EffectsPanel.swift:74 "Tap a sound, then press \"Put it here\"."; VoicePanel.swift:223 "After 3, 2, 1 talk while the video plays." Each panel gains 21 pt. In Cut, together with the first finding, 'Only cut in two here' then shows about half of itself with its scissors and words instead of a sliver. Leave the Nepali halves until the Nepali screenshots exist (third finding) and then cut any hint that runs to more than two lines the same way.

######## nepali wording (12)

[12] CONFUSES / small :: A single piece is called "भिडियो" in Look, Speed and Sound, so "सबै भिडियोमा लगाउनुहोस्" reads as "put it on all my videos"
   FILES: ios/Sources/UI/Panels/Clip/FilterPanel.swift:43,45; ios/Sources/UI/Panels/Clip/VolumePanel.swift:15,43,65; ios/Sources/UI/Panels/Clip/SpeedPanel.swift:14; ios/Sources/UI/Panels/Clip/ArrangePanel.swift:39
   SHE: Home taught her that "भिडियो" is a whole saved video ("मेरा भिडियोहरू"). In Look she sees the button "सबै भिडियोमा लगाउनुहोस्" and in Sound "सबै भिडियोमा यस्तै": she cannot tell whether this touches her other saved videos, and half of her pieces are photos, which the word leaves out although the button changes them too. In Order the orange line says "4 मध्ये 2 नम्बर" with no noun at all.
   PROOF: The glossary word for one piece is टुक्रा: Home card "\(count) टुक्रा" (HomeView.swift:412), film strip label "टुक्रा" (FilmstripView.swift:111), delete question "भिडियोको यो टुक्रा" (EditorScreen.swift:269), and friction finding 14 already moved ArrangePanel from "यो भिडियो" to "यो टुक्रा". These six strings in the neighbouring clip panels were not moved. The English halves all say "clip". vm.updateAllClips in FilterPanel.swift:47 and VolumePanel.swift:67 changes photos as well as videos.
   FIX: Nepali halves only, English unchanged.
FilterPanel.swift:43  "अब सबै भिडियोमा यही रङ लाग्यो।" -> "अब सबै टुक्रामा यही रङ लाग्यो।"
FilterPanel.swift:45  "सबै भिडियोमा लगाउनुहोस्" -> "सबै टुक्रामा लगाउनुहोस्"
VolumePanel.swift:15  "यो भिडियोको आवाज ठूलो वा सानो बनाउनुहोस्।" -> "यो टुक्राको आवाज ठूलो वा सानो बनाउनुहोस्।"
VolumePanel.swift:43  "अब सबै भिडियोको आवाज यस्तै भयो।" -> "अब सबै टुक्राको आवाज यस्तै भयो।"
VolumePanel.swift:65  "सबै भिडियोमा यस्तै" -> "सबै टुक्रामा यस्तै"
SpeedPanel.swift:14  "यो भिडियो कति छिटो चल्ने छान्नुहोस्।" -> "यो टुक्रा कति छिटो चल्ने, छान्नुहोस्।"
ArrangePanel.swift:39  "\(count) मध्ये \(index + 1) नम्बर" -> "\(count) मध्ये टुक्रा \(index + 1)"
Leave "यो भिडियोमा आफ्नै आवाज छैन" (VolumePanel.swift:22) and "यहाँ अहिले कुनै भिडियो छैन": there the word is right.

[13] WRONG-RESULT / small :: "अगाडि" means earlier in three places and later in a fourth; the fun-sound note says the opposite of what happened
   FILES: ios/Sources/UI/Panels/Extra/EffectsPanel.swift:295; ios/Sources/UI/Panels/Clip/ArrangePanel.swift:16,46,51; ios/Sources/UI/Panels/Clip/TrimPanel.swift:391,392; ios/Sources/UI/Editor/EditorScreen.swift:402,417
   SHE: She puts clapping at the end of the video. The app moves it earlier so it fits and tells her "ताली अलि अगाडि, 0:28 मा राखियो". For a video, "अगाडि" is what people say for forward ("भिडियो अलि अगाडि लैजानु"), so she reads that the sound went further on, not back. In Order the two big buttons say "अगाडि सार्नुहोस्" and "पछाडि सार्नुहोस्", and "पछाडि" is also the Green screen word for behind the picture ("पछाडि के देखाउने").
   PROOF: EditorScreen.swift:417 T("Forward a little", "अलि अगाडि") uses अगाडि for later. ArrangePanel.swift:46 T("Move earlier", "अगाडि सार्नुहोस्"), TrimPanel.swift:391 T("earlier", "अगाडि") and EffectsPanel.swift:295 ("a little earlier" = "अलि अगाडि") use it for earlier. The Cut tool already has the unambiguous pair: SplitPanel.swift:47,51 "यहाँभन्दा अघिको भाग" / "पछिको भाग". GreenScreenPanel.swift:202,246 use पछाडि for behind. ui-42-tool-arrange.png shows the two Order buttons with left and right arrows under the film strip.
   FIX: Rule: time is always अघि / पहिले (earlier) and पछि (later); पछाडि stays only for behind the picture.
EffectsPanel.swift:295  "\(sound.symbol) \(name) अलि अगाडि, \(time) मा राखियो, ताकि भिडियो सकिनुअघि पूरै सुनियोस्।" -> "\(sound.symbol) \(name) अलि पहिले, \(time) मा राखियो। यसो गर्दा भिडियो सकिनुअघि पूरै सुनिन्छ।" (also drops the bookish "ताकि")
ArrangePanel.swift:16  "यो टुक्रा अगाडि वा पछाडि सार्नुहोस्।" -> "यो टुक्रा अघि वा पछि सार्नुहोस्।"
ArrangePanel.swift:46  "अगाडि सार्नुहोस्" -> "अघि सार्नुहोस्"
ArrangePanel.swift:51  "पछाडि सार्नुहोस्" -> "पछि सार्नुहोस्"
TrimPanel.swift:391  "अगाडि" -> "अघि";  TrimPanel.swift:392  "पछाडि" -> "पछि" (spoken labels of the minus and plus buttons)
EditorScreen.swift:402  "अलि पछाडि" -> "अलि अघि";  EditorScreen.swift:417  "अलि अगाडि" -> "अलि पछि" (spoken labels of the two round step buttons)

[14] CONFUSES / small :: Four sentences that say something else in Nepali than in English (Cut, microphone, Green screen, Shape)
   FILES: ios/Sources/UI/Panels/Clip/SplitPanel.swift:55; ios/Sources/UI/Panels/Sound/VoicePanel.swift:319; ios/Sources/UI/Panels/Extra/GreenScreenPanel.swift:150,350; ios/Sources/UI/Panels/Project/FormatPanel.swift:42
   SHE: Cut: the third button reads "यहाँ दुई टुक्रा मात्र पार्नुहोस्", which a reader takes as "make only two pieces here" (मात्र sits on "दुई टुक्रा"), not "only cut, remove nothing". My voice, when the microphone is refused: "...दिइएको छैन। दिनको लागि: ..." reads first as "for the day:" because दिन is also day. Green screen hint: "एउटै रङको हरियो वा नीलो पछाडिको भाग हटाउँछ" is a knot of four modifiers, while the button under it says simply "पछाडिको रङ हटाउनुहोस्". Shape: "चित्रले आकार नभरेमा खाली किनारा:" is written-office Nepali (the "-एमा" form) and uses चित्र for what Look and Turn call तस्बिर.
   PROOF: SplitPanel.swift:55 T("Only cut in two here", "यहाँ दुई टुक्रा मात्र पार्नुहोस्"). VoicePanel.swift:318-319 T("...To allow it: press Open Settings...", "...दिनको लागि: ..."); the camera message for the same situation (HomeView.swift:163) has no such clause and reads cleanly. GreenScreenPanel.swift:198 already has the natural wording "यो भिडियोको पछाडि एउटै हरियो वा नीलो रङ छ भने". FilterPanel.swift:18 and RotatePanel.swift:14 use तस्बिर for the video picture.
   FIX: SplitPanel.swift:55  "यहाँ दुई टुक्रा मात्र पार्नुहोस्" -> "यहाँ काटेर दुई टुक्रा पार्नुहोस्"
VoicePanel.swift:319  "यो एपलाई माइक चलाउन दिइएको छैन। दिनको लागि: \"सेटिङ खोल्नुहोस्\" थिच्नुहोस्, अनि Microphone खोलिदिनुहोस् र फर्केर आउनुहोस्।" -> "यो एपलाई माइक चलाउन दिइएको छैन। \"सेटिङ खोल्नुहोस्\" थिच्नुहोस्, अनि Microphone खोलिदिनुहोस् र फर्केर आउनुहोस्।"
GreenScreenPanel.swift:150  "एउटै रङको हरियो वा नीलो पछाडिको भाग हटाउँछ।" -> "पछाडिको एउटै हरियो वा नीलो रङ हटाउँछ।"
GreenScreenPanel.swift:350  "यसमा एउटै हरियो वा नीलो रङको पछाडिको भाग भेटिएन, त्यसैले मैले केही फेरिनँ।" -> "यसको पछाडि एउटै हरियो वा नीलो रङ भेटिएन, त्यसैले मैले केही फेरिनँ।"
FormatPanel.swift:42  "चित्रले आकार नभरेमा खाली किनारा:" -> "तस्बिरले पूरै ठाउँ भरेन भने छेउमा के राख्ने:"

[15] CONFUSES / small :: "स्लाइडर" is not a word she uses; five lines tell her to move a thing she cannot name
   FILES: ios/Sources/UI/Panels/Clip/SplitPanel.swift:18,38,87; ios/Sources/UI/Panels/Clip/AdjustPanel.swift:18; ios/Sources/UI/Panels/Sound/VoicePanel.swift:713
   SHE: Cut is the tool she needs most, and its one line of help starts "स्लाइडरलाई काट्ने ठाउँमा सार्नुहोस्". भिडियो, फोटो, सेभ, ग्यालरी and बटन are loan words she says herself; स्लाइडर is not, and nothing on the screen carries that word. What she actually sees is a white knob on an orange line.
   PROOF: ui-13-tool-split.png: the time control is an orange line with a white knob, above the panel, with no label. The app already found a way round the word once: EffectsPanel.swift:422 says "अहिले भिडियो जहाँ छ त्यहीँ". The five strings listed still say स्लाइडर.
   FIX: Name the thing by what she sees ("सेतो डल्लो") where she must move it, and speak of where the video is where only the place matters.
SplitPanel.swift:38  "स्लाइडरलाई काट्ने ठाउँमा सार्नुहोस्। अनि तलको एउटा बटन थिच्नुहोस्।" -> "माथिको सेतो डल्लो काट्ने ठाउँमा सार्नुहोस्। अनि तलको एउटा बटन थिच्नुहोस्।"
SplitPanel.swift:18  "स्लाइडर यहाँ छ: " -> "भिडियो अहिले यहाँ छ: "
SplitPanel.swift:87  "यो ठाउँ छेउको धेरै नजिक छ। स्लाइडर अलि सारेर फेरि थिच्नुहोस्।" -> "यो ठाउँ छेउको धेरै नजिक छ। सेतो डल्लो अलि सारेर फेरि थिच्नुहोस्।"
AdjustPanel.swift:18  "स्लाइडर सार्नुहोस्, वा - र + थिच्नुहोस्।" -> "सेतो डल्लो सार्नुहोस्, वा - र + थिच्नुहोस्।"
VoicePanel.swift:713  "\(startText) भनेको अहिले स्लाइडर भएको ठाउँ हो।" -> "\(startText) भनेको भिडियो अहिले भएको ठाउँ हो।"

[16] CONFUSES / small :: Delete has three verbs: मेट्नुहोस् on Home, मेटाउनुहोस् in the editor, and a question that asks हटाउने but answers मेटाउनुहोस्
   FILES: ios/Sources/UI/Editor/EditorToolbar.swift:106; ios/Sources/UI/Editor/EditorScreen.swift:269,279; ios/Sources/UI/Panels/Clip/ArrangePanel.swift:60,72,78; ios/Sources/UI/Panels/Clip/SplitPanel.swift:72
   SHE: On Home the red button is "मेट्नुहोस्" and the answer "हो, मेट्नुहोस्". In the editor the red tool is "मेटाउने" and the answer "हो, मेटाउनुहोस्". In Order she presses "यो टुक्रा मेटाउनुहोस्", is asked "यो टुक्रा भिडियोबाट हटाउने हो?" and must answer "हो, मेटाउनुहोस्": three words for one act in one dialog. A careful reader wonders whether मेट्नु, मेटाउनु and हटाउनु do different things.
   PROOF: HomeView.swift:152,460 and VoicePanel.swift:819,824,831 use the मेट् stem. EditorToolbar.swift:106, EditorScreen.swift:269,279 and ArrangePanel.swift:60,78 use मेटाउ. ArrangePanel.swift:72 asks with हटाउने. The sticker, text, sound and music dialogs are consistent inside themselves with हटाउ (question and answer match), so they can stay.
   FIX: Glossary: a whole thing of hers (a piece, a recording, a saved video) is मेट्नुहोस्; something laid on the video (text, sticker, fun sound, music, the colour behind) is हटाउनुहोस्. Change the मेटाउ stem to मेट् (it is also shorter on the 88 point tool button):
EditorToolbar.swift:106  "मेटाउने" -> "मेट्ने"
EditorScreen.swift:269  "भिडियोको यो टुक्रा मेटाउने हो?" -> "भिडियोको यो टुक्रा मेट्ने हो?"
EditorScreen.swift:279  "हो, मेटाउनुहोस्" -> "हो, मेट्नुहोस्"
ArrangePanel.swift:60  "यो टुक्रा मेटाउनुहोस्" -> "यो टुक्रा मेट्नुहोस्"
ArrangePanel.swift:72  "यो टुक्रा भिडियोबाट हटाउने हो?" -> "यो टुक्रा मेट्ने हो?"
ArrangePanel.swift:78  "हो, मेटाउनुहोस्" -> "हो, मेट्नुहोस्"
SplitPanel.swift:72  "अब दुई टुक्रा भए। एउटा हटाउन, त्यसलाई छानेर मेटाउने बटन थिच्नुहोस्।" -> "अब दुई टुक्रा भए। एउटा मेट्न, त्यसलाई छानेर \"मेट्ने\" बटन थिच्नुहोस्।"

[17] CONFUSES / small :: The Undo notes say it "फेरि आउँछ" while the button labelled "फेरि" is Redo, right beside "फिर्ता"
   FILES: ios/Sources/UI/Editor/EditorScreen.swift:274; ios/Sources/UI/Panels/Clip/ArrangePanel.swift:83; ios/Sources/UI/Panels/Clip/SplitPanel.swift:77,82; ios/Sources/UI/Panels/Sound/VoicePanel.swift:633
   SHE: After deleting a piece she reads "माथिको "फिर्ता" थिचे यो फेरि आउँछ". At the top there are two small look-alike buttons, "फिर्ता" and "फेरि". The sentence contains both words, and the one that matches what she wants ("फेरि", again) is the wrong button, greyed out at that moment. The delete question also writes the button name with single quotes and the word बटन, every other note with double quotes and without.
   PROOF: EditorScreen.swift:186 T("Undo", "फिर्ता") and :190 T("Redo", "फेरि") sit side by side (ui-05-editor.png, top bar). The five notes listed all describe Undo with the word फेरि. EditorScreen.swift:274 is the only string that writes 'फिर्ता' with single quotes.
   FIX: Keep both button labels; take the word फेरि out of the sentences about Undo.
EditorScreen.swift:274  "माथिको 'फिर्ता' बटन थिचे यो फेरि आउँछ।" -> "माथिको \"फिर्ता\" थिचे यो फर्केर आउँछ।"
ArrangePanel.swift:83  "माथिको \"फिर्ता\" थिचे यो फेरि आउँछ।" -> "माथिको \"फिर्ता\" थिचे यो फर्केर आउँछ।"
SplitPanel.swift:77  "अघिको भाग हट्यो। माथिको \"फिर्ता\" थिचे फेरि आउँछ।" -> "अघिको भाग हट्यो। माथिको \"फिर्ता\" थिचे फर्केर आउँछ।"
SplitPanel.swift:82  "पछिको भाग हट्यो। माथिको \"फिर्ता\" थिचे फेरि आउँछ।" -> "पछिको भाग हट्यो। माथिको \"फिर्ता\" थिचे फर्केर आउँछ।"
VoicePanel.swift:633  "रेकर्डिङ मेटियो। फेरि ल्याउन माथिको \"फिर्ता\" थिच्नुहोस्।" -> "रेकर्डिङ मेटियो। फर्काउन माथिको \"फिर्ता\" थिच्नुहोस्।"

[18] CONFUSES / small :: Bookish words on tools and labels: शैली, क्रम, मिलाउने, गाढापन, संस्करण, प्रयास
   FILES: ios/Sources/UI/Editor/EditorToolbar.swift:36,49,52; ios/Sources/UI/Panels/Project/TemplatePanel.swift:83,131,132; ios/Sources/UI/Panels/Clip/ArrangePanel.swift:15; ios/Sources/UI/Panels/Project/TransitionPanel.swift:16; ios/Sources/UI/Panels/Clip/AdjustPanel.swift:36; ios/Sources/UI/Home/HelpView.swift:32; ios/Sources/UI/Home/AddMediaSheet.swift:178; ios/Sources/UI/Home/HomeView.swift:234; ios/Sou
   SHE: The second tool of the row is "शैली", a literary word; the panel behind it explains itself with the everyday verb ("म पूरै भिडियो सजाइदिन्छु"). "क्रम" is a school word for what the panel calls moving a piece before or after. "मिलाउने" in everyday speech means to put in order or fix up, which is what the Order tool does, while the Blend panel itself speaks of मिसिने. The contrast slider is "गाढापन", a made noun. Help shows "संस्करण 1.0". Four error lines ask her to "प्रयास गर्नुहोस्" where the button she must press is called "फेरि गर्नुहोस्" or has its own name.
   PROOF: TemplatePanel.swift:84 "एउटा थिच्नुहोस्, म पूरै भिडियो सजाइदिन्छु।" under the title "तयारी शैली". TransitionPanel.swift:60,69 "बिस्तारै मिसिने", "एउटा बिस्तारै अर्कोमा मिसिन्छ" under the title "मिलाउने". AdjustPanel.swift:46 already uses the pair form "न्यानो / शीतल" for the next slider. docs/CONTRACT_UI.md rule 6 asks for "simple, warm, everyday spoken words".
   FIX: EditorToolbar.swift:36  "शैली" -> "सजावट"
TemplatePanel.swift:83  "तयारी शैली" -> "तयारी सजावट"
TemplatePanel.swift:131  "शैली नराख्ने" -> "सजावट नराख्ने"
TemplatePanel.swift:132  "तयारी शैली हटाउँछ" -> "तयारी सजावट हटाउँछ"
EditorToolbar.swift:52 and ArrangePanel.swift:15  "क्रम" -> "अघि पछि"
EditorToolbar.swift:49 and TransitionPanel.swift:16  "मिलाउने" -> "मिसाउने"
AdjustPanel.swift:36  "गाढापन" -> "फिक्का / गाढा"
HelpView.swift:32  "संस्करण" -> "भर्सन"
AddMediaSheet.swift:178 and HomeView.swift:234  "खिचेको भिडियो खोल्न सकिएन। कृपया फेरि एकपटक प्रयास गर्नुहोस्।" -> "खिचेको भिडियो खोल्न सकिएन। फेरि एकपटक खिच्नुहोस्।"
MediaImporter.swift:353  "इन्टरनेट खुलेको छ कि छैन हेर्नुहोस्। अनि \"ग्यालरीबाट छान्नुहोस्\" थिचेर फेरि प्रयास गर्नुहोस्।" -> "इन्टरनेट खुलेको छ कि छैन हेर्नुहोस्। अनि फेरि \"ग्यालरीबाट छान्नुहोस्\" थिच्नुहोस्।"
MoreMusicSheet.swift:262  "यो गीत भिडियोमा राख्न सकिएन। फोन भरिएको हुन सक्छ। फेरि प्रयास गर्नुहोस्।" -> "यो गीत भिडियोमा राख्न सकिएन। फोन भरिएको हुन सक्छ। फेरि एकपटक थिच्नुहोस्।"
Also update the tool words in docs/CONTRACT_UI.md lines 153-154 ("मिलाउने" -> "मिसाउने", "क्रम" -> "अघि पछि"). गति, आकार, सामान्य and अनुमति are common enough to stay.

[19] LOOKS-UNFINISHED / small :: Small glossary breaks: पर्दा, संगीत, रोज्नुहोस्, ठिक छ, three wordings for loudness, "आवाज 1" for a recording; and no written glossary
   FILES: ios/Sources/UI/Panels/Clip/RotatePanel.swift:36,46; ios/Sources/UI/Panels/Project/MagicPanel.swift:57; ios/Sources/UI/Panels/Project/FormatPanel.swift:22; ios/Sources/UI/Panels/Project/StickerPanel.swift:51; ios/Sources/UI/Panels/Project/TransitionPanel.swift:17; ios/Sources/UI/Panels/Extra/GreenScreenPanel.swift:364; ios/Sources/UI/Editor/EditorScreen.swift:70; ios/Sources/UI/Panels/Clip/VolumePa
   SHE: "पर्दा" is the green cloth in one tool ("हरियो पर्दा") and the phone screen in another ("पर्दा भर्नुहोस्", fill the curtain). Music is गीत on the tool, धुन in the list and संगीत in Magic. She is told छान्नुहोस् on Home and रोज्नुहोस् in four panels. OK is "हुन्छ" on Home and "ठिक छ" in the editor. The loudness slider has three names. Her recordings are listed under "तपाईंका रेकर्डिङहरू" as "आवाज 1", then the question asks about "यो रेकर्डिङ".
   PROOF: RotatePanel.swift:46 T("Fill the screen", "पर्दा भर्नुहोस्") against EditorToolbar.swift:50 "हरियो पर्दा". MagicPanel.swift:57 "पछाडि मीठो संगीत" against MusicPanel.swift:230 "एपमै भएका धुनहरू". छान्नुहोस् in HomeView.swift:103, MusicPanel.swift:80, GreenScreenPanel.swift:250; रोज् in the four files listed. HomeView.swift:178 "हुन्छ" against EditorScreen.swift:70 "ठिक छ". VolumePanel.swift:46 "आवाज कति", EffectsPanel.swift:213 and MusicPanel.swift:192 "कति ठूलो आवाज", VoicePanel.swift:366 "मेरो आवाज कति ठूलो". VoicePanel.swift:384 "तपाईंका रेकर्डिङहरू", :807 "आवाज", :819 "यो रेकर्डिङ मेट्ने हो?".
   FIX: RotatePanel.swift:36  "पर्दामा कसरी देखाउने" -> "तस्बिर कसरी देखाउने"
RotatePanel.swift:46  "पर्दा भर्नुहोस्" -> "पूरै ठाउँ भर्नुहोस्"
MagicPanel.swift:57  "पछाडि मीठो संगीत" -> "पछाडि मीठो धुन"
FormatPanel.swift:22  "तयार भिडियोको आकार रोज्नुहोस्।" -> "तयार भिडियोको आकार छान्नुहोस्।"
StickerPanel.swift:51  "एउटा रोज्नुहोस्" -> "एउटा छान्नुहोस्"
TransitionPanel.swift:17  "एउटा टुक्राबाट अर्कोमा कसरी जाने, रोज्नुहोस्।" -> "एउटा टुक्राबाट अर्कोमा कसरी जाने, छान्नुहोस्।"
GreenScreenPanel.swift:364  "एउटै रङ भेटिएन, त्यसैले हरियो रोजेँ।" -> "एउटै रङ भेटिएन, त्यसैले हरियो छानेँ।"
EditorScreen.swift:70  "ठिक छ" -> "हुन्छ"
VolumePanel.swift:46  "आवाज कति" -> "आवाज कति ठूलो"
EffectsPanel.swift:213 and MusicPanel.swift:192  "कति ठूलो आवाज" -> "आवाज कति ठूलो"
VoicePanel.swift:807  "आवाज" -> "रेकर्डिङ"
Then add the glossary under rule 6 of docs/CONTRACT_UI.md so later strings follow it: Undo फिर्ता; Redo फेरि; Play चलाउनुहोस्; Stop रोक्नुहोस्; Listen सुन्नुहोस्; Done भयो; Finished सकियो; Back फर्कनुहोस्; Close बन्द गर्नुहोस्; OK हुन्छ; Try again फेरि गर्नुहोस्; Save सेभ; Share पठाउनुहोस्; Photos ग्यालरी; Record a video भिडियो खिच्नुहोस्; record a voice रेकर्ड, a take रेकर्डिङ; Add थप्नुहोस्; Choose छान्नुहोस्; Press थिच्नुहोस्; Drag तान्नुहोस्; Move सार्नुहोस्; piece टुक्रा; part भाग; whole video पूरै भिडियो; Delete (a piece, a recording, a saved video) मेट्नुहोस्; Remove (text, sticker, sound, music) हटाउनुहोस्; earlier अघि or पहिले; later पछि; behind पछाडि; Music गीत; tune धुन; Sound आवाज; My voice मेरो आवाज; loudness आवाज कति ठूलो; Text अक्षर; picture of the video तस्बिर; sticker or tile picture चित्र; slider सेतो डल्लो; seconds सेकेन्ड; Start सुरु; End अन्त्य; More अरू; Less कम; More (amount) बढी; पर्दा only in हरियो पर्दा.

[20] LOOKS-UNFINISHED / small :: Seconds are shortened to "से", and a handful of spellings differ from the rest of the app
   FILES: ios/Sources/UI/Theme.swift:48; ios/Sources/UI/Home/HelpView.swift:14; ios/Sources/UI/Editor/StartOfferView.swift:97; ios/Sources/UI/Panels/Project/StickerPanel.swift:75; ios/Sources/UI/Panels/Project/TextPanel.swift:207; ios/Sources/UI/Home/HomeView.swift:144; ios/Sources/Core/Templates.swift:103,122,176; ios/Sources/Core/BuiltInMusicCatalog.swift:16; ios/Sources/UI/Panels/Clip/TrimPanel.swift:78;
   SHE: In Shorten the big orange number reads "4.5 से", in Speed "अहिलेको लम्बाइ: 4.5 से", in her recordings "0:05 बाट सुरु, 4.5 से लामो". "से" is not an abbreviation anyone uses; the photo tiles in the same Shorten panel write "सेकेन्ड" in full. The spellings are small, but one of them ("सधैं सँगै") is drawn onto her Family video as its closing words.
   PROOF: Theme.swift:48 T("s", "से") is used by TrimPanel.swift:152,218, SpeedPanel.swift:39 and VoicePanel.swift:795; TrimPanel.swift:135 T("sec", "सेकेन्ड"). "आफैँ" is written with chandrabindu five times (StartOfferView.swift:127, EffectsPanel.swift:184, GreenScreenPanel.swift:220, VoicePanel.swift:564,749) and once as "आफैं" (HelpView.swift:14). AdjustPanel.swift:51 writes "पहिले जस्तै", TemplatePanel.swift:93 "पहिलेजस्तै". No test compares Nepali text (ios/Tests has only "नमस्ते" as sample overlay text).
   FIX: Theme.swift:48  "से" -> "सेकेन्ड" (the Shorten line has lineLimit 1 with minimumScaleFactor 0.7 and layoutPriority 1, so "4.5 सेकेन्ड" fits)
HelpView.swift:14  "आफैं" -> "आफैँ" (rest of the sentence unchanged)
StartOfferView.swift:97  "अरू हेर्न औंलाले माथि सार्नुहोस्।" -> "अरू हेर्न औँलाले माथि सार्नुहोस्।"
StickerPanel.swift:75  "सार्न भिडियोमा औंलाले तान्नुहोस्।" -> "सार्न भिडियोमा औँलाले तान्नुहोस्।"
TextPanel.swift:207  "वा भिडियोमा औंलाले तानेर सार्नुहोस्" -> "वा भिडियोमा औँलाले तानेर सार्नुहोस्"
HomeView.swift:144  "सधैंको लागि" -> "सधैँको लागि"
Templates.swift:122  "सधैं सँगै" -> "सधैँ सँगै"
Templates.swift:103  "दशैं, तिहार र अरू चाडपर्व" -> "दसैँ, तिहार र अरू चाडपर्व"
Templates.swift:176  "हाम्रो सानो खुशी" -> "हाम्रो सानो खुसी"
BuiltInMusicCatalog.swift:16  "चाडपर्वको खुशी" -> "चाडपर्वको खुसी"
TrimPanel.swift:78  "सुन्तला रङका छेउ तान्नुहोस्, वा - र + थिच्नुहोस्।" -> "सुन्तले रङका छेउ तान्नुहोस्, वा - र + थिच्नुहोस्।"
TemplatePanel.swift:93  "पहिलेजस्तै हुन्छ" -> "पहिले जस्तै हुन्छ"
The template words only change for styles applied after the update; words already on a saved video stay as they are.

[21] LOOKS-UNFINISHED / small :: Five lines that are not how one would say it at home ("बस,", "अझ थप्नुहोस्", "पठाउन "पठाउनुहोस्"", the Magic button, the Blend note)
   FILES: ios/Sources/UI/Editor/StartOfferView.swift:112; ios/Sources/UI/Panels/Project/MagicPanel.swift:34; ios/Sources/UI/Home/AddMediaSheet.swift:34; ios/Sources/UI/Export/ExportFlowView.swift:259; ios/Sources/UI/Panels/Project/TransitionPanel.swift:26
   SHE: The biggest button of the first question reads "बस, राम्रो बनाइदिनुहोस्": "बस," for "just" is Hindi film speech, not Nepali. The two other do-it-for-me buttons say "आफैँ ...दिनुहोस्". The Magic button asks with a plain "राम्रो बनाउनुहोस्" (as if she had to do it). "अझ थप्नुहोस्" is "add still more"; people say "अरू थप्नुहोस्". "पठाउन "पठाउनुहोस्" थिच्नुहोस्" repeats itself, while the same advice one screen earlier says "अरूलाई दिन". The Blend note tells her to press Done and then add, but drops the name of the Add button that the English names.
   PROOF: StartOfferView.swift:112 against EffectsPanel.swift:184 "आफैँ आवाज राखिदिनुहोस्" and GreenScreenPanel.swift:220 "आफैँ खोजिदिनुहोस्". ExportFlowView.swift:229 "अरूलाई दिन \"पठाउनुहोस्\" थिच्नुहोस्" against :259. TransitionPanel.swift:25 English "Press Done, then Add to put in one more video or photo."; MediaImporter.swift:330 already has the pattern "\"थप्नुहोस्\" थिचेर ... राख्नुहोस्".
   FIX: StartOfferView.swift:112  "बस, राम्रो बनाइदिनुहोस्" -> "आफैँ राम्रो बनाइदिनुहोस्"
MagicPanel.swift:34  "राम्रो बनाउनुहोस्" -> "राम्रो बनाइदिनुहोस्"
AddMediaSheet.swift:34  "अझ थप्नुहोस्" -> "अरू थप्नुहोस्"
ExportFlowView.swift:259  "सानो कपी तयार भयो। पठाउन \"पठाउनुहोस्\" थिच्नुहोस्।" -> "सानो कपी तयार भयो। अरूलाई दिन \"पठाउनुहोस्\" थिच्नुहोस्।"
TransitionPanel.swift:26  "यसका लागि दुईवटा टुक्रा चाहिन्छ। \"भयो\" थिचेर अर्को भिडियो वा फोटो थप्नुहोस्।" -> "यसका लागि दुईवटा टुक्रा चाहिन्छ। \"भयो\" थिच्नुहोस्, अनि \"थप्नुहोस्\" थिचेर अर्को भिडियो वा फोटो राख्नुहोस्।"

[22] LOOKS-UNFINISHED / small :: No Nepali screen has ever been photographed: every walk-through ran in English
   FILES: .github/workflows/ios-build.yml:10-18 and the step "Tests on the simulator"; ios/UITests/SmokeUITests.swift:29-30
   SHE: She uses the app in Nepali. Whether "रमाइलो आवाज" shrinks to a hair under its icon, whether "भिडियो सेभ गर्नुहोस्" still reads at arm's length, whether a two-line Nepali button pushes "भयो" off the edge: nobody has looked. Every string change in this review also lands unseen unless one run is made in her language.
   PROOF: All 43 pictures in build_artifacts/fixes-48824462142/test-shots are English (ui-05-editor.png: Home, Undo, Redo, Save video; ui-13 and ui-42 likewise). SmokeUITests.swift:29 reads `env["UI_LANGUAGE"] ?? "en"` and passes it as `-language`, which AppSettings.swift:19 picks up, but the workflow never sets it: there is no UI_LANGUAGE anywhere under .github. The test finds controls only by identifier (its own header comment), so it runs unchanged in Nepali.
   FIX: No Swift change. In .github/workflows/ios-build.yml add under workflow_dispatch inputs:
      ui_language:
        description: "Language of the walk-through (en or ne)"
        type: string
        default: "en"
and in the step "Tests on the simulator" change the line
          TEST_RUNNER_SHOTS_DIR="$RUNNER_TEMP/shots" xcodebuild \
to
          TEST_RUNNER_SHOTS_DIR="$RUNNER_TEMP/shots" TEST_RUNNER_UI_LANGUAGE="${{ inputs.ui_language || 'en' }}" xcodebuild \
(xcodebuild hands TEST_RUNNER_ variables to the test without the prefix, exactly as it already does for SHOTS_DIR). Then once per polish round: gh workflow run ios-build --ref main -f tests=true -f ui_language=ne, and read the 43 pictures for shrunken or cut Nepali. A push keeps running in English.

[23] NICE-TO-HAVE / small :: The green Save button carries three Nepali words where English has two
   FILES: ios/Sources/UI/Editor/EditorScreen.swift:211; ios/Sources/UI/Home/HelpView.swift:23; ios/Sources/UI/Export/ExportFlowView.swift:251; ios/Sources/App/AppSettings.swift:29
   SHE: The most important button of the editor says "भिडियो सेभ गर्नुहोस्" in a box 60 points high beside three other buttons. It has to break into two lines and, on a narrower phone, shrink; the English "Save video" sits on one line at full size. She is already inside a video, so the word भिडियो adds nothing.
   PROOF: EditorScreen.swift:211-220: buttonFont 22 bold, lineLimit(2), minimumScaleFactor(0.55), height 60, horizontal padding 8 plus a 22 point icon. In ui-05-editor.png "Save video" spans about 109 points of a 163 point button. Measured in the same size and weight with the Windows Devanagari font (an estimate, the iPhone font differs by some percent): "भिडियो सेभ गर्नुहोस्" about 185 points, "सेभ गर्नुहोस्" about 110 points, the same as the English. On a 375 point phone the button is 139 points wide (375 - 20 - 3 x 64 - 3 x 8), leaving about 90 for the words.
   FIX: EditorScreen.swift:211  "भिडियो सेभ गर्नुहोस्" -> "सेभ गर्नुहोस्"
HelpView.swift:23  "मन परेपछि हरियो \"भिडियो सेभ गर्नुहोस्\" बटन थिच्नुहोस्। भिडियो तपाईंको ग्यालरीमा बस्छ।" -> "मन परेपछि हरियो \"सेभ गर्नुहोस्\" बटन थिच्नुहोस्। भिडियो तपाईंको ग्यालरीमा बस्छ।"
ExportFlowView.swift:251  in the long sentence replace \"भिडियो सेभ गर्नुहोस्\" with \"सेभ गर्नुहोस्\" (rest unchanged)
AppSettings.swift:29  the example in the comment, to match.
Confirm with the Nepali walk-through of the previous finding before and after.

######## robustness (10)

[24] CRASH-OR-DATA-LOSS / medium :: Getting a video out of iCloud can wait for many minutes with a spinner and no way out
   FILES: ios/Sources/UI/Theme.swift:350-391 (LoadingOverlay has no button); ios/Sources/UI/Home/HomeView.swift:140-141, 239-254; ios/Sources/UI/Home/AddMediaSheet.swift:96-97, 183-197; ios/Sources/UI/Home/MediaImporter.swift:120-131, 196-201, 222-225
   SHE: She picks an older video. On a phone that keeps originals in iCloud the picker first has to download it (a 10 minute 4K video is 1.7 to 4.4 GB). On weak internet she sees a spinner and "Getting your video ready. A long video can take a minute." for as long as the download takes. Nothing moves, nothing can be pressed, the screen never sleeps (battery), and the only exit is to swipe the app away, which she does not know. What she picked is then lost.
   PROOF: MediaImporter.importVideo awaits item.loadTransferable with no timeout and no cancellation check. HomeView and AddMediaSheet set isBusy and show LoadingOverlay(importer.progressText); LoadingOverlay (Theme.swift:350-391) draws only a spinner and text, and every other control is guarded by `guard !isBusy`. isIdleTimerDisabled is set true at HomeView.swift:243 and only reset in finishNewProject, which runs after the await returns. For one item progressText has no count at all (MediaImporter.swift:303-306).
   FIX: 1) Theme.swift LoadingOverlay: add `let onStop: (() -> Void)?` (init parameter `onStop: (() -> Void)? = nil`, existing callers unchanged) and `@State private var waitedLong = false`. On the ZStack add `.task { try? await Task.sleep(nanoseconds: 20_000_000_000); if !Task.isCancelled { waitedLong = true } }`. Under the text, `if let onStop, waitedLong { Text(T("If this takes very long, it may be coming from iCloud. Check that the internet is on.", "धेरै बेर लाग्यो भने यो iCloud बाट आउँदै हुन सक्छ। इन्टरनेट खुलेको छ कि छैन हेर्नुहोस्।")).font(Theme.smallFont).foregroundColor(Theme.textDim).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true); BigButton(T("Stop", "रोक्नुहोस्"), icon: "xmark", kind: .secondary, id: "loading.stop", action: onStop) }`. The button only appears after 20 s, so a stray touch in a normal import cannot hit it.
2) MediaImporter: add `private(set) var arrived: [Clip] = []`; in importPicked set `arrived = []` first, put `if Task.isCancelled { break }` at the top of the loop, and append each clip to `arrived` as well. In importVideo after the loadTransferable line: `if Task.isCancelled { try? FileManager.default.removeItem(at: picked.url); return nil }`. In importPhoto after the data line: `if Task.isCancelled { return nil }`.
3) HomeView: `@State private var importTask: Task<Void, Never>?` and `@State private var importingProject: Project?`. In importPicked store the Task in importTask, set importingProject right after createProject, and directly after `await importer.importPicked(...)` add `guard !Task.isCancelled else { return }; importTask = nil; importingProject = nil`. Overlay: `LoadingOverlay(importer.progressText, onStop: { stopImport() })`. New `stopImport()`: `guard let task = importTask, let project = importingProject else { return }; task.cancel(); importTask = nil; importingProject = nil; let clips = importer.arrived; if clips.isEmpty { isBusy = false; UIApplication.shared.isIdleTimerDisabled = false; store.delete(project.id) } else { finishNewProject(project, clips: clips, picked: clips.count, failure: "", failureDetail: nil) }`.
4) AddMediaSheet: the same pattern; Stop does `isBusy = false`, idle timer off, and `report(importer.arrived)` when it is not empty (otherwise the sheet stays open).
New behaviour: after 20 s of waiting a Stop button and the iCloud hint appear; Stop gives the screen back at once whether or not the system honours the cancel, keeps what already came in, and a file that arrives late is thrown away instead of landing in a deleted project.

[25] CONFUSES / small :: The lock button or another app in the middle of saving ends in the red "The video was not saved" page
   FILES: ios/Sources/UI/Export/ExportFlowView.swift:108-116, 460-501, 690-694; screenshot build_artifacts/48818764666/test-shots/ui-46-save-working.png
   SHE: Saving a long video takes minutes. If she presses the side button, answers a call full screen or looks at a message, she comes back to a red cross, "The video was not saved", "Saving stopped because the app was closed" and a line of technical English from the system under it. Nothing was her fault and nothing is lost, but she has to read, understand and press Try again, and the wait starts from zero.
   PROOF: The view only notes the event (`if step == .working { leftApp = true }`, line 109) and uses it to choose the failure sentence (plainFailure, 691-694). The outcome handler always shows step = .failed with failDetail = the system's reason (496-500). didBecomeActive (111-116) only handles the Photos permission case. The saving page (ui-46) says "Please keep the app open" but nothing recovers when she does not. Not provable from code: whether a very short absence lets the export survive; check on the phone with the lock button at about 30 percent.
   FIX: ExportFlowView: add `@State private var retryWhenBack = false`. In the Task's switch replace the `.failed` case with: `case .failed(let message, let detail): failText = message; failDetail = detail; step = .failed; if leftApp { if UIApplication.shared.applicationState == .active { startExport(wanted) } else { retryWhenBack = true } } else { Haptics.warning() }` (exportTask is already nil at this point and startExport resets leftApp, so each restart needs a new absence: no loop). In the didBecomeActive handler add first: `if retryWhenBack { retryWhenBack = false; if step == .failed && exportTask == nil { startExport(quality) } }`. Optional line on the working page while a restart runs (a new @State flag set in the branch above and cleared on finish): T("The app was closed for a moment, so I am starting again.", "एप एकछिन बन्द भएकोले फेरि सुरुबाट गर्दैछु।"). New behaviour: when she comes back the saving page is simply running again; the failure page is kept for real faults and for Cancel.

[26] WRONG-RESULT / medium :: When the phone is too full the save fails after the whole wait, says "Something went wrong", and Try again fails the same way every time
   FILES: ios/Sources/Engine/VideoExporter.swift:105-108; ios/Sources/UI/Export/ExportFlowView.swift:436-459, 519-522, 537-539, 690-708; ios/Sources/Store/ProjectStore.swift:68-75; ios/Sources/UI/Home/MediaImporter.swift:54-63, 347-354
   SHE: With, say, 500 MB free she saves a 10 minute video (about 620 MB at 1080p). It runs for minutes, fails near the end and tells her "Something went wrong while saving. Press Try again." She tries again and waits again, with the same end, because nothing ever tells her the phone is full. The same phone state makes a picked photo or video fail with "Check that the internet is on", and her edits stop being stored without a word.
   PROOF: VideoExporter removes the partial file before throwing (lines 105-107). Only then ExportFlowView.plainFailure asks phoneIsAlmostFull(), which is true only under 300 MB free (line 707): once the partial file is gone the phone is back above that, so the generic sentence is chosen. startExport has no check of free space before the work. Measured from the test exports of run 48824462142 (ffprobe): 1080x1920 is 8.3 Mbit/s (about 1.04 MB per second), 720p is 4.4 Mbit/s; the phone's encoder may differ, so check one real export. ProjectStore.save uses `try?` for both encode and write (73-74), so a failed autosave is silent. sajiloWriteData returning false ends in HomeImportWords.nothingOpenedHelp, which only names the internet.
   FIX: 1) ExportFlowView: add `private static func freeBytes() -> Int? { let home = URL(fileURLWithPath: NSHomeDirectory()); return (try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity }` and `@State private var lowestFree: Int = Int.max`. In startExport set `lowestFree = ExportFlowView.freeBytes() ?? Int.max`. In runExport's progress closure after `progress = value` add `if let free = ExportFlowView.freeBytes() { lowestFree = min(lowestFree, free) }` (five cheap calls a second). In plainFailure change the second test to `if lowestFree < 300_000_000 || ExportFlowView.phoneIsAlmostFull()`. The existing sentence "The phone is almost full. Delete some old photos or videos, then press Try again." is then shown when the disk really ran out during the work.
2) Check before the wait: in startExport, right after `let folder = vm.mediaFolder` and BEFORE newExportURL is called (it deletes the last finished file): `let rate: Double = wanted == .high ? 1_300_000 : 700_000; let needed = Int64(project.totalDuration * rate) + 200_000_000; let home = URL(fileURLWithPath: NSHomeDirectory()); if let room = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage, room < needed { quality = wanted; failText = <the same phone-is-almost-full sentence>; failDetail = ""; step = .failed; return }`. She is told in the first second, not after ten minutes.
3) ProjectStore: add `private(set) var lastSaveFailed = false`, set it from the result of encode and write in save(). EditorViewModel.scheduleSave: after the save, `if ProjectStore.shared.lastSaveFailed, !saidSaveFailed { saidSaveFailed = true; errorMessage = T("The phone is full, so your changes cannot be kept. Delete some old photos or videos.", "फोन भरिएकोले तपाईंले गरेका परिवर्तन सेभ हुन सकेनन्। केही पुराना फोटो वा भिडियो हटाउनुहोस्।") }` (new private var saidSaveFailed).
4) HomeView.finishNewProject and AddMediaSheet.finishImport: when free space (same key as in 1) is under 500_000_000, use T("The phone is almost full. Delete some old photos or videos, then try again.", "फोनमा ठाउँ कम छ। केही पुराना फोटो वा भिडियो हटाउनुहोस्, अनि फेरि प्रयास गर्नुहोस्।") as the detail line in place of the internet and iCloud lines.

[27] CONFUSES / small :: An import that is cut short leaves an empty "Video N" on Home and its copied files on the phone
   FILES: ios/Sources/UI/Home/HomeView.swift:246-253, 258-268; ios/Sources/Store/ProjectStore.swift:14-19, 58-66, 99-120; ios/Sources/UI/Home/MediaImporter.swift:24-31
   SHE: She picks 30 photos and videos, the phone works on them, and she leaves the app (a call, the home gesture, or she swipes it away because it takes long) and the phone closes it. Next time "My videos" shows a new card "Video 3, Nothing in it yet" with a grey picture. Opening it shows an empty editor. What had already been copied (possibly gigabytes) stays on the phone, invisible, until she opens that empty video and presses Home.
   PROOF: HomeView.importPicked calls store.createProject() before the import; createProject saves project.json at once (ProjectStore.swift:64). The project is only filled or deleted in finishNewProject, which runs after the last item. loadAll (99-120) loads every project.json, including one with no clips, and HomeProjectCard has the text "Nothing in it yet" for exactly that state. The files already moved into Projects/<id>/media are only removed by cleanMedia, which runs from EditorViewModel.shutdown. The picker copies in tmp ("picked-<uuid>", MediaImporter.swift:27-29) are only removed on the normal paths.
   FIX: 1) ProjectStore: `static let pendingImportKey = "import.pendingProject"` and `func markImporting(_ id: UUID?) { UserDefaults.standard.set(id?.uuidString, forKey: ProjectStore.pendingImportKey) }`. HomeView.importPicked and importRecording: call `store.markImporting(project.id)` right after createProject and `store.markImporting(nil)` as the first line of finishNewProject.
2) ProjectStore.loadAll, in the normal-use branch after the sample cleanup: `if let pending = UserDefaults.standard.string(forKey: ProjectStore.pendingImportKey) { UserDefaults.standard.removeObject(forKey: ProjectStore.pendingImportKey); if let ghost = found.first(where: { $0.id.uuidString == pending }), ghost.clips.isEmpty { try? FileManager.default.removeItem(at: folder(for: ghost.id)); found.removeAll { $0.id == ghost.id } } }`. Only the one project that was being filled when the app died is removed, never a project that merely decodes as empty.
3) ProjectStore.init, before loadAll (nothing is in flight at launch): `let tmp = FileManager.default.temporaryDirectory; for url in (try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? [] where url.lastPathComponent.hasPrefix("picked-") { try? FileManager.default.removeItem(at: url) }`.
Optional second step, so nothing she picked is lost: give MediaImporter.importPicked a parameter `onEach: ((Clip) -> Void)? = nil` called after each clip, and in HomeView append the clip to a local copy of the project and store.save it; the half-filled video then survives and opens with what had arrived.

[28] CONFUSES / small :: After a call, an alarm or pulled-out earphones the Play button says "Stop" while nothing plays
   FILES: ios/Sources/App/EditorViewModel.swift:69-87, 117-140, 202-215, 482-497; ios/Sources/UI/Editor/EditorScreen.swift:49-54, 76-81
   SHE: The preview is playing and the phone rings, a timer goes off or the earphones come out. iOS pauses the video. When she looks again the orange button still reads "Stop" and the time stands still. Her first press does nothing she can see (it only flips the button to "Play"); the second press plays. If she records a new clip with "Add" from inside the editor, the sound of the preview may afterwards be quiet (see proof).
   PROOF: isPlaying is only set false in pause(), reachedEnd() and the empty-project branch of scheduleRebuild. A search of ios/Sources finds no observer for AVAudioSession.interruptionNotification, routeChangeNotification or timeControlStatus; the editor only reacts to scenePhase == .background (EditorScreen.swift:76-81), and a banner call or an alarm does not send the app to the background. configureAudioSession() runs only in init and after a voice recording, not after the camera sheet (EditorScreen.swift:49-54). Not provable from code: the system camera is known to leave the app's audio session in a recording category; check on the phone by recording through Add and then pressing Play.
   FIX: EditorViewModel: add `private var interruptionObserver: AnyCancellable?` and `private var routeObserver: AnyCancellable?`. At the end of init (after the timeObserver line, same pattern as endObserver in install): `interruptionObserver = NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: DispatchQueue.main).sink { [weak self] note in let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt; if raw == AVAudioSession.InterruptionType.began.rawValue { self?.pause() } }` and `routeObserver = NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main).sink { [weak self] note in let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt; if raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.pause() } }`. Set both to nil in shutdown(). EditorScreen, AddMediaSheet onDone: call `vm.configureAudioSession()` before `vm.appendClips(clips)`. New behaviour: whenever the system stops the sound the button goes back to "Play" (and a running voice recording ends and is kept through the existing onChange of isPlaying), so every press does what the button says.

[29] SLOWS / small :: After she allows Photos in Settings the whole video is made again from zero
   FILES: ios/Sources/UI/Export/ExportFlowView.swift:245-252, 481-493, 567-597, 622-642, 655-672
   SHE: The first time she saves, the phone asks whether the app may add to Photos. If she presses "Don't Allow", the finished page sends her to Settings. Changing that switch makes iOS close the app, so when she comes back she is on Home, not on the page. She opens the video, presses "Save video" and waits all the minutes again, although the finished file is still on the phone.
   PROOF: The page's own help text expects this: "If this page is gone, press Save video once more" (line 250). A finished file is only remembered when it went into Photos (`if result == .saved { ExportFlowView.remember(...) }`, 490-492), so after a restart showAlreadySaved finds nothing and startExport runs the full export. The file itself stays in Caches/Finished until the next export (ProjectStore.newExportURL).
   FIX: ExportFlowView: 1) `remember` gets a parameter `inPhotos: Bool = true`, writes `"inPhotos": inPhotos` into the entry and fills savedThisSitting only when inPhotos is true. 2) `record(for:)` also returns `inPhotos: (entry["inPhotos"] as? Bool) ?? true` (old entries count as saved). 3) In the `.finished` branch for the video itself replace the `if result == .saved` call with `if result != .appOnly { ExportFlowView.remember(project, url: fileURL, seconds: seconds, inPhotos: result == .saved) }`. 4) isInPhotosAlready: `return earlier.mark == mark && earlier.inPhotos`. 5) showAlreadySaved: in the `earlier` branch keep `let waiting = !earlier.inPhotos`; after the fileExists guard set `photos = waiting ? (PhotoSaver.isRefused() ? .refused : .failed) : .saved`, then `step = .done`, and `if waiting && !PhotoSaver.isRefused() { saveAgain() }` (saveAgain already calls remember with the default inPhotos true on success). New behaviour: back from Settings, one press of "Save video" shows the finished page at once with "Putting it in Photos..." and then "Your video is in Photos", with no second export. The automated test is unchanged (its result is .appOnly, which is still not remembered).

[30] WRONG-RESULT / small :: A piece whose file is gone is saved as an empty stretch without a word
   FILES: ios/Sources/Engine/CompositionBuilder.swift:856-897; ios/Sources/Engine/RenderTypes.swift:6-16; ios/Sources/UI/Export/ExportFlowView.swift:533-536; ios/project.yml:27-28
   SHE: If one of five clips can no longer be read, the saved video simply shows the plain background for those seconds, and that is the copy she sends to the family. The saving page reports success. In the editor the only sign is a grey box in the row of pictures.
   PROOF: build() records the first unreadable clip in firstMissing (870-872) but throws only when no clip at all is usable (894-897); otherwise the clip becomes a placeholder layer (886-887) and the export completes. ExportFlowView already has the right sentence for EngineError.missingMedia (533-536), but it can only appear when every clip is missing. A file can really vanish: UIFileSharingEnabled and LSSupportsOpeningDocumentsInPlace are true (needed for the phone test), so Projects/<id>/media is visible and deletable in the Files app. No existing test exports a project with one missing clip (checked ios/Tests).
   FIX: RenderTypes.swift: add `var failOnMissing: Bool = false` to RenderOptions (the memberwise calls RenderOptions(shortSide:fps:) keep compiling) and make export(_:) return `RenderOptions(shortSide: quality.shortSide, fps: 30, failOnMissing: true)`. CompositionBuilder.build, directly after the clip loop and before `guard usableClips > 0`: `if options.failOnMissing, let name = firstMissing { throw EngineError.missingMedia(name) }`. ExportFlowView line 534: extend the sentence to T("One of the videos or photos in this video could not be found. It shows as an empty grey box in the row of pictures. Press Back, tap that box, press Delete, then save again.", "यो भिडियोभित्रको एउटा भिडियो वा फोटो भेटिएन। तस्बिरहरूको लहरमा त्यो खाली खैरो बाकसजस्तो देखिन्छ। \"फर्कनुहोस्\" थिचेर त्यो बाकस छान्नुहोस्, \"मेट्नुहोस्\" थिच्नुहोस्, अनि फेरि सेभ गर्नुहोस्।"). The preview keeps today's forgiving behaviour (preview options leave failOnMissing false). New behaviour: a video with a hole is never saved silently; she is told before the wait what to take out.

[31] SLOWS / medium :: Every video she makes keeps full copies of its clips forever, inside the phone backup, and nothing shows how much room that takes
   FILES: ios/Sources/Store/ProjectStore.swift:14-19, 28-39, 89-92; ios/Sources/UI/Home/HomeView.swift:143-159, 394-479; ios/Sources/Store/MusicLibrary.swift:236-242
   SHE: Each picked video is copied into the app (a 10 minute 4K clip is 1.7 to 4.4 GB) and stays there after the finished video is in Photos, until she deletes the card on Home. After some months the app holds tens of gigabytes, the phone reports it is full, and the iCloud backup (5 GB when free) stops fitting. Nothing in the app shows that old cards are what takes the room.
   PROOF: MediaImporter moves every imported file into Documents/Projects/<id>/media. cleanMedia only removes files no clip uses; store.delete is the only thing that frees a project, and the delete question (HomeView.swift:143-159) and the card (394-479) never mention size. Only Documents/Music is excluded from backup (MusicLibrary.swift:236-242); ProjectStore.init sets no such flag, so all media copies are part of the device backup.
   FIX: 1) ProjectStore.init, after createDirectory and before loadAll, same pattern as MusicLibrary.prepareFolder: `var values = URLResourceValues(); values.isExcludedFromBackup = true; var target = root; try? target.setResourceValues(values)`. Consequence to accept: after a restore onto a new phone the list of unfinished videos starts empty; finished videos are in Photos.
2) ProjectStore: `nonisolated static func bytes(in folder: URL) -> Int64 { var total: Int64 = 0; guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }; for case let url as URL in walker { total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }; return total }`.
3) HomeProjectCard: `@State private var sizeText = ""` and on the card `.task(id: project.modifiedAt) { let folder = ProjectStore.shared.folder(for: project.id); let bytes = await Task.detached { ProjectStore.bytes(in: folder) }.value; sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }`; when sizeText is not empty show a third small line T("Takes \(sizeText) on the phone", "फोनमा \(sizeText) ठाउँ लिएको छ"). In the delete question's detail add the sentence T("Deleting it frees room on the phone.", "मेटेपछि फोनमा ठाउँ खाली हुन्छ।") before the sentence about Photos.

[32] NICE-TO-HAVE / small :: Downloaded "More music" songs stay in Documents for good although every video already has its own copy
   FILES: ios/Sources/Store/MusicLibrary.swift:59-72, 92-114, 234-243; ios/Sources/UI/Panels/Sound/MoreMusicSheet.swift:248-268; CLAUDE.md known issue 5
   SHE: Each song she fetches (2.6 to 12 MB, 48 in the list) stays on the phone twice: once in the library folder and once inside every video that uses it. The library copy is never removed and shows up in the Files app next to her videos.
   PROOF: MoreMusicSheet.use copies the song into the project's media folder ("The video gets its own copy", lines 255-258), so Documents/Music is only a re-use cache. MusicLibrary keeps it in Documents (init, 63-64) and never deletes anything except through remove(), which no automatic path calls. The code already copes with a missing file: refresh() turns a vanished song back into "Get it" and songIsGone() explains it.
   FIX: MusicLibrary.init: build `folder` from `.cachesDirectory` instead of `.documentDirectory` (`let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]; folder = caches.appendingPathComponent("Music", isDirectory: true)`), and once, right after, remove the old folder: `let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]; try? FileManager.default.removeItem(at: documents.appendingPathComponent("Music", isDirectory: true))`. Update the two comments that say Documents/Music. New behaviour: iOS may clear the songs by itself when the phone runs short of room, she can fetch any of them again with "Get it", and no video loses its music because each has its own copy. Songs fetched before the update are fetched again on next use.

[33] NICE-TO-HAVE / small :: The picker stops at 30 without saying why
   FILES: ios/Sources/UI/Home/HomeView.swift:98-102; ios/Sources/UI/Home/AddMediaSheet.swift:55-59
   SHE: For a festival or wedding video she wants 40 photos. After the 30th the gallery simply does not take another tap and gives no reason. She has to make the video with 30 and know to press Add for the rest.
   PROOF: Both PhotosPicker calls pass `maxSelectionCount: 30`. Nothing in the engine depends on that number: clips alternate on two video tracks whatever their count (CompositionBuilder.swift:844-848), photos are decoded one at a time into a 128 MB cache (FrameCompositor.swift:32-36), and the importer works through the items one after another (MediaImporter.swift:123-128).
   FIX: Change `maxSelectionCount: 30` to `maxSelectionCount: 60` in both files. The waiting text already counts "12 of 60". Check once on the phone with 60 photos that the film strip and the saved video are fine.

######## speed and smoothness (10)

[34] SLOWS / small :: The video stops for a moment each time a new photo comes in, on the very first play
   FILES: ios/Sources/Engine/FrameCompositor.swift L21-73 (RenderPhotoSource.image) and L234-263 (render); ios/Sources/Engine/CompositionBuilder.swift L486-502, L951-984
   SHE: She picks photos, taps Birthday, and the phone plays her new video by itself. At every change from one photo to the next the picture freezes for a blink while the music runs on, exactly at the start of the soft blend. This is the first time she sees her video. A second play is smooth (up to about 20 photos), so it looks like a fault that comes and goes.
   PROOF: A photo is decoded "when a frame first needs" it (comment L21-23): image() runs CGImageSourceCreateThumbnailAtIndex with kCGImageSourceCreateThumbnailFromImageAlways inside FrameCompositor.render, on the one serial render queue. Photos are imported at full camera size (MediaImporter.swift L223-233 writes the picked data unchanged), so each first use decodes the whole photo down to 1440 px while the player waits for that frame. Nothing decodes ahead: the builder only creates RenderPhotoSource objects (L491). The length of the freeze is an estimate (about 0.1 to 0.3 s for a 24 megapixel photo), not measured; the mechanism is certain. The cache (128 MB, about 20 photos at preview size) is why a second play is smooth.
   FIX: Decode the next photos ahead, off the render queue; preview and export keep the one render path.
1) FrameCompositor.swift, class RenderPhotoSource, add:
private static let warmQueue = DispatchQueue(label: "sajilo.engine.photo.warm", qos: .userInitiated)
private let decodeLock = NSLock()
private var warmAsked = false
func warm() { lock.lock(); let skip = warmAsked || failed; warmAsked = true; lock.unlock(); if skip { return }; RenderPhotoSource.warmQueue.async { _ = self.image() } }
In image(), right after `if knownBad { return nil }`, add: `decodeLock.lock(); defer { decodeLock.unlock() }; if let hit = RenderPhotoSource.cache.object(forKey: key) { return hit }` (a frame that needs the photo while it is being warmed waits for that decode and does not start a second one).
2) RenderInstruction: add `let upcoming: [RenderPhotoSource]` and an init parameter `upcoming: [RenderPhotoSource] = []`, assigned before super.init().
3) FrameCompositor.render: first line inside `if let instruction = ...`: `for photo in instruction.upcoming { photo.warm() }`.
4) CompositionBuilder.build step 5: in the loop, instead of appending the instruction, append to `var pieces: [(range: CMTimeRange, layers: [RenderLayer])]`. After the loop: for each (position, piece), collect `upcoming` from pieces[position + 1] and pieces[position + 2] where they exist (each layer's `photo` and `backdrop?.photo`), then append RenderInstruction(timeRange: piece.range, layers: piece.layers, transition: piece.layers.count >= 2 ? project.transition : .none, canvas: renderSize, background: project.background, overlays: overlays, total: totalSeconds, upcoming: upcoming). Then `for layer in pieces.first?.layers ?? [] { layer.photo?.warm() }` so the first picture decodes while the rest of the build runs.
New behaviour: the next photo is ready seconds before its blend starts (styles show a photo 4 to 5 s), so the first play runs without the freezes. At export size four photos are 100 MB, inside the 128 MB cache.

[35] SLOWS / small :: "Making your video ..." looks at the clips one after the other, and decodes every photo again in full
   FILES: ios/Sources/Engine/AutoDirector.swift L23, L43-50; ios/Sources/Engine/Thumbnailer.swift L19-42, L138-146; ios/Sources/UI/Editor/StartOfferView.swift L143-162
   SHE: After she answers "What is this video for?" she watches a spinner with "Making your video ...". With twenty photos this wait grows to several seconds, on every new video, before anything plays.
   PROOF: makeBeautiful loops `for index in result.clips.indices` and awaits suggestAdjustments one clip at a time (L43-50). Each call asks Thumbnailer.image(..., maxPixel: 96) (L23). The cache key holds the pixel size (Thumbnailer.swift L126-129), and the film strip, which is already loaded underneath the question (EditorScreen.swift L34-43 lays the editor out below StartOfferView), cached the same photos at 320. So every photo is decoded from the full camera file a second time just to be measured on 48 x 48 pixels (AutoDirector.swift L131). For a video the still is the exact middle frame with a 0.1 s tolerance (Thumbnailer.swift L36), which makes a 4K file decode its way from the last key frame. Per-clip times are estimates (about 0.1 to 0.3 s each), not measured; the one-by-one order and the missed cache are in the code.
   FIX: 1) AutoDirector.swift L23: `maxPixel: 96` becomes `maxPixel: 320, tolerance: 1.0`. A photo then hits the film strip's cached still (no decode at all); the measuring still shrinks it to 48 x 48.
2) Thumbnailer.image: add a last parameter `tolerance: Double = 0.1` and pass it to makeGenerator in the video branch (`makeGenerator(url: url, maxPixel: pixel, tolerance: tolerance)`). For judging light any frame within a second is as good, and the generator can take the nearest key frame. Other callers keep 0.1.
3) AutoDirector.makeBeautiful step 2, four clips at a time:
let waiting: [Int] = result.clips.indices.filter { !result.clips[$0].hasAdjustments }
var position = 0
while position < waiting.count {
  let upper = min(position + 4, waiting.count)
  let batch: [Int] = Array(waiting[position..<upper]); position = upper
  let clipsNow: [Clip] = result.clips
  let found: [(Int, Double, Double, Double)] = await withTaskGroup(of: (Int, Double, Double, Double).self) { group in
    for index in batch { let clip = clipsNow[index]; group.addTask { let s = await AutoDirector.suggestAdjustments(for: clip, mediaFolder: mediaFolder); return (index, s.brightness, s.contrast, s.saturation) } }
    var all: [(Int, Double, Double, Double)] = []
    for await item in group { all.append(item) }
    return all
  }
  for item in found { result.clips[item.0].brightness = item.1; result.clips[item.0].contrast = item.2; result.clips[item.0].saturation = item.3 }
}
New behaviour: a photo-only video is ready in about the 0.7 s the words are held on screen anyway; videos are looked at four at a time. The corrections themselves do not change for photos.

[36] SLOWS / small :: Chosen photos and videos are fetched strictly one at a time
   FILES: ios/Sources/UI/Home/MediaImporter.swift L120-131 (importPicked), L181-253; ios/Sources/UI/Home/HomeView.swift L239-254; ios/Sources/UI/Home/AddMediaSheet.swift L183-197
   SHE: She chooses 15 photos and 3 videos and reads "Getting your videos ready, 4 of 18" while the count climbs slowly. With items that still live in iCloud each one waits for the one before it, so the wait is the sum of all downloads.
   PROOF: importPicked is `for item in items { if let clip = await importOne(...) ... done += 1 }`: the next item is not asked from Photos until the one before is fetched, written and probed. Each item is independent work (its own file name from newMediaFile, its own hand-over from Photos through loadTransferable), so nothing forces the order of the work, only the order of the result. The gain is an estimate: up to about three times shorter for many small items and for iCloud items, little for one large video.
   FIX: MediaImporter.importPicked: three at a time, result in picked order.
func importPicked(_ items: [PhotosPickerItem], projectID: UUID) async -> [Clip] {
  begin(count: items.count)
  var found: [Int: Clip] = [:]
  let lanes = 3
  await withTaskGroup(of: (Int, Clip?).self) { group in
    var next = 0
    while next < items.count && next < lanes {
      let index = next; let item = items[index]
      group.addTask { let clip = await self.importOne(item, projectID: projectID); return (index, clip) }
      next += 1
    }
    while let finished = await group.next() {
      if let clip = finished.1 { found[finished.0] = clip }
      done += 1
      if next < items.count {
        let index = next; let item = items[index]
        group.addTask { let clip = await self.importOne(item, projectID: projectID); return (index, clip) }
        next += 1
      }
    }
  }
  finish()
  var clips: [Clip] = []
  for index in items.indices { if let clip = found[index] { clips.append(clip) } }
  return clips
}
New behaviour: the same words and the same "n of m" count, the clips in the order she picked them, items that fail still left out and counted as today (HomeView and AddMediaSheet need no change).

[37] SLOWS / medium :: The "smaller copy for sending" is only a quarter smaller, and the whole video is made a second time for it
   FILES: ios/Sources/Engine/VideoExporter.swift L71-72; ios/Sources/UI/Export/ExportFlowView.swift L361-366, L436-452, L516-522; build_artifacts/fixes-48824462142/test-log/test.log L1566, L1578, L1621, L1688; ios/Tests/EngineTests.swift L861-864
   SHE: Her saved video is about 63 MB for each minute. To send it on a slow line she presses "Make a smaller copy for sending", waits through the whole percent screen again, and gets a file that is still about 46 MB a minute.
   PROOF: Measured by the project's own tests: the video itself (1080 x 1920) 6,236,597 bytes for 5.93 s = 8.4 megabits a second; the small copy (1280 x 720) 4,888,330 bytes for 6.33 s = 6.2 megabits a second, because VideoExporter uses AVAssetExportPresetHighestQuality for both qualities (L72). The diagnostic in the same log shows AVAssetExportPreset1280x720 giving 1,643,841 bytes for 3.00 s = 4.4 megabits a second, and keeping an upright picture upright ("720x1280 pixels"). On a 2 megabit upload one minute of video takes about 4.2 minutes (itself), 3.1 minutes (today's small copy) or 2.2 minutes (the preset). The test clips are drawn, not filmed; real footage may differ a little. 8.4 megabits a second is right for the copy that stays in her gallery; it is the small copy that misses its purpose. startExport(.small) also calls VideoExporter.export with the project (L519): every source is decoded and every frame composed again, although the finished file is on the phone (mainURL).
   FIX: Step 1 (proven by the diagnostic): VideoExporter.export L71-72: `let preset = quality == .small ? AVAssetExportPreset1280x720 : AVAssetExportPresetHighestQuality` and use `presetName: preset`. The small copy drops from about 46 to about 33 MB a minute, same picture size.
Step 2 (the second wait): add `static func shrink(fileAt source: URL, to outputURL: URL, progress: @escaping @MainActor (Double) -> Void) async throws` to VideoExporter: the body of `export` from `try SajiloExportRunner.prepareOutput(at: outputURL)` on, with `AVAssetExportSession(asset: AVURLAsset(url: source), presetName: AVAssetExportPreset1280x720)` and without the videoComposition, audioMix and audioTimePitchAlgorithm lines. In ExportFlowView.runExport: `if quality == .small, let finished = mainURL, FileManager.default.fileExists(atPath: finished.path) { try await VideoExporter.shrink(fileAt: finished, to: url, progress: { value in progress = value }) } else { the call that is there today }`. The copy is then made from the finished file: no source is decoded and no frame is drawn again. Add one test that shrinks the "vertical" export and asserts the shorter side is 720 (the diagnostic proves the preset's orientation only with a video composition).
Step 3 (to go lower): add ("960x540", AVAssetExportPreset960x540) to the presets list in EngineTests L861-864, read the printed size from CI, and use it for the small copy if it is near 2.5 megabits a second.
The one-tap save of the video itself stays as it is.

[38] SLOWS / medium :: The picture does not follow a slider or a dragged text while the finger moves
   FILES: ios/Sources/App/EditorViewModel.swift L277-289 (commit), L510-540 (scheduleRebuild), L542-568 (install); ios/Sources/UI/Panels/Clip/AdjustPanel.swift L97-107; ios/Sources/UI/Theme.swift L281; ios/Sources/UI/Editor/PlayerSurface.swift L148-154
   SHE: In "Light and colour" she pulls the Light slider: the number beside it runs (+9, +20, +35) but the video above stays as it was until she holds still or lets go. She cannot see what she is choosing while she chooses it. The same with "How much to take away" in Green screen. When she drags a text over the video the orange ring follows her finger and the text itself often stays behind until she lifts it.
   PROOF: Every change calls scheduleRebuild(delay: 0.12), whose first line is `rebuildTask?.cancel()`; the new task sleeps 0.12 s before it builds. A slider sends a new value for about every 1.2 points of travel (200 steps of 0.01, AdjustPanel L98), so during a normal pull each task is cancelled inside its sleep. A build that is already running is thrown away too: after the build the task checks `!Task.isCancelled` and `wanted == self.generation` (L532). The text drag sends every 0.2 s (PlayerSurface L151), so any build that takes longer than 0.08 s is discarded by the next send; the comment there ("so the picture can catch up while the finger is still down") is not what happens with more than a few clips.
   FIX: EditorViewModel: never throw a started build away; show it and build again if more came.
Add `private var rebuildWaiting = false`.
private func scheduleRebuild(delay: Double) {
  generation += 1
  guard !project.clips.isEmpty else { rebuildTask?.cancel(); rebuildTask = nil; rebuildWaiting = false; isBuilding = false; structureKey = nil; endObserver = nil; player.replaceCurrentItem(with: nil); if isPlaying { isPlaying = false }; return }
  isBuilding = true
  if rebuildTask != nil { rebuildWaiting = true; return }
  startRebuild(delay: delay)
}
private func startRebuild(delay: Double) {
  let folder = mediaFolder
  rebuildTask = Task { [weak self] in
    if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
    guard let self, !Task.isCancelled, !self.isShutDown else { return }
    self.rebuildWaiting = false
    let snapshot = self.project
    var built: BuiltComposition?
    do { built = try await CompositionBuilder.build(project: snapshot, mediaFolder: folder, options: RenderOptions.preview) } catch { built = nil }
    guard !Task.isCancelled, !self.isShutDown else { return }
    self.rebuildTask = nil
    if self.rebuildWaiting {
      // More changes came. A change of look only is shown at once; anything else waits for the newest build.
      if let built, let item = self.player.currentItem, self.structureKey == built.structureKey {
        item.videoComposition = built.videoComposition
        item.audioMix = built.audioMix
        if !self.isPlaying && !self.seekBusy { self.player.seek(to: item.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero) }
      }
      self.startRebuild(delay: 0)
      return
    }
    if let built { self.install(built) } else { self.isBuilding = false; self.errorMessage = T("This video could not be opened.", "यो भिडियो खोल्न सकिएन।") }
  }
}
install() stays as it is and still runs only for the newest state, so the playhead rules (pendingSeek) do not change. isBuilding still ends false after the last build, which TemplatePanel L172 and VoicePanel L558 wait for.
New behaviour: while a slider or a text moves, the picture is redrawn as often as a build takes (several times a second) instead of once after the finger rests. A single tap behaves as today.

[39] SLOWS / medium :: Every change opens every file of the video again and draws every text again
   FILES: ios/Sources/Engine/CompositionBuilder.swift L186-206, L254-333 (loading), L837, L949; ios/Sources/Engine/OverlayRenderer.swift L45-60; ios/Sources/App/EditorViewModel.swift L482-497
   SHE: Each press of plus or minus, each look, each letter of a caption is followed by the small spinner on the preview before the picture changes. The wait grows with the number of pieces in her video, although the pieces did not change.
   PROOF: CompositionBuilder.build creates a new RenderBuildSession each time (L837); its videoSources and audioSources dictionaries live "only inside CompositionBuilder.build" (L185). So each of the builds that follow every change makes a new AVURLAsset per file and awaits loadTracks(.video), load(.naturalSize, .preferredTransform, .timeRange), loadTracks(.audio) and load(.timeRange) (L256-272), also for the carrier and every sound, and OverlayRenderer.renderAll draws every text and sticker again on the main thread (L949, OverlayRenderer L52), including the ones that did not change. The cost is an estimate (a few milliseconds per file, so tens of milliseconds with ten or more pieces), not measured. Checked and found fine, no change needed: decoded photos are kept between builds (FrameCompositor L32-36), the blurred background is worked out at a quarter of the canvas, not of the 4K source (FrameCompositor L546-555), a change of look swaps the renderer without a new player item (EditorViewModel L547-552), and the preview is drawn at 540 pixels.
   FIX: 1) CompositionBuilder.swift, add in the same file:
fileprivate enum RenderSourceShelf {
  private static let lock = NSLock()
  private static var videos: [String: RenderVideoSource] = [:]
  private static var sounds: [String: RenderAudioSource] = [:]
  static func key(for url: URL) -> String? { guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]), let size = values.fileSize else { return nil }; return "\(url.path)|\(size)|\(values.contentModificationDate?.timeIntervalSinceReferenceDate ?? 0)" }
  static func video(_ key: String) -> RenderVideoSource? { lock.lock(); defer { lock.unlock() }; return videos[key] }
  static func sound(_ key: String) -> RenderAudioSource? { lock.lock(); defer { lock.unlock() }; return sounds[key] }
  static func keep(_ source: RenderVideoSource, key: String) { lock.lock(); defer { lock.unlock() }; if videos.count >= 64 { videos.removeAll() }; videos[key] = source }
  static func keep(_ source: RenderAudioSource, key: String) { lock.lock(); defer { lock.unlock() }; if sounds.count >= 64 { sounds.removeAll() }; sounds[key] = source }
  static func clear() { lock.lock(); videos.removeAll(); sounds.removeAll(); lock.unlock() }
}
In videoSource(fileName:), audioSource(url:) and carrierSource(): work out `let shelfKey = RenderSourceShelf.key(for: url)`; when the shelf has that key use it (and still store it in the session's own dictionary, so the asset stays alive for the build as the project rule asks); otherwise load as today and keep the result on the shelf. A file that is gone has no key and is loaded (and refused) as today. Add `extension CompositionBuilder { static func forgetSources() { RenderSourceShelf.clear() } }` and call it in EditorViewModel.shutdown() after `player.replaceCurrentItem(with: nil)`, so nothing outlives the editor.
2) OverlayRenderer: add `@MainActor private static var kept: [String: CIImage] = [:]`. In renderAll build `let key = "\(overlay.kind.rawValue)|\(overlay.style.rawValue)|\(overlay.size)|\(overlay.x)|\(overlay.y)|\(Int(canvas.width))x\(Int(canvas.height))|\(overlay.text)"`; use kept[key] when present, otherwise draw, and store it (`if kept.count >= 40 { kept.removeAll() }` first).
New behaviour: after the first build of a sitting a change no longer touches the files or redraws unchanged texts; together with the finding above this is what sets how often the picture can follow a slider.

[40] LOOKS-UNFINISHED / small :: The pictures of "My videos" are made from nothing every time the first page appears
   FILES: ios/Sources/UI/Home/HomeView.swift L483-522 (HomeProjectCover); ios/Sources/Engine/Thumbnailer.swift L106-122 (projectFrame); ios/Sources/App/SajiloApp.swift L39-44
   SHE: When she opens the app, and each time she comes back from a video with Home or "Finished", her videos show a grey square with a camera sign first; the real pictures pop in one after the other a moment later. It looks as if her videos had to be found again.
   PROOF: RootView shows either the editor or HomeView (SajiloApp L39-44), so HomeView is created anew on every return and each HomeProjectCover starts with `@State image = nil`. Its task calls Thumbnailer.projectFrame, which runs a full CompositionBuilder.build of that project (opens every file, draws every text) and then renders one exact frame through the compositor (Thumbnailer L107-121), per visible card, every time. Nothing keeps the result: there is no memory or disk cache for covers (the Thumbnailer cache at L9-13 is only used for clip stills).
   FIX: Keep each cover beside its project and show it at once.
Thumbnailer.swift, add:
private static let coverCache = NSCache<NSString, UIImage>()
static func keptCover(in folder: URL) -> UIImage? { let file = folder.appendingPathComponent("cover.jpg"); if let hit = coverCache.object(forKey: file.path as NSString) { return hit }; guard let picture = UIImage(contentsOfFile: file.path) else { return nil }; coverCache.setObject(picture, forKey: file.path as NSString); return picture }
static func coverIsCurrent(in folder: URL, since modifiedAt: Date) -> Bool { let file = folder.appendingPathComponent("cover.jpg"); guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey]), let made = values.contentModificationDate else { return false }; return made >= modifiedAt }
static func keepCover(_ picture: UIImage, in folder: URL) { let file = folder.appendingPathComponent("cover.jpg"); coverCache.setObject(picture, forKey: file.path as NSString); if let data = picture.jpegData(compressionQuality: 0.8) { try? data.write(to: file, options: .atomic) } }
HomeView.swift, HomeProjectCover: change `@State private var image: UIImage?` to be set in a new `@MainActor init(project: Project) { self.project = project; _image = State(initialValue: Thumbnailer.keptCover(in: ProjectStore.shared.folder(for: project.id))) }`. In loadCover, after the empty check: `let home = ProjectStore.shared.folder(for: project.id); if image != nil, Thumbnailer.coverIsCurrent(in: home, since: project.modifiedAt) { return }`; after a picture was made: `Thumbnailer.keepCover(picture, in: home)`.
The file sits in the project folder (not in media, so cleanMedia leaves it; deleting the video removes it). New behaviour: the covers are there with the first frame of the page, also after the app was closed; a video that was changed shows its last cover and swaps to the new one when that is made; an unchanged video is never built again.

[41] LOOKS-UNFINISHED / small :: A spinner blinks on the video after every single press
   FILES: ios/Sources/UI/Editor/PlayerSurface.swift L79-81, L96-106; ios/Sources/App/EditorViewModel.swift L287, L524
   SHE: Each plus, each minus, each letter she types makes a small turning wheel appear in the corner of the video for a blink. A wheel means "wait" to her, so the app seems to be struggling with the smallest thing, and during typing it flickers the whole time.
   PROOF: commit() calls scheduleRebuild(delay: 0.12), which sets isBuilding = true at once (L524); it stays true for the 0.12 s wait plus the build. EditorPreviewArea shows the spinner whenever `vm.isBuilding` is true (PlayerSurface L79-81), with no delay, so even a change that is on screen in a fifth of a second shows it.
   FIX: PlayerSurface.swift, EditorPreviewArea: add `@State private var showSpinner = false`; replace `if vm.isBuilding { spinner }` by `if showSpinner { spinner }`; on the GeometryReader (beside `.clipped()`) add:
.task(id: vm.isBuilding) {
  if vm.isBuilding {
    try? await Task.sleep(nanoseconds: 400_000_000)
    if !Task.isCancelled { showSpinner = true }
  } else {
    showSpinner = false
  }
}
New behaviour: the wheel shows only when the preview really takes longer than 0.4 s (opening a long video, a big change); quick changes simply change the picture. vm.isBuilding itself is untouched, so the code that waits on it works as before.

[42] LOOKS-UNFINISHED / small :: Clip pictures flash grey whenever a tool opens or closes, and the Look and Shorten pictures are made again
   FILES: ios/Sources/UI/Editor/EditorScreen.swift L118-151; ios/Sources/UI/Editor/FilmstripView.swift L133-164; ios/Sources/UI/Panels/Clip/FilterPanel.swift L112-118; ios/Sources/UI/Panels/Clip/TrimPanel.swift L239-244, L296-302; ios/Sources/Engine/Thumbnailer.swift L19-42, L126-129
   SHE: When she presses a tool or Done, the row of her clips blinks to grey boxes and back. In Look the eleven small pictures show turning wheels first, on a photo for a noticeable moment. In Shorten the strip she has to drag on is a grey bar until all eight pictures are ready.
   PROOF: lowerPart builds FilmstripView in two different branches (`if let tool = vm.activeTool { ... } else { ... }`, EditorScreen L120-150), so opening or closing a tool makes new cards whose `@State picture` starts nil; the still only comes back through the async `.task`, at least a frame later, although it is in Thumbnailer's memory cache. FilterPanel asks for the still at maxPixel 240 (L116) while the film strip cached 320: the cache key holds the size (Thumbnailer L126-129), so a photo is decoded from the full camera file again and a video frame is fetched again. TrimPanel sets `stills` only when all eight are made (L240-243) and draws a plain rectangle until then (L300-302).
   FIX: 1) Thumbnailer.swift, add a read that never decodes:
static func cached(for clip: Clip, mediaFolder: URL, sourceTime: Double? = nil, maxPixel: CGFloat = 320) -> UIImage? {
  let url = mediaFolder.appendingPathComponent(clip.fileName)
  let pixel = max(16, maxPixel.rounded())
  switch clip.kind {
  case .photo: return cache.object(forKey: cacheKey(url: url, time: -1, pixel: pixel))
  case .video: return cache.object(forKey: cacheKey(url: url, time: clampedTime(sourceTime ?? clip.trimStart, duration: clip.sourceDuration), pixel: pixel))
  }
}
2) FilmstripView.swift, FilmstripPicture: declare `@State private var picture: UIImage?` (no `= nil`) and in init add `_picture = State(initialValue: Thumbnailer.cached(for: clip, mediaFolder: mediaFolder, maxPixel: 320))`. The cards come up with their pictures already in them.
3) FilterPanel.swift L116: `maxPixel: 240` becomes `maxPixel: 320` (the same still the film strip holds, and sharper on the 96 point tiles).
4) TrimPanel.swift, first lines of the `.task(id: clip.id)` body: `if stills.isEmpty, let first = Thumbnailer.cached(for: clip, mediaFolder: vm.mediaFolder, maxPixel: 320) { stills = Array(repeating: first, count: 8) }`, then the existing strip call replaces them. The strip shows the clip at once and fills in its eight moments when they are ready.

[43] NICE-TO-HAVE / small :: Pulling the time slider asks for the exact frame at every step
   FILES: ios/Sources/App/EditorViewModel.swift L163-200 (beginScrub, scrub, endScrub, runSeek); ios/Sources/UI/Editor/EditorScreen.swift L395-413
   SHE: When she pulls the time slider through a video filmed in high quality, the picture follows in slow jumps behind her finger, which makes it hard to find the place she wants to cut.
   PROOF: scrub(to:) calls seek(to:), and runSeek always uses `player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)` (L190). For an exact frame the player must decode from the key frame before it (phone videos have one about every second) for every slider step, and each seek waits for the one before (seekBusy). How slow this is on her phone is not measured; with 4K sources, which the compositor receives at full size (FrameCompositor L184-189 asks for no smaller size), it is an estimated 0.1 to 0.3 s per step.
   FIX: EditorViewModel.runSeek: `let slack: CMTime = isScrubbing ? CMTime(value: 300, timescale: 600) : .zero` and `player.seek(to: time, toleranceBefore: slack, toleranceAfter: slack) { ... }` (same completion block). EditorViewModel.endScrub becomes:
guard isScrubbing else { return }
isScrubbing = false
seek(to: clock.time)
if resumeAfterScrub { resumeAfterScrub = false; play() }
New behaviour: while the finger is on the slider the player may show the nearest frame it has (at most half a second away), so the picture keeps up with the finger; the moment she lifts it, the exact frame of the shown time is drawn, so Cut and Shorten work on exactly what she sees at rest. The round half-second buttons stay exact. Try it on the phone with a real 4K clip: if the small settle on lifting the finger bothers, use `value: 150`.

######## accessibility and reach (12)

[44] SLOWS / medium :: The screen dims and locks while she reads, because the app keeps it awake only while importing and saving
   FILES: ios/Sources/UI/Theme.swift:33-37 (Haptics); ios/Sources/UI/Home/HomeView.swift:222,243,261; ios/Sources/UI/Home/AddMediaSheet.swift:167,187,203; ios/Sources/UI/Export/ExportFlowView.swift:119,459,464
   SHE: She opens Help (six steps of text), the "What is this video for?" page (nine tiles) or a long panel such as Music or My voice, and reads slowly without touching. With the iPhone's default Auto-Lock of 30 seconds the screen goes dark after about 20 seconds and locks at 30. She has to wake and unlock the phone, again and again, in the middle of reading.
   PROOF: A search for isIdleTimerDisabled in ios/Sources finds it set to true only at the start of an import (HomeView 222, 243; AddMediaSheet 167, 187), at the start of an export (ExportFlowView 459) and in the UI-test seeder (SajiloApp 96, 100). Nothing holds the screen in the editor, on Home, in Help or on the start question. A paused AVPlayer does not hold it either.
   FIX: Theme.swift, add next to Haptics (no @MainActor on it: Haptics.tap is not isolated and must be able to call it, exactly as Haptics itself calls UIKit today):

enum StayAwake {
    private static var stamp = 0
    private static var holds = 0
    /// A button was pressed: the screen stays on for five more minutes.
    static func touch() {
        UIApplication.shared.isIdleTimerDisabled = true
        stamp += 1
        let mine = stamp
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) {
            if mine == StayAwake.stamp && StayAwake.holds == 0 {
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
    }
    /// Slow work begins.
    static func hold() { holds += 1; UIApplication.shared.isIdleTimerDisabled = true }
    /// Slow work is over.
    static func letGo() { holds = max(holds - 1, 0); touch() }
}

Haptics.tap becomes: static func tap() { StayAwake.touch(); UIImpactFeedbackGenerator(style: .light).impactOccurred() }. Every Theme control already calls Haptics.tap, so every press renews the five minutes.
Replace the direct settings so a stale five-minute timer can never switch the screen off in the middle of a long import or save: HomeView 222 and 243 -> StayAwake.hold(), 261 -> StayAwake.letGo(); AddMediaSheet 167 and 187 -> StayAwake.hold(), 203 -> StayAwake.letGo(); ExportFlowView 459 -> StayAwake.hold(), 464 -> StayAwake.letGo(), and delete line 119 (the export task always passes line 464, also after Cancel, so the count stays balanced). Leave SajiloApp.keepAwake as it is.
New behaviour: the screen stays lit for five minutes after her last press anywhere in the app, for the whole of an import or save, and a phone left lying with the editor open still goes to sleep.

[45] WRONG-RESULT / medium :: A second touch of a shaky finger presses whatever has just appeared under it, and adds a twin sticker
   FILES: ios/Sources/UI/Editor/EditorScreen.swift:32-88,118-151; ios/Sources/UI/Panels/Project/StickerPanel.swift:174-179; ios/Sources/UI/Panels/Clip/SplitPanel.swift:93-113
   SHE: Her finger lands twice. (1) On a tool in the tool row: the panel opens at once and the second touch hits a button of that panel. For Cut the buttons "Remove everything after here" and "Only cut in two here" lie in the band where the tool row was, and both act with no question. (2) On Done or "I will do it myself": the second touch lands on the preview (the video starts playing) or on a tool. (3) On a sticker: two identical stickers sit on top of each other; she drags one away and a copy stays in the middle. (4) On a Cut button: the green "The part before is gone" is replaced at once by the orange "This place is too close to the edge. Move the slider a little and press again", so she moves the slider and cuts off more.
   PROOF: EditorScreen.lowerPart swaps the tool row for the panel in the same frame with nothing that swallows touches. On a 402 x 874 screen panelLimit gives the Cut panel the bottom 344 points (y 496 to 840) and SplitPanel's second and third buttons fall at about y 718 to 824, the tool row was at y 746 to 832 (computed from the constants in EditorScreen and the row heights, not photographed). StickerPanel.addSticker (174-179) has no guard, unlike TextPanel.addText which got one in friction finding 10. SplitPanel.cut and remove (93-113): after a success the playhead sits at the clip edge, so a second call returns false and sets result = .tooClose.
   FIX: EditorScreen.swift: add `@State private var settling: Bool = false` and

private func settle() {
    guard !SampleSeeder.isUITest else { return }
    settling = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { settling = false }
}

In body change `GeometryReader { geo in screen(size: geo.size) }` to the same followed by `.allowsHitTesting(!settling)`, and add beside the existing onChange modifiers: `.onChange(of: vm.activeTool) { _ in settle() }` and `.onChange(of: vm.project.startOfferDone) { done in if done { settle() } }`. The editor ignores touches for 0.4 s after a panel opens or closes and after the start question goes away (not in the UI test, which taps on purpose).
StickerPanel.addSticker, first lines: `if let current = selected, current.text == emoji, abs(current.x - 0.5) < 0.001, abs(current.y - 0.5) < 0.001, abs(current.size - 0.2) < 0.001 { return }` (the same sticker, still untouched in the middle, is not added twice).
SplitPanel: add `@State private var doneAt: Date = Date.distantPast` and

private var justDone: Bool {
    let worked = result == .done || result == .removedBefore || result == .removedAfter
    return worked && Date().timeIntervalSince(doneAt) < 1.5
}

First line of cut() and of remove(before:): `if justDone { return }`; in each success branch add `doneAt = Date()`. The green line then stays.

[46] CONFUSES / medium :: When the phone's own volume is turned down she hears nothing and no screen says why
   FILES: ios/Sources/App/EditorViewModel.swift:43,60,78,89-94,493; ios/Sources/UI/Editor/PlayerSurface.swift:66-85
   SHE: Her hearing is weaker and the media volume of an older person's phone is often at zero or one step (it is separate from the ringer). She presses Play, or Listen on a tune, or taps a fun sound: the picture moves, nothing is heard, and she cannot tell whether the music was added, whether her voice was recorded or whether the app is broken.
   PROOF: The audio session is .playback (EditorViewModel 92), so the silent switch does not mute the app: that case is handled. The opposite case is not: a search of ios/Sources for outputVolume finds nothing, and no text in the app mentions the phone's volume buttons.
   FIX: EditorViewModel.swift: add `@Published private(set) var phoneIsQuiet = false` and `private var volumeObserver: AnyCancellable?`. In init right after `configureAudioSession()`:

volumeObserver = AVAudioSession.sharedInstance().publisher(for: \.outputVolume)
    .receive(on: DispatchQueue.main)
    .sink { [weak self] level in
        let quiet = level < 0.13
        if self?.phoneIsQuiet != quiet { self?.phoneIsQuiet = quiet }
    }

(same closure pattern as endObserver at line 560; Combine is already imported). In shutdown() add `volumeObserver = nil`.
PlayerSurface.swift, EditorPreviewArea: in the ZStack after `if vm.isBuilding { spinner }` add `if showsQuietLine { quietLine }` with

private var showsQuietLine: Bool {
    guard vm.phoneIsQuiet, !vm.player.isMuted, !SampleSeeder.isUITest else { return false }
    return vm.isPlaying || vm.activeTool == EditorTool.music || vm.activeTool == EditorTool.effects
}

private var quietLine: some View {
    Text(T("The phone's sound is turned down. Press the volume button on its left side.",
           "फोनको आवाज सानो छ। फोनको देब्रे छेउको आवाज बढाउने बटन थिच्नुहोस्।"))
        .font(Theme.smallFont)
        .foregroundColor(Color.white)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.78))
        .frame(maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
}

New behaviour: while the phone's volume is at 0, 1 or 2 of its 16 steps, a line across the bottom of the preview says so whenever the video plays or the Music or Fun sounds panel is open, and it disappears the moment she presses volume up. It is hidden while she records her voice (the player is muted then on purpose). The Nepali line should be read once by a native speaker.

[47] SLOWS / small :: White words on the red buttons reach only 3.4 to 1, and the red word Delete on grey 3.6 to 1
   FILES: ios/Sources/UI/Theme.swift:14,101-106; ios/Sources/UI/Panels/Sound/VoicePanel.swift:682; ios/Sources/UI/Panels/Extra/EffectsPanel.swift:476; ios/Sources/UI/Panels/Extra/GreenScreenPanel.swift:84-89; ios/Sources/UI/Export/ExportFlowView.swift:379; ios/Sources/UI/Editor/EditorToolbar.swift:106; ios/Sources/UI/Home/HomeView.swift:464
   SHE: The largest button of My voice ("Talk over the whole video"), its Stop button, "Remove music", every "Yes, delete" and the Delete beside each fun sound are white on light red. For eyes with cataract or reduced contrast vision these are the hardest words in the app to read, and they sit on the buttons where a mistake costs most. The red word "Delete" in the tool row (16 point) and on each Home card is similarly weak.
   PROOF: From Theme: white on danger (0.96, 0.32, 0.30) is 3.40 to 1. Measured in ui-41-tool-voice.png: button (245, 82, 77), white on it 3.39 to 1, black on it 6.20 to 1. Measured in ui-01-home.png: red Delete word on its grey button 3.57 to 1. Every other pair in Theme is 5.8 to 1 or better (white on card 15.6, dim text on card 8.3, orange on card 7.5, black on orange 10.2, black on green 10.0).
   FIX: Use black ink on red, as the orange and green buttons already do. Theme.swift BigButton.ink: `case .primary, .good, .danger: return Theme.onAccent` and `case .secondary: return Theme.text`. The same change in GreenScreenPanel.swift ExtraPanelHugeButton.ink (84-89). VoicePanel.swift 682: `.foregroundColor(quiet ? Theme.text : Theme.onAccent)`. EffectsPanel.swift 476: `.foregroundColor(Theme.onAccent)`. ExportFlowView.swift 379: `.foregroundColor(Theme.onAccent)`.
For red words on dark add to Theme: `static let dangerText = Color(red: 1.0, green: 0.55, blue: 0.5)` (5.4 to 1 on cardHi, 6.9 to 1 on card) and use it in EditorToolbar.swift 106 (`tint: Theme.dangerText`) and HomeView.swift 464 (`.foregroundColor(Theme.dangerText)`).
New behaviour: every red button reads at 6.2 to 1 and every red word at 5.4 to 1 or better; the colours of the buttons themselves do not change.

[48] CONFUSES / small :: The 3, 2, 1 before a voice recording is fast and silent, and the Stop press gives no tick while she records
   FILES: ios/Sources/UI/Panels/Sound/VoicePanel.swift:81-90,118-131
   SHE: She presses "Talk over the whole video". Each number shows for 0.8 seconds, so in 2.4 seconds she must read "Get ready. The video starts by itself. Then talk." and look up at the small preview. Nothing is felt or heard when the count runs or when recording begins, so she starts talking late or keeps waiting. When she presses Stop, the little tick every other button gives is missing, so she presses again.
   PROOF: runCountdown sleeps 800_000_000 ns per number (line 125) and calls no haptic. prepare() sets the session to .playAndRecord (line 85) and never calls setAllowHapticsAndSystemSoundsDuringRecording; Apple's documented default is that haptics and system sounds are silenced while the microphone records, so Haptics.tap() in VoiceHugeButton does nothing during the take.
   FIX: VoicePanel.swift, VoiceRecorderBox.prepare: after the do/catch block that sets the category (after line 90) add `try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)` (iOS 13).
runCountdown: change 800_000_000 to 1_000_000_000 (and the comment to "one second each"); after `phase = .counting` add `Haptics.tap()`; change `if left > 0 { countdown = left }` to `if left > 0 { countdown = left; Haptics.tap() }`.
New behaviour: three seconds, one tick in the hand for each number (felt before the microphone is recording, so nothing lands in the take), and the Stop button ticks like every other button.

[49] SLOWS / small :: Nothing calls her back when a long save is finished
   FILES: ios/Sources/UI/Export/ExportFlowView.swift:1-4,56-85,481-495; ios/Sources/UI/Theme.swift:34
   SHE: The saving page says "Please keep the app open. This can take a few minutes." She puts the phone down or looks away. When the video is in her gallery the only signal is one short vibration, which she does not feel on a table and may not feel in the hand. She comes back late or keeps staring at the percentage.
   PROOF: ExportFlowView.startExport, case .finished (481-495): `step = .done` and `Haptics.success()`, no sound. Haptics.tap uses UIImpactFeedbackGenerator(style: .light), the faintest of the three strengths. The app already ships a 1.7 second tune made for it (BuiltInSoundCatalog "tada", "बधाई धुन") and the audio session is .playback, so a sound plays even with the silent switch on.
   FIX: ExportFlowView.swift: add `import AVFoundation`; add `@State private var chime: AVAudioPlayer?`; in case .finished, right after `Haptics.success()` (line 495):

if !isCopy, let tune = BuiltInSounds.url(forID: "tada"), let ring = try? AVAudioPlayer(contentsOf: tune) {
    ring.volume = 0.8
    ring.play()
    chime = ring
}

The instant "already saved" page (showAlreadySaved) stays silent. Theme.swift line 34: change `.light` to `.medium` so the confirming tick of every button can be felt by less sensitive fingers.
New behaviour: a short happy tune plays once when "Your video is in Photos" appears after a real save.

[50] SLOWS / small :: The part of every slider that is still to come is nearly invisible (1.3 to 1)
   FILES: ios/Sources/App/SajiloApp.swift:5-20; seen in ios/Sources/UI/Editor/EditorScreen.swift:407-416 and ios/Sources/UI/Theme.swift:281-284
   SHE: On the time slider she sees an orange line and a white knob, but not the track to the right of it, so she cannot see how much of the video is left or how far the knob can be pushed. The same on Loudness, Light, Colour and the other sliders: the range that a slider has is not visible.
   PROOF: Measured in ui-22-tool-filter.png: unfilled track (41, 42, 46) on the screen (18, 19, 23) is 1.29 to 1. In ui-30-tool-adjust.png: track (55, 57, 63) on the panel (33, 36, 42) is 1.35 to 1. The filled part is 8.98 to 1. No code sets a track colour (a search for UISlider finds nothing).
   FIX: SajiloApp.swift, add to struct SajiloApp:

init() {
    // The part of a slider that is still to come: the system draws it almost as dark as the screen.
    UISlider.appearance().maximumTrackTintColor = UIColor(white: 0.45, alpha: 1)
}

That grey is 3.9 to 1 on the screen and 3.3 to 1 on a panel, and still clearly darker than the orange part. SwiftUI draws its Slider with UISlider on iOS 16 to 18, where this setting is honoured. On the iOS 26 runtime of her phone and of the CI simulator this is not proven: check ui-05-editor.png after the next run. If the track has not changed nothing is lost, and the fallback is a hand-drawn track behind the slider.

[51] SLOWS / small :: The buttons made for people who cannot drag are the smallest in the app, under its own 60 point rule
   FILES: ios/Sources/UI/Theme.swift:202,278,285,334; ios/Sources/UI/Editor/EditorScreen.swift:402,417; ios/Sources/UI/Editor/FilmstripView.swift:17; ios/Sources/UI/Editor/EditorToolbar.swift:81
   SHE: The round minus and plus beside every slider, and the two step buttons beside the time slider, exist "for people who find dragging hard", yet they are 52 point circles. The choice chips (Top, Middle, Bottom, Whole video, Only this clip, Soft, Black, White) are 56 tall and Done is 56 tall. The Add card and the More button sit 6 points from a half-visible clip or tool, so a touch a little to the left opens something else.
   PROOF: Theme.minTap is 60 and the contract says nothing that can be tapped is under 60 points. StepSlider passes size: 52 (Theme 278, 285), the scrubber passes size: 52 (EditorScreen 402, 417), ChoiceChip has minHeight: 56 (Theme 202), the Done capsule has minHeight: 56 (Theme 334). Measured in ui-30-tool-adjust.png: the minus button is 51.6 points across. FilmstripView 17 and EditorToolbar 81 use HStack(spacing: 6); in ui-11-tool-trim.png the cut-off third clip ends 6 points before Add.
   FIX: Theme.swift 278 and 285: `size: 60`. EditorScreen.swift 402 and 417: `size: 60` (the play row stays 124 tall: 60 + 4 + 60). Theme.swift 202: `minHeight: Theme.minTap`. Theme.swift 334: `.frame(minHeight: Theme.minTap)` (a panel header with a one-line hint grows by 4 points; Shorten already falls back to scrolling through ViewThatFits). FilmstripView.swift 17 and EditorToolbar.swift 81: `HStack(spacing: 10)`. All slider panels already scroll, so 8 more points per slider row cuts nothing off.

[52] NICE-TO-HAVE / small :: The phone's Larger Text setting is ignored: fine for buttons, but the reading text stays at the phone's normal size
   FILES: ios/Sources/UI/Theme.swift:19-25
   SHE: If Larger Text is switched on for her (common on an older person's phone), messages and settings are shown at 23 points or more, while this app's hints, notes and explanations stay at 17 and 20 points. The one line of help at the top of each panel becomes the smallest text she reads all day.
   PROOF: Every font in Theme is Font.system(size:) with a fixed number, which does not follow Dynamic Type. Titles and buttons (22 to 30 bold) are already at or above what the largest ordinary system setting gives, so fixed is acceptable there and keeps the tuned layouts. smallFont (17, the panel hints through PanelScaffold line 321 and about 25 other lines) equals the system's default body size; bodyFont is 20.
   FIX: First look at her phone: Settings, Display & Brightness, Text Size and Settings, Accessibility, Display & Text Size, Larger Text. If both are at the default, change nothing. If not, Theme.swift:

/// 1.0 normally, up to 1.2 when Larger Text is switched on in the phone's settings.
static let reading: CGFloat = min(max(UIFontMetrics(forTextStyle: .body).scaledValue(for: 100) / 100, 1), 1.2)
static let bodyFont = Font.system(size: 20 * reading, weight: .medium)
static let smallFont = Font.system(size: 17 * reading, weight: .medium)

Only the two reading fonts grow (to 24 and about 20). They are used in wrapping or shrinking text, not in the fixed-height rows (top bar, play row, tool row, film strip use toolFont, buttonFont and headFont). At the default setting the factor is exactly 1, so nothing changes for anyone else. To see it before it reaches her, run the smoke test once with the extra launch arguments "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL" (ios/UITests/SmokeUITests.swift line 30) and look at the screenshots.

[53] NICE-TO-HAVE / small :: Greyed-out buttons fade to 35 percent, so Undo and Redo are ghosts she cannot read
   FILES: ios/Sources/UI/Editor/EditorScreen.swift:226,327; ios/Sources/UI/Panels/Clip/ArrangePanel.swift:50,55
   SHE: Help and a dozen messages say "press Undo at the top". When she opens a video, Undo and Redo are both greyed out so far that the word is hard to read and the button nearly melts into the bar. She cannot learn where the button is before she needs it. In Order, "Move earlier" on the first clip fades the same way.
   PROOF: EditorBarButton uses .opacity(enabled ? 1 : 0.35) (line 327), the Save button the same (226), ArrangePanel 0.4 (50, 55). Measured in ui-22-tool-filter.png: the word Redo (109, 109, 113) on its button (30, 31, 37) is 3.19 to 1 at 16 points, and the button against the bar is 1.13 to 1. At 0.5 the word computes to 4.4 to 1, still far from an active button at 12.1 to 1.
   FIX: EditorScreen.swift 226 and 327: `0.35` becomes `0.5`. ArrangePanel.swift 50 and 55: `0.4` becomes `0.5`. The loudness card and take buttons in VoicePanel and the Music buttons already use 0.5.

[54] LOOKS-UNFINISHED / small :: Tool names that do not fit shrink to about 12 points instead of taking a second line
   FILES: ios/Sources/UI/Theme.swift:156-159
   SHE: In the tool row "Green screen" is drawn at about 12 points and "Fun sounds" at about 14, next to neighbours at 16. In Nepali "रमाइलो आवाज" is at the limit of the 80 points a tool button has. These are the names she reads to find a tool.
   PROOF: ToolButton's label has .lineLimit(1).minimumScaleFactor(0.6) in a button 88 wide with 4 points of padding each side, so the floor is 9.6 points, below the rule in Theme ("never use a font smaller than toolFont"). Measured in build_artifacts/48818764666/test-shots/ui-44-clip-chosen.png: the visible end of "Green screen" has an x-height of 20 pixels against 26 for "My voice" beside it, which is 77 percent, about 12.3 points.
   FIX: Theme.swift, ToolButton label (156-159):

Text(title)
    .font(Theme.toolFont)
    .multilineTextAlignment(.center)
    .lineLimit(2)
    .minimumScaleFactor(0.85)

The button is 86 tall: icon 32 + gap 6 + two lines of 16 point text (about 38, Devanagari about 45) fits. Two-word names then break into two full-size lines ("Green / screen", "Fun / sounds", "रमाइलो / आवाज"); one-word names look as they do now.

[55] NICE-TO-HAVE / small :: VoiceOver cannot tell which choice is selected, and the sliders have no name
   FILES: ios/Sources/UI/Theme.swift:167-168,206-207,281-284; ios/Sources/UI/Panels/Clip/TrimPanel.swift:42-43; ios/Sources/UI/Editor/FilmstripView.swift:110-112; ios/Sources/UI/Editor/EditorScreen.swift:407-416
   SHE: Only if she or a helper ever switches VoiceOver on (unlikely for her, so this is last): every chip, tile and clip card is read by name with no "selected", because the chosen one is marked only by orange. Each slider is read as a bare percentage with no word saying what it changes. The icon-only buttons are fine: RoundIconButton always carries a label, and the preview has one.
   PROOF: The only accessibilityAddTraits in ios/Sources is on the preview (PlayerSurface 117). ChoiceChip, ToolButton, ClipPanelTile and FilmstripCard show selection by fill or border colour only. StepSlider puts its title in a separate Text; the Slider (Theme 281-284) and the scrubber (EditorScreen 407-416) have an identifier but no accessibilityLabel.
   FIX: One line each, placed before the identifier modifier. Theme.swift ChoiceChip: `.accessibilityAddTraits(isSelected ? [.isSelected] : [])`. Theme.swift ToolButton: `.accessibilityAddTraits(isOn ? [.isSelected] : [])`. TrimPanel.swift ClipPanelTile: `.accessibilityAddTraits(isSelected ? [.isSelected] : [])`. FilmstripView.swift FilmstripCard: change the label to `T("Clip", "टुक्रा") + " \(index + 1), " + TimeText.clock(clip.playDuration)` and add `.accessibilityAddTraits(isCurrent ? [.isSelected] : [])`. Theme.swift StepSlider's Slider: `.accessibilityLabel(title)`. EditorScreen.swift scrubber Slider: `.accessibilityLabel(T("Place in the video", "भिडियोको ठाउँ"))`. No visible change and no identifier changes, so the smoke test is unaffected.

######## small delights (7)

[56] CONFUSES / small :: BUILD FIRST (1 of 3): nothing ever asks her which language she reads; add a one-time welcome with two huge buttons
   FILES: ios/Sources/App/AppSettings.swift L14-25; ios/Sources/App/SajiloApp.swift L36-51; ios/Sources/UI/Home/HomeView.swift L68-72 and L289-314 (HomeBigLabel, reused); new file ios/Sources/UI/Home/WelcomeView.swift
   SHE: She opens the app for the first time and it is in whatever language the phone is set to. On a phone set to English every word is English. The only way to Nepali is a grey button with a globe on the home page, the same weight as Help, and she has to recognise it before she can read anything else. With the welcome she sees one page: a namaste, the question in both languages, and two buttons 100 points tall, नेपाली and English. One press, never shown again.
   PROOF: AppSettings.init: with no stored "language" it takes Locale.preferredLanguages.first and uses Nepali only when that starts with "ne"; nothing is asked and nothing is stored. HomeView L70 is the only switch: BigButton(T("नेपाली", "English"), icon: "globe", kind: .secondary). Screenshot build_artifacts/fixes-48824462142/test-shots/ui-01-home.png shows it as one of two equal grey buttons above the two start buttons. docs/CONTRACT_UI.md rule 6 makes two languages a ground rule, yet the choice is never offered.
   FIX: No model field. One UserDefaults key, the existing "language".

1) AppSettings.swift: add under `language`:
    /// True until a language was chosen once (the welcome page). Never in the automated test.
    @Published private(set) var needsWelcome: Bool
In init set it in both branches: `needsWelcome = false` after `language = saved`; in the else branch after `language = ...` write `needsWelcome = !CommandLine.arguments.contains("-uiTestSample")`. Add:
    func choose(_ picked: AppLanguage) {
        language = picked        // didSet stores it even when it is the same value
        needsWelcome = false
    }
The smoke test launches with `-language en`, which UserDefaults already returns for the key, so the test never sees the page; the extra argument check is a second lock. On her phone the page shows once after the update unless the home language button was already pressed (then the key exists and her choice stands).

2) SajiloApp.swift RootView.body: first branch of the ZStack becomes `if settings.needsWelcome { WelcomeView() } else if let id = router.openProjectID, let project = store.project(id: id) { ... } else { HomeView() }`.

3) New WelcomeView.swift (9 children in the VStack, under the ViewBuilder limit). It is the one page where text does not go through T, because no language exists yet; say so in its header comment.
    import SwiftUI
    struct WelcomeView: View {
        @EnvironmentObject private var settings: AppSettings
        var body: some View {
            ZStack {
                Theme.bg.ignoresSafeArea()
                VStack(spacing: 16) {
                    Spacer(minLength: 12)
                    Text(verbatim: "🙏").font(.system(size: 64))
                    Text(verbatim: "नमस्ते").font(.system(size: 44, weight: .bold, design: .rounded)).foregroundColor(Theme.text)
                    Text(verbatim: "कुन भाषामा चलाउने?").font(Theme.headFont).foregroundColor(Theme.text).multilineTextAlignment(.center)
                    Text(verbatim: "Which language do you want?").font(Theme.bodyFont).foregroundColor(Theme.textDim).multilineTextAlignment(.center)
                    Button(action: { Haptics.tap(); settings.choose(.nepali) }) {
                        HomeBigLabel(title: "नेपाली", icon: "globe", fill: Theme.accent, ink: Theme.onAccent)
                    }.buttonStyle(PressScaleStyle()).accessibilityIdentifier("welcome.nepali").padding(.top, 12)
                    Button(action: { Haptics.tap(); settings.choose(.english) }) {
                        HomeBigLabel(title: "English", icon: "globe", fill: Theme.text, ink: Theme.onAccent)
                    }.buttonStyle(PressScaleStyle()).accessibilityIdentifier("welcome.english")
                    Text(verbatim: "पछि पनि फेर्न सकिन्छ।\nYou can change it later.").font(Theme.smallFont).foregroundColor(Theme.textDim).multilineTextAlignment(.center)
                    Spacer(minLength: 12)
                }.padding(.horizontal, Theme.pad)
            }
        }
    }
Identifiers: welcome.nepali, welcome.english. The home language button stays as it is.

WHICH THREE FIRST, AND WHY: this one, the celebration when the video is saved, and the photo zoom that alternates. All three are met on every use (first launch, every save, every photo video), none adds a model field, none touches the builder's tracks or the saved projects, and each is under 80 lines, so they can go out together as 1.2 after one compile check. The title card, the remembered style and the greeting make 1.3. The falling confetti is the showpiece but touches the model, the templates, the compositor and the builder, so it gets its own round (1.4) with the birthday screenshot of the smoke test as proof.

[57] LOOKS-UNFINISHED / small :: BUILD FIRST (2 of 3): the moment the video is saved is a still page; add falling paper, a short ta-da and one line of praise
   FILES: ios/Sources/UI/Export/ExportFlowView.swift L1-4 (imports), L93-97 (body ZStack), L117-120 (onDisappear), L271-313 (doneStep), L481-495 (case .finished); new file ios/Sources/UI/Export/CelebrationView.swift; sound already in the bundle: ios/Sources/Core/BuiltInSoundCatalog.swift (id "tada", 1.7 s, made for this app)
   SHE: She waits minutes watching a percentage, and the reward is a green tick on a mostly empty dark page. It reads like a form that was accepted. With the change the tick pops in, coloured paper falls over the page for about three seconds, the phone plays the app's own short ta-da, and above the title it says "बधाई छ! भिडियो राम्रो बन्यो।" This is the page she will show the family.
   PROOF: ExportFlowView.doneStep is a static Circle with a checkmark, the title, the length and the buttons; the only feedback is Haptics.success() at L495. Screenshot build_artifacts/48818764666/test-shots/ui-47-save-finished.png: tick, title, length, then about a third of the screen empty. Nothing in ios/Sources/UI/Export animates.
   FIX: No model field.

1) New CelebrationView.swift:
    import SwiftUI
    struct CelebrationDice {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double((state >> 33) % 100_000) / 100_000.0
        }
    }
    /// Paper pieces that fall once over the page. Decoration only: it takes no touches.
    struct CelebrationView: View {
        private struct Piece { let x: Double; let delay: Double; let speed: Double; let sway: Double; let phase: Double; let size: Double; let color: Int; let round: Bool }
        private static let colors: [Color] = [Theme.accent, Theme.good, Color(red: 1.0, green: 0.86, blue: 0.1), Color(red: 1.0, green: 0.45, blue: 0.6), Color.white]
        private static let pieces: [Piece] = {
            var dice = CelebrationDice(state: 20261212)
            var list: [Piece] = []
            for _ in 0..<70 {
                let x = dice.next(); let delay = dice.next() * 0.9; let speed = 0.38 + dice.next() * 0.3
                let sway = 0.02 + dice.next() * 0.04; let phase = dice.next() * 6.28; let size = 8 + dice.next() * 8
                let color = Int(dice.next() * 5) % 5; let round = dice.next() > 0.6
                list.append(Piece(x: x, delay: delay, speed: speed, sway: sway, phase: phase, size: size, color: color, round: round))
            }
            return list
        }()
        @State private var startedAt = Date()
        var body: some View {
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    let t = timeline.date.timeIntervalSince(startedAt)
                    let width = Double(size.width); let height = Double(size.height)
                    for piece in CelebrationView.pieces {
                        let local = t - piece.delay
                        if local < 0 { continue }
                        let y = -20 + local * piece.speed * (height + 40)
                        if y > height + 20 { continue }
                        let x = (piece.x + sin(local * 3 + piece.phase) * piece.sway) * width
                        let rect = CGRect(x: x - piece.size / 2, y: y - piece.size / 2, width: piece.size, height: piece.size * (piece.round ? 1.0 : 0.6))
                        let shape = piece.round ? Path(ellipseIn: rect) : Path(rect)
                        context.fill(shape, with: .color(CelebrationView.colors[piece.color]))
                    }
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true).ignoresSafeArea()
        }
    }

2) ExportFlowView.swift: add `import AVFoundation`. New state: `@State private var celebrating = false`, `@State private var justMade = false`, `@State private var tickShown = false`, `@State private var cheer: AVAudioPlayer?`.
- body ZStack, after `stepView`: `if celebrating { CelebrationView() }`.
- onDisappear: add `cheer?.stop()`.
- case .finished, the non-copy branch, after `exportedProject = project`: `if result == .saved || result == .appOnly { celebrate() }`. Not on the already-saved shortcut (showAlreadySaved), not for the smaller copy, not when Photos refused.
- New method:
    private func celebrate() {
        justMade = true
        celebrating = true
        if !SampleSeeder.isUITest, let url = BuiltInSounds.url(forID: "tada"), let player = try? AVAudioPlayer(contentsOf: url) {
            player.volume = 0.6
            player.play()
            cheer = player
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            celebrating = false
        }
    }
- doneStep: on the tick's ZStack add `.scaleEffect(tickShown ? 1 : 0.4).animation(.spring(response: 0.45, dampingFraction: 0.55), value: tickShown).onAppear { tickShown = true }`. Directly above the title Text add `if justMade { Text(T("Well done! It looks lovely.", "बधाई छ! भिडियो राम्रो बन्यो।")).font(Theme.headFont).foregroundColor(Theme.accent).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("export.praise") }` (the VStack then has 7 children).
Notes: the app's audio session is .playback, so the ta-da is heard with the silent switch on, at 60 percent of the media volume; drop the sound block if that is not wanted. The overlay is removed after 4 s, so the smoke test's tap on export.done is delayed by a few seconds at most; its ui save-finished screenshot (taken 0.8 s after export.success) will show the paper, which is the proof. Identifier added: export.praise.

[58] LOOKS-UNFINISHED / small :: BUILD FIRST (3 of 3): every photo makes the same slow push-in; let every second photo step back instead
   FILES: ios/Sources/Engine/FrameCompositor.swift L89-105 (RenderLayer) and L386-393 (photo zoom); ios/Sources/Engine/CompositionBuilder.swift L844-869 (the clip loop of build)
   SHE: Her commonest video is ten photos with a style. Each photo creeps closer by the same 6 percent and then the next one starts from the beginning: ten identical moves, which is what makes a slideshow look machine-made. With the change the first photo comes closer, the second starts close and steps back, the third comes closer again. It looks like someone chose the moves. A photo she cut in two with Cut no longer jumps at the cut.
   PROOF: FrameCompositor.canvasImage L386-393: `if layer.kind == .photo { ... scale *= CGFloat(1.0 + 0.06 * progress) }` with progress from 0 to 1 for every photo, no other variation. RenderLayer carries no position of the photo in the video. After Cut in two (EditorViewModel.splitAtPlayhead, photo case) the first half ends at scale 1.06 and the second half starts again at 1.00: a visible jump of 6 percent at the cut.
   FIX: No model field, no change to structureKey (the preview swaps the renderer in place).

1) FrameCompositor.swift, struct RenderLayer: after `var backdrop: RenderBackdrop? = nil` add
    /// Photos only: which photo of the video this is, counted from 0. Every second one zooms the other way.
    var photoIndex: Int = 0
(the memberwise initialiser keeps working for the three existing call sites because the new member has a default).

2) FrameCompositor.swift L386-393 becomes
    if layer.kind == .photo {
        var progress = 0.0
        if layer.duration > 0 {
            progress = (time - layer.start) / layer.duration
        }
        progress = min(max(progress, 0), 1)
        // One photo comes closer, the next one steps back.
        let comesCloser: Bool = layer.photoIndex % 2 == 0
        let amount: Double = comesCloser ? progress : 1 - progress
        scale *= CGFloat(1.0 + 0.06 * amount)
    }
The scale never goes under the old starting scale, so no new background can show.

3) CompositionBuilder.build: before the `for (index, clip) in project.clips.enumerated()` loop add `var photoCount = 0`. In `case .photo:` after the placePhoto line add
    if var moving = layer {
        moving.photoIndex = photoCount
        layer = moving
    }
    photoCount += 1
(the later `if var usable = layer` block copies the value along).
Tests: every photo that an engine test looks at is the first photo of its project (EngineTests L596 segments[3], L739, L779), so those frames are exactly as before. A photo cut in two gets neighbouring numbers, so the first half ends at the scale where the second begins.

[59] LOOKS-UNFINISHED / small :: The style's headline is drawn at the app's smallest letter size on a wide video, white on bright pictures; make it a title card she can read
   FILES: ios/Sources/Core/Templates.swift L224 (wordsSize), L353-366 (opening and closing words); ios/Sources/Engine/OverlayRenderer.swift L5-22 (RenderOverlay) and L53-57; ios/Sources/Engine/FrameCompositor.swift L313-318 (overlay loop in compose)
   SHE: She taps Birthday on a video filmed sideways. "Happy Birthday!" appears in the middle at about 16 points on her screen, the size the app allows only for its smallest labels, over a moving picture. With Baby the words are white with a soft shadow on a picture the style has just made brighter, and with Prayer white serif on a warm one. She has to hunt for the words that were the point of the style. With the change the picture dims softly while the words are up, and on a wide picture the words are half as large again.
   PROOF: Templates.swift L224: wordsSize = 0.085 of the picture's SHORTER side. On a 16:9 video the preview is about 193 points high on her phone, so the letters are 0.085 x 193 = 16 points. Screenshot build_artifacts/fixes-48824462142/test-shots/ui-10-style-birthday.png: the headline spans about a third of the picture's width. Templates.swift L177 (baby: FilterKind.bright with TextStyle.plain) and L149 (prayer: TextStyle.elegant); OverlayRenderer L157-161 and L187-191 draw both as white letters with only a soft shadow. FrameCompositor.compose draws overlays straight onto the picture with nothing behind them.
   FIX: No model field; the veil is decided from fields that exist (fromTemplate, kind), so saved projects and their fingerprints are untouched.

1) OverlayRenderer.swift, struct RenderOverlay: add `let dims: Bool` and
    /// The soft dark veil behind a style's words: it comes and goes over 0.8 s.
    func veil(at time: Double) -> Double {
        if !dims || time < start - 0.0001 || time >= end + 0.0001 { return 0 }
        var alpha = 1.0
        if fadesIn { alpha = min(alpha, (time - start) / 0.8) }
        if fadesOut { alpha = min(alpha, (end - time) / 0.8) }
        return min(max(alpha, 0), 1)
    }
In renderAll pass `dims: overlay.fromTemplate && overlay.kind == .text` in the one RenderOverlay(...) call (the only construction in the project).

2) FrameCompositor.compose, directly before the `for overlay in instruction.overlays` loop:
    // The opening and closing words of a style stand on a soft dark veil, so they can be read on any picture.
    var veil = 0.0
    for overlay in instruction.overlays where overlay.dims {
        veil = max(veil, overlay.veil(at: time))
    }
    if veil > 0.003 {
        picture = faded(black, alpha: 0.32 * veil).composited(over: picture)
    }
(`black` and `faded` already exist in that function.) Her own texts never dim the picture.

3) Templates.swift: add `static let wideWordsSize: Double = 0.12`. In apply, step 5, before the opening words: `let wide: Bool = Double(project.canvasAspect) > 1.2` and `let lettersSize: Double = wide ? VideoTemplate.wideWordsSize : VideoTemplate.wordsSize`; use `size: lettersSize` in both TextOverlay(...) calls (opening and closing). Applying the same style twice still changes nothing (same computed size), and AutoDirector already applies the style a second time after it has chosen the shape. Text wraps at 88 percent of the width, so the longest headline ("जन्मदिनको शुभकामना!") still fits. TemplateTests check start, duration, style and text of the words, not their size.
Videos already styled get the veil at once; their words keep the old size until a style is tapped again.

[60] NICE-TO-HAVE / medium :: The birthday and festival styles have nothing that moves; draw falling paper and flowers in the compositor for the first seconds
   FILES: ios/Sources/Core/Models.swift L427-483 (Project); ios/Sources/Core/Templates.swift L15-70, L85-111, L155-167, L318-319, L408-430; ios/Sources/Engine/FrameCompositor.swift L126-173 (RenderInstruction) and L313 (compose); ios/Sources/Engine/CompositionBuilder.swift L947-982; ios/Sources/UI/Panels/Project/TemplatePanel.swift L89-101 and L141-155; ios/Sources/UI/Export/ExportFlowView.swift L607-614 (w
   SHE: She taps Birthday. The tile promised cake and balloons; the video gets two small emoji in the top corners that never move. With the change coloured paper falls over the first six seconds of a birthday video, and flowers over a festival or wedding video, under the words, then fades away. It is in the preview and in the saved video. Under the styles three buttons let her choose Nothing, Party paper or Flowers on any video.
   PROOF: ui-10-style-birthday.png: the whole decoration of the Birthday style is a cake and a balloon in the corners plus the headline. Templates.swift L89: the blurb says "Cake, balloons and a happy tune". CLAUDE.md, Known Issues 6, lists "falling effects (confetti, hearts)" as an idea not built. FrameCompositor.compose already draws time-dependent overlays over every frame for preview and export alike, so one more loop there reaches both.
   FIX: The cheap way that fits the engine: one transparent sheet of scattered pieces, drawn once per build, slid downwards by the compositor and wrapped round, in two layers of different speed. Two translations and two blends per layer per frame.

MODEL (Models.swift): `enum FallingKind: String, Codable, CaseIterable, Identifiable { case confetti, flowers; var id: String { rawValue } }`. In Project: `var falling: FallingKind?` (nil = nothing); in init(id:name:) `self.falling = nil`; in the tolerant decoder `falling = try? c.decodeIfPresent(FallingKind.self, forKey: .falling)`. It MUST be an Optional: the synthesized encoder leaves a nil Optional out, so the JSON of every existing project stays byte for byte the same. ExportFlowView.fingerprint hashes that JSON; a non-optional field would change every fingerprint and each video already in her gallery would be made and added a second time on the next Save. This holds for every field added in 1.x.

TEMPLATES (Templates.swift): VideoTemplate gets `var falling: FallingKind?` and a last init parameter `falling: FallingKind? = nil`. birthday: `falling: FallingKind.confetti`; festival and wedding: `falling: FallingKind.flowers`. In apply after step 3: `var fallingIsFree: Bool = project.falling == nil; if let old = earlier, project.falling == old.falling { fallingIsFree = true }; if fallingIsFree { project.falling = falling }`. In removeTemplate after the transition lines: `if project.falling == style.falling { project.falling = nil }` (testTakingAStyleOffLeavesNothingOfIt then still gets the video back as it was).

ENGINE. FrameCompositor.swift, new type:
    struct RenderFalling {
        let image: CIImage      // transparent, exactly the canvas, origin at zero
        let speed: Double       // canvas heights per second
        let phase: Double
        let mirrored: Bool
        let fadeFrom: Double
        let end: Double
        func opacity(at time: Double) -> Double {
            if time < 0 || time >= end { return 0 }
            let rise: Double = min(time / 0.5, 1)
            let fall: Double = time <= fadeFrom ? 1 : (end - time) / max(end - fadeFrom, 0.01)
            return min(max(min(rise, fall), 0), 1)
        }
    }
RenderInstruction: `let falling: [RenderFalling]`, last init parameter `falling: [RenderFalling] = []`, assigned before super.init. In compose, before the veil and overlay loops:
    for sheet in instruction.falling {
        let alpha = sheet.opacity(at: time)
        if alpha <= 0.003 { continue }
        let width = canvasRect.width
        let height = canvasRect.height
        var base = sheet.image
        if sheet.mirrored {
            base = base.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: width, ty: 0))
        }
        let travelled: Double = time * sheet.speed + sheet.phase
        let offset = CGFloat(travelled - travelled.rounded(.down)) * height
        let sway = CGFloat(sin(time * 1.3 + sheet.phase * 6.28)) * width * 0.015
        // Core Image counts y from the bottom: falling is a smaller y. Drawn twice, so the sheet wraps round.
        let lower = base.transformed(by: CGAffineTransform(translationX: sway, y: -offset))
        let upper = base.transformed(by: CGAffineTransform(translationX: sway, y: height - offset))
        let both = upper.composited(over: lower).cropped(to: canvasRect)
        picture = faded(both, alpha: alpha).composited(over: picture)
    }
New FallingRenderer.swift (import UIKit, CoreImage): `enum FallingRenderer` with `static let seconds: Double = 6.0`, six bright UIColors, `static let flowers: [String] = ["🌸", "🌼", "🌺"]`, a FallingDice struct (same generator as CelebrationDice, fixed seed, so preview and export match), and `@MainActor static func sheets(for kind: FallingKind?, canvas: CGSize) -> [RenderFalling]`: nil kind or a canvas under 8 pixels returns []; otherwise a UIGraphicsImageRenderer of the canvas size with the same format as OverlayRenderer (scale 1, not opaque, .standard) draws 26 pieces: x anywhere, y between 0.05 and 0.95 of the height less a margin of 0.05 x shortSide (so no piece is cut at the wrap), a random turn through cgContext.saveGState / translateBy / rotate / restoreGState; confetti is a filled rect 0.030 x 0.014 of the shorter side times 0.7 to 1.3; a flower is one emoji drawn with NSString.draw(at:withAttributes:) at font size 0.05 of the shorter side, centred on the point. Return two layers from the one picture: RenderFalling(image:, speed: 0.22, phase: 0.0, mirrored: false, fadeFrom: 4.8, end: 6.0) and (speed: 0.31, phase: 0.45, mirrored: true, same times).
CompositionBuilder.build, after the overlays line: `let falling = await FallingRenderer.sheets(for: project.falling, canvas: renderSize)` and pass `falling: falling` to RenderInstruction(...). structureKey is not touched: it changes drawing only.

UI (TemplatePanel.swift), directly under `grid`:
    Text(T("Falling from the top at the start", "सुरुमा माथिबाट झर्ने")).font(Theme.bodyFont).foregroundColor(Theme.text)
    HStack(spacing: 8) {
        ChoiceChip(T("Nothing", "केही होइन"), isSelected: vm.project.falling == nil, id: "falling.none") { setFalling(nil) }
        ChoiceChip(T("🎊 Party paper", "🎊 रङ्गीन कागज"), isSelected: vm.project.falling == .confetti, id: "falling.confetti") { setFalling(.confetti) }
        ChoiceChip(T("🌸 Flowers", "🌸 फूल"), isSelected: vm.project.falling == .flowers, id: "falling.flowers") { setFalling(.flowers) }
    }
    private func setFalling(_ kind: FallingKind?) { vm.apply { project in project.falling = kind }; TemplatePreview.playFromStart(vm) }
Identifiers: falling.none, falling.confetti, falling.flowers. Undo takes it back like any change.

CHECKS: the smoke test already taps template.birthday and photographs 2.5 s later (style-birthday), so the next run shows the paper with no test change. Add to ModelSanityTests: a project JSON without "falling" decodes to nil, and a new Project encodes with no "falling" key.

[61] SLOWS / small :: The style she uses most is below the fold every time; show last time's style first
   FILES: ios/Sources/UI/Editor/StartOfferView.swift L20-30 (templateRows), L76-93 (grid), L141-162 (make)
   SHE: If her videos are mostly of the grandchild or of food, the tile she wants (Baby, Food) is in the fourth or fifth row of "What is this video for?". Each new video starts with pushing the list up to find the same tile. With the change the style she chose last time is the first tile, with an orange border and the line "अघिल्लो पटक जस्तै", so the second video of the same kind is one press.
   PROOF: StartOfferView.templateRows walks TemplateLibrary.all in its fixed order (birthday, festival, family, travel, prayer, wedding, baby, food, simple). Screenshot build_artifacts/fixes-48824462142/test-shots/ui-03-offer.png: six tiles fit, the Prayer and Wedding row already touches the footer, and Baby, Food and Simple are out of sight behind "Push the list up to see more." Nothing in ios/Sources stores which style was used (the only UserDefaults keys are "language" and "export.savedVideos").
   FIX: No model field. One UserDefaults key: "offer.lastTemplate" (a template id).

StartOfferView.swift:
1) Add
    private static let lastKey = "offer.lastTemplate"
    /// The style used last time, nil when none or in the automated test.
    private var lastID: String? {
        if SampleSeeder.isUITest { return nil }
        return UserDefaults.standard.string(forKey: StartOfferView.lastKey)
    }
2) templateRows: replace `let all = TemplateLibrary.all` by
    var all = TemplateLibrary.all
    if let last = lastID, let index = all.firstIndex(where: { $0.id == last }), index > 0 {
        let favourite = all.remove(at: index)
        all.insert(favourite, at: 0)
    }
3) grid: in the TemplateTile call use `line: template.id == lastID ? T("The same as last time", "अघिल्लो पटक जस्तै") : T(template.blurbEN, template.blurbNE)` and `isOn: template.id == lastID` (the tile's existing orange border and orange name).
4) make(with:): first line after the guard: `if let chosen = template { UserDefaults.standard.set(chosen.id, forKey: StartOfferView.lastKey) }`.
The tile is moved, not copied, so every identifier offer.template.<id> stays unique and unchanged. "Just make it nice" and "I will do it myself" store nothing. The smoke test sees the fixed order.

[62] NICE-TO-HAVE / small :: The home page gives instructions but never greets her or shows what she has made
   FILES: ios/Sources/UI/Home/HomeView.swift L61-78 (header)
   SHE: Every time she opens the app, and every time she comes back from "Finished", the page says the product name and "To make a new video, press one of these two buttons." It talks like a manual. With the change the line under the name greets her by the time of day and counts her work: "शुभ प्रभात! तपाईंले 3 वटा भिडियो बनाउनुभएको छ।" After the save celebration she lands on a page where the number has gone up by one.
   PROOF: HomeView.header is the title Text and the two grey buttons; startButtons begins with the instruction line. Screenshots build_artifacts/fixes-48824462142/test-shots/ui-01-home.png and build_artifacts/48818764666/test-shots/ui-48-home-again.png are the same page before and after a video was saved: nothing on it acknowledges that she just finished one.
   FIX: No model field, no stored key.

HomeView.swift:
1) Add
    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        var hello = T("Namaste", "नमस्ते")
        if hour >= 4 && hour < 12 { hello = T("Good morning", "शुभ प्रभात") }
        if hour >= 17 && hour < 21 { hello = T("Good evening", "शुभ सन्ध्या") }
        let made = store.projects.count
        if made == 0 { return hello + T("! Let us make your first video.", "! आउनुहोस्, पहिलो भिडियो बनाऔं।") }
        if made == 1 { return hello + T("! You have made 1 video.", "! तपाईंले 1 वटा भिडियो बनाउनुभएको छ।") }
        return hello + T("! You have made \(made) videos.", "! तपाईंले \(made) वटा भिडियो बनाउनुभएको छ।")
    }
2) header: between the title Text and the HStack of buttons add
    Text(greeting)
        .font(Theme.headFont)
        .foregroundColor(Theme.accent)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("home.greeting")
The instruction line above the two start buttons stays. The header grows by one or two lines of 24 point type; the page scrolls already, and on her phone ui-01-home.png shows about a quarter of the screen free. The number is the count of "My videos", so it goes down when she deletes one, which is honest. Identifier added: home.greeting. The smoke test's first screenshot (home) shows the line with the count 1.
```
