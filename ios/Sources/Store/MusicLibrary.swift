import Foundation
import Combine

// The "More music" library: songs that are not inside the app. The list ships with the app
// (music_library.json). A song is fetched once from its author's own site and is then kept on the phone
// in Caches/Music, where every video can use it. A video that uses a song has its own copy, so the phone
// may clear this folder when it runs short of room: the song can be fetched again.
// Only music whose author allows this is listed: Kevin MacLeod (incompetech.com), Creative Commons
// Attribution 4.0. The credit must be shown wherever the songs are offered (see CREDITS.md).

/// One song of the library, as it stands in music_library.json.
struct LibraryTrack: Codable, Identifiable, Hashable {
    /// Lowercase letters, digits and dashes. Also the name of the song's file on the phone.
    let id: String
    let title: String
    /// A mood key such as "happy" or "calm". `MusicLibrary.moodName` gives the words for the screen.
    let mood: String
    /// Length in seconds, 0 when the list does not say.
    let seconds: Double
    /// Where the MP3 is fetched from.
    let url: String
    /// Who made it and under which licence. The licence asks that this is shown.
    let credit: String
}

/// The whole list file.
struct MusicLibraryCatalogue: Codable {
    let licence: String
    let author: String
    let tracks: [LibraryTrack]

    /// The list that ships inside the app. nil when the file is missing or cannot be read.
    static func bundled() -> MusicLibraryCatalogue? {
        guard let url = Bundle.main.url(forResource: "music_library", withExtension: "json") else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(MusicLibraryCatalogue.self, from: data)
    }
}

enum LibraryTrackState: Equatable {
    case notDownloaded
    case downloading
    case ready
    case failed
}

/// The songs of the library and which of them are on this phone.
@MainActor
final class MusicLibrary: ObservableObject {
    static let shared = MusicLibrary()

    /// The songs of the bundled list, in the list's order. Empty when the list cannot be read.
    @Published private(set) var tracks: [LibraryTrack] = []
    /// What is known about each song, by its id. A song that is not in here was never fetched.
    @Published private(set) var states: [String: LibraryTrackState] = [:]
    /// Who made the songs and under which licence, as the list says it.
    private(set) var author: String = "Kevin MacLeod (incompetech.com)"
    private(set) var licence: String = "Creative Commons Attribution 4.0"

    /// Caches/Music.
    private let folder: URL

    private init() {
        let manager = FileManager.default
        let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let home = caches.appendingPathComponent("Music", isDirectory: true)
        folder = home
        // Before version 1.3 the songs were kept in Documents/Music, for good and in sight of the Files
        // app. That folder goes away once: its songs move over when the new place is still empty.
        let documents = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let old = documents.appendingPathComponent("Music", isDirectory: true)
        if manager.fileExists(atPath: old.path) {
            if !manager.fileExists(atPath: home.path) {
                try? manager.moveItem(at: old, to: home)
            }
            try? manager.removeItem(at: old)
        }
        if let catalogue = MusicLibraryCatalogue.bundled() {
            tracks = catalogue.tracks
            if !catalogue.author.isEmpty { author = catalogue.author }
            if !catalogue.licence.isEmpty { licence = catalogue.licence }
        }
        prepareFolder()
        refresh()
    }

    // MARK: What the screen asks

