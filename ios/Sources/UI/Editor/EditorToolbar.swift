import SwiftUI

/// The row of tools under the film strip. It scrolls sideways. The "More" button at its right end
/// moves the row along for people who do not know that a row can be pushed with a finger.
struct EditorToolbar: View {
    let vm: EditorViewModel
    let onDelete: () -> Void

    /// Index of the tool at the left edge after the last press of "More".
    @State private var page: Int = 0

    init(vm: EditorViewModel, onDelete: @escaping () -> Void) {
        self.vm = vm
        self.onDelete = onDelete
    }

    private static let order: [EditorTool] = [
        .magic, .template, .trim, .split, .text, .music, .effects, .filter, .speed, .volume, .sticker, .adjust,
        .rotate, .format, .transition, .greenScreen, .voice, .arrange
    ]
    private static let step: Int = 3
    private static let deleteID: String = "tool.delete"

    private static func title(_ tool: EditorTool) -> String {
        switch tool {
        case .magic: return T("Magic", "जादु")
        case .template: return T("Styles", "शैली")
        case .trim: return T("Shorten", "छोटो")
        case .split: return T("Cut", "काट्ने")
        case .text: return T("Text", "अक्षर")
        case .music: return T("Music", "गीत")
        case .effects: return T("Fun sounds", "रमाइलो आवाज")
        case .filter: return T("Look", "रङ")
        case .speed: return T("Speed", "गति")
        case .volume: return T("Sound", "आवाज")
        case .sticker: return T("Sticker", "स्टिकर")
        case .adjust: return T("Light", "उज्यालो")
        case .rotate: return T("Turn", "घुमाउने")
        case .format: return T("Shape", "आकार")
        case .transition: return T("Blend", "मिलाउने")
        case .greenScreen: return T("Green screen", "हरियो पर्दा")
        case .voice: return T("My voice", "मेरो आवाज")
        case .arrange: return T("Order", "क्रम")
        }
    }

    private static func icon(_ tool: EditorTool) -> String {
        switch tool {
        case .magic: return "wand.and.stars"
        case .template: return "sparkles"
        case .trim: return "timer"
        case .split: return "scissors"
        case .text: return "textformat"
        case .music: return "music.note"
        case .effects: return "bell.fill"
        case .filter: return "camera.filters"
        case .speed: return "speedometer"
        case .volume: return "speaker.wave.2.fill"
        case .sticker: return "face.smiling"
        case .adjust: return "sun.max.fill"
        case .rotate: return "rotate.right"
        case .format: return "aspectratio"
        case .transition: return "square.on.square"
        case .greenScreen: return "person.crop.rectangle.fill"
        case .voice: return "mic.fill"
        case .arrange: return "arrow.left.arrow.right"
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    toolRow
                }
                moreButton(proxy)
            }
            .onAppear {
                // Come back to the tool she just used, not to the start of the row.
                if let last = vm.lastTool, let index = EditorToolbar.order.firstIndex(of: last), index >= 3 {
                    page = min(index, EditorToolbar.order.count - 1)
                    proxy.scrollTo(last.rawValue, anchor: .center)
                }
            }
        }
        .padding(.trailing, 8)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private var toolRow: some View {
        HStack(spacing: 10) {
            ForEach(EditorToolbar.order) { tool in
                ToolButton(EditorToolbar.title(tool), icon: EditorToolbar.icon(tool), id: "tool." + tool.rawValue) {
                    vm.openTool(tool)
                }
                .id(tool.rawValue)
            }
            ToolButton(T("Delete", "मेटाउने"), icon: "trash", tint: Theme.danger, id: "tool.delete") {
                onDelete()
            }
            .id(EditorToolbar.deleteID)
        }
        .padding(.horizontal, 12)
    }

    private func moreButton(_ proxy: ScrollViewProxy) -> some View {
        let atEnd = page >= EditorToolbar.order.count
        return Button(action: {
            Haptics.tap()
            showMore(proxy)
        }) {
            VStack(spacing: 6) {
                Image(systemName: atEnd ? "chevron.left" : "chevron.right")
                    .font(.system(size: 26, weight: .bold))
                    .frame(height: 32)
                Text(atEnd ? T("Start", "सुरु") : T("More", "अरू"))
                    .font(Theme.toolFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(Theme.accent)
            .padding(.horizontal, 2)
            .frame(width: 56, height: 86)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier("tool.more")
    }

    /// Three tools further on each press. From the end it goes back to the beginning.
    private func showMore(_ proxy: ScrollViewProxy) {
        let count = EditorToolbar.order.count
        var next = page + EditorToolbar.step
        if page >= count {
            next = 0
        } else if next + EditorToolbar.step > count {
            next = count
        }
        page = next
        withAnimation(.easeInOut(duration: 0.3)) {
            if next >= count {
                proxy.scrollTo(EditorToolbar.deleteID, anchor: .trailing)
            } else {
                proxy.scrollTo(EditorToolbar.order[next].rawValue, anchor: .leading)
            }
        }
    }
}
