import SwiftUI
import PhotosUI
import UIKit

// The "Green screen" panel: takes away what is behind the person in the clip under the playhead and shows
// her own photo, her own video, a ready-made picture or a plain colour there instead. What is behind can be
// one plain colour (a green or blue cloth, a wall), or anything at all: then the phone finds the person.
// The first three views are small pieces that the "Fun sounds" panel in this folder uses too.

// MARK: - Pieces shared by the two panels in this folder

/// A label above a group of controls.
struct ExtraPanelLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(Theme.bodyFont.weight(.semibold))
            .foregroundColor(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One line that says what just happened, or what went wrong and what to press.
struct ExtraPanelNote: View {
    let text: String
    let isProblem: Bool
    let id: String?

    init(_ text: String, isProblem: Bool = false, id: String? = nil) {
        self.text = text
        self.isProblem = isProblem
        self.id = id
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isProblem ? "questionmark.circle" : "checkmark")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(isProblem ? Theme.accent : Theme.good)
            Text(text)
                .font(Theme.bodyFont)
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .axID(id)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

/// The one very large button of a panel.
struct ExtraPanelHugeButton: View {
    let title: String
    let icon: String
    let kind: BigButtonKind
    let id: String
    let action: () -> Void

    init(_ title: String, icon: String, kind: BigButtonKind = .primary, id: String, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.kind = kind
        self.id = id
        self.action = action
    }

    private var fill: Color {
        switch kind {
        case .primary: return Theme.accent
        case .good: return Theme.good
        case .secondary: return Theme.cardHi
        case .danger: return Theme.danger
        }
    }

    private var ink: Color {
        switch kind {
        case .primary, .good, .danger: return Theme.onAccent
        case .secondary: return Theme.text
        }
    }

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 32, weight: .bold))
                Text(title)
                    .font(Theme.headFont)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(ink)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 92)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}

// MARK: - The panel

struct GreenScreenPanel: View {
    @ObservedObject var vm: EditorViewModel
    @StateObject private var importer = MediaImporter()

    @State private var pickedItem: PhotosPickerItem?
    /// The clip that was on screen when she pressed "Choose a photo or video".
    @State private var pickTargetID: UUID?
    @State private var isFinding = false
    @State private var isImporting = false
    /// What happened when the colour was looked for. Shown at the top.
    @State private var note: String?
    @State private var noteIsProblem = false
    /// True after "Take the background away" found no plain colour. Nothing was changed then, and the panel
    /// offers the two other ways: let the phone find the person, or take green away all the same.
    @State private var notFound = false
    /// Shown under the "Choose a photo or video" button when her choice could not be used.
    @State private var pickProblem: String?
    /// The small pictures on the buttons of the ready-made backdrops. Drawn once, off the main thread.
    @State private var artPictures: [ChromaBackdropColor: UIImage] = [:]
    /// A small blurred picture of this clip, for the button "My own room, blurred".
    @State private var roomPicture: UIImage?

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    private var busy: Bool { isFinding || isImporting || importer.isWorking }

    private var busyText: String {
        if isFinding {
            return T("Looking for the colour", "रङ खोज्दैछु")
        }
        return T("Getting your photo or video ready", "तपाईंको फोटो वा भिडियो तयार हुँदैछ")
    }

    var body: some View {
        PanelScaffold(
            title: T("Green screen", "हरियो पर्दा"),
            hint: T("Takes away what is behind the person.",
                    "मान्छेको पछाडि जे छ, त्यो हटाउँछ।"),
            onDone: {
                vm.closeTool()
            }
        ) {
            if let clip = vm.currentClip {
                ScrollView(.vertical) {
                    // Not a lazy stack: every control is there from the start, also the ones further down.
                    VStack(alignment: .leading, spacing: 14) {
                        if let note {
                            ExtraPanelNote(note, isProblem: noteIsProblem, id: "green.message")
                        }
                        if let key = clip.chroma {
                            onPart(clip: clip, key: key)
                        } else {
                            offPart(clip: clip)
                        }
                    }
                    .padding(.bottom, 12)
                }
            } else {
                ExtraPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"), isProblem: true)
            }
        }
        .overlay(alignment: .center) {
            if busy {
                LoadingOverlay(busyText)
            }
        }
        .onChange(of: pickedItem) { item in
            guard let item else { return }
            pickedItem = nil
            importBackdrop(item)
        }
        .onChange(of: vm.currentClipID) { _ in
            note = nil
            pickProblem = nil
            notFound = false
        }
        .task {
            await loadArtPictures()
        }
        .task(id: GreenScreenPanel.roomKey(for: vm.currentClip)) {
            await loadRoomPicture()
        }
    }

