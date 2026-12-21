import Foundation
import Testing
@testable import Zforge

/// D-129: a window opened for an archive from Finder only holds the sandbox access macOS
/// gives to that file, not to its folder. Extracting writes next to the archive, so the
/// window activates the folder's stored grant first, or asks for the folder when there is
/// none, instead of failing with "You don't have permission to save the file".
@MainActor
@Suite("A window opened for an archive gets its folder's access before extracting (D-129)")
struct ArchiveWindowFolderAccessTests {
    @Test("With a stored grant for the archive's folder, opening and Extract Selected activate it")
    func storedGrantIsActivated() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.zip(named: "Report.zip")
        let grants = RecordingGrants(granted: [fixture.root])
        let browser = fixture.browser(initialURL: archive, grants: grants)
        defer { browser.close() }
        await browser.start()
        #expect(await grants.activatedPaths == [fixture.root.standardizedFileURL.path],
            "Opening activates the folder's grant: edits rewrite the archive beside it")
        browser.select(try #require(browser.items.first { $0.name == "Readme.txt" }))
        #expect(browser.archiveToolbarAction == .extractSelected)

        #expect(await browser.performArchiveToolbarAction() == "Selected items extracted successfully.")
        #expect(await grants.activatedPaths.contains(fixture.root.standardizedFileURL.path),
            "The folder holding the archive is where the items are written")
        #expect(FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("Report/Readme.txt").path))
        #expect(browser.pendingAuthorizationURL == nil, "A stored grant needs no question")
    }

    @Test("Without a grant, Extract Selected asks for the archive's folder and extracts after access is given")
    func missingGrantAsksForTheFolder() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.zip(named: "Report.zip")
        let grants = RecordingGrants(granted: [])
        let browser = fixture.browser(initialURL: archive, grants: grants)
        defer { browser.close() }
        await browser.start()
        guard case .archive = browser.location else { Issue.record("The archive did not open"); return }
        browser.select(try #require(browser.items.first { $0.name == "Readme.txt" }))
        let extracted = fixture.root.appendingPathComponent("Report/Readme.txt")

        #expect(await browser.performArchiveToolbarAction() == nil)
        #expect(browser.pendingAuthorizationURL == fixture.root.standardizedFileURL)
        #expect(!FileManager.default.fileExists(atPath: extracted.path), "Nothing is written before access")

        await browser.authorize(fixture.root, intendedURL: fixture.root.standardizedFileURL)
        #expect(browser.pendingAuthorizationURL == nil)
        #expect(FileManager.default.fileExists(atPath: extracted.path), "The extraction continues after access")
        #expect(browser.contextualFeedbackMessage == "Selected items extracted successfully.")
    }

    @Test("Cancelling the folder question lets a later Extract Selected ask again")
    func cancelledQuestionAsksAgain() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.zip(named: "Report.zip")
        let browser = fixture.browser(initialURL: archive, grants: RecordingGrants(granted: []))
        defer { browser.close() }
        await browser.start()
        browser.select(try #require(browser.items.first { $0.name == "Readme.txt" }))

        #expect(await browser.performArchiveToolbarAction() == nil)
        #expect(browser.pendingAuthorizationURL == fixture.root.standardizedFileURL)
        browser.authorizationPanelDidCancel()
        #expect(browser.pendingAuthorizationURL == nil, "The window keeps showing the archive, with no question pending")

        #expect(await browser.performArchiveToolbarAction() == nil)
        #expect(browser.pendingAuthorizationURL == fixture.root.standardizedFileURL, "The question is shown again")
    }
}

private actor RecordingGrants: AccessGrantStoring {
    private var granted: [String]
    private(set) var activatedPaths: [String] = []

    init(granted: [URL]) { self.granted = granted.map { $0.standardizedFileURL.path } }

    func hasGrant(for url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return granted.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    func storeGrant(for url: URL) { granted.append(url.standardizedFileURL.path) }

    func activateGrant(for url: URL) throws -> URL {
        guard hasGrant(for: url) else { throw BrowserError.permissionDenied(url) }
        activatedPaths.append(url.standardizedFileURL.path)
        return url.standardizedFileURL
    }

    func removeGrant(for url: URL) { granted.removeAll { $0 == url.standardizedFileURL.path } }
    func stopAll() {}
}

@MainActor
private struct Fixture {
    let container: URL
    let root: URL
    let input: URL
    let suite: String
    let preferences: FileBrowserPreferences

    init() throws {
        container = TestFixtures.root
            .appendingPathComponent("ArchiveWindowFolderAccess-\(UUID().uuidString)", isDirectory: true)
        root = container.appendingPathComponent("Downloads", isDirectory: true)
        input = container.appendingPathComponent("Input", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        suite = "ZforgeTestSuite.ArchiveWindowFolderAccess-\(UUID().uuidString)"
        preferences = FileBrowserPreferences(defaults: try #require(UserDefaults(suiteName: suite)))
        preferences.language = .english
        preferences.viewMode = .list
    }

    /// A ZIP holding `Readme.txt`.
    func zip(named name: String) async throws -> URL {
        let readme = input.appendingPathComponent("Readme.txt")
        try Data("readme".utf8).write(to: readme)
        let archive = root.appendingPathComponent(name)
        try await NativeSevenZipArchiveEngine().createArchive(
            from: [readme], outputURL: archive,
            options: CompressionOptions(format: .zip), password: nil, progress: { _ in })
        return archive
    }

    func browser(initialURL: URL, grants: some AccessGrantStoring) -> FileBrowserState {
        FileBrowserState(preferences: preferences, fileSystem: FileSystemService(),
            grants: grants, archives: ArchiveSessionClient(engine: NativeSevenZipArchiveEngine()),
            initialURL: initialURL)
    }

    func cleanUp() {
        UserDefaults(suiteName: suite)?.removeTestSuite(named: suite)
        try? FileManager.default.removeItem(at: container)
    }
}
