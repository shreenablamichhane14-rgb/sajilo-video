import SwiftUI
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers
import UIKit

// Getting videos, photos and sounds into a project's media folder.

/// A sound that was copied into the media folder.
struct ImportedSound {
    let fileName: String
    let duration: Double
    let title: String
}

/// A video handed over by the photo picker. The picker deletes its own file as soon as the
/// importing closure returns, so the closure copies it to a temporary file that belongs to us.
private struct SajiloPickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let source = received.file
            let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("picked-" + UUID().uuidString + "." + ext)
            try FileManager.default.copyItem(at: source, to: copy)
            return SajiloPickedMovie(url: copy)
        }
    }
}

// MARK: - File work (never on the main thread when it can be slow)

/// Moves a file. Falls back to copy and remove. False when neither worked.
private func sajiloMoveFile(from source: URL, to target: URL) -> Bool {
    let manager = FileManager.default
    do {
        try manager.moveItem(at: source, to: target)
        return true
    } catch {
        do {
            try manager.copyItem(at: source, to: target)
            try? manager.removeItem(at: source)
            return true
        } catch {
            return false
        }
    }
}

private func sajiloWriteData(_ data: Data, to url: URL) async -> Bool {
    await Task.detached(priority: .userInitiated) { () -> Bool in
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }.value
}

/// Any picture the phone can read, written again as a JPEG. For the rare photo format ImageIO refuses as it is.
private func sajiloJPEGData(from data: Data) async -> Data? {
    await Task.detached(priority: .userInitiated) { () -> Data? in
        guard let image = UIImage(data: data) else { return nil }
        return image.jpegData(compressionQuality: 0.92)
    }.value
}

/// Copies a file picked in the Files app. Its URL is security scoped: access is opened around the copy.
private func sajiloCopyScopedFile(from source: URL, to target: URL) async -> Bool {
    await Task.detached(priority: .userInitiated) { () -> Bool in
        let scoped = source.startAccessingSecurityScopedResource()
        defer {
            if scoped { source.stopAccessingSecurityScopedResource() }
        }
        var copied = false
        var coordinationError: NSError?
        // The coordinator also fetches a file that is still in iCloud.
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readable in
            do {
                try FileManager.default.copyItem(at: readable, to: target)
                copied = true
            } catch {
                copied = false
            }
        }
        if !copied {
            try? FileManager.default.removeItem(at: target)
            do {
                try FileManager.default.copyItem(at: source, to: target)
                copied = true
            } catch {
                copied = false
            }
        }
        return copied
    }.value
}

// MARK: - The importer

@MainActor
final class MediaImporter: ObservableObject {
    @Published private(set) var isWorking: Bool = false
    /// Items finished so far in the running import.
    @Published private(set) var done: Int = 0
    /// Items in the running import.
    @Published private(set) var total: Int = 0
    /// What the running `importPicked` has brought in so far, in the order she picked them.
    /// When she presses Stop, the screens keep these.
    private(set) var arrived: [Clip] = []

    private var running = 0

    init() {}

