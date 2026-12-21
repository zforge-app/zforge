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
    let folders: MobileFolderAccess
    let profiles: MobileCompressionProfiles
    /// Closes the window's document, which shows the launch scene again.
    @ObservationIgnored var closeDocument: () -> Void = {}

    /// The archive on disk the window shows, and its root level.
    private(set) var archiveURL: URL?
    private(set) var rootLocation: BrowserLocation?
    private(set) var isOpening = false
    var path: [BrowserLocation] = [] {
        didSet {
            closeInnerSessionsOutsidePath()
            // What the stage showed belongs to the level that was left.
            if path != oldValue {
                focusedItem = nil
                editingSelection = nil
            }
        }
    }
    private(set) var titles: [BrowserLocation: String] = [:]
    /// The size of the archive on disk, for the stage.
    private(set) var archiveSize: Int64?
    /// The folder or archive that was opened to reach each level under the root.
    private(set) var levelItems: [BrowserLocation: BrowserItem] = [:]
    /// The number of items each visited level lists.
    private(set) var levelCounts: [BrowserLocation: Int] = [:]
    /// The item a tap put on the stage (iPhone Duo, see `DuoFold`).
    private(set) var focusedItem: BrowserItem?
    /// The items checked on the visible level while it is in Edit mode; nil outside Edit mode.
    var editingSelection: [BrowserItem]?
    /// Changes when something changes what listings show, so visible lists reload. Operations
    /// do not change it: none of them changes the open archive.
    private(set) var revision = 0

    @ObservationIgnored private var rootSessionID: UUID?
    @ObservationIgnored private var innerRoots: [(location: BrowserLocation, sessionID: UUID)] = []
    @ObservationIgnored private var accessedArchive: URL?
    @ObservationIgnored private var cancelCurrent: (() -> Void)?
    /// Settings › Extract To, read at each extraction. Tests give their own instead of
    /// changing the process's setting, which suites running alongside would also read.
    @ObservationIgnored private let extractTo: () -> MobileSettings.ExtractTo

    /// The opening whose archive the window shows or is about to show; nil once it was closed.
    @ObservationIgnored private var currentOpening: Opening?
    /// The window is gone: nothing more is opened or started for it.
    @ObservationIgnored private var windowIsClosed = false

    /// One opening of a document. Another archive can arrive from another app while one is
    /// still opening, so each opening checks that it is the current one before it changes
    /// what the window shows.
    private final class Opening {
        var task: Task<Void, Never>?
    }

    init(presenter: MobilePresenter, folders: MobileFolderAccess = MobileFolderAccess(),
         profiles: MobileCompressionProfiles = MobileCompressionProfiles(),
         extractTo: @escaping () -> MobileSettings.ExtractTo = { MobileSettings.extractTo }) {
        self.presenter = presenter
        self.folders = folders
        self.profiles = profiles
        self.extractTo = extractTo
    }

    // MARK: - Archive screen

    /// Opens the window's document, in place of the archive shown and of any still opening: that
    /// one is cancelled, its password prompt included, and changes nothing here any more.
    func openDocument(_ url: URL) async {
        let sessions = leaveArchive()
        guard !windowIsClosed else { return await closeSessions(sessions) }
        let opening = Opening()
        currentOpening = opening
        isOpening = true
        let task = Task {
            await closeSessions(sessions)
            await open(url, as: opening)
        }
        opening.task = task
        await task.value
    }

    private func open(_ url: URL, as opening: Opening) async {
        // The opening holds the archive's security scope until the window shows it.
        var scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let result = try await withPassword(archiveName: url.lastPathComponent) { password in
                try await self.engine.openArchive(at: url, password: password)
            }
            guard opening === currentOpening else { return await closeSessions([result.address.sessionID]) }
            if scoped { accessedArchive = url }
            scoped = false
            isOpening = false
            let location = BrowserLocation.archive(result.address)
            titles = [location: result.displayName]
            rootSessionID = result.address.sessionID
            archiveURL = url
            archiveSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
            rootLocation = location
            path = []
        } catch {
            guard opening === currentOpening else { return }
            present(error)
            close()
        }
    }

    /// Back to the launch scene.
    func close() {
        let sessions = leaveArchive()
        Task { await closeSessions(sessions) }
        closeDocument()
    }

    /// The window closed (its scene was disconnected): every prompt still waiting is answered as
    /// cancelled, the operation in progress is cancelled, and the archive is closed.
    func windowDidClose() {
        windowIsClosed = true
        presenter.windowDidClose()
        cancelOperation()
        close()
    }

    /// Cancels the opening in progress and forgets the archive the window shows, at once, so
    /// that nothing opened afterwards is affected. Returns the engine sessions to close.
    private func leaveArchive() -> [UUID] {
        currentOpening?.task?.cancel()
        currentOpening = nil
        isOpening = false
        let sessions = innerRoots.map(\.sessionID) + [rootSessionID].compactMap { $0 }
        innerRoots = []
        rootSessionID = nil
        rootLocation = nil
        archiveURL = nil
        archiveSize = nil
        path = []
        titles = [:]
        levelItems = [:]
        levelCounts = [:]
        focusedItem = nil
        editingSelection = nil
        accessedArchive?.stopAccessingSecurityScopedResource()
        accessedArchive = nil
        return sessions
    }

    /// Closes engine sessions in a task of its own: the caller's may have been cancelled.
    private func closeSessions(_ sessions: [UUID]) async {
        guard !sessions.isEmpty else { return }
        await Task { [engine] in
            for session in sessions { await engine.closeSession(session) }
        }.value
    }

    func title(for location: BrowserLocation) -> String {
        if let title = titles[location] { return title }
        if case let .archive(address) = location { return (address.internalPath as NSString).lastPathComponent }
        return ""
    }

    func items(at location: BrowserLocation) async throws -> [BrowserItem] {
        guard case let .archive(address) = location else { return [] }
        let items = try await engine.items(at: address)
        let listed = BrowserSort().sorted(MobileSettings.showHiddenFiles ? items : items.filter { !$0.isHidden })
        levelCounts[location] = listed.count
        return listed
    }

    /// A tap on a row: a folder or an archive opens as the next level; a file opens in Quick
    /// Look, or, in a window the iPhone Duo's fold divides, goes on the stage, where Quick Look
    /// is one button away.
    func activate(_ item: BrowserItem) async {
        if item.isContainer {
            titles[item.location] = item.name
            levelItems[item.location] = item
            path.append(item.location)
        } else if item.isArchive {
            let opening = currentOpening
            do {
                let result = try await withPassword(archiveName: item.name) { password in
                    try await self.engine.openInnerArchive(item: item, password: password)
                }
                // Another archive took the window meanwhile, or it was closed.
                guard opening === currentOpening else { return await closeSessions([result.address.sessionID]) }
                let location = BrowserLocation.archive(result.address)
                titles[location] = result.displayName
                levelItems[location] = item
                innerRoots.append((location, result.address.sessionID))
                path.append(location)
            } catch {
                guard opening === currentOpening else { return }
                present(error)
            }
        } else if fold != nil {
            focusedItem = item
        } else {
            await preview(item)
        }
    }

    // MARK: - Stage (iPhone Duo)

    /// The fold dividing this window; nil on every device and in every window without one.
    var fold: DuoFold? { presenter.foldState.fold }

    /// The level the archive screen shows.
    var currentLocation: BrowserLocation? { path.last ?? rootLocation }

    /// What the stage shows: the checked items in Edit mode, else the item a tap put there,
    /// else the folder or archive the list is in.
    var stageContent: MobileStageContent? {
        guard let location = currentLocation else { return nil }
        if let editingSelection { return .selection(editingSelection) }
        if let focusedItem { return .item(focusedItem) }
        let count = levelCounts[location]
        if let opened = levelItems[location] {
            return .level(MobileLevelSummary(
                name: title(for: location), isFolder: opened.isDirectory, kind: opened.displayKind(locale: nil),
                size: opened.isDirectory ? nil : opened.size, date: opened.isDirectory ? opened.modificationDate : nil,
                itemCount: count))
        }
        return .level(MobileLevelSummary(
            name: title(for: location), isFolder: false, kind: AppLocalization.string("Archive"),
            size: archiveSize, date: nil, itemCount: count))
    }

    /// The file to draw on the stage for `item`, extracted into the app's temporary directory.
    /// Nil when the item is not previewed without being asked for: over the automatic preview
    /// limit, or needing a password. Quick Look, an explicit action, has neither limit.
    func stagePreview(of item: BrowserItem) async -> URL? {
        guard let archive = archiveURL,
              ArchivePreviewLimits.defaults.allowsAutomaticPreview(of: item, on: ArchiveVolumeKind.of(archive))
        else { return nil }
        return try? await engine.materialize(item: item, purpose: .preview, automaticLimit: nil, password: nil)
    }

    private func closeInnerSessionsOutsidePath() {
        let visible = Set(path)
        let closing = innerRoots.filter { !visible.contains($0.location) }
        guard !closing.isEmpty else { return }
        innerRoots.removeAll { !visible.contains($0.location) }
        for root in closing {
            titles.removeValue(forKey: root.location)
            levelItems.removeValue(forKey: root.location)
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

    /// Extracts items of the open archive next to the archive on disk. Encrypted contents ask
    /// for the password of the archive that holds them, as Extract All does; the engine keeps
    /// the one that worked for the session (D-122).
    func extract(_ items: [BrowserItem]) async {
        guard let archive = archiveURL else { return }
        var archiveName = archive.lastPathComponent
        if case let .archive(address) = items.first?.location,
           let name = try? await engine.archiveHierarchy(for: address).last {
            archiveName = name
        }
        let done: Void? = await write(
            into: archive.deletingLastPathComponent(), pickingEveryTime: extractTo() == .ask,
            title: AppLocalization.string("Extracting selected items…")
        ) { [archiveName] model, folder, progress in
            try await model.withPassword(archiveName: archiveName) { password in
                try await model.engine.extractItems(
                    items, to: folder, password: password,
                    resolveConflict: { conflict in await model.presenter.askConflict(conflict) },
                    progress: progress)
            }
        }
        if done != nil {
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
            let name = ArchiveNaming.extractionDirectoryName(for: url.lastPathComponent, fallback: url.lastPathComponent)
            let destination = await write(
                into: url.deletingLastPathComponent(), pickingEveryTime: extractTo() == .ask,
                title: AppLocalization.string("Extracting “\(url.lastPathComponent)”…")
            ) { model, folder, progress in
                let destination = Self.availableURL(in: folder, base: name, extension: nil)
                try await model.withPassword(archiveName: url.lastPathComponent) { password in
                    try await model.engine.extractArchive(
                        at: url, to: destination, password: password,
                        resolveConflict: { conflict in await model.presenter.askConflict(conflict) },
                        progress: progress)
                }
                return destination
            }
            guard let destination else { return }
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

    /// Compresses items into a new archive next to them, named after the item: with the default
    /// profile (Compress), or with a profile and options the user adjusts (Compress Custom…, and
    /// Compress when the default profile requires a password).
    func compress(_ urls: [URL], custom: Bool) async {
        guard let first = urls.first else { return }
        let scoped = urls.map { $0.startAccessingSecurityScopedResource() }
        defer { for (url, didStart) in zip(urls, scoped) where didStart { url.stopAccessingSecurityScopedResource() } }
        let suggested = urls.count == 1 ? ArchiveNaming.baseName(first.lastPathComponent) : "Archive"
        var options = profiles.defaultProfile.options
        var password: String?
        var name = suggested
        if custom || options.requiresPassword {
            guard let choice = await presenter.compressionChoice(suggestedName: suggested, profiles: profiles) else { return }
            options = choice.options
            password = choice.password
            name = choice.name
        }
        // The device's threads, fewer threads or a smaller dictionary when memory is short.
        let fitted = MobileCompressionMemory.fitting(options)
        let output = await write(
            into: first.deletingLastPathComponent(), title: AppLocalization.string("Compressing selected items…")
        ) { [name, password] model, folder, progress in
            let output = Self.availableURL(in: folder, base: name, extension: fitted.format.fileExtension)
            try await model.engine.createArchive(from: urls, outputURL: output, options: fitted, password: password, progress: progress)
            return output
        }
        if let output {
            presenter.toast(AppLocalization.string("Archive created successfully."), detail: Self.place(of: output))
        }
    }

    // MARK: - Writing

    /// Runs `body` with a progress panel in the folder to write into for `folder`: that folder
    /// when Zforge may write there, otherwise the one the user allows. Nil when it failed or
    /// was cancelled.
    ///
    /// iOS gives Zforge only the items the user picked, so the first write into a folder asks
    /// for it once in the system folder picker, already on that folder; the permission is
    /// remembered, and picking another folder writes there instead. When the system refuses a
    /// write in a remembered folder after all, its permission was lost: the folder is asked for
    /// again and `body` runs once more. `pickingEveryTime` opens the picker for every write
    /// instead (Settings › Extract To › Ask Each Time).
    private func write<T: Sendable>(
        into folder: URL, pickingEveryTime: Bool = false, title: String,
        _ body: @escaping (MobileAppModel, URL, @escaping ArchiveProgressHandler) async throws -> T
    ) async -> T? {
        var remembered = !pickingEveryTime && folders.canWrite(into: folder)
        var destination = folder
        if !remembered {
            guard let asked = pickingEveryTime ? await pickedFolder(startingAt: folder) : await allowedFolder(folder)
            else { return nil }
            destination = asked
        }
        while true {
            let target = destination
            switch await run(title, { model, progress in try await body(model, target, progress) }) {
            case let .success(value):
                return value
            case let .failure(error):
                guard remembered, Self.isWriteRefusal(error) else {
                    present(error)
                    return nil
                }
                guard let asked = await allowedFolder(folder) else { return nil }
                destination = asked
                remembered = false
            }
        }
    }

    /// Asks for `folder` (“Allow Zforge to Access This Folder”, then the system folder picker
    /// opened on it) and returns where to write: `folder`, or another folder the user picked.
    private func allowedFolder(_ folder: URL) async -> URL? {
        // Asked because Zforge cannot write there: what was remembered around it is lost.
        folders.forgetFolders(around: folder)
        guard await presenter.askFolderAccess(),
              let picked = await pickedFolder(startingAt: folder) else { return nil }
        return MobileFolderAccess.isInside(folder, picked) ? folder : picked
    }

    /// The folder the user picks in the system folder picker opened on `folder`, remembered
    /// unless it is already allowed.
    private func pickedFolder(startingAt folder: URL) async -> URL? {
        guard let picked = await presenter.pickFolder(startingAt: folder) else { return nil }
        if !folders.canWrite(into: picked) {
            folders.forgetFolders(around: picked)
            folders.add(picked)
        }
        return picked
    }

    /// Whether the system refused a write for lack of permission.
    private static func isWriteRefusal(_ error: Error) -> Bool {
        if let error = error as? CocoaError { return error.code == .fileWriteNoPermission }
        if let error = error as? POSIXError { return error.code == .EACCES || error.code == .EPERM }
        return false
    }

    /// A setting that changes listings (Show hidden files) reloads the visible ones.
    func settingsChanged() {
        revision += 1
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
        switch await run(title, body) {
        case .success:
            return true
        case let .failure(error):
            present(error)
            return false
        }
    }

    /// Runs `body` with a progress panel, which is closed before the result is returned, so
    /// whatever reports the result is never shown under or over the panel.
    ///
    /// The panel shows no fraction: the engine reports none while 7-Zip works, only the start
    /// and end of its phases, which left the bar at 0% through an extraction and full through a
    /// compression (2026-12-14). Those reports are ignored.
    private func run<T: Sendable>(
        _ title: String,
        _ body: @escaping (MobileAppModel, @escaping ArchiveProgressHandler) async throws -> T
    ) async -> Result<T, Error> {
        guard !windowIsClosed else { return .failure(CancellationError()) }
        let progress = presenter.showProgress(title) { [weak self] in self?.cancelOperation() }
        let handler: ArchiveProgressHandler = { _ in }
        let task = Task { () -> Result<T, Error> in
            do {
                return .success(try await body(self, handler))
            } catch {
                return .failure(error)
            }
        }
        cancelCurrent = { task.cancel() }
        let result = await task.value
        presenter.hideProgress(progress)
        cancelCurrent = nil
        return result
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

/// The folders the user allowed Zforge to write into, kept as bookmarks (Settings ▸ Allowed
/// Folders lists them and revokes them).
///
/// A remembered folder is not proof of a permission: a bookmark can come back without it (one
/// stored on the user's iPad did, 2026-12-10), and the system can withdraw it. So a folder
/// counts as allowed only while the system lets Zforge write into it.
@MainActor
@Observable
final class MobileFolderAccess {
    struct Folder: Identifiable {
        let id = UUID()
        let url: URL
        /// Nil when the system gave no bookmark: the folder stays allowed until the app quits.
        let bookmark: Data?
        /// Whether this entry holds the folder's security scope open, to close it when revoked.
        fileprivate let isAccessing: Bool
    }

    private static let defaultsKey = "mobileAllowedFolders"
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isWritable: (URL) -> Bool
    /// The app's own folder (On My iPhone/iPad › Zforge), always writable and never listed.
    @ObservationIgnored private let ownFolder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private(set) var folders: [Folder] = []

    init(defaults: UserDefaults = ZforgeDefaults.application,
         isWritable: @escaping (URL) -> Bool = { FileManager.default.isWritableFile(atPath: $0.path) }) {
        self.defaults = defaults
        self.isWritable = isWritable
        var renewed = false
        for bookmark in defaults.array(forKey: Self.defaultsKey) as? [Data] ?? [] {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) else { continue }
            let isAccessing = url.startAccessingSecurityScopedResource()
            // A stale bookmark still resolves, but has to be made again to keep doing so.
            let current = stale ? (try? url.bookmarkData()) ?? bookmark : bookmark
            renewed = renewed || current != bookmark
            folders.append(Folder(url: url, bookmark: current, isAccessing: isAccessing))
        }
        if renewed { save() }
    }

    /// Whether Zforge can write into `folder` now: the app's own folder, or a folder inside an
    /// allowed one whose permission still holds.
    func canWrite(into folder: URL) -> Bool {
        if Self.isInside(folder, ownFolder) { return true }
        return folders.contains { Self.isInside(folder, $0.url) } && isWritable(folder)
    }

    /// Remembers a folder the user just picked. Its security scope is opened first: the
    /// bookmark made while it is open is the one that carries the permission to a later launch.
    func add(_ url: URL) {
        let isAccessing = url.startAccessingSecurityScopedResource()
        let entry = Folder(url: url, bookmark: try? url.bookmarkData(), isAccessing: isAccessing)
        // Picked again: the new permission replaces the entry it had.
        let path = Self.components(url)
        for replaced in folders where Self.components(replaced.url) == path { close(replaced) }
        folders.removeAll { Self.components($0.url) == path }
        folders.append(entry)
        save()
    }

    /// Forgets the allowed folders around `folder`, after the system refused a write there:
    /// they no longer hold a permission, and Allowed Folders must not list them.
    func forgetFolders(around folder: URL) {
        let lost = folders.filter { Self.isInside(folder, $0.url) }
        guard !lost.isEmpty else { return }
        lost.forEach(close)
        folders.removeAll { entry in lost.contains { $0.id == entry.id } }
        save()
    }

    func remove(_ id: Folder.ID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        close(folders.remove(at: index))
        save()
    }

    /// Revokes every folder the user allowed; the app's own folder stays writable.
    func forgetAll() {
        folders.forEach(close)
        folders = []
        save()
    }

    private func close(_ folder: Folder) {
        if folder.isAccessing { folder.url.stopAccessingSecurityScopedResource() }
    }

    private func save() {
        defaults.set(folders.compactMap(\.bookmark), forKey: Self.defaultsKey)
    }

    /// Whether `folder` is `root` or inside it, compared by path components.
    static func isInside(_ folder: URL, _ root: URL) -> Bool {
        let inner = components(folder)
        let outer = components(root)
        return inner.count >= outer.count && Array(inner.prefix(outer.count)) == outer
    }

    private static func components(_ url: URL) -> [String] {
        url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    }
}
