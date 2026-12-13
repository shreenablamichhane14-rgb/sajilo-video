import SwiftUI

/// Shows the panel of the open tool. It takes the place of the film strip and the tool row.
struct ToolPanelHost: View {
    let vm: EditorViewModel
    let tool: EditorTool

    init(vm: EditorViewModel, tool: EditorTool) {
        self.vm = vm
        self.tool = tool
    }

    var body: some View {
        switch tool {
        case .magic:
            MagicPanel(vm: vm)
        case .template:
            TemplatePanel(vm: vm)
        case .trim:
            TrimPanel(vm: vm)
        case .split:
            SplitPanel(vm: vm)
        case .text:
            TextPanel(vm: vm)
        case .music:
            MusicPanel(vm: vm)
        case .effects:
            EffectsPanel(vm: vm)
        case .filter:
            FilterPanel(vm: vm)
        case .speed:
            SpeedPanel(vm: vm)
        case .volume:
            VolumePanel(vm: vm)
        case .sticker:
            StickerPanel(vm: vm)
        case .adjust:
            AdjustPanel(vm: vm)
        case .rotate:
            RotatePanel(vm: vm)
        case .format:
            FormatPanel(vm: vm)
        case .transition:
            TransitionPanel(vm: vm)
        case .greenScreen:
            GreenScreenPanel(vm: vm)
        case .voice:
            VoicePanel(vm: vm)
        case .arrange:
            ArrangePanel(vm: vm)
        case .visual:
            VisualEffectsPanel(vm: vm)
        }
    }
}
