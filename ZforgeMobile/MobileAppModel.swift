import Foundation
import Observation

enum MobileTab: Hashable {
    case recents
    case browse
}

/// A long operation in progress, shown over the window with a Cancel button.
struct MobileOperation: Identifiable {
    let id = UUID()
    let title: String
    var fraction: Double?
}

struct MobilePasswordPrompt: Identifiable {
    let id = UUID()
    let archiveName: String
    let isRetry: Bool
    let continuation: CheckedContinuation<String?, Never>
}

struct MobileConflictPrompt: Identifiable {
    let id = UUID()
    let conflict: ArchiveConflict
    let continuation: CheckedContinuation<ArchiveConflictDecision, Never>
}

struct MobileMessage: Identifiable {
    let id = UUID()
    let title: String
    let detail: String?
}

/// The state of the iPhone and iPad app: navigation, archive sessions and the operations the
/// browser starts. The engine, its sessions and the archive models are the Mac app's own.
@MainActor
@Observable
final class MobileAppModel {
    let engine = NativeSevenZipArchiveEngine()
    let fileSystem = FileSystemService()
    let locations = MobileLocationStore()
    let recents = MobileRecentsStore()

    var selectedTab: MobileTab = .browse
    var browsePath: [BrowserLocation] = [] {
        didSet { closeSessionsOutsidePath() }
    }
    private(set) var titles: [BrowserLocation: String] = [:]
    /// Changes after every operation that can change a listing, so visible lists reload.
    private(set) var revision = 0

    var operation: MobileOperation?
    var passwordPrompt: MobilePasswordPrompt?
    var conflictPrompt: MobileConflictPrompt?
    var message: MobileMessage?
    var previewURL: URL?
    var shareURLs: [URL] = []
    var isPickingLocation = false

    private var archiveRoots: [(location: BrowserLocation, sessionID: UUID)] = []
    private var operationTask: Task<Void, Never>?
    private var externalAccess: [URL] = []

    // MARK: - Listing

    func title(for location: BrowserLocation) -> String {
        if let title = titles[location] { return title }
        switch location {
        case let .fileSystem(url): return url.lastPathComponent
        case let .archive(address): return (address.internalPath as NSString).lastPathComponent
        default: return ""
        }
    }

    func items(at location: BrowserLocation) async throws -> [BrowserItem] {
        let items: [BrowserItem]
        switch location {
        case let .fileSystem(url):
            items = try await fileSystem.items(in: url, showHidden: false, includeExtendedMetadata: false)
        case let .archive(address):
            items = try await engine.items(at: address)
        default:
            items = []
        }
        return BrowserSort().sorted(items)
    }

    // MARK: - Navigation

    func showFolder(_ url: URL, title: String) {
        let location = BrowserLocation.fileSystem(url)
        titles[location] = title
        browsePath = [location]
    }

    func activate(_ item: BrowserItem) async {
        if item.isContainer {
            titles[item.location] = item.name
            browsePath.append(item.location)
        } else if item.isArchive {
            await openArchive(item)
        } else {
            await preview(item)
        }
    }

    func openArchive(_ item: BrowserItem) async {
        do {
            let result: ArchiveOpenResult
            if case let .fileSystem(url) = item.location {
                result = try await withPassword(archiveName: item.name) { password in
                    try await self.engine.openArchive(at: url, password: password)
                }
                recents.record(url)
            } else {
                result = try await withPassword(archiveName: item.name) { password in
                    try await self.engine.openInnerArchive(item: item, password: password)
                }
            }
            pushArchive(result)
        } catch {
            present(error)
        }
    }

    func openRecent(_ url: URL) async {
        selectedTab = .browse
        let parent = url.deletingLastPathComponent()
        let location = BrowserLocation.fileSystem(parent)
        titles[location] = parent.lastPathComponent
        browsePath = [location]
        do {
            let result = try await withPassword(archiveName: url.lastPathComponent) { password in
                try await self.engine.openArchive(at: url, password: password)
            }
            recents.record(url)
            pushArchive(result)
        } catch {
            present(error)
        }
    }

    /// An archive or folder opened from Files or another app ("Open in Zforge").
    func openExternal(_ url: URL) async {
        if url.startAccessingSecurityScopedResource() { externalAccess.append(url) }
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        if isDirectory {
            selectedTab = .browse
            showFolder(url, title: url.lastPathComponent)
        } else {
            await openRecent(url)
        }
    }

    private func pushArchive(_ result: ArchiveOpenResult) {
        let location = BrowserLocation.archive(result.address)
        titles[location] = result.displayName
        archiveRoots.append((location, result.address.sessionID))
        browsePath.append(location)
    }

    private func closeSessionsOutsidePath() {
        let visible = Set(browsePath)
        let closing = archiveRoots.filter { !visible.contains($0.location) }
        guard !closing.isEmpty else { return }
        archiveRoots.removeAll { !visible.contains($0.location) }
        for root in closing {
            titles.removeValue(forKey: root.location)
            Task { await engine.closeSession(root.sessionID) }
        }
    }

    // MARK: - Actions

