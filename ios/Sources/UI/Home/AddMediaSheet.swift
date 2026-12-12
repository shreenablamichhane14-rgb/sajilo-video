import SwiftUI
import PhotosUI
import UIKit

/// Shown by the editor to add more videos or photos to the video that is open.
/// Calls `onDone` once: with the new clips, or with an empty array when the person pressed Cancel.
/// The editor closes the sheet.
struct AddMediaSheet: View {
    private let projectID: UUID
    private let onDone: ([Clip]) -> Void

    @StateObject private var importer = MediaImporter()
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var isBusy = false
    @State private var hasReported = false
    @State private var showCameraBlocked = false
    @State private var notice: String?
    /// A second, quieter line under `notice`.
    @State private var noticeDetail: String?
    /// Clips that came in while others could not: they go to the editor when she presses OK.
    @State private var pendingClips: [Clip]?
    /// The running import of picked items, so that the Stop button can end it.
    @State private var importTask: Task<Void, Never>?

    init(projectID: UUID, onDone: @escaping ([Clip]) -> Void) {
        self.projectID = projectID
        self.onDone = onDone
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(T("Add more", "अरू थप्नुहोस्"))
                        .font(Theme.titleFont)
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(T("Record a new video, or choose videos and photos you already have.",
                           "नयाँ भिडियो खिच्नुहोस्, वा पहिले नै भएका भिडियो र फोटो छान्नुहोस्।"))
                        .font(Theme.bodyFont)
                        .foregroundColor(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)

                    Button(action: {
                        Haptics.tap()
                        startRecording()
                    }) {
                        HomeBigLabel(title: T("Record a video", "भिडियो खिच्नुहोस्"), icon: "video.fill",
                                     fill: Theme.accent, ink: Theme.onAccent)
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityIdentifier("add.record")

                    PhotosPicker(selection: $pickedItems,
                                 maxSelectionCount: 60,
                                 selectionBehavior: .ordered,
                                 matching: .any(of: [.videos, .images]),
                                 preferredItemEncoding: .current) {
                        HomeBigLabel(title: T("Choose from Photos", "ग्यालरीबाट छान्नुहोस्"),
                                     icon: "photo.on.rectangle", fill: Theme.text, ink: Theme.onAccent)
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityIdentifier("add.pick")

                    BigButton(T("Cancel", "फर्कनुहोस्"), icon: "xmark", kind: .secondary, id: "add.cancel") {
                        cancel()
                    }
                    .padding(.top, 12)
                }
                .padding(.horizontal, Theme.pad)
                .padding(.top, 24)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            overlays
        }
        .interactiveDismissDisabled(isBusy || pendingClips != nil)
        .onChange(of: pickedItems) { items in
            guard !items.isEmpty else { return }
            pickedItems = []
            importPicked(items)
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { url in
                showCamera = false
                if let url {
                    importRecording(url)
                }
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder private var overlays: some View {
        if isBusy {
            LoadingOverlay(importer.progressText, onStop: stopAction)
        } else if showCameraBlocked {
            HomeMessageCard(
                text: T("The camera is switched off for this app.", "यो एपको लागि क्यामेरा बन्द छ।"),
                detail: T("Press \"Open Settings\", then switch Camera on and come back.",
                          "\"सेटिङ खोल्नुहोस्\" थिच्नुहोस्, क्यामेरा खोलिदिनुहोस् र फर्केर आउनुहोस्।"),
                primaryTitle: T("Open Settings", "सेटिङ खोल्नुहोस्"),
                primaryID: "add.settings.open",
                onPrimary: {
                    showCameraBlocked = false
                    CameraPicker.openSettings()
                },
                secondaryTitle: T("Not now", "अहिले होइन"),
                secondaryID: "add.settings.cancel",
                onSecondary: { showCameraBlocked = false })
        } else if let text = notice {
            HomeMessageCard(
                text: text,
                detail: noticeDetail,
                primaryTitle: T("OK", "हुन्छ"),
                primaryIcon: "checkmark",
                primaryID: "add.message.ok",
                onPrimary: { closeNotice() })
        }
    }

    // MARK: What the buttons do

    /// The OK button of a message. When clips wait behind the message, they go to the editor now.
    private func closeNotice() {
        notice = nil
        noticeDetail = nil
        if let clips = pendingClips {
            pendingClips = nil
            report(clips)
        }
    }

    private func cancel() {
        guard !isBusy else { return }
        report([])
    }

    /// Tells the editor the result. Only the first call counts.
    private func report(_ clips: [Clip]) {
        guard !hasReported else { return }
        hasReported = true
        onDone(clips)
    }

    private func startRecording() {
        guard !isBusy, !hasReported else { return }
        guard CameraPicker.isAvailable else {
            Haptics.warning()
            notice = T("This phone has no camera that can be used here. Please press \"Choose from Photos\" instead.",
                       "यो फोनमा क्यामेरा चलाउन मिलेन। बरु \"ग्यालरीबाट छान्नुहोस्\" थिच्नुहोस्।")
            return
        }
        if CameraPicker.isBlocked {
            Haptics.warning()
            showCameraBlocked = true
            return
        }
        showCamera = true
    }

    private func importRecording(_ url: URL) {
        guard !isBusy, !hasReported else { return }
        isBusy = true
        // Fetching and copying can take minutes: the phone must not dim and lock in the middle.
        StayAwake.hold()
        let started = Date()
        Task { @MainActor in
            // Like the phone's own camera: what she records is kept in her gallery too.
            if !SampleSeeder.isUITest {
                _ = await PhotoSaver.save(videoAt: url)
            }
            let clips = await importer.importRecording(at: url, projectID: projectID)
            await HomeImportPacing.settle(since: started)
            finishImport(clips, picked: 1,
                         failure: T("The video you recorded could not be opened. Please record it once more.",
                                    "खिचेको भिडियो खोल्न सकिएन। फेरि एकपटक खिच्नुहोस्।"),
                         failureDetail: nil)
        }
    }

    private func importPicked(_ items: [PhotosPickerItem]) {
        guard !isBusy, !hasReported else { return }
        isBusy = true
        // Fetching and copying can take minutes: the phone must not dim and lock in the middle.
        StayAwake.hold()
        let started = Date()
        let picked = items.count
        importTask = Task { @MainActor in
            let clips = await importer.importPicked(items, projectID: projectID)
            // After Stop the screen was already given back by `stopImport`: nothing is left to do here.
            guard !Task.isCancelled else { return }
            importTask = nil
            await HomeImportPacing.settle(since: started)
            finishImport(clips, picked: picked,
                         failure: HomeImportWords.nothingOpened,
                         failureDetail: HomeImportWords.nothingOpenedHelp)
        }
    }

    /// The Stop button of the waiting page. Only a pick from Photos can be stopped: that is the
    /// import that may wait for iCloud for many minutes.
    private var stopAction: (() -> Void)? {
        guard importTask != nil else { return nil }
        return { stopImport() }
    }

    /// Gives the screen back at once, whether or not the phone ends the download behind it.
    /// What already came in goes to the editor; with nothing in yet the sheet stays open.
    private func stopImport() {
        guard let task = importTask else { return }
        task.cancel()
        importTask = nil
        isBusy = false
        StayAwake.letGo()
        let clips = importer.arrived
        if !clips.isEmpty {
            report(clips)
        }
    }

    /// Hands the new clips to the editor, or says that nothing came in.
    /// When only some of the `picked` items came in, it first says how many are missing and why.
    private func finishImport(_ clips: [Clip], picked: Int, failure: String, failureDetail: String?) {
        isBusy = false
        StayAwake.letGo()
        // With a phone that is almost full, that is the likely reason and not the internet or iCloud.
        let phoneFull = HomeImportWords.phoneIsAlmostFull
        if clips.isEmpty {
            Haptics.warning()
            notice = failure
            noticeDetail = phoneFull ? HomeImportWords.phoneFullHelp : failureDetail
            return
        }
        let missing = picked - clips.count
        guard missing > 0 else {
            report(clips)
            return
        }
        // Some could not be fetched (usually iCloud with no internet). Say so before going back.
        Haptics.warning()
        pendingClips = clips
        notice = HomeImportWords.leftOut(missing: missing, picked: picked)
        noticeDetail = phoneFull ? HomeImportWords.phoneFullHelp : HomeImportWords.leftOutHelpInAdd(missing: missing)
    }
}
