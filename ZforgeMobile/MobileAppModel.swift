import Foundation
import Observation

/// The state of an iPhone or iPad window: the open archive and its navigation, and the
/// operations started from the archive screen or from the system browser's menus. The engine,
/// its sessions and the archive models are the Mac app's own.
@MainActor
@Observable
final class MobileAppModel {
    let engine = NativeSevenZipArchiveEngine()
    @ObservationIgnored let presenter: MobilePresenter
    @ObservationIgnored private let folders = MobileFolderAccess()
    /// Closes the window's document, which shows the launch scene again.
    @ObservationIgnored var closeDocument: () -> Void = {}

    /// The archive on disk the window shows, and its root level.
    private(set) var archiveURL: URL?
    private(set) var rootLocation: BrowserLocation?
    private(set) var isOpening = false
    var path: [BrowserLocation] = [] {
        didSet { closeInnerSessionsOutsidePath() }
    }
    private(set) var titles: [BrowserLocation: String] = [:]
    /// Changes after every operation that can change a listing, so visible lists reload.
    private(set) var revision = 0

    @ObservationIgnored private var rootSessionID: UUID?
    @ObservationIgnored private var innerRoots: [(location: BrowserLocation, sessionID: UUID)] = []
    @ObservationIgnored private var accessedArchive: URL?
    @ObservationIgnored private var cancelCurrent: (() -> Void)?

    init(presenter: MobilePresenter) {
        self.presenter = presenter
    }

    // MARK: - Archive screen

    func openDocument(_ url: URL) async {
        await closeSessions()
        if url.startAccessingSecurityScopedResource() { accessedArchive = url }
        isOpening = true
        defer { isOpening = false }
        do {
            let result = try await withPassword(archiveName: url.lastPathComponent) { password in
                try await self.engine.openArchive(at: url, password: password)
            }
            let location = BrowserLocation.archive(result.address)
            titles = [location: result.displayName]
            rootSessionID = result.address.sessionID
            archiveURL = url
            rootLocation = location
            path = []
        } catch {
            present(error)
            close()
        }
    }

    /// Back to the launch scene.
    func close() {
        Task { await closeSessions() }
        closeDocument()
    }

    private func closeSessions() async {
        let sessions = innerRoots.map(\.sessionID) + [rootSessionID].compactMap { $0 }
        innerRoots = []
        rootSessionID = nil
        rootLocation = nil
        archiveURL = nil
        path = []
        titles = [:]
        accessedArchive?.stopAccessingSecurityScopedResource()
        accessedArchive = nil
        for session in sessions { await engine.closeSession(session) }
    }

    func title(for location: BrowserLocation) -> String {
        if let title = titles[location] { return title }
        if case let .archive(address) = location { return (address.internalPath as NSString).lastPathComponent }
        return ""
    }

    func items(at location: BrowserLocation) async throws -> [BrowserItem] {
        guard case let .archive(address) = location else { return [] }
        let items = try await engine.items(at: address)
        return BrowserSort().sorted(MobileSettings.showHiddenFiles ? items : items.filter { !$0.isHidden })
    }

    func activate(_ item: BrowserItem) async {
        if item.isContainer {
            titles[item.location] = item.name
            path.append(item.location)
        } else if item.isArchive {
            do {
                let result = try await withPassword(archiveName: item.name) { password in
                    try await self.engine.openInnerArchive(item: item, password: password)
                }
                let location = BrowserLocation.archive(result.address)
                titles[location] = result.displayName
                innerRoots.append((location, result.address.sessionID))
                path.append(location)
            } catch {
                present(error)
            }
        } else {
            await preview(item)
        }
    }

    private func closeInnerSessionsOutsidePath() {
        let visible = Set(path)
        let closing = innerRoots.filter { !visible.contains($0.location) }
        guard !closing.isEmpty else { return }
        innerRoots.removeAll { !visible.contains($0.location) }
        for root in closing {
            titles.removeValue(forKey: root.location)
            Task { await engine.closeSession(root.sessionID) }
        }
    }

    func preview(_ item: BrowserItem) async {
        guard let url = await materialize(item, purpose: .preview) else { return }
        presenter.preview(url)
    }

    func share(_ item: BrowserItem) async {
        guard let url = await materialize(item, purpose: .openExternally) else { return }
        presenter.share([url])
    }

    /// A file that is not an archive, picked in the browser.
    func previewFile(_ url: URL) {
        presenter.preview(url)
    }

