import SwiftUI
import UIKit
import Combine
import CryptoKit
import AVFoundation

// Saving the finished video with one tap. The screen starts making the video in the best quality as
// soon as it appears, puts it into Photos, then says where it is and offers to show it or send it.
// One full-screen view. Nothing here changes the project.
//
// A video that is already in her gallery is not made or added a second time: pressing "Save video"
// again on an unchanged video goes straight to the finished page, where Share is.
// A finished file that Photos has not taken yet (she said no, then allowed it in Settings, and the
// phone closed the app on the way) is not made a second time either: only Photos is asked again.
// When the phone is locked or another app is opened in the middle, the work starts again by itself.

private enum ExportStep {
    case working, done, failed
}

/// Where the finished video is, as far as the Photos app goes.
private enum ExportPhotosState {
    /// It is in Photos.
    case saved
    /// This app is not allowed to add to Photos: the person said no, or a rule on the phone does.
    case refused
    /// Adding is allowed, but Photos did not take the file.
    case failed
    /// Photos was never asked (the automated test). The file is in the app only.
    case appOnly
}

private enum ExportOutcome {
    case finished(url: URL, photos: ExportPhotosState, seconds: Double)
    case stopped
    case failed(message: String, detail: String)
}

/// A video that went into Photos while the app was open: the project as it was, the file, the length.
private struct ExportMemory {
    let project: Project
    let url: URL
    let seconds: Double
}

@MainActor
struct ExportFlowView: View {
    @ObservedObject var vm: EditorViewModel
    /// Back to the editor: Cancel, and Back on the page that says it did not work.
    private let onClose: () -> Void
    /// "Finished" on the saved page: she is done with this video.
    private let onFinished: () -> Void

    /// The videos saved to Photos since the app was opened, by project.
    private static var savedThisSitting: [UUID: ExportMemory] = [:]
    /// UserDefaults: for each project a fingerprint of the video that is in Photos, so that the next
    /// day the same video is not added to her gallery a second time.
    private static let recordKey = "export.savedVideos"

    @State private var step: ExportStep = .working
    /// What is being made now or was made last: the video itself (.high) or the smaller copy (.small).
    @State private var quality: ExportQuality = .high
    /// The video is started by itself when the screen appears, once.
    @State private var didStart = false
    @State private var progress: Double = 0
    @State private var exportTask: Task<Void, Never>?
    /// Cancel was pressed and the work is winding down.
    @State private var isStopping = false
    /// The file is made and is on its way into Photos.
    @State private var isFinishing = false
    /// The app went to the background while the video was being made.
    @State private var leftApp = false
    /// The finished video, best quality.
    @State private var mainURL: URL?
    @State private var photos: ExportPhotosState = .appOnly
    @State private var finishedSeconds: Double = 0
    /// The smaller copy for sending, when one was made.
    @State private var smallURL: URL?
    @State private var smallInPhotos = false
    /// "Try again" on the finished page is asking Photos once more.
    @State private var isSavingAgain = false
    /// Photos was asked once more and still said no.
    @State private var stillRefused = false
    /// "See it in Photos" could not open the Photos app.
    @State private var photosAppDidNotOpen = false
    @State private var failText = ""
    @State private var failDetail = ""
    /// The project as it was when the video itself was made, for remembering it once it is in Photos.
    @State private var exportedProject: Project?
    /// The work failed while the app was away: it starts again the moment she is back.
    @State private var retryWhenBack = false
    /// The work that runs now was started again by itself after the app had been away.
    @State private var startedAgain = false
    /// The least free room seen while the video was being made, in bytes. The half-made file is
    /// removed when the work fails, so asking afterwards would no longer show that the phone was full.
    @State private var lowestFree: Int = Int.max
    /// The short tune that calls her back when a real save is finished.
    @State private var chime: AVAudioPlayer?
    /// Paper is falling over the page right now: for about four seconds after a new video is saved.
    @State private var celebrating: Bool = false
    /// A new video was made and saved while this screen was open: the page says one line of praise.
    @State private var justMade: Bool = false
    /// The tick has popped in. It does that once, when the finished page first shows.
    @State private var tickShown: Bool = false

