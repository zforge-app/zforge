import Foundation
import Observation

/// The folders Zforge may browse on iPhone and iPad (ZF-100). The app sees only its own
/// Documents folder ("On My iPhone/iPad › Zforge") and the folders the user picks in the system
/// document picker, which iCloud Drive, external drives, SMB shares and third-party providers
/// reach through. Access to a picked folder is kept with a bookmark.
@MainActor
@Observable
final class MobileLocationStore {
    struct Location: Identifiable, Hashable {
        let id: UUID
        var name: String
        /// Nil while the bookmark does not resolve: a disconnected drive or a removed folder.
        var url: URL?
    }

    private struct StoredLocation: Codable {
        let id: UUID
        var name: String
        var bookmark: Data
    }

    private static let defaultsKey = "mobileLocations"

    private(set) var locations: [Location] = []
    private var stored: [StoredLocation] = []
    private var accessedURLs: [UUID: URL] = [:]
    private let defaults: UserDefaults

    /// The app's own folder, shown in Files as "On My iPhone/iPad › Zforge".
    let deviceFolder: URL

    init(defaults: UserDefaults = ZforgeDefaults.application, fileManager: FileManager = .default) {
        self.defaults = defaults
        deviceFolder = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? fileManager.createDirectory(at: deviceFolder, withIntermediateDirectories: true)
        if let data = defaults.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode([StoredLocation].self, from: data) {
            stored = decoded
        }
        resolveAll()
    }

    /// Adds a folder the user picked; picking a folder already listed keeps one entry.
    func add(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        guard let bookmark = try? url.bookmarkData() else {
            if scoped { url.stopAccessingSecurityScopedResource() }
            return
        }
        if let existing = locations.first(where: { $0.url?.standardizedFileURL == url.standardizedFileURL }) {
            if scoped { url.stopAccessingSecurityScopedResource() }
            if let index = stored.firstIndex(where: { $0.id == existing.id }) { stored[index].bookmark = bookmark }
            save()
            return
        }
        let id = UUID()
        stored.append(StoredLocation(id: id, name: url.lastPathComponent, bookmark: bookmark))
        if scoped { accessedURLs[id] = url }
        locations.append(Location(id: id, name: url.lastPathComponent, url: url))
        save()
    }

    func remove(_ id: UUID) {
        accessedURLs.removeValue(forKey: id)?.stopAccessingSecurityScopedResource()
        stored.removeAll { $0.id == id }
        locations.removeAll { $0.id == id }
        save()
    }

    /// Resolves the bookmarks again, for drives connected since the last check.
    func resolveAll() {
        for url in accessedURLs.values { url.stopAccessingSecurityScopedResource() }
        accessedURLs.removeAll()
        var changed = false
        locations = stored.indices.map { index in
            let entry = stored[index]
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: entry.bookmark, bookmarkDataIsStale: &stale) else {
                return Location(id: entry.id, name: entry.name, url: nil)
            }
            if url.startAccessingSecurityScopedResource() { accessedURLs[entry.id] = url }
            if stale, let refreshed = try? url.bookmarkData() {
                stored[index].bookmark = refreshed
                changed = true
            }
            return Location(id: entry.id, name: entry.name, url: url)
        }
        if changed { save() }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(stored) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}

/// Archives opened in Zforge, newest first (ZF-100): iOS has no system-wide recents query, so the
/// list holds only what Zforge itself opened.
@MainActor
@Observable
final class MobileRecentsStore {
    struct Entry: Identifiable, Hashable {
        let id: UUID
        let name: String
        let url: URL?
        let date: Date
    }

    private struct StoredEntry: Codable {
        let id: UUID
        let name: String
        let bookmark: Data
        let date: Date
    }

    private static let defaultsKey = "mobileRecentArchives"
    private static let limit = 20

    private(set) var entries: [Entry] = []
    private var stored: [StoredEntry] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = ZforgeDefaults.application) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode([StoredEntry].self, from: data) {
            stored = decoded
        }
        resolve()
    }

    func record(_ url: URL) {
        guard let bookmark = try? url.bookmarkData() else { return }
        stored.removeAll { entry in
            var stale = false
            return (try? URL(resolvingBookmarkData: entry.bookmark, bookmarkDataIsStale: &stale))?
                .standardizedFileURL == url.standardizedFileURL
        }
        stored.insert(StoredEntry(id: UUID(), name: url.lastPathComponent, bookmark: bookmark, date: .now), at: 0)
        stored = Array(stored.prefix(Self.limit))
        save()
        resolve()
    }

    func remove(_ id: UUID) {
        stored.removeAll { $0.id == id }
        save()
        resolve()
    }

    private func resolve() {
        entries = stored.map { entry in
            var stale = false
            let url = try? URL(resolvingBookmarkData: entry.bookmark, bookmarkDataIsStale: &stale)
            return Entry(id: entry.id, name: entry.name, url: url, date: entry.date)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(stored) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}