    /// Copies picked videos and photos into the project's media folder (ProjectStore.newMediaFile) and
    /// describes them with MediaProbe. Keeps the picked order. Items that fail are skipped.
    /// Three items are fetched at a time: each one is its own work (its own hand-over from Photos, its
    /// own file), so only the order of the result is kept, not the order of the work.
    /// `onEach` is called once with every clip the moment it is in (this can be out of the picked
    /// order). When the calling task is cancelled (the Stop button) it ends early: what came in
    /// before is in `arrived`, in picked order, and a file that comes in after the cancel is thrown away.
    func importPicked(_ items: [PhotosPickerItem], projectID: UUID,
                      onEach: ((Clip) -> Void)? = nil) async -> [Clip] {
        begin(count: items.count)
        arrived = []
        let lanes = 3
        let clips: [Clip] = await withTaskGroup(of: (Int, Clip?).self, returning: [Clip].self) { group in
            // `places[n]` is the picked position of `found[n]`: the two arrays run side by side,
            // sorted by picked position.
            var places: [Int] = []
            var found: [Clip] = []
            var next = 0
            while next < items.count && next < lanes && !Task.isCancelled {
                let index = next
                let item = items[index]
                group.addTask {
                    let clip = await self.importOne(item, projectID: projectID)
                    return (index, clip)
                }
                next += 1
            }
            // Cancelling the calling task cancels the lanes too. The ones still on their way are
            // waited for, so that their files can be removed.
            while let finished = await group.next() {
                if Task.isCancelled {
                    // Stop was pressed while this one was on its way: nobody waits for it any more.
                    if let late = finished.1 {
                        self.removeLateFile(of: late, projectID: projectID)
                    }
                    continue
                }
                if let clip = finished.1 {
                    let spot = places.firstIndex(where: { $0 > finished.0 }) ?? places.count
                    places.insert(finished.0, at: spot)
                    found.insert(clip, at: spot)
                    self.arrived = found
                    onEach?(clip)
                }
                self.done += 1
                if next < items.count {
                    let index = next
                    let item = items[index]
                    group.addTask {
                        let clip = await self.importOne(item, projectID: projectID)
                        return (index, clip)
                    }
                    next += 1
                }
            }
            return found
        }
        finish()
        return clips
    }

    /// Removes the file of a clip that came in after Stop was pressed.
    /// (The path is built by hand: `mediaFolder(for:)` would create the folder of a project
    /// that may have been deleted in the meantime.)
    private func removeLateFile(of clip: Clip, projectID: UUID) {
        let late = ProjectStore.shared.folder(for: projectID)
            .appendingPathComponent("media", isDirectory: true)
            .appendingPathComponent(clip.fileName)
        try? FileManager.default.removeItem(at: late)
    }

    /// Moves a just-recorded video file into the media folder. Empty array when it fails.
    func importRecording(at url: URL, projectID: UUID) async -> [Clip] {
        begin(count: 1)
        let clip = await importMovieFile(at: url, projectID: projectID)
        done = 1
        finish()
        if let clip {
            return [clip]
        }
        return []
    }

    /// Copies a sound file chosen in the Files app (security-scoped URL) into the media folder.
    func importAudioFile(at url: URL, projectID: UUID) async -> ImportedSound? {
        begin(count: 1)
        let sound = await copyAudioFile(at: url, projectID: projectID)
        done = 1
        finish()
        return sound
    }

    /// Takes the sound out of a video picked from Photos (MediaProbe.extractAudio) into the media folder.
    func importSound(fromVideo item: PhotosPickerItem, projectID: UUID) async -> ImportedSound? {
        begin(count: 1)
        let sound = await extractSound(fromVideo: item, projectID: projectID)
        done = 1
        finish()
        return sound
    }

    // MARK: Progress

    private func begin(count: Int) {
        running += 1
        done = 0
        total = max(count, 0)
        isWorking = true
    }

    private func finish() {
        running = max(running - 1, 0)
        if running == 0 {
            isWorking = false
        }
    }

    // MARK: One item

    private func importOne(_ item: PhotosPickerItem, projectID: UUID) async -> Clip? {
        let types = item.supportedContentTypes
        let looksLikeVideo = types.contains(where: { $0.conforms(to: .movie) })
        let looksLikePhoto = types.contains(where: { $0.conforms(to: .image) })
        if looksLikeVideo {
            if let clip = await importVideo(item, projectID: projectID) {
                return clip
            }
            if !looksLikePhoto || Task.isCancelled {
                return nil
            }
        }
        return await importPhoto(item, projectID: projectID)
    }

    private func importVideo(_ item: PhotosPickerItem, projectID: UUID) async -> Clip? {
        // This is the long wait when the video still lives in iCloud: the phone downloads it first.
        guard let picked = try? await item.loadTransferable(type: SajiloPickedMovie.self) else {
            return nil
        }
        if Task.isCancelled {
            try? FileManager.default.removeItem(at: picked.url)
            return nil
        }
        return await importMovieFile(at: picked.url, projectID: projectID)
    }

