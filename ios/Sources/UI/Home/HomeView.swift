import SwiftUI
import PhotosUI
import UIKit

/// The first screen: start a new video (record or choose), or open one that was made before.
struct HomeView: View {
    @EnvironmentObject private var store: ProjectStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var importer = MediaImporter()

    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var showHelp = false
    @State private var isBusy = false
    @State private var showCameraBlocked = false
    @State private var notice: String?
    /// A second, quieter line under `notice`.
    @State private var noticeDetail: String?
    /// A new video that waits behind a message: it opens when she presses OK.
    @State private var pendingOpen: UUID?
    @State private var deleteTarget: Project?
    /// The running import of picked items, so that the Stop button can end it.
    @State private var importTask: Task<Void, Never>?
    /// The new video that the running import is filling.
    @State private var importingProject: Project?

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    startButtons
                    projectList
                }
                .padding(.horizontal, Theme.pad)
                .padding(.top, 12)
                .padding(.bottom, 36)
            }
            .scrollIndicators(.hidden)
            overlays
        }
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
        .sheet(isPresented: $showHelp) {
            HelpView()
        }
    }

    // MARK: Pieces of the screen

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The same sign the phone shows while the app opens, so the first page has a face of
            // its own. Only a picture: the name beside it is what a screen reader reads.
            HStack(spacing: 12) {
                Image("LaunchLogo")
                    .resizable()
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                Text(T("Sajilo Video", "सजिलो भिडियो"))
                    .font(Theme.titleFont)
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            // A hello, and how much she has made, instead of only instructions. Body size and not
            // head size: at head size it takes two lines and, with the sign above it, makes the
            // header 77 points taller, so that the first video card reaches the home bar of an
            // 874 point screen. At body size the whole card stays clear of it.
            Text(greeting)
                .font(Theme.bodyFont)
                .foregroundColor(Theme.accent)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home.greeting")
            HStack(spacing: 12) {
                // Shows the name of the OTHER language, written in that language.
                BigButton(T("नेपाली", "English"), icon: "globe", kind: .secondary, id: "home.language") {
                    settings.language = settings.language == .nepali ? .english : .nepali
                }
                BigButton(T("Help", "मद्दत"), icon: "questionmark.circle", kind: .secondary, id: "home.help") {
                    showHelp = true
                }
            }
        }
    }

    /// The line under the name: a hello by the time of day and the number of videos in "My videos".
    /// The number is the count of that list, so it is one more after a new video and one less after
    /// a delete. Nothing is stored for it.
    private var greeting: String {
        let hour: Int = Calendar.current.component(.hour, from: Date())
        var hello: String = T("Namaste", "नमस्ते")
        if hour >= 4 && hour < 12 {
            hello = T("Good morning", "शुभ प्रभात")
        }
        if hour >= 17 && hour < 21 {
            hello = T("Good evening", "शुभ सन्ध्या")
        }
        let made: Int = store.projects.count
        if made == 0 {
            return hello + T("! Let us make your first video.", "! आउनुहोस्, पहिलो भिडियो बनाऔं।")
        }
        if made == 1 {
            return hello + T("! You have made 1 video.", "! तपाईंले 1 वटा भिडियो बनाउनुभएको छ।")
        }
        return hello + T("! You have made \(made) videos.", "! तपाईंले \(made) वटा भिडियो बनाउनुभएको छ।")
    }

    private var startButtons: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(T("To make a new video, press one of these two buttons.",
                   "नयाँ भिडियो बनाउन तलका दुईमध्ये एउटा बटन थिच्नुहोस्।"))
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
            .accessibilityIdentifier("home.record")

            PhotosPicker(selection: $pickedItems,
                         maxSelectionCount: 60,
                         selectionBehavior: .ordered,
                         matching: .any(of: [.videos, .images]),
                         preferredItemEncoding: .current) {
                HomeBigLabel(title: T("Choose from Photos", "ग्यालरीबाट छान्नुहोस्"), icon: "photo.on.rectangle",
                             fill: Theme.text, ink: Theme.onAccent)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityIdentifier("home.pick")
        }
    }

    private var projectList: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(T("My videos", "मेरा भिडियोहरू"))
                .font(Theme.headFont)
                .foregroundColor(Theme.text)
                .padding(.top, 8)
            if store.projects.isEmpty {
                // A picture before the words: the box then reads as a note and not as a button
                // that is switched off.
                HStack(spacing: 12) {
                    Image(systemName: "video.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(Theme.textDim)
                    Text(T("The videos you make will wait for you here.",
                           "तपाईंले बनाएका भिडियो यहाँ देखिनेछन्।"))
                        .font(Theme.bodyFont)
                        .foregroundColor(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Theme.pad)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(store.projects.enumerated()), id: \.element.id) { pair in
                        HomeProjectCard(index: pair.offset,
                                        project: pair.element,
                                        onOpen: { open(pair.element) },
                                        onDelete: { deleteTarget = pair.element })
                    }
                }
            }
        }
    }

    @ViewBuilder private var overlays: some View {
        if isBusy {
            LoadingOverlay(importer.progressText, onStop: stopAction)
        } else if let target = deleteTarget {
            HomeMessageCard(
                text: T("Delete \"\(target.name)\" for good?", "\"\(target.name)\" सधैँको लागि मेट्ने हो?"),
                detail: T("It cannot be brought back. Deleting it frees room on the phone. Videos you already saved to Photos stay there.",
                          "मेटेपछि फिर्ता आउँदैन। मेटेपछि फोनमा ठाउँ खाली हुन्छ। ग्यालरीमा सेभ भइसकेका भिडियो भने त्यहीँ रहन्छन्।"),
                primaryTitle: T("No, keep it", "होइन, राख्नुहोस्"),
                primaryIcon: "arrow.left",
                primaryKind: .secondary,
                primaryID: "home.delete.cancel",
                onPrimary: { deleteTarget = nil },
                secondaryTitle: T("Yes, delete it", "हो, मेट्नुहोस्"),
                secondaryIcon: "trash",
                secondaryKind: .danger,
                secondaryID: "home.delete.confirm",
                onSecondary: {
                    store.delete(target.id)
                    deleteTarget = nil
                })
        } else if showCameraBlocked {
            HomeMessageCard(
                text: T("The camera is switched off for this app.", "यो एपको लागि क्यामेरा बन्द छ।"),
                detail: T("Press \"Open Settings\", then switch Camera on and come back.",
                          "\"सेटिङ खोल्नुहोस्\" थिच्नुहोस्, क्यामेरा खोलिदिनुहोस् र फर्केर आउनुहोस्।"),
                primaryTitle: T("Open Settings", "सेटिङ खोल्नुहोस्"),
                primaryID: "home.settings.open",
                onPrimary: {
                    showCameraBlocked = false
                    CameraPicker.openSettings()
                },
                secondaryTitle: T("Not now", "अहिले होइन"),
                secondaryID: "home.settings.cancel",
                onSecondary: { showCameraBlocked = false })
        } else if let text = notice {
            HomeMessageCard(
                text: text,
                detail: noticeDetail,
                primaryTitle: T("OK", "हुन्छ"),
                primaryIcon: "checkmark",
                primaryID: "home.message.ok",
                onPrimary: { closeNotice() })
        }
    }

    // MARK: What the buttons do

    private func open(_ project: Project) {
        guard !isBusy else { return }
        router.open(project.id)
    }

    /// The OK button of a message. When a new video waits behind the message, it opens now.
    private func closeNotice() {
        notice = nil
        noticeDetail = nil
        if let id = pendingOpen {
            pendingOpen = nil
            router.open(id)
        }
    }

    private func startRecording() {
        guard !isBusy else { return }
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
        guard !isBusy else { return }
        isBusy = true
        // Fetching and copying can take minutes: the phone must not dim and lock in the middle.
        StayAwake.hold()
        let started = Date()
        Task { @MainActor in
            // Like the phone's own camera: what she records is kept in her gallery too.
            if !SampleSeeder.isUITest {
                _ = await PhotoSaver.save(videoAt: url)
            }
            let project = store.createProject()
            store.markImporting(project.id)
            let clips = await importer.importRecording(at: url, projectID: project.id)
            await HomeImportPacing.settle(since: started)
            finishNewProject(project, clips: clips, picked: 1,
                             failure: T("The video you recorded could not be opened. Please record it once more.",
                                        "खिचेको भिडियो खोल्न सकिएन। फेरि एकपटक खिच्नुहोस्।"),
                             failureDetail: nil)
        }
    }

    private func importPicked(_ items: [PhotosPickerItem]) {
        guard !isBusy else { return }
        isBusy = true
        // Fetching and copying can take minutes: the phone must not dim and lock in the middle.
        StayAwake.hold()
        let started = Date()
        let picked = items.count
        importTask = Task { @MainActor in
            let project = store.createProject()
            store.markImporting(project.id)
            importingProject = project
            // What has come in is stored on the way: if the phone closes the app in the middle of a
            // long import, the video opens next time with what had arrived. At most once in 3 seconds,
            // because every save makes the card behind the waiting page draw its picture again.
            var partial = project
            var storedAt = started
            let clips = await importer.importPicked(items, projectID: project.id, onEach: { clip in
                partial.clips.append(clip)
                if Date().timeIntervalSince(storedAt) >= 3 {
                    storedAt = Date()
                    store.save(partial)
                }
            })
            // After Stop the screen was already given back by `stopImport`: nothing is left to do here.
            guard !Task.isCancelled else { return }
            importTask = nil
            importingProject = nil
            await HomeImportPacing.settle(since: started)
            finishNewProject(project, clips: clips, picked: picked,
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
    /// What already came in is kept and opens; with nothing in it the new video is removed again.
    private func stopImport() {
        guard let task = importTask, let project = importingProject else { return }
        task.cancel()
        importTask = nil
        importingProject = nil
        let clips = importer.arrived
        if clips.isEmpty {
            isBusy = false
            StayAwake.letGo()
            store.markImporting(nil)
            store.delete(project.id)
        } else {
            finishNewProject(project, clips: clips, picked: clips.count, failure: "", failureDetail: nil)
        }
    }

    /// Fills the new project and opens it, or removes it again when nothing came in.
    /// When only some of the `picked` items came in, it first says how many are missing and why.
    private func finishNewProject(_ project: Project, clips: [Clip], picked: Int, failure: String,
                                  failureDetail: String?) {
        store.markImporting(nil)
        isBusy = false
        StayAwake.letGo()
        // With a phone that is almost full, that is the likely reason and not the internet or iCloud.
        let phoneFull = HomeImportWords.phoneIsAlmostFull
        guard !clips.isEmpty else {
            store.delete(project.id)
            Haptics.warning()
            notice = failure
            noticeDetail = phoneFull ? HomeImportWords.phoneFullHelp : failureDetail
            return
        }
        var filled = project
        filled.clips = clips
        store.save(filled)
        let missing = picked - clips.count
        guard missing > 0 else {
            router.open(filled.id)
            return
        }
        // Some could not be fetched (usually iCloud with no internet). Say so before the video opens.
        Haptics.warning()
        pendingOpen = filled.id
        notice = HomeImportWords.leftOut(missing: missing, picked: picked)
        noticeDetail = phoneFull ? HomeImportWords.phoneFullHelp : HomeImportWords.leftOutHelpOnHome(missing: missing)
    }
}

// MARK: - Shared with AddMediaSheet

/// The face of the two very large start buttons. A view and not a Button, because a PhotosPicker
/// takes a plain label; the record button wraps the same face in a Button.
struct HomeBigLabel: View {
    let title: String
    let icon: String
    let fill: Color
    let ink: Color

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 36, weight: .bold))
                .frame(width: 56)
            Text(title)
                .font(Theme.headFont)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .foregroundColor(ink)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, minHeight: 100)
        .background(fill)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// A message in the middle of the screen with one or two big answers. Used instead of the small
