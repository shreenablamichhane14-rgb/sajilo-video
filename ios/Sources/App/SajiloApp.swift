import SwiftUI
import UIKit

@main
struct SajiloApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var store = ProjectStore.shared
    @StateObject private var router = AppRouter()

    init() {
        // The part of a slider that is still to come: the system draws it almost as dark as the screen.
        UISlider.appearance().maximumTrackTintColor = UIColor(white: 0.45, alpha: 1)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(store)
                .environmentObject(router)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

/// Which screen is showing: the home screen, or the editor for one project.
@MainActor
final class AppRouter: ObservableObject {
    @Published var openProjectID: UUID?

    func open(_ id: UUID) { openProjectID = id }
    func closeEditor() { openProjectID = nil }
}

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: ProjectStore
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if settings.needsWelcome {
                // Once, before anything else: which language she reads. Never in the automated test.
                WelcomeView()
            } else if let id = router.openProjectID, let project = store.project(id: id) {
                EditorScreen(project: project)
                    .id(id)
            } else {
                HomeView()
            }
        }
        // A new language redraws everything (the language is chosen on the welcome page and on the home screen only).
        .id(settings.language)
        .task {
            SampleSeeder.keepAwakeIfAsked()
            await SampleSeeder.seedIfAsked()
        }
    }
}

/// For the automated smoke test: launched with `-uiTestSample YES` the app starts with exactly one
/// project, "Sample", made of the three small test files that ship in the bundle.
enum SampleSeeder {
    static var isUITest: Bool { CommandLine.arguments.contains("-uiTestSample") }

    @MainActor
    static func seedIfAsked() async {
        guard isUITest else { return }
        keepAwake()
        let store = ProjectStore.shared
        // In test mode the store holds only the test's own projects (see ProjectStore.loadAll), so this
        // can never remove a real video.
        store.deleteAll()
        var project = store.createProject()
        project.name = "Sample"
        project.isSample = true
        let folder = store.mediaFolder(for: project.id)
        var clips: [Clip] = []
        let samples: [(String, String)] = [("sample_landscape", "mp4"), ("sample_portrait", "mov"), ("sample_photo", "jpg")]
        for (name, ext) in samples {
            guard let source = Bundle.main.url(forResource: name, withExtension: ext) else { continue }
            let file = store.newMediaFile(for: project.id, ext: ext)
            do {
                try FileManager.default.copyItem(at: source, to: file.url)
                if ext == "jpg" {
                    clips.append(try MediaProbe.photoClip(fileName: file.fileName, mediaFolder: folder))
                } else {
                    clips.append(try await MediaProbe.videoClip(fileName: file.fileName, mediaFolder: folder))
                }
            } catch {
                continue
            }
        }
        project.clips = clips
        store.save(project)
    }

    /// Launched with `-keepAwake` (by tools/phone_test.py, between two test runs on a real phone) this is
    /// the normal app with the person's own videos; only the screen does not lock while it is in front,
    /// so the next test run needs nobody to unlock the phone.
    @MainActor
    static func keepAwakeIfAsked() {
        if CommandLine.arguments.contains("-keepAwake") {
            keepAwake()
        }
    }

    private static var awakeTimer: Timer?

    /// A real phone must not lock between the steps of a test or between two test runs.
    @MainActor
    private static func keepAwake() {
        UIApplication.shared.isIdleTimerDisabled = true
        awakeTimer?.invalidate()
        awakeTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            Task { @MainActor in
                UIApplication.shared.isIdleTimerDisabled = true
            }
        }
    }
}
