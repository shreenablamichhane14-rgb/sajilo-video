import SwiftUI

/// The row of tools under the film strip. It scrolls sideways. The "More" button at its right end
/// moves the row along for people who do not know that a row can be pushed with a finger.
struct EditorToolbar: View {
    let vm: EditorViewModel
    let onDelete: () -> Void

    /// Place in the row (`rowIDs`) of the button at the left edge after the last press of "More".
    @State private var page: Int = 0

    init(vm: EditorViewModel, onDelete: @escaping () -> Void) {
        self.vm = vm
        self.onDelete = onDelete
    }

    private static let order: [EditorTool] = [
        .magic, .template, .trim, .split, .text, .music, .effects, .filter, .visual, .speed, .volume, .sticker,
        .adjust, .rotate, .format, .transition, .greenScreen, .voice, .arrange
    ]
    private static let step: Int = 3
    private static let deleteID: String = "tool.delete"
    /// The empty spot after the last tool. "More" scrolls to it at the end of the row.
    private static let rowEndID: String = "tool.row.end"
    /// How many tools stand before Delete: Magic, Styles, Shorten, Cut. Delete then sits beside Cut,
    /// one press of "More" from the start, because taking a piece out is an everyday job.
    private static let toolsBeforeDelete: Int = 4
    /// The row as it is drawn, left to right: the tools with Delete among them. "More" walks along this.
    private static let rowIDs: [String] = {
        var ids: [String] = EditorToolbar.order.map { $0.rawValue }
        ids.insert(EditorToolbar.deleteID, at: min(EditorToolbar.toolsBeforeDelete, ids.count))
        return ids
    }()

    private static func title(_ tool: EditorTool) -> String {
        switch tool {
        case .magic: return T("Magic", "जादु")
        case .template: return T("Styles", "सजावट")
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
        case .transition: return T("Blend", "मिसाउने")
        case .greenScreen: return T("Green screen", "हरियो पर्दा")
        case .voice: return T("My voice", "मेरो आवाज")
        case .arrange: return T("Order", "अघि पछि")
        case .visual: return T("Effects", "इफेक्ट")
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
        case .visual: return "burst.fill"
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            HStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    toolRow
                }
                // The row fades out at its right end: a part-visible button then reads as
                // "the row goes on", not as a broken box.
                .mask {
                    HStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [Color.black, Color.black.opacity(0)], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 28)
                    }
                }
                moreButton(proxy)
            }
            .onAppear {
                // Come back to the tool she just used, not to the start of the row.
                if let last = vm.lastTool, let index = EditorToolbar.rowIDs.firstIndex(of: last.rawValue),
                   index >= 3 {
                    page = min(index, EditorToolbar.rowIDs.count - 1)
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
            ForEach(Array(EditorToolbar.order.prefix(EditorToolbar.toolsBeforeDelete))) { tool in
                toolButton(tool)
            }
            ToolButton(T("Delete", "मेट्ने"), icon: "trash", tint: Theme.dangerText, id: "tool.delete") {
                onDelete()
            }
            .id(EditorToolbar.deleteID)
            ForEach(Array(EditorToolbar.order.dropFirst(EditorToolbar.toolsBeforeDelete))) { tool in
                toolButton(tool)
            }
            // Room after the last tool, so it stands clear of the fade at the end of the row.
            Color.clear.frame(width: 22, height: 1).id(EditorToolbar.rowEndID)
        }
        .padding(.horizontal, 12)
    }

    private func toolButton(_ tool: EditorTool) -> some View {
        ToolButton(EditorToolbar.title(tool), icon: EditorToolbar.icon(tool), id: "tool." + tool.rawValue) {
            vm.openTool(tool)
        }
        .id(tool.rawValue)
    }

    private func moreButton(_ proxy: ScrollViewProxy) -> some View {
        let atEnd = page >= EditorToolbar.rowIDs.count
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

    /// Three buttons further on each press. From the end it goes back to the beginning.
    private func showMore(_ proxy: ScrollViewProxy) {
        let ids = EditorToolbar.rowIDs
        let count = ids.count
        var next = page + EditorToolbar.step
        if page >= count {
            next = 0
        } else if next + EditorToolbar.step > count {
            next = count
        }
        page = next
        withAnimation(.easeInOut(duration: 0.3)) {
            if next >= count {
                // The end of the row, past the last tool (Delete now stands near the start, beside Cut).
                proxy.scrollTo(EditorToolbar.rowEndID, anchor: .trailing)
            } else {
                proxy.scrollTo(ids[next], anchor: .leading)
            }
        }
    }
}