/// system alert: asking before a delete, and saying what went wrong.
struct HomeMessageCard: View {
    private let text: String
    private let detail: String?
    private let primaryTitle: String
    private let primaryIcon: String?
    private let primaryKind: BigButtonKind
    private let primaryID: String
    private let onPrimary: () -> Void
    private let secondaryTitle: String?
    private let secondaryIcon: String?
    private let secondaryKind: BigButtonKind
    private let secondaryID: String?
    private let onSecondary: (() -> Void)?

    init(text: String,
         detail: String? = nil,
         primaryTitle: String,
         primaryIcon: String? = nil,
         primaryKind: BigButtonKind = .primary,
         primaryID: String,
         onPrimary: @escaping () -> Void,
         secondaryTitle: String? = nil,
         secondaryIcon: String? = nil,
         secondaryKind: BigButtonKind = .secondary,
         secondaryID: String? = nil,
         onSecondary: (() -> Void)? = nil) {
        self.text = text
        self.detail = detail
        self.primaryTitle = primaryTitle
        self.primaryIcon = primaryIcon
        self.primaryKind = primaryKind
        self.primaryID = primaryID
        self.onPrimary = onPrimary
        self.secondaryTitle = secondaryTitle
        self.secondaryIcon = secondaryIcon
        self.secondaryKind = secondaryKind
        self.secondaryID = secondaryID
        self.onSecondary = onSecondary
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.74)
                .ignoresSafeArea()
                .onTapGesture { }
            VStack(spacing: 18) {
                Text(text)
                    .font(Theme.headFont)
                    .foregroundColor(Theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .font(Theme.bodyFont)
                        .foregroundColor(Theme.textDim)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                BigButton(primaryTitle, icon: primaryIcon, kind: primaryKind, id: primaryID, action: onPrimary)
                    .padding(.top, 4)
                if let secondaryTitle, let onSecondary {
                    BigButton(secondaryTitle, icon: secondaryIcon, kind: secondaryKind, id: secondaryID,
                              action: onSecondary)
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(20)
        }
    }
}

// MARK: - One saved video

private struct HomeProjectCard: View {
    let index: Int
    let project: Project
    let onOpen: () -> Void
    let onDelete: () -> Void
    /// How much room this video's own copies take on the phone, for example "1.4 GB". Empty until it is counted.
    @State private var sizeText = ""

