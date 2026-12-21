import AppKit
import Foundation

/// Where a windowless extraction writes.
nonisolated enum WindowlessExtractionTarget: Equatable, Sendable {
    /// The archive's own folder (Extract Here).
    case here
    /// A folder named after the archive, next to it (Extract to “Name”, and ZF-78).
    case named
    /// A folder the user chooses when the operation starts (Extract…).
    case choose
}

/// An operation from Finder that needs no browser window: every action of the Zforge
/// submenu except Open, and the archives Finder opens to extract (ZF-78).
nonisolated enum WindowlessOperation: Equatable, Sendable {
    case extract([URL], to: WindowlessExtractionTarget)
    case validate([URL])
    case compress([URL], custom: Bool)
    case addToArchive([URL])

    /// The operation for an action chosen in Finder's Zforge submenu; nil for Open, whose
    /// purpose is to browse the archive in a window.
    init?(_ request: FinderMenuRequest) {
        let urls = request.urls
        // Any volume of a split archive extracts or validates the whole set, once (ZF-83).
        switch request.action {
        case .open, .removeFromArchive: return nil
        case .extractHere: self = .extract(ArchiveVolumeName.onePerSet(urls), to: .here)
        case .extractNamed: self = .extract(ArchiveVolumeName.onePerSet(urls), to: .named)
        case .extractChoose: self = .extract(ArchiveVolumeName.onePerSet(urls), to: .choose)
        case .validate: self = .validate(ArchiveVolumeName.onePerSet(urls))
        case .compress: self = .compress(urls, custom: false)
        case .compressCustom: self = .compress(urls, custom: true)
        case .addToArchive: self = .addToArchive(urls)
        }
    }
}

/// What the progress panel says is running, and about which item.
nonisolated enum WindowlessActivity: Equatable, Sendable {
    case extracting(String)
    case validating(String)
    /// The archive being created.
    case compressing(String)
    /// The archive receiving the items.
    case adding(String)

    var subject: String {
        switch self {
        case let .extracting(name), let .validating(name), let .compressing(name), let .adding(name): name
        }
    }
}

/// Why an archive's password is asked.
nonisolated enum WindowlessPasswordPurpose: Equatable, Sendable {
    case extract, validate, update
}

/// An operation that did not complete, reported in an alert.
nonisolated struct WindowlessFailure: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case extract, validate, compress, add }
    let kind: Kind
    /// The archive the operation reads or writes.
    let subject: String
    let reason: String
}

/// A completed operation, reported in a notification.
nonisolated struct WindowlessSuccess: Equatable, Sendable {
    /// The item the operation produced or checked.
    let title: String
    let message: String
    /// What clicking the notification shows in Finder.
    let reveal: [URL]
}

/// The choices of Compress Custom….
struct WindowlessCompressionChoice {
    let options: CompressionOptions
    let password: String?
    let outputURL: URL
    let tags: [String]
}

/// The interface of operations that run without a browser window (ZF-78, ZF-114): a
/// progress panel, the questions an operation can raise, alerts for failures and a
/// notification when it completes. Everything is app-level.
@MainActor
protocol WindowlessOperationPresenting: AnyObject, Sendable {
    func showProgress(_ activity: WindowlessActivity, cancel: @escaping @MainActor () -> Void)
    /// The completed fraction, or nil while it is unknown.
    func updateProgress(_ fraction: Double?)
    func hideProgress()
    /// A folder chosen by the user to grant access to `folder` (it or a parent); nil when cancelled.
    func folderAccess(for folder: URL) async -> URL?
    /// The archive's password; nil when the user cancels.
    func password(archive: String, purpose: WindowlessPasswordPurpose, retry: Bool) async -> String?
    func resolveConflict(_ conflict: ArchiveConflict) async -> ArchiveConflictDecision
    /// The folder Extract… writes to; nil when cancelled.
    func chooseExtractionFolder(startingAt folder: URL) async -> URL?
    /// The archive Add to Archive… adds to; nil when cancelled.
    func chooseArchive(startingAt folder: URL) async -> URL?
    /// Whether the user confirms modifying the archive.
    func confirmAddition(itemCount: Int, archive: String) async -> Bool
    /// The password of a default profile that requires one; nil when cancelled.
    func compressionPassword() async -> String?
    /// The options, name and folder of Compress Custom…; nil when cancelled.
    func customCompression(sources: [URL], directory: URL) async -> WindowlessCompressionChoice?
    func reportFailure(_ failure: WindowlessFailure) async
    func reportInvalidArchives(_ report: ArchiveValidationReport) async
    func reportSuccess(_ success: WindowlessSuccess) async
}