    // MARK: Off

    @ViewBuilder
    private func offPart(clip: Clip) -> some View {
        if notFound {
            // Nothing was changed. What she can press now stands right under the line that says so:
            // most videos without one plain colour are ordinary videos, so the person comes first.
            personOffer(clipID: clip.id, kind: BigButtonKind.primary)
            // For a real green cloth that is lit unevenly, so that the search does not see one colour.
            BigButton(T("Take green away anyway", "तैपनि हरियो हटाउनुहोस्"), kind: .secondary, id: "green.force") {
                forceGreen(clipID: clip.id)
            }
            // Still there for another moment of the clip, but grey: the one orange button is the person.
            colourOffer(clip: clip, kind: BigButtonKind.secondary)
        } else {
            colourOffer(clip: clip, kind: BigButtonKind.primary)
            personOffer(clipID: clip.id, kind: BigButtonKind.secondary)
        }
    }

    /// For a video in front of a cloth or a wall of one colour: the phone looks for that colour.
    @ViewBuilder
    private func colourOffer(clip: Clip, kind: BigButtonKind) -> some View {
        Text(clip.kind == .photo
             ? T("If this photo has a plain green or blue background I can take it away and show your own photo or video behind it.",
                 "यो फोटोको पछाडि एउटै हरियो वा नीलो रङ छ भने म त्यो हटाएर त्यसको ठाउँमा तपाईंको आफ्नै फोटो वा भिडियो देखाउन सक्छु।")
             : T("If this video has a plain green or blue background I can take it away and show your own photo or video behind it.",
                 "यो भिडियोको पछाडि एउटै हरियो वा नीलो रङ छ भने म त्यो हटाएर त्यसको ठाउँमा तपाईंको आफ्नै फोटो वा भिडियो देखाउन सक्छु।"))
            .font(Theme.bodyFont)
            .foregroundColor(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
        ExtraPanelHugeButton(T("Take the background away", "पछाडिको रङ हटाउनुहोस्"),
                             icon: "person.crop.rectangle.fill", kind: kind, id: "green.on") {
            findColour(for: clip, firstTime: true)
        }
    }

    /// For an ordinary video, without a cloth: the phone finds the person.
    private func personOffer(clipID: UUID, kind: BigButtonKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(T("No green or blue cloth? The phone can also find the person by itself and take away everything else.",
                   "हरियो वा नीलो कपडा छैन? फोनले मान्छेलाई आफैँ चिनेर अरू सबै हटाउन सक्छ।"))
                .font(Theme.bodyFont)
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            BigButton(T("Keep only the person", "मान्छे मात्र राख्नुहोस्"), icon: "person.fill", kind: kind,
                      id: "green.person") {
                keepPerson(clipID: clipID)
            }
        }
    }

    // MARK: On

    /// From the top: how the background is found, what to show behind (her next step, so it comes
    /// early), then the fine settings, then off.
    @ViewBuilder
    private func onPart(clip: Clip, key: ChromaKey) -> some View {
        modePart(clip: clip, key: key)
        backdropPart(clip: clip, key: key)
        if key.mode == .color {
            colourPart(clip: clip, key: key)
        }
        edgePart(key: key)
        BigButton(T("Turn it off", "बन्द गर्नुहोस्"), icon: "xmark", kind: .secondary, id: "green.off") {
            switchOff(clipID: clip.id)
        }
    }

