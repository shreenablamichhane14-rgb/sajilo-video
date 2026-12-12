import SwiftUI
import UIKit

// "Shorten": choose which part of a video is kept, or how long a photo stays.
// This file also holds two small pieces shared by the clip panels (ClipPanelTile, ClipPanelNote).

/// A large choice that fills the width it is given. The chosen one is orange.
/// It also fills the height it is given, so the tiles of one row match when one label takes two lines:
/// the row that holds them must carry `.fixedSize(horizontal: false, vertical: true)`, or they grow.
struct ClipPanelTile: View {
    let title: String
    let icon: String?
    let isSelected: Bool
    let id: String
    let action: () -> Void

    init(_ title: String, icon: String? = nil, isSelected: Bool, id: String, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isSelected = isSelected
        self.id = id
        self.action = action
    }

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            VStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 26, weight: .bold)).frame(height: 30)
                }
                Text(title)
                    .font(Theme.bodyFont.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundColor(isSelected ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 76, maxHeight: .infinity)
            .background(isSelected ? Theme.accent : Theme.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}

/// One plain line of words inside a clip panel.
struct ClipPanelNote: View {
    let text: String
    let color: Color

    init(_ text: String, color: Color = Theme.textDim) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(Theme.bodyFont)
            .foregroundColor(color)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TrimPanel: View {
    @ObservedObject var vm: EditorViewModel

    init(vm: EditorViewModel) {
        self.vm = vm
    }

    private var hint: String {
        if let clip = vm.currentClip, clip.kind == .photo {
            return T("Choose how long this photo stays.", "यो फोटो कति बेर देखिने छान्नुहोस्।")
        }
        return T("Drag the orange ends, or press - and +.", "सुन्तले रङका छेउ तान्नुहोस्, वा - र + थिच्नुहोस्।")
    }

    var body: some View {
        PanelScaffold(title: T("Shorten", "छोटो बनाउने"), hint: hint, onDone: { vm.closeTool() }) {
            if let clip = vm.currentClip {
                if clip.kind == .photo {
                    TrimPanelPhotoPart(vm: vm, clip: clip)
                } else {
                    TrimPanelVideoPart(vm: vm, clip: clip)
                        .id(clip.id)
                }
            } else {
                ClipPanelNote(T("There is no video here yet.", "यहाँ अहिले कुनै भिडियो छैन।"))
            }
        }
    }
}

// MARK: - Photo

private struct TrimPanelPhotoPart: View {
    @ObservedObject var vm: EditorViewModel
    let clip: Clip
    /// True after "Use for all photos", until another photo or another length is chosen.
    @State private var saidAll = false

    init(vm: EditorViewModel, clip: Clip) {
        self.vm = vm
        self.clip = clip
    }

    private let choices: [Int] = [2, 3, 4, 5, 8]

    private var photoCount: Int {
        vm.project.clips.filter { $0.kind == .photo }.count
    }

    var body: some View {
        // As tall as its rows where they fit. On a small screen the same rows can be pushed up.
        ViewThatFits(in: .vertical) {
            rows
            ScrollView(.vertical) {
                rows
                    .padding(.bottom, 4)
            }
        }
        .onChange(of: clip.id) { _ in
            saidAll = false
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 12) {
            ClipPanelNote(T("How long should this photo stay?", "यो फोटो कति बेर देखियोस्?"), color: Theme.text)
            HStack(spacing: 8) {
                ForEach(choices, id: \.self) { seconds in
                    ClipPanelTile("\(seconds)\n" + T("sec", "सेकेन्ड"),
                                  isSelected: abs(clip.photoDuration - Double(seconds)) < 0.05,
                                  id: "photo.seconds.\(seconds)") {
                        choose(seconds)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if photoCount > 1 {
                BigButton(T("Use for all photos", "सबै फोटोमा यही समय राख्नुहोस्"), icon: "square.on.square",
                          kind: .secondary, id: "photo.seconds.all") {
                    useForAll()
                }
            }
            if saidAll {
                ClipPanelNote(T("All photos now stay this long.", "अब सबै फोटो यति नै बेर देखिन्छन्।"),
                              color: Theme.good)
            } else {
                ClipPanelNote(T("Stays for: ", "देखिने समय: ") + TimeText.seconds(clip.playDuration))
            }
        }
    }

    private func choose(_ seconds: Int) {
        saidAll = false
        vm.updateClip(clip.id) { $0.photoDuration = Double(seconds) }
        vm.selectClip(clip.id)
    }

    /// Every photo of the video gets the seconds of this one. One change, so one Undo takes it back.
    private func useForAll() {
        let seconds: Double = clip.photoDuration
        vm.updateAllClips { item in
            if item.kind == .photo {
                item.photoDuration = seconds
            }
        }
        vm.selectClip(clip.id)
        saidAll = true
    }
}

// MARK: - Video

private struct TrimPanelVideoPart: View {
    let vm: EditorViewModel
    let clip: Clip

    @State private var stills: [UIImage] = []
    /// Handle positions while a finger is dragging, in seconds of the file. nil = not dragging.
    @State private var dragStart: Double?
    @State private var dragEnd: Double?
    @State private var baseStart: Double?
    @State private var baseEnd: Double?

    init(vm: EditorViewModel, clip: Clip) {
        self.vm = vm
        self.clip = clip
    }

    private let stripHeight: CGFloat = 64
    private let stripInset: CGFloat = 40
    private let nudge: Double = 0.5

    private var length: Double { max(clip.sourceDuration, 0.1) }
    private var start: Double { dragStart ?? clip.trimStart }
    private var end: Double { dragEnd ?? clip.trimEnd }
    private var minSpan: Double { min(max(Clip.minPlayDuration * clip.speed, 0.3), length) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                stripBody(width: geo.size.width)
            }
            .frame(height: stripHeight)

            // The new length and the button that plays exactly the kept part, always in view.
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("New length", "नयाँ लम्बाइ"))
                        .font(Theme.smallFont)
                        .foregroundColor(Theme.textDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(TimeText.seconds(max(end - start, 0) / max(clip.speed, 0.1)))
                        .font(Theme.headFont.monospacedDigit())
                        .foregroundColor(Theme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .layoutPriority(1)
                BigButton(T("Play this part", "यो भाग हेर्नुहोस्"), icon: "play.fill", kind: .secondary, id: "trim.play") {
                    playPart()
                }
            }

            // Start and End side by side, so both stay in view under the row above.
            ViewThatFits(in: .vertical) {
                endsRow
                ScrollView(.vertical) {
                    endsRow
                        .padding(.bottom, 4)
                }
            }
        }
        .task(id: clip.id) {
            // The film strip's still of this clip is in memory: the strip shows it at once, eight
            // times, and its eight moments take their places when they are ready.
            if stills.isEmpty,
               let first = Thumbnailer.cached(for: clip, mediaFolder: vm.mediaFolder, maxPixel: 320) {
                stills = Array(repeating: first, count: 8)
            }
            let pictures = await Thumbnailer.strip(for: clip, mediaFolder: vm.mediaFolder, count: 8, maxPixel: 160)
            // A strip that could not be made leaves what is showing.
            if !Task.isCancelled, !pictures.isEmpty || stills.isEmpty {
                stills = pictures
            }
        }
    }

    private var endsRow: some View {
        HStack(alignment: .top, spacing: 10) {
            endGroup(title: T("Start", "सुरु"), value: start,
                     minusID: "trim.start.minus", plusID: "trim.start.plus",
                     minus: { commitStart(start - nudge) },
                     plus: { commitStart(start + nudge) })
            endGroup(title: T("End", "अन्त्य"), value: end,
                     minusID: "trim.end.minus", plusID: "trim.end.plus",
                     minus: { commitEnd(end - nudge) },
                     plus: { commitEnd(end + nudge) })
        }
    }

    // MARK: The strip

    private func stripBody(width: CGFloat) -> some View {
        let track: CGFloat = max(width - stripInset * 2, 1)
        let x0: CGFloat = stripInset + CGFloat(start / length) * track
        let x1: CGFloat = stripInset + CGFloat(end / length) * track
        let leftDark: CGFloat = max(x0 - stripInset, 0)
        let rightDark: CGFloat = max(stripInset + track - x1, 0)
        let kept: CGFloat = max(x1 - x0, 1)
        return ZStack(alignment: .topLeading) {
            stillsRow(width: track)
                .offset(x: stripInset)
            Rectangle()
                .fill(Color.black.opacity(0.72))
                .frame(width: leftDark, height: stripHeight)
                .offset(x: stripInset)
            Rectangle()
                .fill(Color.black.opacity(0.72))
                .frame(width: rightDark, height: stripHeight)
                .offset(x: x1)
            Rectangle()
                .stroke(Theme.accent, lineWidth: 4)
                .frame(width: kept, height: stripHeight)
                .offset(x: x0)
            handle(leading: true)
                .offset(x: x0 - 40)
                .gesture(startDrag(track: track))
                .accessibilityLabel(T("Start", "सुरु"))
            handle(leading: false)
                .offset(x: x1 - 16)
                .gesture(endDrag(track: track))
                .accessibilityLabel(T("End", "अन्त्य"))
        }
        .frame(width: width, height: stripHeight, alignment: .topLeading)
    }

    private func stillsRow(width: CGFloat) -> some View {
        let count = max(stills.count, 1)
        let tile: CGFloat = width / CGFloat(count)
        return HStack(spacing: 0) {
            if stills.isEmpty {
                Rectangle().fill(Theme.cardHi)
            } else {
                ForEach(0..<stills.count, id: \.self) { index in
                    Image(uiImage: stills[index])
                        .resizable()
                        .scaledToFill()
                        .frame(width: tile, height: stripHeight)
                        .clipped()
                }
            }
        }
        .frame(width: width, height: stripHeight)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    /// A 56 point wide touch area with a 16 point orange bar. The bar sits just outside the kept part.
    private func handle(leading: Bool) -> some View {
        HStack(spacing: 0) {
            if leading {
                Spacer(minLength: 0)
            } else {
                Color.clear.frame(width: 16, height: stripHeight)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.accent)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Theme.onAccent)
                    .frame(width: 4, height: 26)
            }
            .frame(width: 16, height: stripHeight)
            if leading {
                Color.clear.frame(width: 16, height: stripHeight)
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(width: 56, height: stripHeight)
        .contentShape(Rectangle())
    }

    private func startDrag(track: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let base = baseStart ?? clip.trimStart
                if baseStart == nil { baseStart = base }
                let moved = Double(value.translation.width / track) * length
                let upper = max(end - minSpan, 0)
                dragStart = min(max(base + moved, 0), upper)
            }
            .onEnded { _ in
                let wanted = dragStart
                baseStart = nil
                dragStart = nil
                if let wanted {
                    commitStart(wanted)
                }
            }
    }

    private func endDrag(track: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let base = baseEnd ?? clip.trimEnd
                if baseEnd == nil { baseEnd = base }
                let moved = Double(value.translation.width / track) * length
                let lower = min(start + minSpan, length)
                dragEnd = max(min(base + moved, length), lower)
            }
            .onEnded { _ in
                let wanted = dragEnd
                baseEnd = nil
                dragEnd = nil
                if let wanted {
                    commitEnd(wanted)
                }
            }
    }

    // MARK: The rows

    /// One end of the kept part: "End: 0:07.5" with its minus and plus button under it.
    private func endGroup(title: String, value: Double, minusID: String, plusID: String,
                          minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        VStack(spacing: 2) {
            Text(title + ": " + stamp(value))
                .font(Theme.bodyFont.monospacedDigit())
                .foregroundColor(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 12) {
                RoundIconButton(icon: "minus", label: title + " " + T("earlier", "अघि"), size: 60, id: minusID, action: minus)
                RoundIconButton(icon: "plus", label: title + " " + T("later", "पछि"), size: 60, id: plusID, action: plus)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// 2.5 -> "0:02.5"
    private func stamp(_ seconds: Double) -> String {
        let tenths = Int((max(seconds, 0) * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
    }

    // MARK: Changes

    private func commitStart(_ wanted: Double) {
        let upper = max(clip.trimEnd - minSpan, 0)
        let value = min(max(wanted, 0), upper)
        vm.updateClip(clip.id) { $0.trimStart = value }
        vm.selectClip(clip.id)
    }

    private func commitEnd(_ wanted: Double) {
        let lower = min(clip.trimStart + minSpan, length)
        let value = max(min(wanted, length), lower)
        vm.updateClip(clip.id) { $0.trimEnd = value }
        // Show the new last moment, and keep the playhead on this clip.
        if let seg = vm.layout.segment(for: clip.id) {
            let first = seg.start + seg.transitionIn + 0.01
            vm.seek(to: max(first, seg.end - seg.transitionOut - 0.08))
        } else {
            vm.selectClip(clip.id)
        }
    }

    private func playPart() {
        guard let seg = vm.layout.segment(for: clip.id) else { return }
        let from = seg.start + seg.transitionIn / 2 + 0.01
        let to = seg.end - seg.transitionOut / 2 - 0.05
        vm.play(from: from, to: max(to, from + 0.1))
    }
}