/// Runs Finder operations with no browser window, one at a time, showing only their
/// progress, the questions they raise and their outcome: a notification when they
/// complete, an alert when they fail, nothing when the user cancels (ZF-78, ZF-114). A
/// folder Zforge reads or writes needs a grant, as in the browser.
@MainActor
final class WindowlessOperationCoordinator {
    static let shared = WindowlessOperationCoordinator(
        archives: ArchiveSessionClient(engine: .shared), grants: grantStore(arguments: ProcessInfo.processInfo.arguments),
        presenter: WindowlessOperationPanelPresenter())

    /// The Finder UI fixture's files are in Zforge's own container, which the sandbox always
    /// opens; its browser windows use the fixture grants, so its windowless actions do too.
    static func grantStore(arguments: [String]) -> any AccessGrantStoring {
        arguments.contains("--ui-finder-fixtures") ? UIFixtureAccessGrantStore() : AccessGrantStore()
    }

    private let archives: any ArchiveServing
    private let grants: any AccessGrantStoring
    private let presenter: any WindowlessOperationPresenting
    private let preferences: FileBrowserPreferences
    private var queue: [WindowlessOperation] = []
    private var running: Task<Void, Never>?
    private var current: Task<Void, Error>?
    private var cancelsQueue = false
    private var idleWaiters: [CheckedContinuation<Void, Never>] = []
    /// Called each time the last waiting operation ends.
    var onIdle: (@MainActor () -> Void)?

    init(archives: any ArchiveServing, grants: any AccessGrantStoring, presenter: any WindowlessOperationPresenting,
         preferences: FileBrowserPreferences = .shared) {
        self.archives = archives
        self.grants = grants
        self.presenter = presenter
        self.preferences = preferences
    }

    var isIdle: Bool { queue.isEmpty && running == nil }

    private var locale: Locale? { preferences.language.locale }

    /// Extracts archives Finder opened into folders named after them (ZF-78). Each archive
    /// is its own operation; one already waiting is not added again.
    func extract(_ urls: [URL]) {
        for url in urls.map(\.standardizedFileURL) where !queue.contains(where: { operation in
            guard case let .extract(waiting, .named) = operation else { return false }
            return waiting.contains { ArchiveVolumeName.setKey(for: $0) == ArchiveVolumeName.setKey(for: url) }
        }) {
            enqueue(.extract([url], to: .named))
        }
    }

    func perform(_ operation: WindowlessOperation) {
        enqueue(operation)
    }

    private func enqueue(_ operation: WindowlessOperation) {
        queue.append(operation)
        guard running == nil else { return }
        cancelsQueue = false
        running = Task { [weak self] in await self?.drain() }
    }

    /// Cancels the running operation and drops the waiting ones (quitting Zforge).
    func cancelAll() {
        cancelsQueue = true
        queue.removeAll()
        current?.cancel()
    }

    func waitUntilIdle() async {
        guard !isIdle else { return }
        await withCheckedContinuation { idleWaiters.append($0) }
    }

    private func drain() async {
        while !queue.isEmpty, !cancelsQueue {
            switch queue.removeFirst() {
            case let .extract(urls, target): await extract(urls, to: target)
            case let .validate(urls): await validate(urls)
            case let .compress(urls, custom): await compress(urls, custom: custom)
            case let .addToArchive(urls): await add(urls)
            }
        }
        await grants.stopAll()
        running = nil
        let waiters = idleWaiters
        idleWaiters.removeAll()
        waiters.forEach { $0.resume() }
        onIdle?()
    }

