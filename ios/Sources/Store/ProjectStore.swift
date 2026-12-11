import Foundation

/// Saves the person's videos-in-progress. One folder per project in Documents/Projects:
/// `project.json` plus a `media` folder with copies of the videos, photos and sounds it uses.
@MainActor
final class ProjectStore: ObservableObject {
    static let shared = ProjectStore()

    /// Newest first.
    @Published private(set) var projects: [Project] = []

    private let root: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = docs.appendingPathComponent("Projects", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        loadAll()
    }

    // MARK: Folders

    func folder(for id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    /// The folder that holds the project's videos, photos and sounds. Created when missing.
    func mediaFolder(for id: UUID) -> URL {
        let url = folder(for: id).appendingPathComponent("media", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A new, unused file name in the project's media folder, for example ("3F0A...-.mov", its URL).
    func newMediaFile(for id: UUID, ext: String) -> (fileName: String, url: URL) {
        let clean = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        let name = UUID().uuidString + "." + (clean.isEmpty ? "dat" : clean)
        return (name, mediaFolder(for: id).appendingPathComponent(name))
    }

    /// Where a finished video is written before it goes to Photos. Older finished files are removed.
    func newExportURL(for project: Project) -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = caches.appendingPathComponent("Finished", isDirectory: true)
        if let old = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for url in old { try? FileManager.default.removeItem(at: url) }
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        return dir.appendingPathComponent("SajiloVideo-\(stamp).mp4")
    }

    // MARK: Projects

    func project(id: UUID) -> Project? { projects.first { $0.id == id } }

    /// A new empty project, saved at once.
    func createProject() -> Project {
        var number = projects.count + 1
        let names = Set(projects.map { $0.name })
        while names.contains(T("Video", "भिडियो") + " \(number)") { number += 1 }
        let project = Project(name: T("Video", "भिडियो") + " \(number)")
        _ = mediaFolder(for: project.id)
        save(project)
        return project
    }

    func save(_ project: Project) {
        var p = project
        p.modifiedAt = Date()
        let dir = folder(for: p.id)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(p) {
            try? data.write(to: dir.appendingPathComponent("project.json"), options: .atomic)
        }
        var list = projects.filter { $0.id != p.id }
        list.insert(p, at: 0)
        projects = list
    }

    func rename(_ id: UUID, to name: String) {
        guard var p = project(id: id) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        p.name = trimmed
        save(p)
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(for: id))
        projects.removeAll { $0.id == id }
    }

    func deleteAll() {
        for p in projects { try? FileManager.default.removeItem(at: folder(for: p.id)) }
        projects = []
    }

    func loadAll() {
        var found: [Project] = []
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for dir in dirs {
            let file = dir.appendingPathComponent("project.json")
            guard let data = try? Data(contentsOf: file),
                  let project = try? JSONDecoder().decode(Project.self, from: data) else { continue }
            found.append(project)
        }
        if SampleSeeder.isUITest {
            // The automated test must never see, change or delete a real video: while it runs, the app
            // knows only the test's own project. Real projects stay on disk, untouched.
            found = found.filter { $0.isSample }
        } else {
            // Normal use: a project left behind by the automated test is removed.
            for leftover in found where leftover.isSample {
                try? FileManager.default.removeItem(at: folder(for: leftover.id))
            }
            found = found.filter { !$0.isSample }
        }
        projects = found.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    /// Removes media files that nothing in the project uses any more. Call it when the editor closes
    /// (never while it is open: Undo may still need a removed clip's file).
    func cleanMedia(for project: Project) {
        var used = Set(project.clips.map { $0.fileName })
        for clip in project.clips {
            if let backdrop = clip.chroma?.backdropFileName { used.insert(backdrop) }
        }
        if let file = project.music?.fileName { used.insert(file) }
        for v in project.voiceOvers { used.insert(v.fileName) }
        let dir = mediaFolder(for: project.id)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for url in files where !used.contains(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
