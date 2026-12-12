import SwiftUI
import UIKit

// The one look of the app: dark, very high contrast, very large type and buttons.
// Every screen uses these colours, fonts and controls and nothing else.

enum Theme {
    // Colours
    static let bg = Color(red: 0.07, green: 0.075, blue: 0.09)        // screen background
    static let card = Color(red: 0.13, green: 0.14, blue: 0.165)      // panels and cards
    static let cardHi = Color(red: 0.2, green: 0.21, blue: 0.245)     // buttons that sit on a card
    static let accent = Color(red: 1.0, green: 0.62, blue: 0.11)      // main action, selection
    static let good = Color(red: 0.2, green: 0.8, blue: 0.46)         // save, done
    static let danger = Color(red: 0.96, green: 0.32, blue: 0.3)      // delete
    /// Red words on a dark card or button. Lighter than `danger`, so they can be read.
    static let dangerText = Color(red: 1.0, green: 0.55, blue: 0.5)
    static let text = Color.white
    static let textDim = Color(white: 0.74)
    static let onAccent = Color.black

    // Type. Large on purpose. Never use a font smaller than `toolFont`.
    static let titleFont = Font.system(size: 30, weight: .bold, design: .rounded)
    static let headFont = Font.system(size: 24, weight: .bold, design: .rounded)
    static let buttonFont = Font.system(size: 22, weight: .bold, design: .rounded)
    static let bodyFont = Font.system(size: 20, weight: .medium)
    static let smallFont = Font.system(size: 17, weight: .medium)
    static let toolFont = Font.system(size: 16, weight: .semibold)

    static let corner: CGFloat = 18
    static let pad: CGFloat = 16
    /// Smallest height of anything that can be tapped.
    static let minTap: CGFloat = 60
}

enum Haptics {
    /// The tick of every button. Medium strength, so less sensitive fingers feel it too.
    /// Every press also keeps the screen lit for five more minutes.
    static func tap() {
        StayAwake.touch()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

/// Keeps the screen from dimming and locking while she reads slowly or while slow work runs.
/// Call it from the main thread only (buttons and the screens' own main-actor code do).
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

    /// Slow work begins: the screen stays on until `letGo()`.
    static func hold() {
        holds += 1
        UIApplication.shared.isIdleTimerDisabled = true
    }

    /// Slow work is over: five more minutes, then the phone may sleep again.
    static func letGo() {
        holds = max(holds - 1, 0)
        touch()
    }
}

enum TimeText {
    /// 75.4 -> "1:15"
    static func clock(_ seconds: Double) -> String {
        let s = Int(max(seconds, 0).rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// 4.52 -> "4.5 s"
    static func seconds(_ seconds: Double) -> String {
        String(format: "%.1f", max(seconds, 0)) + " " + T("s", "सेकेन्ड")
    }
}

extension View {
    /// Accessibility identifier when one is given.
    @ViewBuilder func axID(_ id: String?) -> some View {
        if let id { self.accessibilityIdentifier(id) } else { self }
    }

    func cardStyle() -> some View {
        self.background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

enum BigButtonKind { case primary, good, secondary, danger }

/// The standard full-width button: a word, an optional icon, at least 64 points tall.
struct BigButton: View {
    let title: String
    let icon: String?
    let kind: BigButtonKind
    let id: String?
    let action: () -> Void

    init(_ title: String, icon: String? = nil, kind: BigButtonKind = .primary, id: String? = nil,
         action: @escaping () -> Void) {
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
            .foregroundColor(ink)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .axID(id)
    }
}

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
            .foregroundColor(Theme.dangerText)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4)
            .background(Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .axID(id)
    }
}

/// A square tool: an icon with its name under it, on one or two lines. Used in the editor's tool row.
struct ToolButton: View {
    let title: String
    let icon: String
    let isOn: Bool
    let tint: Color
    let id: String?
    let action: () -> Void

    init(_ title: String, icon: String, isOn: Bool = false, tint: Color = Theme.text, id: String? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isOn = isOn
        self.tint = tint
        self.id = id
        self.action = action
    }

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 28, weight: .semibold))
                    .frame(height: 32)
                Text(title)
                    .font(Theme.toolFont)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .foregroundColor(isOn ? Theme.onAccent : tint)
            .padding(.horizontal, 4)
            .frame(width: 88, height: 86)
            .background(isOn ? Theme.accent : Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .axID(id)
    }
}

/// One choice out of a few (speed, format, style ...). The chosen one is orange.
struct ChoiceChip: View {
    let title: String
    let icon: String?
    let isSelected: Bool
    let id: String?
    let action: () -> Void

    init(_ title: String, icon: String? = nil, isSelected: Bool, id: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isSelected = isSelected
        self.id = id
        self.action = action
    }

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 22, weight: .semibold))
                }
                Text(title)
                    .font(Theme.bodyFont.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
            }
            .foregroundColor(isSelected ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 16)
            .frame(minWidth: 64, minHeight: Theme.minTap)
            .background(isSelected ? Theme.accent : Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .axID(id)
    }
}

/// A round button with only an icon. Give it an accessibility label through `label`.
struct RoundIconButton: View {
    let icon: String
    let label: String
    let size: CGFloat
    let fill: Color
    let ink: Color
    let id: String?
    let action: () -> Void

