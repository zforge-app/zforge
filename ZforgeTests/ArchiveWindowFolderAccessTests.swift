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

    /// The edits that rewrite the archive beside itself.
    enum Edit: String, CaseIterable {
        case remove, add, moveInside, copyInside, moveOut, promisedMoveOut
    }

    @Test("Without a grant, an edit asks for the archive's folder, changes nothing, and continues after access is given",
          arguments: Edit.allCases)
    func editAsksForTheFolder(_ edit: Edit) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.zipWithFolder(named: "Report.zip")
        let original = try Data(contentsOf: archive)
        let browser = fixture.browser(initialURL: archive, grants: RecordingGrants(granted: []))
        browser.canWriteFolder = { _ in false }
        browser.archiveTransferConfirmation = { _ in true }
        defer { browser.close() }
        await browser.start()

        try await fixture.perform(edit, in: browser)
        #expect(browser.pendingAuthorizationURL == fixture.root.standardizedFileURL)
        #expect(browser.error == nil)
        #expect(try Data(contentsOf: archive) == original, "Nothing is written before access")

        await browser.authorize(fixture.root, intendedURL: fixture.root.standardizedFileURL)
        #expect(browser.pendingAuthorizationURL == nil)
        #expect(browser.error == nil)
        let expected: Set<String> = switch edit {
        case .remove, .moveOut, .promisedMoveOut: ["Docs", "Docs/Inside.txt"]
        case .add: ["Readme.txt", "Added.txt", "Docs", "Docs/Inside.txt"]
        case .moveInside: ["Docs", "Docs/Inside.txt", "Docs/Readme.txt"]
        case .copyInside: ["Readme.txt", "Docs", "Docs/Inside.txt", "Docs/Readme.txt"]
        }
        #expect(try await fixture.entries(of: archive) == expected, "The edit continues after access")
        if edit == .moveOut {
            #expect(FileManager.default.fileExists(atPath: fixture.input.appendingPathComponent("Moved.txt").path))
        }
    }

    @Test("An edit needs no question with a stored grant, or when the folder can already be written",
          arguments: [true, false])
    func editWithAccessDoesNotAsk(storedGrant: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.zipWithFolder(named: "Report.zip")
        let browser = fixture.browser(initialURL: archive, grants: RecordingGrants(granted: storedGrant ? [fixture.root] : []))
        // A window opened by a shortcut holds the folder's access without a stored grant.
        browser.canWriteFolder = { _ in !storedGrant }
        defer { browser.close() }
        await browser.start()

        try await fixture.perform(.remove, in: browser)
        #expect(browser.pendingAuthorizationURL == nil)
        #expect(browser.error == nil)
        #expect(try await fixture.entries(of: archive) == ["Docs", "Docs/Inside.txt"])
    }

    @Test("Editing an archive inside the archive asks for the folder of the archive on disk", arguments: [Edit.remove, .add])
    func innerArchiveAsksForTheOuterFolder(_ edit: Edit) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let inner = try await fixture.zipWithFolder(named: "Inner.zip")
        let archive = fixture.root.appendingPathComponent("Outer.zip")
        try await NativeSevenZipArchiveEngine().createArchive(
            from: [inner], outputURL: archive, options: CompressionOptions(format: .zip), password: nil, progress: { _ in })
        try FileManager.default.removeItem(at: inner)
        let browser = fixture.browser(initialURL: archive, grants: RecordingGrants(granted: []))
        browser.canWriteFolder = { _ in false }
        defer { browser.close() }
        await browser.start()
        await browser.open(try #require(browser.items.first { $0.name == "Inner.zip" }))

        try await fixture.perform(edit, in: browser)
        #expect(browser.pendingAuthorizationURL == fixture.root.standardizedFileURL, "Not the inner archive's working copy")
        await browser.authorize(fixture.root, intendedURL: fixture.root.standardizedFileURL)
        #expect(browser.error == nil)
        #expect(browser.items.contains { $0.name == "Readme.txt" } == (edit == .add))
        #expect(browser.items.contains { $0.name == "Added.txt" } == (edit == .add))
    }

    @Test("Cancelling, or choosing a folder that does not hold the archive, changes nothing and lets the edit ask again")
    func refusedEditAsksAgain() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.zipWithFolder(named: "Report.zip")
        let original = try Data(contentsOf: archive)
        let browser = fixture.browser(initialURL: archive, grants: RecordingGrants(granted: []))
        browser.canWriteFolder = { _ in false }
        defer { browser.close() }
        await browser.start()

        try await fixture.perform(.remove, in: browser)
        browser.authorizationPanelDidCancel()
        #expect(browser.pendingAuthorizationURL == nil)

        try await fixture.perform(.remove, in: browser)
        #expect(browser.pendingAuthorizationURL == fixture.root.standardizedFileURL)
        await browser.authorize(fixture.input, intendedURL: fixture.root.standardizedFileURL)
        #expect(browser.error != nil, "The chosen folder does not give access to the archive's folder")
        #expect(browser.pendingAuthorizationURL == nil, "An unchanged pending folder would never show the panel again")
        #expect(try Data(contentsOf: archive) == original)

        browser.error = nil
        try await fixture.perform(.remove, in: browser)
        #expect(browser.pendingAuthorizationURL == fixture.root.standardizedFileURL)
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

    /// A ZIP holding `Readme.txt` and `Docs/Inside.txt`.
    func zipWithFolder(named name: String) async throws -> URL {
        let readme = input.appendingPathComponent("Readme.txt")
        let docs = input.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try Data("readme".utf8).write(to: readme)
        try Data("inside".utf8).write(to: docs.appendingPathComponent("Inside.txt"))
        let archive = root.appendingPathComponent(name)
        try await NativeSevenZipArchiveEngine().createArchive(
            from: [readme, docs], outputURL: archive,
            options: CompressionOptions(format: .zip), password: nil, progress: { _ in })
        return archive
    }

    /// Runs an edit on `Readme.txt` as the window's commands and drags do.
    func perform(_ edit: ArchiveWindowFolderAccessTests.Edit, in browser: FileBrowserState) async throws {
        let readme = try #require(browser.items.first { $0.name == "Readme.txt" })
        let docs = try #require(browser.items.first { $0.name == "Docs" }?.location.archiveAddress)
        switch edit {
        case .remove:
            await browser.deleteArchiveItems([readme])
        case .add:
            let added = input.appendingPathComponent("Added.txt")
            try Data("added".utf8).write(to: added)
            await browser.requestArchiveAddition([added], to: try #require(browser.location.archiveAddress))
            await browser.confirmArchiveAddition(try #require(browser.pendingArchiveAddition))
        case .moveInside, .copyInside:
            try await browser.reorganizeArchiveItems([readme], to: docs, moving: edit == .moveInside)
        case .moveOut:
            try await browser.transferArchiveItems(
                [readme], to: [input.appendingPathComponent("Moved.txt")], moving: true, resolveConflicts: true)
        case .promisedMoveOut:
            try await browser.finishPromisedArchiveMove([readme])
        }
    }

    /// Every path in the archive on disk, without trailing slashes. Read off the main actor,
    /// which the window tests running at the same time need.
    func entries(of archive: URL) async throws -> Set<String> {
        try await Task.detached {
            let list = Process()
            let output = Pipe()
            list.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
            list.arguments = ["-1", archive.path]
            list.standardOutput = output
            try list.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            list.waitUntilExit()
            return Set(String(decoding: data, as: UTF8.self).split(separator: "\n")
                .map { $0.hasSuffix("/") ? String($0.dropLast()) : String($0) })
        }.value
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