    // MARK: Running

    private enum Outcome {
        case success
        case needsPassword
        case cancelled
        case failure(any Error)
    }

    /// Runs one engine call with the progress panel shown; Cancel in the panel cancels it.
    private func run(_ activity: WindowlessActivity,
                     _ body: @escaping @Sendable (@escaping ArchiveProgressHandler) async throws -> Void) async -> Outcome {
        let presenter = self.presenter
        let attempt = Task {
            try await body { progress in Task { @MainActor in presenter.updateProgress(progress.fraction) } }
        }
        current = attempt
        presenter.showProgress(activity) { [weak self] in self?.current?.cancel() }
        let result = await attempt.result
        current = nil
        presenter.hideProgress()
        switch result {
        case .success: return .success
        case let .failure(error):
            if [.passwordRequired, .invalidPassword].contains(error as? ArchiveEngineError) { return .needsPassword }
            if error is CancellationError || error as? ArchiveEngineError == .cancelled || cancelsQueue { return .cancelled }
            return .failure(error)
        }
    }

    /// Runs `body` until it completes, asking for the password each time the archive needs
    /// one; nil when the user cancels.
    private func runAskingPassword(_ activity: WindowlessActivity, archive: String, purpose: WindowlessPasswordPurpose,
                                   _ body: @escaping @Sendable (String?, @escaping ArchiveProgressHandler) async throws -> Void)
        async -> Outcome {
        var password: String?
        var asked = false
        while !cancelsQueue {
            let attempt = password
            let outcome = await run(activity) { progress in try await body(attempt, progress) }
            guard case .needsPassword = outcome else { return outcome }
            guard !cancelsQueue,
                  let supplied = await presenter.password(archive: archive, purpose: purpose, retry: asked)
            else { return .cancelled }
            password = supplied
            asked = true
        }
        return .cancelled
    }

    // MARK: Extract

    private func extract(_ archiveURLs: [URL], to target: WindowlessExtractionTarget) async {
        guard let first = archiveURLs.first else { return }
        var chosen: URL?
        if target == .choose {
            guard let folder = await presenter.chooseExtractionFolder(startingAt: first.deletingLastPathComponent())
            else { return }
            chosen = folder
        }
        var destinations: [URL] = []
        for archive in archiveURLs where !cancelsQueue {
            let name = archive.lastPathComponent
            let folder = archive.deletingLastPathComponent()
            guard await prepareAccess(to: folder, failure: .extract, subject: name) else { return }
            let destination = switch target {
            case .here: folder
            case .named: folder.appendingPathComponent(ArchiveNaming.extractionDirectoryName(
                for: name, fallback: AppLocalization.string("Archive", locale: locale)), isDirectory: true)
            case .choose: chosen ?? folder
            }
            // The engine creates the folder first; one left empty by a cancelled or failed
            // extraction is removed unless it was already there.
            let destinationExisted = FileManager.default.fileExists(atPath: destination.path)
            defer { if !destinationExisted { Self.removeIfEmpty(destination) } }
            let presenter = self.presenter
            let archives = self.archives
            let outcome = await runAskingPassword(.extracting(name), archive: name, purpose: .extract) { password, progress in
                try await archives.extractArchive(
                    at: archive, to: destination, password: password,
                    resolveConflict: { conflict in await presenter.resolveConflict(conflict) }, progress: progress)
            }
            switch outcome {
            case .success: destinations.append(destination)
            // Cancel (panel, password or conflict) stops the whole operation, without an alert.
            case .cancelled, .needsPassword: return
            case let .failure(error):
                await presenter.reportFailure(WindowlessFailure(
                    kind: .extract, subject: name, reason: error.localizedDescription))
                return
            }
        }
        guard destinations.count == archiveURLs.count else { return }
        // Here, the items join the archive's folder: Finder shows the archive among them.
        let reveal = target == .here ? archiveURLs : Array(Set(destinations)).sorted { $0.path < $1.path }
        await presenter.reportSuccess(WindowlessSuccess(
            title: Self.names(archiveURLs, locale: locale),
            message: AppLocalization.string("Archives extracted successfully.", locale: locale),
            reveal: reveal))
    }

