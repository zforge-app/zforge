import Foundation
@testable import Zforge

/// Grants for the folders given; a stored grant is added to them.
actor FixedGrants: AccessGrantStoring {
    private var granted: [URL]
    private(set) var stored: [URL] = []
    init(granted: [URL]) { self.granted = granted.map(\.standardizedFileURL) }
    func hasGrant(for url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return granted.contains { path == $0.path || path.hasPrefix($0.path + "/") }
    }
    func storeGrant(for url: URL) {
        stored.append(url.standardizedFileURL)
        granted.append(url.standardizedFileURL)
    }
    func activateGrant(for url: URL) throws -> URL {
        guard hasGrant(for: url) else { throw BrowserError.permissionDenied(url) }
        return url
    }
    func removeGrant(for url: URL) {}
    func stopAll() {}
}

/// Answers a windowless operation's questions as the test sets them and records, in order,
/// what the user would see: `show <subject>`, `hide`, `access <folder>`, `password <archive>
/// retry=<Bool>`, `conflict <path>`, `choose-folder`, `choose-archive`, `confirm <count>
/// <archive>`, `compression-password`, `custom`, `failure <subject>`, `invalid <count>` and
/// `success <title>`.
@MainActor
final class WindowlessRecordingPresenter: WindowlessOperationPresenting {
    private(set) var events: [String] = []
    private(set) var activities: [WindowlessActivity] = []
    private(set) var passwordPurposes: [WindowlessPasswordPurpose] = []
    private(set) var failures: [WindowlessFailure] = []
    private(set) var reports: [ArchiveValidationReport] = []
    private(set) var successes: [WindowlessSuccess] = []
    var accessAnswer: URL?
    var passwords: [String] = []
    var conflictDecision: ArchiveConflictDecision = .keep(applyToAll: true)
    var onConflict: (() -> Void)?
    var extractionFolder: URL?
    var archiveToAddTo: URL?
    var confirmsAddition = true
    var compressionPasswordAnswer: String?
    var customChoice: ((_ sources: [URL], _ directory: URL) -> WindowlessCompressionChoice?)?

    func showProgress(_ activity: WindowlessActivity, cancel: @escaping @MainActor () -> Void) {
        activities.append(activity)
        events.append("show \(activity.subject)")
    }
    func updateProgress(_ fraction: Double?) {}
    func hideProgress() { events.append("hide") }
    func folderAccess(for folder: URL) async -> URL? {
        events.append("access \(folder.lastPathComponent)")
        return accessAnswer
    }
    func password(archive: String, purpose: WindowlessPasswordPurpose, retry: Bool) async -> String? {
        passwordPurposes.append(purpose)
        events.append("password \(archive) retry=\(retry)")
        return passwords.isEmpty ? nil : passwords.removeFirst()
    }
    func resolveConflict(_ conflict: ArchiveConflict) async -> ArchiveConflictDecision {
        events.append("conflict \(conflict.path)")
        onConflict?()
        return conflictDecision
    }
    func chooseExtractionFolder(startingAt folder: URL) async -> URL? {
        events.append("choose-folder")
        return extractionFolder
    }
    func chooseArchive(startingAt folder: URL) async -> URL? {
        events.append("choose-archive")
        return archiveToAddTo
    }
    func confirmAddition(itemCount: Int, archive: String) async -> Bool {
        events.append("confirm \(itemCount) \(archive)")
        return confirmsAddition
    }
    func compressionPassword() async -> String? {
        events.append("compression-password")
        return compressionPasswordAnswer
    }
    func customCompression(sources: [URL], directory: URL) async -> WindowlessCompressionChoice? {
        events.append("custom")
        return customChoice?(sources, directory)
    }
    func reportFailure(_ failure: WindowlessFailure) async {
        failures.append(failure)
        events.append("failure \(failure.subject)")
    }
    func reportInvalidArchives(_ report: ArchiveValidationReport) async {
        reports.append(report)
        events.append("invalid \(report.failures.count)")
    }
    func reportSuccess(_ success: WindowlessSuccess) async {
        successes.append(success)
        events.append("success \(success.title)")
    }
}

/// A temporary `Downloads` folder for archives and items, with a recording presenter.
@MainActor
struct WindowlessFixture {
    let container: URL
    let root: URL
    let input: URL
    let presenter = WindowlessRecordingPresenter()

    init() throws {
        container = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderArchiveExtraction-\(UUID().uuidString)", isDirectory: true)
        root = container.appendingPathComponent("Downloads", isDirectory: true)
        input = container.appendingPathComponent("Input", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
    }

    func coordinator(grants: any AccessGrantStoring,
                     preferences: FileBrowserPreferences = .shared) -> WindowlessOperationCoordinator {
        WindowlessOperationCoordinator(archives: ArchiveSessionClient(engine: NativeSevenZipArchiveEngine()),
            grants: grants, presenter: presenter, preferences: preferences)
    }

    /// A ZIP holding `Readme.txt` and `Folder/Inner.txt`; `payloadSize` makes `Readme.txt`
    /// that many pseudo-random bytes instead.
    func zip(named name: String, payloadSize: Int? = nil) async throws -> URL {
        let source = input.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = source.appendingPathComponent("Folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var generator = SystemRandomNumberGenerator()
        let readme = payloadSize.map { Data((0..<$0).map { _ in UInt8.random(in: 0...255, using: &generator) }) }
            ?? Data("readme".utf8)
        try readme.write(to: source.appendingPathComponent("Readme.txt"))
        try Data("inner".utf8).write(to: folder.appendingPathComponent("Inner.txt"))
        let archive = root.appendingPathComponent(name)
        try await NativeSevenZipArchiveEngine().createArchive(
            from: [source.appendingPathComponent("Readme.txt"), folder], outputURL: archive,
            options: CompressionOptions(format: .zip), password: nil, progress: { _ in })
        return archive
    }

    /// A damaged copy of `zip(named:)`: the compressed data of its first entry is overwritten.
    func damagedZip(named name: String) async throws -> URL {
        let archive = try await zip(named: name, payloadSize: 256 * 1024)
        let handle = try FileHandle(forUpdating: archive)
        try handle.seek(toOffset: 4096)
        try handle.write(contentsOf: Data(repeating: 0xA5, count: 2048))
        try handle.close()
        return archive
    }

    func encrypted7z(named name: String, password: String) async throws -> URL {
        let payload = input.appendingPathComponent("Secret.txt")
        try Data("secret".utf8).write(to: payload)
        var options = CompressionOptions(format: .sevenZip)
        options.requiresPassword = true
        options.encryptFileNames = true
        let archive = root.appendingPathComponent(name)
        try await NativeSevenZipArchiveEngine().createArchive(from: [payload], outputURL: archive, options: options,
            password: password, progress: { _ in })
        return archive
    }

    /// A file in the `Downloads` folder.
    func file(named name: String, contents: String = "note") throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    /// The relative paths of the files inside `archive`, extracted into a scratch folder.
    func contents(of archive: URL, password: String? = nil) async throws -> [String] {
        let output = container.appendingPathComponent("Check-\(UUID().uuidString)", isDirectory: true)
        try await NativeSevenZipArchiveEngine().extractArchive(
            at: archive, to: output, password: password,
            resolveConflict: { _ in .replace(applyToAll: true) }, progress: { _ in })
        let enumerator = FileManager.default.enumerator(at: output, includingPropertiesForKeys: [.isRegularFileKey])
        var paths: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                paths.append(String(url.standardizedFileURL.path.dropFirst(output.standardizedFileURL.path.count + 1)))
            }
        }
        return paths.sorted()
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: container)
    }
}