    func preview(_ item: BrowserItem) async {
        if let url = item.localURL {
            previewURL = url
            return
        }
        do {
            previewURL = try await engine.materialize(item: item, purpose: .preview, automaticLimit: nil)
        } catch {
            present(error)
        }
    }

    func share(_ item: BrowserItem) async {
        if let url = item.localURL {
            shareURLs = [url]
            return
        }
        do {
            shareURLs = [try await engine.materialize(item: item, purpose: .openExternally, automaticLimit: nil)]
        } catch {
            present(error)
        }
    }

    /// Extracts an archive into a folder named after it, next to it, as the Mac's Extract to "Name".
    func extractHere(_ item: BrowserItem) {
        guard let url = item.localURL else { return }
        let folderName = ArchiveNaming.extractionDirectoryName(for: item.name, fallback: item.name)
        let destination = url.deletingLastPathComponent().appendingPathComponent(folderName, isDirectory: true)
        run(title: AppLocalization.string("Extracting “\(item.name)”…")) { model, progress in
            try await model.withPassword(archiveName: item.name) { password in
                try await model.engine.extractArchive(
                    at: url, to: destination, password: password,
                    resolveConflict: { conflict in await model.resolve(conflict) },
                    progress: progress)
            }
        }
    }

    /// Extracts items of an open archive next to the archive on disk.
    func extract(_ items: [BrowserItem], from address: ArchiveAddress) {
        run(title: AppLocalization.string("Extracting selected items…")) { model, progress in
            let archive = try await model.engine.outermostArchiveURL(for: address)
            try await model.engine.extractItems(
                items, to: archive.deletingLastPathComponent(), password: nil,
                resolveConflict: { conflict in await model.resolve(conflict) },
                progress: progress)
        }
    }

    func validate(_ item: BrowserItem) {
        guard let url = item.localURL else { return }
        run(title: AppLocalization.string("Validating archives…")) { model, _ in
            try await model.withPassword(archiveName: item.name) { password in
                try await model.engine.testArchive(at: url, password: password)
            }
            model.message = MobileMessage(title: AppLocalization.string("Archives validated successfully."), detail: item.name)
        }
    }

    /// Compresses items into a ZIP archive next to them, named after the item (or "Archive").
    func compress(_ items: [BrowserItem]) {
        let urls = items.compactMap(\.localURL)
        guard let first = urls.first else { return }
        let folder = first.deletingLastPathComponent()
        let base = urls.count == 1 ? ArchiveNaming.baseName(first.lastPathComponent) : "Archive"
        let output = Self.availableURL(in: folder, base: base, extension: "zip")
        run(title: AppLocalization.string("Compressing selected items…")) { model, progress in
            try await model.engine.createArchive(
                from: urls, outputURL: output, options: CompressionOptions(format: .zip),
                password: nil, progress: progress)
        }
    }

    func delete(_ item: BrowserItem) {
        guard let url = item.localURL else { return }
        do {
            try FileManager.default.removeItem(at: url)
            revision += 1
        } catch {
            present(error)
        }
    }

    func cancelOperation() {
        operationTask?.cancel()
        Task { await engine.cancelAllOperations() }
    }

    // MARK: - Prompts

    func answerPassword(_ password: String?) {
        guard let prompt = passwordPrompt else { return }
        passwordPrompt = nil
        prompt.continuation.resume(returning: password)
    }

    func answerConflict(_ decision: ArchiveConflictDecision) {
        guard let prompt = conflictPrompt else { return }
        conflictPrompt = nil
        prompt.continuation.resume(returning: decision)
    }

    private func resolve(_ conflict: ArchiveConflict) async -> ArchiveConflictDecision {
        await withCheckedContinuation { continuation in
            conflictPrompt = MobileConflictPrompt(conflict: conflict, continuation: continuation)
        }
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
            let answer = await withCheckedContinuation { continuation in
                passwordPrompt = MobilePasswordPrompt(archiveName: archiveName, isRetry: isRetry, continuation: continuation)
            }
            guard let answer else { throw CancellationError() }
            password = answer
            isRetry = true
        }
    }

    private func run(title: String, _ body: @escaping (MobileAppModel, @escaping ArchiveProgressHandler) async throws -> Void) {
        guard operation == nil else { return }
        let current = MobileOperation(title: title)
        operation = current
        let id = current.id
        let progress: ArchiveProgressHandler = { [weak self] update in
            Task { @MainActor in
                guard let self, self.operation?.id == id else { return }
                self.operation?.fraction = update.fraction
            }
        }
        operationTask = Task {
            do {
                try await body(self, progress)
            } catch {
                present(error)
            }
            operation = nil
            operationTask = nil
            revision += 1
        }
    }

    private func present(_ error: Error) {
        if error is CancellationError { return }
        if let engineError = error as? ArchiveEngineError, engineError == .cancelled { return }
        message = MobileMessage(title: error.localizedDescription, detail: nil)
    }

    private static func availableURL(in folder: URL, base: String, extension fileExtension: String) -> URL {
        var candidate = folder.appendingPathComponent(base).appendingPathExtension(fileExtension)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(number)").appendingPathExtension(fileExtension)
            number += 1
        }
        return candidate
    }
}
