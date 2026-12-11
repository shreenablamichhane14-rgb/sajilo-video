import SwiftUI

// The "Text" panel: words on the video. Also holds two small pieces the other
// whole-video panels share (a section label and the "Whole video / Only this clip" row).

/// A quiet label above a group of controls.
struct ProjectPanelLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(Theme.bodyFont)
            .foregroundColor(Theme.textDim)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Whole video" or "Only this clip" for one text or sticker.
struct OverlayWhenRow: View {
    @ObservedObject var vm: EditorViewModel
    let overlayID: UUID
    let idPrefix: String

    private var isWhole: Bool {
        guard let overlay = vm.project.overlays.first(where: { $0.id == overlayID }) else { return true }
        return overlay.duration == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProjectPanelLabel(T("When should it show?", "कहिले देखिने?"))
            HStack(spacing: 10) {
                ChoiceChip(T("Whole video", "पूरै भिडियो"), isSelected: isWhole, id: idPrefix + ".when.whole") {
                    showWhole()
                }
                ChoiceChip(T("Only this clip", "यो टुक्रामा मात्र"), isSelected: !isWhole, id: idPrefix + ".when.clip") {
                    showOnCurrentClip()
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func showWhole() {
        vm.updateOverlay(overlayID) { overlay in
            overlay.start = 0
            overlay.duration = nil
        }
    }

    private func showOnCurrentClip() {
        guard let segment = vm.currentSegment else { return }
        let start = segment.start
        let length = segment.duration
        vm.updateOverlay(overlayID) { overlay in
            overlay.start = start
            overlay.duration = length
        }
    }
}

struct TextPanel: View {
    @ObservedObject private var vm: EditorViewModel
    @FocusState private var fieldFocused: Bool
    @State private var askDelete = false
    /// The text whose box holds the keyboard, so that leaving the box tidies up that text and no other.
    @State private var editingID: UUID?

    init(vm: EditorViewModel) {
        _vm = ObservedObject(wrappedValue: vm)
    }

    private var texts: [TextOverlay] {
        vm.project.overlays.filter { $0.kind == .text }
    }

    /// The words a new text starts with. They only show where the text sits: tapping the box empties it.
    private var starterText: String { T("Your text", "तपाईंको अक्षर") }

    private func isStarter(_ s: String) -> Bool {
        s == "Your text" || s == "तपाईंको अक्षर"
    }

    /// One stretch of typing in one box is one Undo step: the key names the box.
    private func editKey(_ id: UUID) -> String {
        "text.edit." + id.uuidString
    }

    private var selected: TextOverlay? {
        guard let id = vm.selectedOverlayID else { return nil }
        return vm.project.overlays.first(where: { $0.id == id && $0.kind == .text })
    }

    var body: some View {
        PanelScaffold(
            title: T("Text", "अक्षर"),
            hint: T("Write words that show on the video.", "भिडियोमा देखिने अक्षर लेख्नुहोस्।"),
            onDone: {
                fieldFocused = false
                finishEditing()
                vm.closeTool()
            }
        ) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    BigButton(T("Add text", "अक्षर थप्नुहोस्"), icon: "plus", id: "text.add") {
                        addText()
                    }
                    if let overlay = selected {
                        editor(for: overlay)
                    }
                    textList
                }
                .padding(.bottom, 16)
            }
        }
        .onAppear {
            chooseOnAppear()
        }
        .onChange(of: vm.selectedOverlayID) { _ in
            askDelete = false
        }
        .onChange(of: fieldFocused) { focused in
            if focused {
                beginEditing()
            } else {
                finishEditing()
            }
        }
        .onDisappear {
            finishEditing()
        }
    }

    // MARK: The chosen text