    private var lengthText: String {
        if project.clips.isEmpty {
            return T("Nothing in it yet", "अहिले खाली छ")
        }
        return T("Length", "लम्बाइ") + " " + TimeText.clock(project.totalDuration)
    }

    private var piecesText: String {
        let count = project.clips.count
        if count == 1 {
            return T("1 piece", "1 टुक्रा")
        }
        return T("\(count) pieces", "\(count) टुक्रा")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // The picture and the name: pressing anywhere here opens the video.
            Button(action: {
                Haptics.tap()
                onOpen()
            }) {
                HStack(alignment: .center, spacing: 14) {
                    HomeProjectCover(project: project)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(project.name)
                            .font(Theme.headFont)
                            .foregroundColor(Theme.text)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        Text(lengthText)
                            .font(Theme.smallFont)
                            .foregroundColor(Theme.textDim)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(piecesText)
                            .font(Theme.smallFont)
                            .foregroundColor(Theme.textDim)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if !sizeText.isEmpty {
                            Text(T("Takes \(sizeText) on the phone", "फोनमा \(sizeText) ठाउँ लिएको छ"))
                                .font(Theme.smallFont)
                                .foregroundColor(Theme.textDim)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityIdentifier("home.project.\(index)")

            HStack(spacing: 12) {
                BigButton(T("Open", "खोल्नुहोस्"), icon: "play.fill", kind: .primary,
                          id: "home.project.\(index).open", action: onOpen)
                Button(action: {
                    Haptics.tap()
                    onDelete()
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "trash")
                            .font(.system(size: 22, weight: .bold))
                        Text(T("Delete", "मेट्नुहोस्"))
                            .font(Theme.buttonFont)
                            .lineLimit(1)
                    }
                    .foregroundColor(Theme.dangerText)
                    .padding(.horizontal, 16)
                    .frame(minHeight: Theme.minTap + 4)
                    .background(Theme.cardHi)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                }
                .buttonStyle(PressScaleStyle())
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("home.project.\(index).delete")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .task(id: project.modifiedAt) {
            await loadSize()
        }
    }

    /// Adds up the files of this video off the main thread: old cards are what fills the phone,
    /// and the card is the place to see it.
    @MainActor private func loadSize() async {
        let folder = ProjectStore.shared.folder(for: project.id)
        let bytes = await Task.detached(priority: .utility) { () -> Int64 in
            ProjectStore.bytes(in: folder)
        }.value
        if Task.isCancelled { return }
        sizeText = HomeProjectCard.roomText(bytes)
    }

    /// 1_400_000_000 -> "1.4 GB", 245_000_000 -> "245 MB". Under 1 MB there is nothing worth saying.
    /// Written by hand and not with ByteCountFormatter, which follows the phone's own language and
    /// can write the digits in another script: numbers stay 0-9 in this app.
    private static func roomText(_ bytes: Int64) -> String {
        let megabytes = Double(bytes) / 1_000_000
        if megabytes < 1 {
            return ""
        }
        if megabytes >= 1000 {
            return String(format: "%.1f GB", megabytes / 1000)
        }
        return String(format: "%.0f MB", megabytes)
    }
}

/// The cover picture of one saved video. Its own view so that each card loads its picture by
/// itself, and loads it again when the video was changed. The picture is kept beside the project
/// (`Thumbnailer.keptCover`), so the card comes up with it and an unchanged video is never built again.
private struct HomeProjectCover: View {
    let project: Project
    @State private var image: UIImage?

    private let side: CGFloat = 104

    @MainActor init(project: Project) {
        self.project = project
        _image = State(initialValue: Thumbnailer.keptCover(in: ProjectStore.shared.folder(for: project.id)))
    }

    var body: some View {
        Theme.cardHi
            .frame(width: side, height: side)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "video.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundColor(Theme.textDim)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .task(id: project.modifiedAt) {
                await loadCover()
            }
    }

    @MainActor private func loadCover() async {
        guard !project.clips.isEmpty else {
            image = nil
            return
        }
        // The cover that is showing was made after the last change: nothing to build.
        let home = ProjectStore.shared.folder(for: project.id)
        if image != nil, Thumbnailer.coverIsCurrent(in: home, since: project.modifiedAt) { return }
        // Changed since (or never made): the old cover stays on the card until the new one is ready.
        let folder = ProjectStore.shared.mediaFolder(for: project.id)
        let time = min(0.5, project.totalDuration * 0.25)
        let picture = await Thumbnailer.projectFrame(project: project, mediaFolder: folder, at: time, shortSide: 240)
        if Task.isCancelled { return }
        if let picture {
            image = picture
            Thumbnailer.keepCover(picture, in: home)
        }
    }
}