    init(icon: String, label: String, size: CGFloat = 56, fill: Color = Theme.cardHi, ink: Color = Theme.text,
         id: String? = nil, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.size = size
        self.fill = fill
        self.ink = ink
        self.id = id
        self.action = action
    }

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            Image(systemName: icon)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundColor(ink)
                .frame(width: size, height: size)
                .background(fill)
                .clipShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(label)
        .axID(id)
    }
}

/// A slider with a minus and a plus button, for people who find dragging hard.
struct StepSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let valueText: String?
    let id: String?
    let onEditingChanged: (Bool) -> Void

    init(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double = 0.1,
         valueText: String? = nil, id: String? = nil, onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
        self.title = title
        self._value = value
        self.range = range
        self.step = step
        self.valueText = valueText
        self.id = id
        self.onEditingChanged = onEditingChanged
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(Theme.bodyFont).foregroundColor(Theme.text)
                Spacer()
                if let valueText {
                    Text(valueText).font(Theme.bodyFont.monospacedDigit()).foregroundColor(Theme.accent)
                }
            }
            HStack(spacing: 10) {
                RoundIconButton(icon: "minus", label: T("Less", "कम"), size: 60, id: id.map { $0 + ".minus" }) {
                    value = max(range.lowerBound, value - step)
                }
                Slider(value: $value, in: range, onEditingChanged: onEditingChanged)
                    .tint(Theme.accent)
                    .frame(minHeight: 44)
                    .axID(id)
                RoundIconButton(icon: "plus", label: T("More", "बढी"), size: 60, id: id.map { $0 + ".plus" }) {
                    value = min(range.upperBound, value + step)
                }
            }
        }
    }
}

/// The frame of every tool panel: a title, one line of help, a big green Done button, then the tool.
struct PanelScaffold<Content: View>: View {
    let title: String
    let hint: String?
    let doneID: String
    let onDone: () -> Void
    let content: () -> Content

    init(title: String, hint: String? = nil, doneID: String = "panel.done", onDone: @escaping () -> Void,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.hint = hint
        self.doneID = doneID
        self.onDone = onDone
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // From the top: Done starts at the same place in every panel, however long the hint is.
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.headFont)
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if let hint {
                        Text(hint)
                            .font(Theme.smallFont)
                            .foregroundColor(Theme.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Button(action: { Haptics.tap(); onDone() }) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark").font(.system(size: 22, weight: .bold))
                        Text(T("Done", "भयो")).font(Theme.buttonFont)
                    }
                    .foregroundColor(Theme.onAccent)
                    .padding(.horizontal, 18)
                    .frame(minHeight: Theme.minTap)
                    .background(Theme.good)
                    .clipShape(Capsule())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityIdentifier(doneID)
            }
            content()
                // The last 16 points of a list that scrolls fade into the panel colour: a soft lower
                // edge says "there is more", a hard cut looks broken. A panel that fits keeps them free.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    LinearGradient(colors: [Theme.card.opacity(0), Theme.card], startPoint: .top, endPoint: .bottom)
                        .frame(height: Theme.pad)
                        .allowsHitTesting(false)
                }
        }
        .padding([.top, .horizontal], Theme.pad)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.card)
    }
}

/// Covers the screen while something slow happens. With `progress` it shows a bar and a percentage.
/// With `onStop` a Stop button and a line about iCloud appear after 20 seconds of waiting, never
/// earlier, so a stray touch during a normal import cannot hit it.
struct LoadingOverlay: View {
    let text: String
    let progress: Double?
    let onStop: (() -> Void)?

    @State private var waitedLong: Bool = false

    init(_ text: String, progress: Double? = nil, onStop: (() -> Void)? = nil) {
        self.text = text
        self.progress = progress
        self.onStop = onStop
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.74).ignoresSafeArea()
            VStack(spacing: 18) {
                if let progress {
                    let p = min(max(progress, 0), 1)
                    Text("\(Int((p * 100).rounded()))%")
                        .font(Theme.titleFont.monospacedDigit())
                        .foregroundColor(Theme.text)
                    ProgressView(value: p)
                        .progressViewStyle(.linear)
                        .tint(Theme.accent)
                        .scaleEffect(x: 1, y: 2.5, anchor: .center)
                        .frame(width: 230)
                } else {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(Theme.accent)
                        .scaleEffect(1.8)
                        .frame(height: 56)
                }
                Text(text)
                    .font(Theme.headFont)
                    .foregroundColor(Theme.text)
                    .multilineTextAlignment(.center)
                if let onStop, waitedLong {
                    Text(T("If this takes very long, it may be coming from iCloud. Check that the internet is on.",
                           "धेरै बेर लाग्यो भने यो iCloud बाट आउँदै हुन सक्छ। इन्टरनेट खुलेको छ कि छैन हेर्नुहोस्।"))
                        .font(Theme.smallFont)
                        .foregroundColor(Theme.textDim)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    BigButton(T("Stop", "रोक्नुहोस्"), icon: "xmark", kind: .secondary, id: "loading.stop",
                              action: onStop)
                }
            }
            .padding(28)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(24)
        }
        .task {
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            if !Task.isCancelled { waitedLong = true }
        }
    }
}