    @ViewBuilder
    private func editor(for overlay: TextOverlay) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                ProjectPanelLabel(T("Tap the box and write", "बाकसमा थिचेर लेख्नुहोस्"))
                TextField(T("Write here", "यहाँ लेख्नुहोस्"), text: textBinding(overlay.id))
                    .font(Theme.headFont)
                    .foregroundColor(Theme.text)
                    .focused($fieldFocused)
                    .submitLabel(.done)
                    .onSubmit {
                        fieldFocused = false
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: Theme.minTap)
                    .background(Theme.bg)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(fieldFocused ? Theme.accent : Theme.textDim, lineWidth: 2)
                    )
                    .accessibilityIdentifier("text.field")
                    .id(overlay.id)
                if fieldFocused {
                    HStack(spacing: 12) {
                        BigButton(T("Erase", "मेट्नुहोस्"), icon: "xmark", kind: .secondary, id: "text.clear") {
                            eraseText(overlay.id)
                        }
                        BigButton(T("Close keyboard", "किबोर्ड बन्द"), icon: "keyboard.chevron.compact.down",
                                  kind: .secondary, id: "text.keyboard.close") {
                            fieldFocused = false
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                ProjectPanelLabel(T("How it looks", "कस्तो देखिने"))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(TextStyle.allCases) { style in
                            TextPanelStyleTile(style: style, isSelected: overlay.style == style) {
                                setStyle(style, for: overlay.id)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 2)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                ProjectPanelLabel(T("Where", "कहाँ राख्ने"))
                HStack(spacing: 10) {
                    ChoiceChip(T("Top", "माथि"), isSelected: isAt(overlay, 0.14), id: "text.pos.top") {
                        setPosition(0.14, for: overlay.id)
                    }
                    ChoiceChip(T("Middle", "बीचमा"), isSelected: isAt(overlay, 0.5), id: "text.pos.middle") {
                        setPosition(0.5, for: overlay.id)
                    }
                    ChoiceChip(T("Bottom", "तल"), isSelected: isAt(overlay, 0.84), id: "text.pos.bottom") {
                        setPosition(0.84, for: overlay.id)
                    }
                    Spacer(minLength: 0)
                }
                ProjectPanelLabel(T("or drag it on the video", "वा भिडियोमा औंलाले तानेर सार्नुहोस्"))
            }

            VStack(alignment: .leading, spacing: 8) {
                ProjectPanelLabel(T("Size of the letters", "अक्षरको साइज"))
                HStack(spacing: 12) {
                    BigButton(T("Smaller", "सानो"), icon: "minus", kind: .secondary, id: "text.size.minus") {
                        changeSize(by: 1.0 / 1.15, for: overlay.id)
                    }
                    BigButton(T("Bigger", "ठूलो"), icon: "plus", kind: .secondary, id: "text.size.plus") {
                        changeSize(by: 1.15, for: overlay.id)
                    }
                }
            }

            OverlayWhenRow(vm: vm, overlayID: overlay.id, idPrefix: "text")

            deleteSection(for: overlay.id)
        }
    }

    @ViewBuilder
    private func deleteSection(for id: UUID) -> some View {
        if askDelete {
            VStack(alignment: .leading, spacing: 10) {
                Text(T("Take this text off the video?", "यो अक्षर भिडियोबाट हटाउने हो?"))
                    .font(Theme.bodyFont)
                    .foregroundColor(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    BigButton(T("Yes, delete", "हो, हटाउनुहोस्"), icon: "trash", kind: .danger, id: "text.delete.yes") {
                        deleteText(id)
                    }
                    BigButton(T("No, keep it", "होइन, राख्नुहोस्"), kind: .secondary, id: "text.delete.no") {
                        askDelete = false
                    }
                }
            }
        } else {
            BigButton(T("Delete this text", "यो अक्षर हटाउनुहोस्"), icon: "trash", kind: .danger, id: "text.delete") {
                askDelete = true
            }
        }
    }

    // MARK: The texts already on the video

    @ViewBuilder
    private var textList: some View {
        if texts.isEmpty {
            ProjectPanelLabel(T("There is no text yet. Press Add text.",
                                "अहिलेसम्म कुनै अक्षर छैन। \"अक्षर थप्नुहोस्\" थिच्नुहोस्।"))
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ProjectPanelLabel(T("Texts on this video. Tap one to change it.",
                                    "यो भिडियोका अक्षरहरू। फेर्न एउटा थिच्नुहोस्।"))
                ForEach(Array(texts.enumerated()), id: \.element.id) { pair in
                    textRow(index: pair.offset, item: pair.element)
                }
            }
        }
    }

    private func textRow(index: Int, item: TextOverlay) -> some View {
        let isChosen = item.id == vm.selectedOverlayID
        return Button(action: {
            Haptics.tap()
            choose(item)
        }) {
            HStack(spacing: 12) {
                Image(systemName: "textformat")
                    .font(.system(size: 22, weight: .semibold))
                Text(item.text.isEmpty ? T("(empty)", "(खाली)") : item.text)
                    .font(Theme.bodyFont)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                if isChosen {
                    Image(systemName: "checkmark")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(Theme.accent)
                }
            }
            .foregroundColor(Theme.text)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isChosen ? Theme.accent : Color.clear, lineWidth: 3)
            )
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier("text.item.\(index)")
    }

    // MARK: Actions

    private func textBinding(_ id: UUID) -> Binding<String> {
        Binding<String>(
            get: {
                vm.project.overlays.first(where: { $0.id == id })?.text ?? ""
            },
            set: { newValue in
                vm.updateOverlay(id, coalesce: editKey(id)) { overlay in
                    overlay.text = newValue
                }
            }
        )
    }

    /// The keyboard came up. Starter words are taken out of the box so that her own words are not glued
    /// onto them. It shares the typing key, so Undo after typing brings the text back as it was.
    private func beginEditing() {
        guard let overlay = selected else { return }
        editingID = overlay.id
        if isStarter(overlay.text) {
            vm.updateOverlay(overlay.id, coalesce: editKey(overlay.id)) { target in
                target.text = ""
            }
        }
    }

    /// The box was left. A text without words would be invisible, so it gets the starter words back.
    /// The next change then starts a new Undo step. Safe to call more than once.
    private func finishEditing() {
        if let id = editingID {
            editingID = nil
            let current: String? = vm.project.overlays.first(where: { $0.id == id })?.text
            if let current, current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let words = starterText
                vm.updateOverlay(id, coalesce: editKey(id)) { target in
                    target.text = words
                }
            }
        }
        vm.endCoalescing()
    }

    /// Opens on the text that is on screen right now, if there is one. Otherwise nothing is chosen and the
    /// panel shows "Add text" and the list (a tap on a list row jumps the video to that text).
    private func chooseOnAppear() {
        guard selected == nil else { return }
        let now = vm.currentTime
        let total = vm.duration
        if let showing = texts.last(where: { $0.isVisible(at: now, total: total) }) {
            vm.selectedOverlayID = showing.id
        }
    }

    /// The first of bottom, middle, top where no text sits yet, so a new text never lands on another one.
    private func freeHeight() -> Double {
        let taken: [Double] = texts.map { $0.y }
        let heights: [Double] = [0.84, 0.5, 0.14]
        for height in heights {
            if !taken.contains(where: { abs($0 - height) < 0.05 }) {
                return height
            }
        }
        return 0.84
    }

    private func addText() {
        fieldFocused = false
        finishEditing()
        // A second press while the new text still holds its starter words would lay a twin on top of it.
        if let current = selected, isStarter(current.text) { return }
        let overlay = TextOverlay(kind: .text, text: starterText, style: .plain,
                                  size: 0.07, x: 0.5, y: freeHeight(), start: 0, duration: nil)
        vm.addOverlay(overlay)
        vm.selectedOverlayID = overlay.id
    }

    private func choose(_ item: TextOverlay) {
        fieldFocused = false
        finishEditing()
        vm.selectedOverlayID = item.id
        if !item.isVisible(at: vm.currentTime, total: vm.duration) {
            vm.seek(to: item.start + 0.05)
        }
    }

    /// No key: "Erase" is always its own Undo step.
    private func eraseText(_ id: UUID) {
        vm.updateOverlay(id) { overlay in
            overlay.text = ""
        }
    }

    private func setStyle(_ style: TextStyle, for id: UUID) {
        vm.updateOverlay(id) { overlay in
            overlay.style = style
        }
    }

    private func isAt(_ overlay: TextOverlay, _ y: Double) -> Bool {
        abs(overlay.y - y) < 0.01
    }

    private func setPosition(_ y: Double, for id: UUID) {
        vm.updateOverlay(id) { overlay in
            overlay.x = 0.5
            overlay.y = y
        }
    }

    private func changeSize(by factor: Double, for id: UUID) {
        vm.updateOverlay(id, coalesce: "text.size") { overlay in
            overlay.size = min(max(overlay.size * factor, 0.03), 0.3)
        }
    }

    private func deleteText(_ id: UUID) {
        fieldFocused = false
        editingID = nil
        vm.endCoalescing()
        askDelete = false
        vm.deleteOverlay(id)
    }
}

