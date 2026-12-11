import SwiftUI
import PhotosUI
import UIKit

// The "Green screen" panel: takes one plain colour (green or blue) out of the clip under the playhead and
// shows her own photo, her own video or a plain colour behind it.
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
        case .primary, .good: return Theme.onAccent
        case .secondary, .danger: return Theme.text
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
    /// True after "Take the background away" found no plain colour. Nothing was changed then, and a second
    /// button offers to take green away all the same.
    @State private var notFound = false
    /// Shown under the "Choose a photo or video" button when her choice could not be used.
    @State private var pickProblem: String?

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
            hint: T("Takes a plain green or blue background away.",
                    "एउटै रङको हरियो वा नीलो पछाडिको भाग हटाउँछ।"),
            onDone: {
                vm.closeTool()
            }
        ) {
            if let clip = vm.currentClip {
                ScrollView(.vertical) {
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
    }

    // MARK: Off

    @ViewBuilder
    private func offPart(clip: Clip) -> some View {
        Text(clip.kind == .photo
             ? T("If this photo has a plain green or blue background I can take it away and show your own photo or video behind it.",
                 "यो फोटोको पछाडि एउटै हरियो वा नीलो रङ छ भने म त्यो हटाएर त्यसको ठाउँमा तपाईंको आफ्नै फोटो वा भिडियो देखाउन सक्छु।")
             : T("If this video has a plain green or blue background I can take it away and show your own photo or video behind it.",
                 "यो भिडियोको पछाडि एउटै हरियो वा नीलो रङ छ भने म त्यो हटाएर त्यसको ठाउँमा तपाईंको आफ्नै फोटो वा भिडियो देखाउन सक्छु।"))
            .font(Theme.bodyFont)
            .foregroundColor(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
        ExtraPanelHugeButton(T("Take the background away", "पछाडिको रङ हटाउनुहोस्"),
                             icon: "person.crop.rectangle.fill", id: "green.on") {
            findColour(for: clip, firstTime: true)
        }
        if notFound {
            // For a real green cloth that is lit unevenly, so that the search does not see one colour.
            BigButton(T("Take green away anyway", "तैपनि हरियो हटाउनुहोस्"), kind: .secondary, id: "green.force") {
                forceGreen(clipID: clip.id)
            }
        }
    }

    // MARK: On

    @ViewBuilder
    private func onPart(clip: Clip, key: ChromaKey) -> some View {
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

        VStack(alignment: .leading, spacing: 10) {
            ExtraPanelLabel(T("What to show behind", "पछाडि के देखाउने"))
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
            ExtraPanelLabel(T("Or one plain colour", "वा एउटै रङ राख्नुहोस्"))
            backdropRow([ChromaBackdropColor.black, ChromaBackdropColor.white], clipID: clip.id, key: key)
            backdropRow([ChromaBackdropColor.blue, ChromaBackdropColor.pink], clipID: clip.id, key: key)
        }

        BigButton(T("Turn it off", "बन्द गर्नुहोस्"), icon: "xmark", kind: .secondary, id: "green.off") {
            switchOff(clipID: clip.id)
        }
    }

    private func backdropRow(_ colors: [ChromaBackdropColor], clipID: UUID, key: ChromaKey) -> some View {
        HStack(spacing: 10) {
            ForEach(colors) { color in
                GreenPanelSwatchChip(title: name(of: color),
                                     swatch: swatch(of: color),
                                     isSelected: key.backdropFileName == nil && key.backdropColor == color,
                                     id: "green.bg." + color.rawValue,
                                     action: { setBackdropColor(color, clipID: clipID) })
            }
        }
    }

    private func name(of color: ChromaBackdropColor) -> String {
        switch color {
        case .black: return T("Black", "कालो")
        case .white: return T("White", "सेतो")
        case .blue: return T("Blue", "नीलो")
        case .pink: return T("Pink", "गुलाबी")
        }
    }

    /// The same colours the renderer draws.
    private func swatch(of color: ChromaBackdropColor) -> Color {
        switch color {
        case .black: return Color.black
        case .white: return Color.white
        case .blue: return Color(red: 0.16, green: 0.45, blue: 0.9)
        case .pink: return Color(red: 1.0, green: 0.6, blue: 0.75)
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
                         "यसमा एउटै हरियो वा नीलो रङको पछाडिको भाग भेटिएन, त्यसैले मैले केही फेरिनँ।")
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
                         "एउटै रङ भेटिएन, त्यसैले हरियो रोजेँ।")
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