    private func materialize(_ item: BrowserItem, purpose: ArchiveMaterializationPurpose) async -> URL? {
        do {
            return try await withPassword(archiveName: item.name) { password in
                try await self.engine.materialize(item: item, purpose: purpose, automaticLimit: nil, password: password)
            }
        } catch {
            present(error)
            return nil
        }
    }

    /// Extracts the whole archive into a folder named after it, next to it.
    func extractAll() async {
        guard let url = archiveURL else { return }
        await extractHere([url])
    }

    /// Extracts items of the open archive next to the archive on disk.
    func extract(_ items: [BrowserItem]) async {
        guard let archive = archiveURL,
              let folder = await extractionFolder(next: archive) else { return }
        let done = await perform(AppLocalization.string("Extracting selected items…")) { model, progress in
            try await model.engine.extractItems(
                items, to: folder, password: nil,
                resolveConflict: { conflict in await model.presenter.askConflict(conflict) },
                progress: progress)
        }
        if done {
            presenter.toast(AppLocalization.string("Items extracted successfully."), detail: nil)
        }
    }

    // MARK: - Browser actions

    /// Extracts each archive into a folder named after it, next to it.
    func extractHere(_ urls: [URL]) async {
        var written: [URL] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let folder = await extractionFolder(next: url) else { return }
            let name = ArchiveNaming.extractionDirectoryName(for: url.lastPathComponent, fallback: url.lastPathComponent)
            let destination = Self.availableURL(in: folder, base: name, extension: nil)
            let done = await perform(AppLocalization.string("Extracting “\(url.lastPathComponent)”…")) { model, progress in
                try await model.withPassword(archiveName: url.lastPathComponent) { password in
                    try await model.engine.extractArchive(
                        at: url, to: destination, password: password,
                        resolveConflict: { conflict in await model.presenter.askConflict(conflict) },
                        progress: progress)
                }
            }
            guard done else { return }
            written.append(destination)
        }
        if let last = written.last {
            presenter.toast(AppLocalization.string("Archives extracted successfully."), detail: Self.place(of: last))
        }
    }

    func validate(_ urls: [URL]) async {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let done = await perform(AppLocalization.string("Validating archives…")) { model, _ in
                try await model.withPassword(archiveName: url.lastPathComponent) { password in
                    try await model.engine.testArchive(at: url, password: password)
                }
            }
            guard done else { return }
        }
        presenter.toast(AppLocalization.string("Archives validated successfully."),
                        detail: urls.count == 1 ? urls[0].lastPathComponent : nil)
    }

    /// Compresses items into a new archive next to them: a ZIP named after the item, or the
    /// options the user picks.
    func compress(_ urls: [URL], custom: Bool) async {
        guard let first = urls.first else { return }
        let scoped = urls.map { $0.startAccessingSecurityScopedResource() }
        defer { for (url, didStart) in zip(urls, scoped) where didStart { url.stopAccessingSecurityScopedResource() } }
        let suggested = urls.count == 1 ? ArchiveNaming.baseName(first.lastPathComponent) : "Archive"
        var options = CompressionOptions(format: .zip)
        var password: String?
        var name = suggested
        if custom {
            guard let choice = await presenter.compressionChoice(suggestedName: suggested) else { return }
            options = choice.options
            password = choice.password
            name = choice.name
        }
        guard let folder = await writableFolder(first.deletingLastPathComponent()) else { return }
        let output = Self.availableURL(in: folder, base: name, extension: options.format == .sevenZip ? "7z" : "zip")
        let done = await perform(AppLocalization.string("Compressing selected items…")) { model, progress in
            try await model.engine.createArchive(from: urls, outputURL: output, options: options, password: password, progress: progress)
        }
        if done {
            presenter.toast(AppLocalization.string("Archive created successfully."), detail: Self.place(of: output))
        }
    }

    // MARK: - Writing

    /// The folder to write into. iOS gives Zforge only the items the user picked, so the first
    /// write into a folder asks for it once in the system folder picker, already on that folder;
    /// the permission is remembered. Picking another folder writes there instead.
    /// Where an extraction writes: next to the archive, or the folder the user picks each time
    /// (Settings › Extract To).
    private func extractionFolder(next archive: URL) async -> URL? {
        let folder = archive.deletingLastPathComponent()
        guard MobileSettings.extractTo == .ask else { return await writableFolder(folder) }
        guard let picked = await presenter.pickFolder(startingAt: folder) else { return nil }
        if !folders.covers(picked) { folders.add(picked) }
        return picked
    }

    /// Settings › Forget Allowed Folders.
    func forgetAllowedFolders() {
        folders.forgetAll()
    }

    private func writableFolder(_ folder: URL) async -> URL? {
        if folders.covers(folder) { return folder }
        guard await presenter.askFolderAccess(),
              let picked = await presenter.pickFolder(startingAt: folder) else { return nil }
        folders.add(picked)
        return MobileFolderAccess.isInside(folder, picked) ? folder : picked
    }

    // MARK: - Running

    func cancelOperation() {
        cancelCurrent?()
        Task { await engine.cancelAllOperations() }
    }

    /// Runs `body` with a progress panel; false when it failed or was cancelled.
    private func perform(
        _ title: String,
        _ body: @escaping (MobileAppModel, @escaping ArchiveProgressHandler) async throws -> Void
    ) async -> Bool {
        let progress = presenter.showProgress(title) { [weak self] in self?.cancelOperation() }
        let handler: ArchiveProgressHandler = { update in
            Task { @MainActor in progress.fraction = update.fraction }
        }
        let task = Task { () -> Error? in
            do {
                try await body(self, handler)
                return nil
            } catch {
                return error
            }
        }
        cancelCurrent = { task.cancel() }
        let failure = await task.value
        presenter.hideProgress(progress)
        cancelCurrent = nil
        revision += 1
        if let failure {
            present(failure)
            return false
        }
        return true
    }

    /// Runs `body` without a password, then asks for one while the engine says it is required
    /// or wrong. Cancelling the prompt ends the operation silently.
    private func withPassword<T>(archiveName: String, _ body: (String?) async throws -> T) async throws -> T {
        var password: String?
        var isRetry = false
        while true {
            do {
                return try await body(password)
            } catch ArchiveEngineError.passwordRequired {
            } catch ArchiveEngineError.invalidPassword {
                isRetry = true
            }
            guard let answer = await presenter.askPassword(archiveName: archiveName, isRetry: isRetry) else {
                throw CancellationError()
            }
            password = answer
            isRetry = true
        }
    }

    private func present(_ error: Error) {
        if error is CancellationError { return }
        if let engineError = error as? ArchiveEngineError, engineError == .cancelled { return }
        presenter.showMessage(error.localizedDescription)
    }

    /// The name of a written result. Its folder is not named: iOS reports an app's folder as
    /// "Documents", not with the name Files shows.
    private static func place(of url: URL) -> String {
        url.lastPathComponent
    }

    private static func availableURL(in folder: URL, base: String, extension fileExtension: String?) -> URL {
        func candidate(_ name: String) -> URL {
            let url = folder.appendingPathComponent(name, isDirectory: fileExtension == nil)
            return fileExtension.map { url.appendingPathExtension($0) } ?? url
        }
        var url = candidate(base)
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = candidate("\(base) \(number)")
            number += 1
        }
        return url
    }
}