    /// Moves a movie file that we own into the media folder and describes it.
    private func importMovieFile(at url: URL, projectID: UUID) async -> Clip? {
        let store = ProjectStore.shared
        let folder = store.mediaFolder(for: projectID)
        let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
        let file = store.newMediaFile(for: projectID, ext: ext)
        guard sajiloMoveFile(from: url, to: file.url) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        do {
            let clip = try await MediaProbe.videoClip(fileName: file.fileName, mediaFolder: folder)
            return clip
        } catch {
            try? FileManager.default.removeItem(at: file.url)
            return nil
        }
    }

    private func importPhoto(_ item: PhotosPickerItem, projectID: UUID) async -> Clip? {
        guard let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty else {
            return nil
        }
        if Task.isCancelled {
            return nil
        }
        let store = ProjectStore.shared
        let folder = store.mediaFolder(for: projectID)
        let types = item.supportedContentTypes
        let imageType = types.first(where: { $0.conforms(to: .image) && $0.preferredFilenameExtension != nil })
        let ext = imageType?.preferredFilenameExtension ?? types.first?.preferredFilenameExtension ?? "jpg"

        let file = store.newMediaFile(for: projectID, ext: ext)
        if await sajiloWriteData(data, to: file.url) {
            if let clip = try? MediaProbe.photoClip(fileName: file.fileName, mediaFolder: folder) {
                return clip
            }
            try? FileManager.default.removeItem(at: file.url)
        }

        // Second try: let UIKit read it and keep it as a JPEG.
        guard let jpeg = await sajiloJPEGData(from: data), !Task.isCancelled else {
            return nil
        }
        let second = store.newMediaFile(for: projectID, ext: "jpg")
        guard await sajiloWriteData(jpeg, to: second.url) else {
            return nil
        }
        if let clip = try? MediaProbe.photoClip(fileName: second.fileName, mediaFolder: folder) {
            return clip
        }
        try? FileManager.default.removeItem(at: second.url)
        return nil
    }

    // MARK: Sounds

    private func copyAudioFile(at url: URL, projectID: UUID) async -> ImportedSound? {
        let store = ProjectStore.shared
        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
        let file = store.newMediaFile(for: projectID, ext: ext)
        guard await sajiloCopyScopedFile(from: url, to: file.url) else {
            return nil
        }
        let seconds = await MediaProbe.duration(of: file.url)
        guard seconds > 0 else {
            try? FileManager.default.removeItem(at: file.url)
            return nil
        }
        var title = url.deletingPathExtension().lastPathComponent
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            title = T("My song", "मेरो गीत")
        }
        return ImportedSound(fileName: file.fileName, duration: seconds, title: title)
    }

    private func extractSound(fromVideo item: PhotosPickerItem, projectID: UUID) async -> ImportedSound? {
        guard let picked = try? await item.loadTransferable(type: SajiloPickedMovie.self) else {
            return nil
        }
        let store = ProjectStore.shared
        let file = store.newMediaFile(for: projectID, ext: "m4a")
        do {
            try await MediaProbe.extractAudio(from: picked.url, to: file.url)
        } catch {
            try? FileManager.default.removeItem(at: picked.url)
            try? FileManager.default.removeItem(at: file.url)
            return nil
        }
        try? FileManager.default.removeItem(at: picked.url)
        let seconds = await MediaProbe.duration(of: file.url)
        guard seconds > 0 else {
            try? FileManager.default.removeItem(at: file.url)
            return nil
        }
        return ImportedSound(fileName: file.fileName, duration: seconds,
                             title: T("Sound of my video", "मेरो भिडियोको आवाज"))
    }
}

extension MediaImporter {
    /// The words for `LoadingOverlay` while an import runs, for example "Getting your videos ready" and "2 of 5".
    var progressText: String {
        guard total > 1 else {
            return T("Getting your video ready", "तपाईंको भिडियो तयार हुँदैछ") + "\n"
                + T("A long video can take a minute.", "लामो भिडियोलाई एक मिनेट जति लाग्न सक्छ।")
        }
        let current = min(done + 1, total)
        return T("Getting your videos ready", "तपाईंका भिडियो तयार हुँदैछन्") + "\n"
            + T("\(current) of \(total)", "\(total) मध्ये \(current)")
    }
}