    /// The two ways to take the background away, as a question she can answer, and for the second one a
    /// line about what the phone does. One under the other, so the plain words fit at full size.
    private func modePart(clip: Clip, key: ChromaKey) -> some View {
        let isPerson = key.mode == .person
        return VStack(alignment: .leading, spacing: 10) {
            ExtraPanelLabel(T("What is behind the person?", "मान्छेको पछाडि के छ?"))
            GreenPanelModeChip(title: T("A cloth or wall of one colour", "एउटै रङको कपडा वा भित्ता"),
                               icon: "drop.fill",
                               isSelected: !isPerson,
                               id: "green.mode.color",
                               action: { setMode(ChromaMode.color, clipID: clip.id) })
            GreenPanelModeChip(title: T("No cloth: the phone finds the person", "कपडा छैन: फोनले मान्छे आफैँ खोज्छ"),
                               icon: "person.fill",
                               isSelected: isPerson,
                               id: "green.mode.person",
                               action: { setMode(ChromaMode.person, clipID: clip.id) })
            if isPerson {
                Text(T("The phone finds the person in every picture and takes away everything else. Where nobody is in the picture, only what is behind shows.",
                       "फोनले हरेक तस्बिरमा मान्छे खोज्छ र अरू सबै हटाउँछ। तस्बिरमा मान्छे नभएको बेला पछाडिको मात्र देखिन्छ।"))
                    .font(Theme.smallFont)
                    .foregroundColor(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// What stands behind: her own room blurred (without a cloth only), her own photo or video, a
    /// ready-made picture or a plain colour.
    private func backdropPart(clip: Clip, key: ChromaKey) -> some View {
        let isPerson = key.mode == .person
        return VStack(alignment: .leading, spacing: 10) {
            ExtraPanelLabel(T("What to show behind", "पछाडि के देखाउने"))
            if isPerson {
                GreenPanelRoomChip(title: T("My own room, blurred", "आफ्नै कोठा, धमिलो पारेर"),
                                   picture: roomPicture,
                                   isSelected: key.backdropFileName == nil && key.backdropColor == .blur,
                                   id: "green.bg.blur",
                                   action: { setBackdropColor(ChromaBackdropColor.blur, clipID: clip.id) })
            }
            PhotosPicker(selection: $pickedItem,
                         matching: PHPickerFilter.any(of: [PHPickerFilter.images, PHPickerFilter.videos]),
                         preferredItemEncoding: .current) {
                GreenPanelWideLabel(title: T("Choose a photo or video", "फोटो वा भिडियो छान्नुहोस्"),
                                    icon: "photo.on.rectangle",
                                    isOn: key.backdropFileName != nil)
            }
            .accessibilityIdentifier("green.pick")
            .simultaneousGesture(TapGesture().onEnded { _ in
                // Remember which clip this is for and keep the video still while she chooses.
                pickTargetID = clip.id
                vm.pause()
            })
            if let pickProblem {
                ExtraPanelNote(pickProblem, isProblem: true, id: "green.pick.message")
            } else if key.backdropFileName != nil {
                ExtraPanelNote(key.backdropIsVideo
                               ? T("Your video is behind it now.", "अब पछाडि तपाईंको भिडियो देखिन्छ।")
                               : T("Your photo is behind it now.", "अब पछाडि तपाईंको फोटो देखिन्छ।"),
                               id: "green.pick.message")
            }
            ExtraPanelLabel(T("Or a ready-made picture or a colour", "वा तयार चित्र वा एउटा रङ छान्नुहोस्"))
            // Three in a row, built by hand: all nine are there from the start.
            backdropRow([ChromaBackdropColor.sky, ChromaBackdropColor.sunset, ChromaBackdropColor.garden],
                        clipID: clip.id, key: key)
            backdropRow([ChromaBackdropColor.studio, ChromaBackdropColor.stage, ChromaBackdropColor.black],
                        clipID: clip.id, key: key)
            backdropRow([ChromaBackdropColor.white, ChromaBackdropColor.blue, ChromaBackdropColor.pink],
                        clipID: clip.id, key: key)
        }
    }

    private func backdropRow(_ colors: [ChromaBackdropColor], clipID: UUID, key: ChromaKey) -> some View {
        HStack(spacing: 10) {
            ForEach(colors) { color in
                GreenPanelBackdropTile(title: name(of: color),
                                       color: patch(of: color),
                                       picture: artPictures[color],
                                       isSelected: key.backdropFileName == nil && key.backdropColor == color,
                                       id: "green.bg." + color.rawValue,
                                       action: { setBackdropColor(color, clipID: clipID) })
            }
        }
    }

    /// Only for one plain colour: which colour, and how much around it.
    @ViewBuilder
    private func colourPart(clip: Clip, key: ChromaKey) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ExtraPanelLabel(T("Colour to take away", "कुन रङ हटाउने"))
            BigButton(T("Find it for me", "आफैँ खोजिदिनुहोस्"), icon: "wand.and.stars", kind: .secondary,
                      id: "green.auto") {
                findColour(for: clip, firstTime: false)
            }
            HStack(spacing: 10) {
                GreenPanelSwatchChip(title: T("Green", "हरियो"),
                                     swatch: Color(red: 0.1, green: 0.8, blue: 0.25),
                                     isSelected: isNear(key.hue, ChromaKey.greenHue),
                                     id: "green.color.green",
                                     action: { setHue(ChromaKey.greenHue, clipID: clip.id) })
                GreenPanelSwatchChip(title: T("Blue", "नीलो"),
                                     swatch: Color(red: 0.1, green: 0.35, blue: 0.95),
                                     isSelected: isNear(key.hue, ChromaKey.blueHue),
                                     id: "green.color.blue",
                                     action: { setHue(ChromaKey.blueHue, clipID: clip.id) })
            }
        }

        StepSlider(T("How much to take away", "कति हटाउने"),
                   value: strengthBinding(clipID: clip.id),
                   range: 0...1,
                   step: 0.1,
                   valueText: "\(Int((key.strength * 100).rounded()))%",
                   id: "green.strength")
    }

    /// The outline of what stays, for both ways.
    private func edgePart(key: ChromaKey) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            StepSlider(T("Clean the edge", "छेउ सफा गर्ने"),
                       value: edgeBinding(),
                       range: 0...1,
                       step: 0.1,
                       valueText: "\(Int((key.edge * 100).rounded()))%",
                       id: "green.edge")
            Text(T("More takes away the thin line left around the person.",
                   "बढी गर्दा मान्छेको वरिपरि बाँकी रहेको मसिनो धर्को हट्छ।"))
                .font(Theme.smallFont)
                .foregroundColor(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func name(of color: ChromaBackdropColor) -> String {
        switch color {
        case .black: return T("Black", "कालो")
        case .white: return T("White", "सेतो")
        case .blue: return T("Blue", "नीलो")
        case .pink: return T("Pink", "गुलाबी")
        case .sky: return T("Sky", "आकाश")
        case .sunset: return T("Sunset", "सूर्यास्त")
        case .studio: return T("Studio", "स्टुडियो")
        case .stage: return T("Stage", "मञ्च")
        case .garden: return T("Garden", "बगैँचा")
        case .blur: return T("My own room, blurred", "आफ्नै कोठा, धमिलो पारेर")
        }
    }

    /// The colour of a backdrop's button. For the four plain colours it is the colour the renderer draws;
    /// for a ready-made picture it is what shows until the small picture is drawn.
    private func patch(of color: ChromaBackdropColor) -> Color {
        switch color {
        case .black: return Color.black
        case .white: return Color.white
        case .blue: return Color(red: 0.16, green: 0.45, blue: 0.9)
        case .pink: return Color(red: 1.0, green: 0.6, blue: 0.75)
        case .sky: return Color(red: 0.35, green: 0.62, blue: 0.92)
        case .sunset: return Color(red: 0.93, green: 0.45, blue: 0.3)
        case .studio: return Color(red: 0.45, green: 0.45, blue: 0.47)
        case .stage: return Color(red: 0.1, green: 0.08, blue: 0.12)
        case .garden: return Color(red: 0.25, green: 0.5, blue: 0.25)
        case .blur: return Theme.bg
        }
    }

    private func isNear(_ hue: Double, _ target: Double) -> Bool {
        abs(hue - target) < 0.07
    }

    private func strengthBinding(clipID: UUID) -> Binding<Double> {
        Binding<Double>(
            get: {
                vm.project.clip(id: clipID)?.chroma?.strength ?? 0.5
            },
            set: { newValue in
                let amount = min(max(newValue, 0), 1)
                vm.updateClip(clipID, coalesce: "green.strength") { clip in
                    guard var key = clip.chroma else { return }
                    key.strength = amount
                    clip.chroma = key
                }
            }
        )
    }

    /// "Clean the edge" of the clip under the playhead. One pull of the slider is one Undo step.
    private func edgeBinding() -> Binding<Double> {
        Binding<Double>(
            get: {
                vm.currentClip?.chroma?.edge ?? ChromaKey.defaultEdge
            },
            set: { newValue in
                let amount = min(max(newValue, 0), 1)
                vm.updateCurrentClip(coalesce: "green.edge") { clip in
                    guard var key = clip.chroma else { return }
                    key.edge = amount
                    clip.chroma = key
                }
            }
        )
    }

    // MARK: Small pictures

    /// Changes when another clip comes under the playhead or the person mode goes on or off. Empty
    /// while the picture for "My own room, blurred" is not needed.
    private static func roomKey(for clip: Clip?) -> String {
        guard let clip, let key = clip.chroma, key.mode == .person else { return "" }
        return clip.id.uuidString
    }

    /// The small pictures of the five ready-made backdrops. The engine keeps them, so only the first
    /// opening of the panel draws anything.
    @MainActor private func loadArtPictures() async {
        guard artPictures.isEmpty else { return }
        let made: [ChromaBackdropColor: UIImage] = await Task.detached(priority: .utility) { () -> [ChromaBackdropColor: UIImage] in
            var out: [ChromaBackdropColor: UIImage] = [:]
            let size = CGSize(width: 300, height: 135)
            for color in ChromaBackdropColor.allCases {
                if let picture = ChromaBackdropArt.swatch(for: color, pixelSize: size) {
                    out[color] = UIImage(cgImage: picture)
                }
            }
            return out
        }.value
        if Task.isCancelled { return }
        artPictures = made
    }

    /// The picture for "My own room, blurred": the still of this clip that the film strip holds, blurred.
    @MainActor private func loadRoomPicture() async {
        roomPicture = nil
        guard let clip = vm.currentClip, let key = clip.chroma, key.mode == .person else { return }
        let folder = vm.mediaFolder
        guard let still = await Thumbnailer.image(for: clip, mediaFolder: folder, sourceTime: nil, maxPixel: 320) else {
            return
        }
        if Task.isCancelled { return }
        let made: UIImage? = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let source = still.cgImage else { return nil }
            guard let soft = ChromaBackdropArt.blurredSwatch(of: source) else { return nil }
            return UIImage(cgImage: soft)
        }.value
        if Task.isCancelled { return }
        roomPicture = made
    }

    // MARK: Actions

    /// Looks at the picture under the playhead, finds its plain background colour and removes that colour.
    /// `firstTime`: the green screen is being switched on. Otherwise only the colour changes.
    private func findColour(for clip: Clip, firstTime: Bool) {
        guard !busy else { return }
        isFinding = true
        note = nil
        pickProblem = nil
        notFound = false
        let folder = vm.mediaFolder
        let clipID = clip.id
        let moment = vm.layout.sourceTime(at: vm.currentTime, clip: clip)
        Task { @MainActor in
            let found = await GreenScreenPanel.findHue(for: clip, mediaFolder: folder, sourceTime: moment)
            isFinding = false
            if found == nil && firstTime {
                // An ordinary video: taking green away would turn leaves, grass and clothes black.
                // So nothing is changed, and the panel says so.
                guard vm.currentClipID == clipID else { return }
                note = T("I could not find a plain green or blue background in this picture, so I changed nothing.",
                         "यसको पछाडि एउटै हरियो वा नीलो रङ भेटिएन, त्यसैले मैले केही फेरिनँ।")
                noteIsProblem = true
                notFound = true
                Haptics.warning()
                return
            }
            let hue = found ?? ChromaKey.greenHue
            vm.updateClip(clipID) { target in
                var key = target.chroma ?? ChromaKey()
                key.hue = hue
                target.chroma = key
            }
            if found == nil {
                note = T("I could not find one plain colour, so I chose green.",
                         "एउटै रङ भेटिएन, त्यसैले हरियो छानेँ।")
                noteIsProblem = true
            } else if firstTime {
                note = T("I found the colour and took it away. Now choose what to show behind.",
                         "रङ भेटियो र हटाइयो। अब पछाडि के देखाउने छान्नुहोस्।")
                noteIsProblem = false
                Haptics.success()
            } else {
                note = T("I found the colour.", "रङ भेटियो।")
                noteIsProblem = false
                Haptics.success()
            }
        }
    }

    private static func findHue(for clip: Clip, mediaFolder: URL, sourceTime: Double?) async -> Double? {
        guard let image = await Thumbnailer.image(for: clip, mediaFolder: mediaFolder, sourceTime: sourceTime,
                                                  maxPixel: 320) else {
            return nil
        }
        let hue: Double? = await Task.detached(priority: .userInitiated) { () -> Double? in
            ChromaKeyRenderer.detectHue(in: image)
        }.value
        return hue
    }

    /// Switches the green screen on with plain green although the search found no plain colour.
    private func forceGreen(clipID: UUID) {
        notFound = false
        pickProblem = nil
        vm.updateClip(clipID) { clip in
            clip.chroma = ChromaKey(hue: ChromaKey.greenHue)
        }
        note = T("I took green away. If it does not look right, press Undo at the top.",
                 "हरियो रङ हटाइयो। राम्रो देखिएन भने माथिको \"फिर्ता\" थिच्नुहोस्।")
        noteIsProblem = false
    }

    /// Switches the green screen on without a cloth: the phone finds the person. Until she chooses
    /// something else, her own picture stays behind the person, blurred.
    private func keepPerson(clipID: UUID) {
        notFound = false
        pickProblem = nil
        vm.updateClip(clipID) { clip in
            clip.chroma = ChromaKey(backdropColor: ChromaBackdropColor.blur, mode: ChromaMode.person)
        }
        note = T("The phone now keeps only the person. Behind is your own room, blurred. Below you can choose something else.",
                 "अब फोनले मान्छे मात्र राख्छ। पछाडि तपाईंको आफ्नै कोठा धमिलो देखिन्छ। तल अर्को छान्न सक्नुहुन्छ।")
        noteIsProblem = false
    }

    /// Changes only how the background is found. "My own room, blurred" belongs to the person: with
    /// one plain colour the blurred picture would be the cloth itself, so black takes its place.
    private func setMode(_ mode: ChromaMode, clipID: UUID) {
        note = nil
        vm.updateClip(clipID) { clip in
            guard var key = clip.chroma else { return }
            key.mode = mode
            if mode == ChromaMode.color && key.backdropColor == ChromaBackdropColor.blur {
                key.backdropColor = ChromaBackdropColor.black
            }
            clip.chroma = key
        }
    }

    private func setHue(_ hue: Double, clipID: UUID) {
        note = nil
        vm.updateClip(clipID) { clip in
            guard var key = clip.chroma else { return }
            key.hue = hue
            clip.chroma = key
        }
    }

    private func setBackdropColor(_ color: ChromaBackdropColor, clipID: UUID) {
        pickProblem = nil
        vm.updateClip(clipID) { clip in
            guard var key = clip.chroma else { return }
            key.backdropColor = color
            key.backdropFileName = nil
            key.backdropIsVideo = false
            clip.chroma = key
        }
    }

    private func switchOff(clipID: UUID) {
        note = nil
        pickProblem = nil
        vm.updateClip(clipID) { clip in
            clip.chroma = nil
        }
    }

    private func importBackdrop(_ item: PhotosPickerItem) {
        guard !busy else { return }
        let wanted = pickTargetID ?? vm.currentClipID
        pickTargetID = nil
        guard let clipID = wanted else { return }
        vm.pause()
        pickProblem = nil
        isImporting = true
        let worker = importer
        let projectID = vm.project.id
        Task { @MainActor in
            let clips = await worker.importPicked([item], projectID: projectID)
            isImporting = false
            guard let first = clips.first else {
                Haptics.warning()
                pickProblem = T("I could not open that one. Please choose another photo or video.",
                                "त्यो खोल्न सकिएन। अर्को फोटो वा भिडियो छान्नुहोस्।")
                return
            }
            let fileName = first.fileName
            let isVideo = first.kind == .video
            vm.updateClip(clipID) { clip in
                guard var key = clip.chroma else { return }
                key.backdropFileName = fileName
                key.backdropIsVideo = isVideo
                clip.chroma = key
            }
            Haptics.success()
        }
    }
}

// MARK: - Pieces of this panel

/// A choice with a round patch of its colour and its name. The chosen one is orange.
private struct GreenPanelSwatchChip: View {
    let title: String
    let swatch: Color
    let isSelected: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            HStack(spacing: 10) {
                Circle()
                    .fill(swatch)
                    .frame(width: 30, height: 30)
                    .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 2))
                Text(title)
                    .font(Theme.bodyFont.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .foregroundColor(isSelected ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap, alignment: .leading)
            .background(isSelected ? Theme.accent : Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}

/// The look of a wide button, for the photo picker (which brings its own button).
private struct GreenPanelWideLabel: View {
    let title: String
    let icon: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .bold))
            Text(title)
                .font(Theme.buttonFont)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .foregroundColor(isOn ? Theme.onAccent : Theme.text)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4)
        .background(isOn ? Theme.accent : Theme.cardHi)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

/// One of the two ways to take the background away: an icon and a few words, as wide as the panel.
/// The two stand one under the other and are equally tall. The chosen one is orange.
private struct GreenPanelModeChip: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .bold))
                Text(title)
                    .font(Theme.bodyFont.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .foregroundColor(isSelected ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 72)
            .background(isSelected ? Theme.accent : Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}

/// The small picture on a backdrop choice: its colour, and over it the picture once that is there.
/// Without a picture `icon` stands in for it.
private struct GreenPanelSwatch: View {
    let color: Color
    let picture: UIImage?
    let icon: String?
    /// nil: as wide as there is room.
    let width: CGFloat?
    let height: CGFloat

    var body: some View {
        color
            .frame(width: width, height: height)
            .overlay(alignment: .center) {
                if let picture {
                    // The picture fills the patch and its overhang is cut off. It takes no touches:
                    // the part that is cut off would catch them outside the button.
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFill()
                        .allowsHitTesting(false)
                } else if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(Theme.textDim)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.8), lineWidth: 2))
    }
}

/// A backdrop choice: a small picture of it with its name under the picture. The chosen one is orange.
private struct GreenPanelBackdropTile: View {
    let title: String
    let color: Color
    let picture: UIImage?
    let isSelected: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            VStack(spacing: 5) {
                GreenPanelSwatch(color: color, picture: picture, icon: nil, width: nil, height: 44)
                Text(title)
                    .font(Theme.toolFont)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(isSelected ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity)
            .frame(height: 88)
            .background(isSelected ? Theme.accent : Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}

/// The wide choice "My own room, blurred": a small blurred picture of the clip itself and the words.
private struct GreenPanelRoomChip: View {
    let title: String
    let picture: UIImage?
    let isSelected: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            HStack(spacing: 12) {
                GreenPanelSwatch(color: Theme.bg, picture: picture, icon: "house.fill", width: 78, height: 50)
                Text(title)
                    .font(Theme.bodyFont.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .foregroundColor(isSelected ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 72)
            .background(isSelected ? Theme.accent : Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}