/// The folders the user allowed Zforge to write into, kept as bookmarks.
@MainActor
final class MobileFolderAccess {
    private static let defaultsKey = "mobileAllowedFolders"
    private let defaults: UserDefaults
    private var bookmarks: [Data]
    private var folders: [URL] = []

    init(defaults: UserDefaults = ZforgeDefaults.application) {
        self.defaults = defaults
        bookmarks = defaults.array(forKey: Self.defaultsKey) as? [Data] ?? []
        // The app's own folder (On My iPhone/iPad › Zforge) is always writable.
        folders = [FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]]
        for bookmark in bookmarks {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) {
                _ = url.startAccessingSecurityScopedResource()
                folders.append(url)
            }
        }
    }

    func covers(_ folder: URL) -> Bool {
        folders.contains { Self.isInside(folder, $0) }
    }

    /// Revokes every folder the user allowed; the app's own folder stays writable.
    func forgetAll() {
        for folder in folders.dropFirst() { folder.stopAccessingSecurityScopedResource() }
        folders = Array(folders.prefix(1))
        bookmarks = []
        defaults.removeObject(forKey: Self.defaultsKey)
    }

    func add(_ url: URL) {
        _ = url.startAccessingSecurityScopedResource()
        folders.append(url)
        if let bookmark = try? url.bookmarkData() {
            bookmarks.append(bookmark)
            defaults.set(bookmarks, forKey: Self.defaultsKey)
        }
    }

    /// Whether `folder` is `root` or inside it, compared by path components.
    static func isInside(_ folder: URL, _ root: URL) -> Bool {
        let inner = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let outer = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        return inner.count >= outer.count && Array(inner.prefix(outer.count)) == outer
    }
}