    private static func removeIfEmpty(_ folder: URL) {
        guard let contents = try? FileManager.default.contentsOfDirectory(atPath: folder.path), contents.isEmpty else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Validate

    /// Tests every archive and lists the invalid ones at the end, by name and reason, as the
    /// browser does (OR-26). Cancel stops it; the invalid archives found before are listed.
    private func validate(_ archiveURLs: [URL]) async {
        var failures: [ArchiveValidationReport.Failure] = []
        var tested = 0
        testing: for archive in archiveURLs where !cancelsQueue {
            let name = archive.lastPathComponent
            guard await prepareAccess(to: archive.deletingLastPathComponent(), failure: .validate, subject: name)
            else { break }
            let archives = self.archives
            let outcome = await runAskingPassword(.validating(name), archive: name, purpose: .validate) { password, _ in
                try await archives.testArchive(at: archive, password: password)
            }
            switch outcome {
            case .success: tested += 1
            case .cancelled, .needsPassword: break testing
            case let .failure(error):
                failures.append(ArchiveValidationReport.Failure(url: archive, reason: error.localizedDescription))
                tested += 1
            }
        }
        if !failures.isEmpty {
            await presenter.reportInvalidArchives(ArchiveValidationReport(
                failures: failures, archiveCount: archiveURLs.count, testedCount: tested))
        } else if tested == archiveURLs.count, !archiveURLs.isEmpty {
            await presenter.reportSuccess(WindowlessSuccess(
                title: Self.names(archiveURLs, locale: locale),
                message: AppLocalization.string("Archives validated successfully.", locale: locale),
                reveal: archiveURLs))
        }
    }

    // MARK: Compress

    private func compress(_ sources: [URL], custom: Bool) async {
        guard let directory = ArchiveOutputNaming.creationDirectory(for: sources),
              await prepareAccess(toFoldersOf: sources, failure: .compress, subject: sources[0].lastPathComponent)
        else { return }
        let options: CompressionOptions
        let password: String?
        let outputURL: URL
        var tags: [String] = []
        if custom {
            guard let choice = await presenter.customCompression(sources: sources, directory: directory) else { return }
            (options, password, outputURL, tags) = (choice.options, choice.password, choice.outputURL, choice.tags)
            guard !ArchiveOutputNaming.exists(outputURL, options: options) else {
                await presenter.reportFailure(WindowlessFailure(
                    kind: .compress, subject: outputURL.lastPathComponent,
                    reason: AppLocalization.string("An archive with that name already exists.", locale: locale)))
                return
            }
        } else {
            let profile = preferences.defaultCompressionProfile
            options = profile.options
            if options.requiresPassword {
                var supplied = preferences.sessionPassword(for: profile.id)
                if supplied.isEmpty { supplied = await presenter.compressionPassword() ?? "" }
                guard !supplied.isEmpty else { return }
                preferences.setSessionPassword(supplied, for: profile.id)
                password = supplied
            } else {
                password = nil
            }
            outputURL = ArchiveOutputNaming.uniqueURL(for: sources, in: directory, format: options.format)
        }
        // A folder chosen in Compress Custom… is reached through the panel's access.
        let outputFolder = outputURL.deletingLastPathComponent()
        let scoped = outputFolder.startAccessingSecurityScopedResource()
        defer { if scoped { outputFolder.stopAccessingSecurityScopedResource() } }
        let archives = self.archives
        let outcome = await run(.compressing(outputURL.lastPathComponent)) { progress in
            try await archives.createArchive(
                from: sources, outputURL: outputURL, options: options, password: password, progress: progress)
        }
        switch outcome {
        case .success: break
        case .cancelled, .needsPassword: return
        case let .failure(error):
            await presenter.reportFailure(WindowlessFailure(
                kind: .compress, subject: outputURL.lastPathComponent, reason: error.localizedDescription))
            return
        }
        var message = AppLocalization.string("Archive created successfully.", locale: locale)
        if !tags.isEmpty {
            var values = URLResourceValues()
            values.tagNames = tags
            var tagged = outputURL
            if (try? tagged.setResourceValues(values)) == nil {
                message = AppLocalization.string("Archive created, but tags could not be applied.", locale: locale)
            }
        }
        await presenter.reportSuccess(WindowlessSuccess(
            title: outputURL.lastPathComponent, message: message, reveal: [outputURL]))
    }

    // MARK: Add to Archive

    private func add(_ sources: [URL]) async {
        guard let directory = ArchiveOutputNaming.creationDirectory(for: sources),
              await prepareAccess(toFoldersOf: sources, failure: .add, subject: sources[0].lastPathComponent),
              let archive = await presenter.chooseArchive(startingAt: directory)
        else { return }
        let name = archive.lastPathComponent
        // Spanned ZIP and RAR split archives cannot be written (ZF-83); `.NNN` sets can.
        let refusal: String? = if ArchiveVolumeName.parse(archive).map(\.scheme.isNumbered) == false {
            AppLocalization.string("Multi-volume archives cannot be updated.", locale: locale)
        } else if !ArchiveFormatRegistry.supportsUpdating(name) {
            AppLocalization.string("Only ZIP and 7z archives can be updated.", locale: locale)
        } else {
            nil
        }
        if let refusal {
            await presenter.reportFailure(WindowlessFailure(kind: .add, subject: name, reason: refusal))
            return
        }
        guard await presenter.confirmAddition(itemCount: sources.count, archive: name) else { return }
        // The archive chosen in the panel is reached through the panel's access.
        let scoped = archive.startAccessingSecurityScopedResource()
        defer { if scoped { archive.stopAccessingSecurityScopedResource() } }
        let archives = self.archives
        let outcome = await runAskingPassword(.adding(name), archive: name, purpose: .update) { password, progress in
            try await archives.addItems(from: sources, to: archive, internalPath: "", password: password, progress: progress)
        }
        switch outcome {
        case .success:
            await presenter.reportSuccess(WindowlessSuccess(
                title: name, message: AppLocalization.string("Items added to archive successfully.", locale: locale),
                reveal: [archive]))
        case .cancelled, .needsPassword: return
        case let .failure(error):
            await presenter.reportFailure(WindowlessFailure(kind: .add, subject: name, reason: error.localizedDescription))
        }
    }

    // MARK: Access

    private func prepareAccess(toFoldersOf urls: [URL], failure: WindowlessFailure.Kind, subject: String) async -> Bool {
        var folders: [URL] = []
        for folder in urls.map({ $0.deletingLastPathComponent().standardizedFileURL }) where !folders.contains(folder) {
            folders.append(folder)
        }
        for folder in folders {
            guard await prepareAccess(to: folder, failure: failure, subject: subject) else { return false }
        }
        return true
    }

    /// The folder needs a grant, as when the browser shows it; without one the user
    /// chooses the folder (or a parent) in the same panel the browser uses. Declining is
    /// not an error.
    private func prepareAccess(to folder: URL, failure: WindowlessFailure.Kind, subject: String) async -> Bool {
        if await grants.hasGrant(for: folder), (try? await grants.activateGrant(for: folder)) != nil { return true }
        guard !cancelsQueue, let chosen = await presenter.folderAccess(for: folder) else { return false }
        do {
            try await grants.storeGrant(for: chosen)
            _ = try await grants.activateGrant(for: folder)
            return true
        } catch {
            await presenter.reportFailure(WindowlessFailure(
                kind: failure, subject: subject, reason: error.localizedDescription))
            return false
        }
    }

    /// The names of the items, as a list in the app's language.
    static func names(_ urls: [URL], locale: Locale?) -> String {
        let formatter = ListFormatter()
        formatter.locale = locale ?? AppLocalization.currentLocale
        let names = urls.map(\.lastPathComponent)
        return formatter.string(from: names) ?? names.joined(separator: ", ")
    }
}