    /// The moods that have songs, in the order of the list, each one once.
    var moods: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for track in tracks {
            if seen.insert(track.mood).inserted {
                result.append(track.mood)
            }
        }
        return result
    }

    func state(of track: LibraryTrack) -> LibraryTrackState {
        return states[track.id] ?? .notDownloaded
    }

    /// The song's file on this phone (Caches/Music/<id>.mp3). nil when it is not there.
    func localURL(for track: LibraryTrack) -> URL? {
        let url = fileURL(for: track)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Looks at the folder again: a song whose file is there is ready, a song whose file is gone can be
    /// fetched again. An old failure is forgotten, so the plain button is offered again.
    func refresh() {
        var next = states
        for track in tracks {
            let known = next[track.id] ?? .notDownloaded
            if known == .downloading { continue }
            if FileManager.default.fileExists(atPath: fileURL(for: track).path) {
                next[track.id] = .ready
            } else if known != .notDownloaded {
                next[track.id] = .notDownloaded
            }
        }
        if next != states {
            states = next
        }
    }

    // MARK: Fetching and removing

    /// Fetches the song from its author's site and keeps it on the phone. True when it is there afterwards.
    /// Needs the internet. It can be called again after a failure.
    func download(_ track: LibraryTrack) async -> Bool {
        if localURL(for: track) != nil {
            setState(.ready, for: track)
            return true
        }
        if state(of: track) == .downloading {
            return false
        }
        guard let remote = URL(string: track.url), remote.scheme?.lowercased() == "https" else {
            setState(.failed, for: track)
            return false
        }
        setState(.downloading, for: track)

        let fetched: (URL, URLResponse)
        do {
            fetched = try await URLSession.shared.download(from: remote)
        } catch {
            setState(.failed, for: track)
            return false
        }
        // The downloaded file is ours now: it has to be moved or removed, nothing cleans it up for us.
        let temporary = fetched.0
        let manager = FileManager.default

        var answerIsGood = false
        if let http = fetched.1 as? HTTPURLResponse, http.statusCode == 200 {
            answerIsGood = MusicLibrary.looksLikeMP3(at: temporary)
        }
        guard answerIsGood else {
            try? manager.removeItem(at: temporary)
            setState(.failed, for: track)
            return false
        }

        prepareFolder()
        let target = fileURL(for: track)
        do {
            if manager.fileExists(atPath: target.path) {
                try manager.removeItem(at: target)
            }
            try manager.moveItem(at: temporary, to: target)
        } catch {
            try? manager.removeItem(at: temporary)
            setState(.failed, for: track)
            return false
        }
        setState(.ready, for: track)
        return true
    }

    /// Takes the song off the phone again. A video that already uses it keeps its own copy.
    func remove(_ track: LibraryTrack) {
        if state(of: track) == .downloading { return }
        try? FileManager.default.removeItem(at: fileURL(for: track))
        setState(.notDownloaded, for: track)
    }

    /// True when a file is not tiny and begins like an MP3: an ID3 tag or an MPEG sound frame.
    /// A Wi-Fi sign-in page answers "200 OK" with a web page, and that must never be kept as a song.
    nonisolated static func looksLikeMP3(at url: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard size >= 50_000 else { return false }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4) else { return false }
        let bytes = [UInt8](head)
        guard bytes.count >= 3 else { return false }
        if bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33 {
            return true
        }
        return bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0
    }

    // MARK: Words for the moods

    /// The English and the Nepali name of a mood ("all" is the choice that shows every song).
    /// nil for a mood this build does not know.
    nonisolated static func moodNames(_ mood: String) -> (english: String, nepali: String)? {
        switch mood {
        case "all": return (english: "All", nepali: "सबै")
        case "happy": return (english: "Happy", nepali: "रमाइलो")
        case "calm": return (english: "Calm", nepali: "शान्त")
        case "love": return (english: "Love", nepali: "माया")
        case "festive": return (english: "Festival", nepali: "चाडपर्व")
        case "prayer": return (english: "Prayer", nepali: "पूजा")
        case "travel": return (english: "Travel", nepali: "घुमघाम")
        case "kids": return (english: "Children", nepali: "केटाकेटी")
        case "tender": return (english: "Tender", nepali: "मन छुने")
        default: return nil
        }
    }

    /// The name of a mood for the screen, in the chosen language.
    nonisolated static func moodName(_ mood: String) -> String {
        if let names = moodNames(mood) {
            return T(names.english, names.nepali)
        }
        return mood.capitalized
    }

    // MARK: Private

    private func fileURL(for track: LibraryTrack) -> URL {
        return folder.appendingPathComponent(track.id + ".mp3")
    }

    private func setState(_ state: LibraryTrackState, for track: LibraryTrack) {
        if states[track.id] != state {
            states[track.id] = state
        }
    }

    /// Makes Caches/Music when it is missing (the phone may have cleared it). The songs can be fetched
    /// again, so the folder stays out of the phone's backup.
    private func prepareFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = folder
        try? target.setResourceValues(values)
    }
}