/// What Home and the Add sheet say when some or all of the picked items did not come in.
/// The usual reason is a photo or video that still lives in iCloud while the internet is off.
enum HomeImportWords {
    /// "3 of 10 could not be loaded and were left out."
    static func leftOut(missing: Int, picked: Int) -> String {
        if missing == 1 {
            return T("1 of \(picked) could not be loaded and was left out.",
                     "\(picked) मध्ये 1 वटा खोल्न सकिएन, त्यसैले त्यो यो भिडियोमा छैन।")
        }
        return T("\(missing) of \(picked) could not be loaded and were left out.",
                 "\(picked) मध्ये \(missing) वटा खोल्न सकिएन, त्यसैले ती यो भिडियोमा छैनन्।")
    }

    /// The second line under `leftOut` on Home: the video opens next, and Add is the way to bring them in.
    static func leftOutHelpOnHome(missing: Int) -> String {
        if missing == 1 {
            return T("It may still be in iCloud. Connect to the internet and put it in with \"Add\".",
                     "त्यो अझै iCloud मा हुन सक्छ। इन्टरनेट खोल्नुहोस् र \"थप्नुहोस्\" थिचेर त्यो फेरि राख्नुहोस्।")
        }
        return T("They may still be in iCloud. Connect to the internet and put them in with \"Add\".",
                 "ती अझै iCloud मा हुन सक्छन्। इन्टरनेट खोल्नुहोस् र \"थप्नुहोस्\" थिचेर ती फेरि राख्नुहोस्।")
    }

    /// The same line inside the Add sheet, where she has just pressed Add.
    static func leftOutHelpInAdd(missing: Int) -> String {
        if missing == 1 {
            return T("It may still be in iCloud. Connect to the internet and press \"Add\" once more.",
                     "त्यो अझै iCloud मा हुन सक्छ। इन्टरनेट खोल्नुहोस् र फेरि एकपटक \"थप्नुहोस्\" थिच्नुहोस्।")
        }
        return T("They may still be in iCloud. Connect to the internet and press \"Add\" once more.",
                 "ती अझै iCloud मा हुन सक्छन्। इन्टरनेट खोल्नुहोस् र फेरि एकपटक \"थप्नुहोस्\" थिच्नुहोस्।")
    }

    /// Nothing of what she picked came in.
    static var nothingOpened: String {
        T("What you chose could not be opened.", "छानेका भिडियो वा फोटो खोल्न सकिएन।")
    }

    static var nothingOpenedHelp: String {
        T("Check that the internet is on. Then press \"Choose from Photos\" and try again.",
          "इन्टरनेट खुलेको छ कि छैन हेर्नुहोस्। अनि फेरि \"ग्यालरीबाट छान्नुहोस्\" थिच्नुहोस्।")
    }

    /// True when the phone has so little room left that a copy of a photo or video can fail for that reason.
    static var phoneIsAlmostFull: Bool {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        guard let free = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity else {
            return false
        }
        return free < 500_000_000
    }

    /// The second line when something did not come in and the phone is almost full: then the
    /// internet and iCloud are not the reason, and saying so would send her the wrong way.
    static var phoneFullHelp: String {
        T("The phone is almost full. Delete some old photos or videos, then try again.",
          "फोनमा ठाउँ कम छ। केही पुराना फोटो वा भिडियो हटाउनुहोस्, अनि फेरि गर्नुहोस्।")
    }
}

/// The picker and the camera slide away with an animation. Opening the next screen in the middle of
/// that animation can leave it half shown, so the screens wait a moment first.
enum HomeImportPacing {
    static func settle(since started: Date, atLeast seconds: Double = 0.6) async {
        let left = seconds - Date().timeIntervalSince(started)
        if left > 0 {
            try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000))
        }
    }
}