    init(vm: EditorViewModel, onClose: @escaping () -> Void, onFinished: @escaping () -> Void) {
        self.vm = vm
        self.onClose = onClose
        self.onFinished = onFinished
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            stepView
            // Decoration over the whole page. It takes no touches, so every button under it works.
            if celebrating {
                CelebrationView()
            }
        }
        .onAppear {
            // One tap: "Save video" in the editor was the only press. The video is made at once,
            // unless this very video is in her gallery already.
            if !didStart {
                didStart = true
                if !showAlreadySaved() {
                    startExport(.high)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            if step == .working { leftApp = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            // Back after the lock button or another app stopped the work: it simply runs again.
            if retryWhenBack {
                retryWhenBack = false
                if step == .failed && exportTask == nil {
                    startExport(quality, again: true)
                }
            }
            // Back from the Settings app: when adding to Photos is allowed now, do it without another press.
            if step == .done && photos == .refused && !PhotoSaver.isRefused() {
                saveAgain()
            }
        }
        .onDisappear {
            // The task still runs to its end after this and lets the screen sleep again there.
            exportTask?.cancel()
        }
    }

    @ViewBuilder private var stepView: some View {
        switch step {
        case .working:
            workingStep
        case .done:
            doneStep
        case .failed:
            failedStep
        }
    }

    // MARK: Step 1, working

    private var percent: Int {
        Int((min(max(progress, 0), 1) * 100).rounded())
    }

    private var workingStep: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 12)
            Text(T("Saving your video", "भिडियो सेभ हुँदैछ"))
                .font(Theme.titleFont)
                .foregroundColor(Theme.text)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Text(verbatim: "\(percent)%")
                .font(Font.system(size: 84, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundColor(Theme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityIdentifier("export.percent")
            ProgressView(value: min(max(progress, 0), 1))
                .progressViewStyle(.linear)
                .tint(Theme.accent)
                .scaleEffect(x: 1, y: 3, anchor: .center)
                .padding(.horizontal, 12)
            Text(T("Please keep the app open", "कृपया एप खुलै राख्नुहोस्"))
                .font(Theme.headFont)
                .foregroundColor(Theme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(startedAgain
                 ? T("The app was closed for a moment, so I am starting again.",
                     "एप एकछिन बन्द भएकोले फेरि सुरुबाट गर्दैछु।")
                 : T("This can take a few minutes.", "केही मिनेट लाग्न सक्छ।"))
                .font(Theme.bodyFont)
                .foregroundColor(Theme.textDim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            workingFooter
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var workingFooter: some View {
        if isStopping {
            waitLine(T("Stopping...", "रोकिँदैछ..."))
        } else if isFinishing {
            waitLine(T("Putting it in Photos...", "ग्यालरीमा राख्दैछु..."))
        } else {
            BigButton(T("Cancel", "रोक्नुहोस्"), icon: "xmark", kind: .secondary, id: "export.cancel") {
                cancelExport()
            }
        }
    }

    private func waitLine(_ text: String) -> some View {
        Text(text)
            .font(Theme.buttonFont)
            .foregroundColor(Theme.textDim)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4)
    }

    // MARK: Step 2, finished

    /// The last thing made was the smaller copy, and the video itself is already done.
    private var isExtraCopy: Bool {
        quality == .small && mainURL != nil
    }

    /// The smaller copy is offered once the video itself is where it should be, and only until one is made.
    private var offersSmallCopy: Bool {
        smallURL == nil && (photos == .saved || photos == .appOnly)
    }

    private var doneTitle: String {
        switch photos {
        case .saved, .appOnly:
            return T("Your video is in Photos", "तपाईंको भिडियो ग्यालरीमा सेभ भयो")
        case .refused, .failed:
            return T("Your video is ready", "तपाईंको भिडियो तयार भयो")
        }
    }

    /// The line under the title. Empty when the title says it all.
    private var doneLine: String {
        switch photos {
        case .saved:
            if photosAppDidNotOpen {
                return T("Open the Photos app on your phone to see it.",
                         "हेर्नका लागि फोनको \"Photos\" एप खोल्नुहोस्।")
            }
            return ""
        case .appOnly:
            return T("Saved in the app. Press Share to send it.",
                     "एपभित्र सेभ भयो। अरूलाई दिन \"पठाउनुहोस्\" थिच्नुहोस्।")
        case .refused:
            return T("I am not allowed to put it into Photos yet.",
                     "मलाई यो भिडियो ग्यालरीमा राख्ने अनुमति अझै छैन।")
        case .failed:
            // Photos is being asked right now: the words about a failure wait for its answer.
            if isSavingAgain { return "" }
            if ExportFlowView.phoneIsAlmostFull() {
                return T("The phone is almost full, so I could not put it into Photos. Delete some old photos or videos, then press Try again.",
                         "फोनमा ठाउँ कम भएकोले ग्यालरीमा राख्न सकिएन। केही पुराना फोटो वा भिडियो हटाउनुहोस्, अनि \"फेरि गर्नुहोस्\" थिच्नुहोस्।")
            }
            return T("I could not put it into Photos. Press Try again, or press Share to send it.",
                     "ग्यालरीमा राख्न सकिएन। \"फेरि गर्नुहोस्\" थिच्नुहोस्, वा अरूलाई दिन \"पठाउनुहोस्\" थिच्नुहोस्।")
        }
    }

    /// What to do when Photos is not allowed, in small words under the line.
    private var refusedHelp: String {
        if stillRefused {
            return T("It is still not allowed. Press the green button and allow it in Settings first.",
                     "अझै अनुमति छैन। पहिले हरियो बटन थिचेर सेटिङमा अनुमति दिनुहोस्।")
        }
        return T("Press the green button. In Settings press \"Photos\", then \"Add Photos Only\". Then come back here. If this page is gone, press \"Save video\" once more.",
                 "हरियो बटन थिच्नुहोस्। सेटिङमा \"Photos\" थिच्नुहोस्, अनि \"Add Photos Only\" छान्नुहोस्। त्यसपछि यहाँ फर्कनुहोस्। यो पाना हराएको भए \"सेभ गर्नुहोस्\" फेरि एकपटक थिच्नुहोस्।")
    }

    private var smallCopyLine: String {
        if smallInPhotos {
            return T("A smaller copy is in Photos too", "सानो कपी पनि ग्यालरीमा सेभ भयो")
        }
        return T("A smaller copy is ready. Press Share to send it.",
                 "सानो कपी तयार भयो। अरूलाई दिन \"पठाउनुहोस्\" थिच्नुहोस्।")
    }

    private var doneLineColor: Color {
        (photos == .refused || photos == .failed) ? Theme.text : Theme.textDim
    }

    /// "Try again" is the main thing to press when nothing but a retry can help.
    private var saveAgainKind: BigButtonKind {
        photos == .failed ? .good : .secondary
    }

    /// Green means "done" everywhere in the app, so "Finished" is green once the video is where it
    /// belongs. While Photos still has to be allowed or tried again, that other button is the green one
    /// (the help text says "press the green button"), and "Finished" stays grey beside it.
    private var finishedKind: BigButtonKind {
        (photos == .refused || photos == .failed) ? .secondary : .good
    }

    private var doneStep: some View {
        ExportPage(top: {
            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(Theme.good).frame(width: 104, height: 104)
                    Image(systemName: "checkmark")
                        .font(.system(size: 52, weight: .bold))
                        .foregroundColor(Theme.onAccent)
                }
                // The tick pops in once, when the page first shows. Scaling moves nothing else.
                .scaleEffect(tickShown ? 1 : 0.4)
                .animation(.spring(response: 0.45, dampingFraction: 0.55), value: tickShown)
                .onAppear { tickShown = true }
                .padding(.top, 8)
                if justMade {
                    // One warm line, only when a new video was made and saved just now.
                    Text(T("Well done! It looks lovely.", "बधाई छ! भिडियो राम्रो बन्यो।"))
                        .font(Theme.headFont)
                        .foregroundColor(Theme.accent)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("export.praise")
                }
                Text(doneTitle)
                    .font(Theme.titleFont)
                    .foregroundColor(Theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("export.success")
                if !doneLine.isEmpty {
                    Text(doneLine)
                        .font(Theme.bodyFont)
                        .foregroundColor(doneLineColor)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if photos == .refused {
                    Text(refusedHelp)
                        .font(Theme.smallFont)
                        .foregroundColor(Theme.textDim)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(T("Length", "लम्बाइ") + ": " + TimeText.clock(finishedSeconds))
                    .font(Theme.headFont)
                    .foregroundColor(Theme.text)
                    .multilineTextAlignment(.center)
                if smallURL != nil {
                    Text(smallCopyLine)
                        .font(Theme.bodyFont)
                        .foregroundColor(Theme.good)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("export.smallDone")
                }
            }
            .frame(maxWidth: .infinity)
        }, bottom: {
            if photos == .refused {
                BigButton(T("Allow it in Settings", "सेटिङमा अनुमति दिनुहोस्"), icon: "gear", kind: .good,
                          id: "export.settings") {
                    openSettings()
                }
            }
            if photos == .refused || photos == .failed {
                if isSavingAgain {
                    waitLine(T("Putting it in Photos...", "ग्यालरीमा राख्दैछु..."))
                } else {
                    BigButton(T("Try again", "फेरि गर्नुहोस्"), icon: "square.and.arrow.down", kind: saveAgainKind,
                              id: "export.saveAgain") {
                        saveAgain()
                    }
                }
            }
            // Gone again once it could not open Photos: the line under the title then says where to look.
            if photos == .saved, !photosAppDidNotOpen, let photosApp = URL(string: "photos-redirect://") {
                BigButton(T("See it in Photos", "ग्यालरीमा हेर्नुहोस्"), icon: "photo.on.rectangle", kind: .secondary,
                          id: "export.openPhotos") {
                    openPhotosApp(photosApp)
                }
            }
            if let url = smallURL ?? mainURL {
                ShareLink(item: url) {
                    HStack(spacing: 12) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 26, weight: .bold))
                        Text(T("Share", "पठाउनुहोस्"))
                            .font(Theme.buttonFont)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundColor(Theme.onAccent)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: Theme.minTap + 4)
                    .background(Theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityIdentifier("export.share")
            }
            BigButton(T("Finished", "सकियो"), icon: "checkmark", kind: finishedKind, id: "export.done") {
                onFinished()
            }
            if offersSmallCopy {
                ExportQuietButton(title: T("Make a smaller copy for sending", "पठाउनका लागि सानो कपी बनाउनुहोस्"),
                                  icon: "square.on.square",
                                  id: "export.small",
                                  action: { startExport(.small) })
            }
        })
    }

    // MARK: When it did not work

    private var failedStep: some View {
        ExportPage(top: {
            VStack(spacing: 18) {
                ZStack {
                    Circle().fill(Theme.danger).frame(width: 104, height: 104)
                    Image(systemName: "xmark")
                        .font(.system(size: 50, weight: .bold))
                        .foregroundColor(Theme.onAccent)
                }
                .padding(.top, 20)
                Text(isExtraCopy
                     ? T("The smaller copy was not made", "सानो कपी बनेन")
                     : T("The video was not saved", "भिडियो सेभ भएन"))
                    .font(Theme.titleFont)
                    .foregroundColor(Theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(failText)
                    .font(Theme.bodyFont)
                    .foregroundColor(Theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("export.failed")
                if isExtraCopy && photos == .saved {
                    Text(T("Your video itself is safe in Photos.", "तपाईंको भिडियो भने ग्यालरीमा सुरक्षित छ।"))
                        .font(Theme.bodyFont)
                        .foregroundColor(Theme.textDim)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !failDetail.isEmpty {
                    Text(failDetail)
                        .font(Theme.smallFont)
                        .foregroundColor(Theme.textDim)
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity)
        }, bottom: {
            BigButton(T("Try again", "फेरि गर्नुहोस्"), icon: "square.and.arrow.down", kind: .primary,
                      id: "export.retry") {
                startExport(quality)
            }
            BigButton(T("Back", "फर्कनुहोस्"), icon: "chevron.left", kind: .secondary, id: "export.close") {
                leaveFailure()
            }
        })
    }

    /// "Back" on the failure page. When only the smaller copy failed, the video itself is done:
    /// go back to the page that says so. Otherwise back to the editor.
    private func leaveFailure() {
        if isExtraCopy {
            step = .done
        } else {
            onClose()
        }
    }

    // MARK: The work

    /// Starts making the video itself (.high) or, when that is done, the smaller copy of it (.small).
    /// `again` is true when the work starts by itself after the app had been away.
    private func startExport(_ wanted: ExportQuality, again: Bool = false) {
        guard exportTask == nil else { return }
        vm.pause()
        let project = vm.project
        let folder = vm.mediaFolder
        // Room on the phone is checked before the wait, not found out after it. About 1.3 MB for
        // each second at 1080p and 0.7 MB at 720p, plus 200 MB to spare. This comes before a new
        // place is asked from the store, which removes the last finished file.
        let length = project.totalDuration
        let wholeLength: Double = length.isFinite ? min(max(length, 0), 86_400) : 0
        let rate: Double = wanted == .high ? 1_300_000 : 700_000
        let needed = Int64(wholeLength * rate) + 200_000_000
        if let room = ExportFlowView.roomForNewFile(), room < needed {
            quality = wanted
            isStopping = false
            isFinishing = false
            failText = fullPhoneText
            failDetail = ""
            step = .failed
            Haptics.warning()
            return
        }
        // The smaller copy goes beside the finished video. Asking the store for a new place would
        // remove the finished video, which Share and "Try again" may still need.
        let isCopy = wanted == .small && mainURL != nil
        // This very video is in her gallery already and only its file is gone (the phone cleared it,
        // or another video was saved since). The file is made again for Share, with no second copy.
        let alreadyInPhotos = wanted == .high && ExportFlowView.isInPhotosAlready(project)
        let url: URL
        if wanted == .small, let first = mainURL {
            url = ExportFlowView.smallCopyURL(beside: first)
        } else {
            url = ProjectStore.shared.newExportURL(for: project)
        }
        quality = wanted
        progress = 0
        isStopping = false
        isFinishing = false
        leftApp = false
        startedAgain = again
        lowestFree = ExportFlowView.freeBytes() ?? Int.max
        step = .working
        StayAwake.hold()
        exportTask = Task { @MainActor in
            let outcome = await runExport(project: project, folder: folder, quality: wanted, url: url,
                                          alreadyInPhotos: alreadyInPhotos)
            // Every way out passes here, so the screen may always sleep again.
            StayAwake.letGo()
            exportTask = nil
            isStopping = false
            isFinishing = false
            switch outcome {
            case .stopped:
                if isCopy {
                    // Only the extra copy was stopped. The video itself is done: back to that page.
                    step = .done
                } else {
                    // Say it, with "Try again" and "Back": a stray touch on the only button of the
                    // waiting page must not look as if the video had been saved.
                    failText = T("You pressed Cancel, so the video was not saved.",
                                 "तपाईंले \"रोक्नुहोस्\" थिच्नुभयो, त्यसैले भिडियो सेभ भएन।")
                    failDetail = ""
                    step = .failed
                    // Nobody pressed Cancel (this task was not cancelled): the phone ended the work
                    // while the app was away.
                    if leftApp && !Task.isCancelled {
                        startAgainAfterAbsence(wanted)
                    }
                }
            case .finished(let fileURL, let result, let seconds):
                if isCopy {
                    smallURL = fileURL
                    smallInPhotos = (result == .saved)
                } else {
                    mainURL = fileURL
                    photos = result
                    finishedSeconds = seconds
                    exportedProject = project
                    // A file that Photos did not take is remembered too, as "not in Photos yet":
                    // the next "Save video" on the unchanged video then only asks Photos again.
                    if result != .appOnly {
                        ExportFlowView.remember(project, url: fileURL, seconds: seconds,
                                                inPhotos: result == .saved)
                    }
                }
                step = .done
                Haptics.success()
                if !isCopy {
                    // A short happy tune calls her back to the phone. Only for the video itself, and
                    // never in the automated walk-through: that one also runs on her own phone and
                    // must stay silent.
                    if !SampleSeeder.isUITest, let tune = BuiltInSounds.url(forID: "tada"),
                       let ring = try? AVAudioPlayer(contentsOf: tune) {
                        ring.volume = 0.8
                        ring.play()
                        chime = ring
                    }
                    // Paper and praise at the same moment, but only when the new video is where it
                    // belongs. When Photos did not take it, the page asks her to do something first,
                    // and falling paper would draw her eye away from that.
                    if result == .saved || result == .appOnly {
                        celebrate()
                    }
                }
            case .failed(let message, let detail):
                failText = message
                failDetail = detail
                step = .failed
                if leftApp && !Task.isCancelled {
                    // The lock button, a call or another app: nothing was her fault. The failure
                    // page stays for real faults and for Cancel. (A cancelled task means this
                    // screen is gone: nothing is started for nobody.)
                    startAgainAfterAbsence(wanted)
                } else {
                    Haptics.warning()
                }
            }
        }
    }

    /// The moment a new video is saved: coloured paper falls once over the page, and the page says
    /// one line of praise. The paper is taken off the page again after four seconds, so that nothing
    /// keeps moving over the buttons (the automated walk-through presses them too).
    private func celebrate() {
        justMade = true
        celebrating = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            celebrating = false
        }
    }

    /// The work ended because the app was away. It starts again at once when she is already back,
    /// otherwise the moment she comes back. Each restart clears `leftApp`, so one absence gives one
    /// restart and a fault that has another cause still reaches the failure page.
    private func startAgainAfterAbsence(_ wanted: ExportQuality) {
        if UIApplication.shared.applicationState == .active {
            startExport(wanted, again: true)
        } else {
            retryWhenBack = true
        }
    }

    private static func smallCopyURL(beside first: URL) -> URL {
        let name = first.deletingPathExtension().lastPathComponent + "-small.mp4"
        return first.deletingLastPathComponent().appendingPathComponent(name)
    }

    private func cancelExport() {
        guard let task = exportTask, !isFinishing else { return }
        isStopping = true
        task.cancel()
    }

    private func runExport(project: Project, folder: URL, quality: ExportQuality, url: URL,
                           alreadyInPhotos: Bool) async -> ExportOutcome {
        do {
            // The smaller copy is made from the finished file when that is still on the phone:
            // nothing of the video is read or drawn a second time, so the wait is short.
            var copied = false
            if quality == .small, let finished = mainURL,
               FileManager.default.fileExists(atPath: finished.path) {
                do {
                    try await VideoExporter.shrink(fileAt: finished, to: url, progress: { value in
                        noteProgress(value)
                    })
                    copied = true
                } catch let error as EngineError {
                    // The finished file could not be read: the copy is made from the video's own
                    // pieces instead, as before. Every other fault is handled below.
                    if case .missingMedia = error {
                        copied = false
                    } else {
                        throw error
                    }
                }
            }
            if !copied {
                try await VideoExporter.export(project: project, mediaFolder: folder, quality: quality, to: url,
                                               progress: { value in
                    noteProgress(value)
                })
            }
        } catch is CancellationError {
            return .stopped
        } catch let error as EngineError {
            switch error {
            case .cancelled:
                return .stopped
            case .emptyProject:
                return .failed(message: T("There is nothing in this video yet. Press Back and add a video or photo.",
                                          "यो भिडियोमा अहिले केही छैन। \"फर्कनुहोस्\" थिचेर भिडियो वा फोटो थप्नुहोस्।"),
                               detail: "")
            case .missingMedia:
                return .failed(message: T("One of the videos or photos in this video could not be found. It shows as an empty grey box in the row of pictures. Press Back, tap that box, press Delete, then save again.",
                                          "यो भिडियोभित्रको एउटा भिडियो वा फोटो भेटिएन। तस्बिरहरूको लहरमा त्यो खाली खैरो बाकसजस्तो देखिन्छ। \"फर्कनुहोस्\" थिचेर त्यो बाकस छान्नुहोस्, \"मेट्नुहोस्\" थिच्नुहोस्, अनि फेरि सेभ गर्नुहोस्।"),
                               detail: "")
            case .exportFailed(let reason):
                if Task.isCancelled { return .stopped }
                return .failed(message: plainFailure(), detail: reason)
            }
        } catch {
            if Task.isCancelled { return .stopped }
            return .failed(message: plainFailure(), detail: error.localizedDescription)
        }

        if Task.isCancelled {
            try? FileManager.default.removeItem(at: url)
            return .stopped
        }

        // The file is made. From here on Cancel is gone: only Photos is left.
        isFinishing = true
        progress = 1
        let measured = await MediaProbe.duration(of: url)
        let seconds = measured > 0.05 ? measured : project.totalDuration
        if alreadyInPhotos {
            return .finished(url: url, photos: .saved, seconds: seconds)
        }
        let result = await putIntoPhotos(url)
        return .finished(url: url, photos: result, seconds: seconds)
    }

    /// Called about five times a second while a file is being made: the percent on screen, and the
    /// least free room seen on the way.
    private func noteProgress(_ value: Double) {
        progress = value
        if let free = ExportFlowView.freeBytes() {
            lowestFree = min(lowestFree, free)
        }
    }

    // MARK: A video that is in Photos already

    /// The finished page at once, with no wait and no second copy in her gallery, when this very
    /// video was made before and its file is still on the phone. False when it has to be made.
    /// A file that Photos has not taken yet (she allowed it in Settings since, or Photos failed) is
    /// shown the same way and Photos is asked again by itself: nothing is made a second time.
    private func showAlreadySaved() -> Bool {
        let project = vm.project
        var found: (url: URL, seconds: Double)?
        // The file is made, but it is not in Photos yet.
        var waiting = false
        if let kept = ExportFlowView.savedThisSitting[project.id],
           ExportFlowView.sameVideo(kept.project, project) {
            found = (url: kept.url, seconds: kept.seconds)
        } else if let earlier = ExportFlowView.record(for: project.id),
                  let mark = ExportFlowView.fingerprint(of: project), earlier.mark == mark {
            let file = ExportFlowView.finishedFolder.appendingPathComponent(earlier.file)
            found = (url: file, seconds: earlier.seconds)
            waiting = !earlier.inPhotos
        }
        guard let hit = found, FileManager.default.fileExists(atPath: hit.url.path) else { return false }
        vm.pause()
        quality = .high
        mainURL = hit.url
        finishedSeconds = hit.seconds > 0.05 ? hit.seconds : project.totalDuration
        let refused = PhotoSaver.isRefused()
        if waiting {
            photos = refused ? .refused : .failed
        } else {
            photos = .saved
        }
        exportedProject = project
        step = .done
        if waiting && !refused {
            saveAgain()
        }
        return true
    }

    /// True when exactly this video went into Photos before, in this sitting or on an earlier day.
    private static func isInPhotosAlready(_ project: Project) -> Bool {
        if let kept = savedThisSitting[project.id], sameVideo(kept.project, project) { return true }
        if let earlier = ExportFlowView.record(for: project.id),
           let mark = ExportFlowView.fingerprint(of: project) {
            return earlier.mark == mark && earlier.inPhotos
        }
        return false
    }

    /// The same video: everything equal but the time it was last stored.
    private static func sameVideo(_ a: Project, _ b: Project) -> Bool {
        var first = a
        first.modifiedAt = b.modifiedAt
        return first == b
    }

    /// A short fingerprint of everything in the project but the time it was last stored.
    private static func fingerprint(of project: Project) -> String? {
        var plain = project
        plain.modifiedAt = Date(timeIntervalSinceReferenceDate: 0)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(plain) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Where ProjectStore.newExportURL puts the finished files.
    private static var finishedFolder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Finished", isDirectory: true)
    }

    /// What is written down about the last finished file of a video. `inPhotos` is false while the
    /// file is made but Photos has not taken it. Entries written before version 1.3 have no such
    /// field: they were only written once the video was in Photos, so they count as saved.
    private static func record(for id: UUID) -> (mark: String, file: String, seconds: Double, inPhotos: Bool)? {
        guard let all = UserDefaults.standard.dictionary(forKey: recordKey),
              let entry = all[id.uuidString] as? [String: Any],
              let mark = entry["mark"] as? String,
              let file = entry["file"] as? String else { return nil }
        let seconds = (entry["seconds"] as? Double) ?? 0
        let inPhotos = (entry["inPhotos"] as? Bool) ?? true
        return (mark: mark, file: file, seconds: seconds, inPhotos: inPhotos)
    }

    /// Call when the video itself is in Photos, or with `inPhotos: false` when its file is made but
    /// Photos has not taken it yet.
    private static func remember(_ project: Project, url: URL, seconds: Double, inPhotos: Bool = true) {
        if inPhotos {
            savedThisSitting[project.id] = ExportMemory(project: project, url: url, seconds: seconds)
        }
        guard let mark = fingerprint(of: project) else { return }
        // Videos she deleted since are dropped, so the list stays as short as "My videos".
        let live = Set(ProjectStore.shared.projects.map { $0.id.uuidString })
        var all: [String: Any] = (UserDefaults.standard.dictionary(forKey: recordKey) ?? [:])
            .filter { live.contains($0.key) }
        let entry: [String: Any] = ["mark": mark, "file": url.lastPathComponent, "seconds": seconds,
                                    "inPhotos": inPhotos]
        all[project.id.uuidString] = entry
        UserDefaults.standard.set(all, forKey: recordKey)
    }

    /// Puts a finished file into Photos and says how that went.
    private func putIntoPhotos(_ url: URL) async -> ExportPhotosState {
        // The automated test cannot answer the system's permission question, so it never asks Photos.
        if SampleSeeder.isUITest { return .appOnly }
        let saved = await PhotoSaver.save(videoAt: url)
        if saved { return .saved }
        return PhotoSaver.isRefused() ? .refused : .failed
    }

    /// "Try again" on the finished page: Photos is asked once more for the file that is already made.
    /// Nothing is made again.
    private func saveAgain() {
        guard !SampleSeeder.isUITest, !isSavingAgain, exportTask == nil, let url = mainURL else { return }
        isSavingAgain = true
        Task { @MainActor in
            let result = await putIntoPhotos(url)
            isSavingAgain = false
            stillRefused = (result == .refused)
            photos = result
            if result == .saved {
                if let project = exportedProject {
                    ExportFlowView.remember(project, url: url, seconds: finishedSeconds)
                }
                Haptics.success()
            } else {
                Haptics.warning()
            }
        }
    }

    private func openPhotosApp(_ url: URL) {
        UIApplication.shared.open(url, options: [:], completionHandler: { opened in
            Task { @MainActor in
                // Nothing answered: say where to look, so the button is never a dead end.
                if !opened { photosAppDidNotOpen = true }
            }
        })
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    /// Why saving failed, in words a person can act on.
    private func plainFailure() -> String {
        if leftApp {
            return T("Saving stopped because the app was closed. Keep the app open and press Try again.",
                     "एप बन्द भएकोले सेभ रोकियो। एप खुलै राखेर \"फेरि गर्नुहोस्\" थिच्नुहोस्।")
        }
        // The room ran out during the work. The half-made file is gone by now, so the phone alone
        // would no longer say so: the lowest value seen on the way is asked as well.
        if lowestFree < 300_000_000 || ExportFlowView.phoneIsAlmostFull() {
            return fullPhoneText
        }
        return T("Something went wrong while saving. Press Try again.",
                 "सेभ गर्दा केही गडबड भयो। \"फेरि गर्नुहोस्\" थिच्नुहोस्।")
    }

    /// The sentence for a phone with too little room, before the wait and after a failure.
    private var fullPhoneText: String {
        T("The phone is almost full. Delete some old photos or videos, then press Try again.",
          "फोनमा ठाउँ कम छ। केही पुराना फोटो वा भिडियो हटाउनुहोस्, अनि \"फेरि गर्नुहोस्\" थिच्नुहोस्।")
    }

    /// Free room on the phone right now, in bytes. Nil when the phone does not say.
    private static func freeBytes() -> Int? {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacity
    }

    /// Room the phone can give to a new file, in bytes: this counts what the phone can clear by
    /// itself. Nil when the phone does not say, and then nothing is refused before the work.
    private static func roomForNewFile() -> Int64? {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey,
                                                         .volumeAvailableCapacityKey])
        let generous: Int64 = values?.volumeAvailableCapacityForImportantUsage ?? 0
        let plain = Int64(values?.volumeAvailableCapacity ?? 0)
        // The first value is 0 on some systems although there is room: the larger of the two counts.
        let room = max(generous, plain)
        return room > 0 ? room : nil
    }

    private static func phoneIsAlmostFull() -> Bool {
        guard let free = freeBytes() else { return false }
        return free < 300_000_000
    }
}

/// The frame of the steps that can grow tall: the words scroll, the big buttons stay at the bottom.
private struct ExportPage<Top: View, Bottom: View>: View {
    private let top: Top
    private let bottom: Bottom

    init(@ViewBuilder top: () -> Top, @ViewBuilder bottom: () -> Bottom) {
        self.top = top()
        self.bottom = bottom()
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                top
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            VStack(spacing: 14) {
                bottom
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A quiet button for something extra: no loud colour, a thin outline, still a full 60 points tall.
private struct ExportQuietButton: View {
    let title: String
    let icon: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                Text(title)
                    .font(Theme.bodyFont)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .foregroundColor(Theme.textDim)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .stroke(Theme.cardHi, lineWidth: 2)
            )
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier(id)
    }
}