// MARK: - Style tiles

private func textPanelStyleName(_ style: TextStyle) -> String {
    switch style {
    case .plain: return T("Simple", "सादा")
    case .outline: return T("Outlined", "घेरा भएको")
    case .boxed: return T("In a box", "बाकसमा")
    case .yellow: return T("Yellow", "पहेँलो")
    case .banner: return T("Red band", "रातो पट्टी")
    case .elegant: return T("Fancy", "सुन्दर")
    }
}

private struct TextPanelStyleTile: View {
    let style: TextStyle
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: {
            Haptics.tap()
            action()
        }) {
            VStack(spacing: 6) {
                TextPanelStyleSample(style: style)
                Text(textPanelStyleName(style))
                    .font(Theme.toolFont)
                    .foregroundColor(isSelected ? Theme.accent : Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(6)
            .frame(width: 112, height: 96)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? Theme.accent : Color.clear, lineWidth: 3)
            )
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier("text.style.\(style.rawValue)")
    }
}

/// A sample word drawn roughly the way the style looks on the video.
private struct TextPanelStyleSample: View {
    let style: TextStyle

    private var word: String { T("Hello", "नमस्ते") }
    private var boldFont: Font { Font.system(size: 20, weight: .bold) }

    var body: some View {
        ZStack {
            Color(red: 0.3, green: 0.42, blue: 0.52)
            sample
        }
        .frame(width: 100, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var sample: some View {
        switch style {
        case .plain:
            Text(word)
                .font(boldFont)
                .foregroundColor(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .shadow(color: Color.black.opacity(0.7), radius: 2, x: 0, y: 1)
        case .outline:
            TextPanelOutlinedWord(word: word, font: boldFont, ink: Color.white)
        case .boxed:
            Text(word)
                .font(boldFont)
                .foregroundColor(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.72))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .yellow:
            TextPanelOutlinedWord(word: word, font: Font.system(size: 21, weight: .heavy),
                                  ink: Color(red: 1.0, green: 0.86, blue: 0.1))
        case .banner:
            Text(word)
                .font(boldFont)
                .foregroundColor(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .background(Color(red: 0.82, green: 0.1, blue: 0.13))
        case .elegant:
            Text(word)
                .font(Font.system(size: 21, weight: .semibold, design: .serif))
                .foregroundColor(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .shadow(color: Color.black.opacity(0.7), radius: 2, x: 0, y: 1)
        }
    }
}

/// Letters with a black edge, made of four black copies behind the coloured word.
private struct TextPanelOutlinedWord: View {
    let word: String
    let font: Font
    let ink: Color

    var body: some View {
        ZStack {
            edge(x: -1.5, y: -1.5)
            edge(x: 1.5, y: -1.5)
            edge(x: -1.5, y: 1.5)
            edge(x: 1.5, y: 1.5)
            Text(word)
                .font(font)
                .foregroundColor(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    private func edge(x: CGFloat, y: CGFloat) -> some View {
        Text(word)
            .font(font)
            .foregroundColor(Color.black)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .offset(x: x, y: y)
    }
}
