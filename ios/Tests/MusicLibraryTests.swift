import XCTest
@testable import Sajilo

/// The "More music" list that ships in the app (music_library.json) and the words for its moods.
/// Nothing here touches the network.
final class MusicLibraryTests: XCTestCase {
    /// Reads the list straight from the app bundle, so a missing or broken file fails with a clear reason.
    private func bundledList(file: StaticString = #filePath, line: UInt = #line) throws -> MusicLibraryCatalogue {
        let found = Bundle.main.url(forResource: "music_library", withExtension: "json")
        let url = try XCTUnwrap(found, "music_library.json is not in the app bundle", file: file, line: line)
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(MusicLibraryCatalogue.self, from: data)
    }

    func testBundledListIsFoundAndDecodes() throws {
        let list = try bundledList()
        XCTAssertGreaterThanOrEqual(list.tracks.count, 30, "the list is too short")
        XCTAssertTrue(list.author.contains("Kevin MacLeod"), "author: \(list.author)")
        XCTAssertTrue(list.licence.contains("Attribution 4.0"), "licence: \(list.licence)")
        XCTAssertNotNil(MusicLibraryCatalogue.bundled(), "the app's own loader could not read the list")
        for track in list.tracks {
            let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertFalse(title.isEmpty, "a song has no title: \(track.id)")
            XCTAssertGreaterThanOrEqual(track.seconds, 0, "bad length for \(track.id)")
        }
    }

    func testIDsAreUniqueAndPlain() throws {
        let tracks = try bundledList().tracks
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        var seen = Set<String>()
        for track in tracks {
            XCTAssertFalse(track.id.isEmpty, "a song has no id: \(track.title)")
            let isPlain = track.id.unicodeScalars.allSatisfy { allowed.contains($0) }
            XCTAssertTrue(isPlain, "only lowercase letters, digits and dashes are allowed: \(track.id)")
            let isNew = seen.insert(track.id).inserted
            XCTAssertTrue(isNew, "the id is used twice: \(track.id)")
        }
    }

    func testAddressesPointAtTheAuthorsSite() throws {
        let tracks = try bundledList().tracks
        for track in tracks {
            XCTAssertTrue(track.url.hasPrefix("https://incompetech.com/"), "not the author's site: \(track.url)")
            XCTAssertTrue(track.url.hasSuffix(".mp3"), "not an MP3 address: \(track.url)")
            XCTAssertFalse(track.url.contains(" "), "a space in the address: \(track.url)")
            XCTAssertNotNil(URL(string: track.url), "not a usable address: \(track.url)")
        }
    }

    func testEveryMoodHasANameInBothLanguages() throws {
        let tracks = try bundledList().tracks
        let moods = Set(tracks.map { $0.mood })
        XCTAssertFalse(moods.isEmpty, "no moods in the list")
        // "all" is the chip that shows every song.
        for mood in moods.sorted() + ["all"] {
            guard let names = MusicLibrary.moodNames(mood) else {
                XCTFail("the mood \"\(mood)\" has no name")
                continue
            }
            let english = names.english.trimmingCharacters(in: .whitespacesAndNewlines)
            let nepali = names.nepali.trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertFalse(english.isEmpty, "no English name for \(mood)")
            XCTAssertFalse(nepali.isEmpty, "no Nepali name for \(mood)")
            XCTAssertNotEqual(english, nepali, "the two names of \(mood) are the same")
            let hasDevanagari = nepali.unicodeScalars.contains { $0.value >= 0x0900 && $0.value <= 0x097F }
            XCTAssertTrue(hasDevanagari, "the Nepali name of \(mood) is not in Devanagari: \(nepali)")
            let shown = MusicLibrary.moodName(mood)
            XCTAssertTrue(shown == names.english || shown == names.nepali, "the screen shows \"\(shown)\" for \(mood)")
        }
    }

    func testEveryCreditNamesTheAuthorAndTheLicence() throws {
        let tracks = try bundledList().tracks
        for track in tracks {
            XCTAssertTrue(track.credit.contains("Kevin MacLeod"), "the credit of \(track.id) does not name the author")
            XCTAssertTrue(track.credit.contains("Attribution 4.0"), "the credit of \(track.id) does not name the licence")
            XCTAssertTrue(track.credit.contains(track.title), "the credit of \(track.id) does not name the song")
        }
    }

    /// The check that decides whether a fetched file is kept. A Wi-Fi sign-in page answers "200 OK" with a
    /// web page: that must be refused, and a real MP3 must never be.
    func testOnlyRealMP3FilesAreKept() throws {
        let folder = FileManager.default.temporaryDirectory
        var made: [URL] = []
        defer {
            for url in made { try? FileManager.default.removeItem(at: url) }
        }
        func makeFile(_ head: [UInt8], size: Int) throws -> URL {
            var data = Data(head)
            if data.count < size {
                data.append(Data(count: size - data.count))
            }
            let url = folder.appendingPathComponent("more-music-test-" + UUID().uuidString + ".bin")
            try data.write(to: url)
            made.append(url)
            return url
        }

        // The first bytes of a song exactly as the author's site sends it: an ID3 tag.
        let tagged = try makeFile([0x49, 0x44, 0x33, 0x02, 0x00, 0x00, 0x00, 0x00, 0x11, 0x3B], size: 60_000)
        XCTAssertTrue(MusicLibrary.looksLikeMP3(at: tagged), "an MP3 that begins with an ID3 tag was refused")

        // An MP3 without a tag begins with a sound frame.
        let bare = try makeFile([0xFF, 0xFB, 0x90, 0x64], size: 60_000)
        XCTAssertTrue(MusicLibrary.looksLikeMP3(at: bare), "an MP3 that begins with a sound frame was refused")

        let page = try makeFile(Array("<!DOCTYPE html><html><body>Sign in to the Wi-Fi</body></html>".utf8), size: 60_000)
        XCTAssertFalse(MusicLibrary.looksLikeMP3(at: page), "a web page was taken for a song")

        let tiny = try makeFile([0x49, 0x44, 0x33, 0x02], size: 2_000)
        XCTAssertFalse(MusicLibrary.looksLikeMP3(at: tiny), "a file far too small to be a song was kept")

        let missing = folder.appendingPathComponent("more-music-test-missing-" + UUID().uuidString + ".bin")
        XCTAssertFalse(MusicLibrary.looksLikeMP3(at: missing), "a file that is not there was kept")
    }

    /// The object the screens use serves the same list, and a song nobody fetched is not on the phone.
    @MainActor
    func testLibraryServesTheBundledList() throws {
        let list = try bundledList()
        let library = MusicLibrary.shared
        let libraryIDs = library.tracks.map { $0.id }
        let listIDs = list.tracks.map { $0.id }
        XCTAssertEqual(libraryIDs, listIDs)

        // Each mood once, in the order of the list.
        var expected: [String] = []
        for track in list.tracks {
            if !expected.contains(track.mood) {
                expected.append(track.mood)
            }
        }
        let moods = library.moods
        XCTAssertEqual(moods, expected)
        XCTAssertEqual(Set(moods).count, moods.count, "a mood is listed twice")

        let unknown = LibraryTrack(id: "no-such-song-for-the-test", title: "Nothing", mood: "happy", seconds: 1,
                                   url: "https://incompetech.com/nothing.mp3", credit: "Nothing")
        let state = library.state(of: unknown)
        XCTAssertEqual(state, LibraryTrackState.notDownloaded)
        let local = library.localURL(for: unknown)
        XCTAssertNil(local, "a song nobody fetched has a file on the phone")
    }
}
