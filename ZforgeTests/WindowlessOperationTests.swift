import AppKit
import Foundation
import Testing
import UserNotifications
@testable import Zforge

/// ZF-114 (user request, 2026-12-16): from Finder's Zforge submenu only Open opens a browser
/// window. Every other action runs without one, showing only its progress, the questions it
/// raises, an alert when it fails and a notification when it completes; Zforge quits after
/// it when the request launched it.
@MainActor
@Suite("Finder actions without a window (ZF-114)")
struct WindowlessOperationTests {
    // MARK: Which actions need a window

    @Test("Open is the only Finder action that needs a window; each other maps to its operation")
    func operationForEachAction() {
        let archive = URL(fileURLWithPath: "/Files/A.zip")
        let volumes = [URL(fileURLWithPath: "/Files/B.7z.001"), URL(fileURLWithPath: "/Files/B.7z.002")]
        let note = URL(fileURLWithPath: "/Files/Note.txt")
        func operation(_ action: BrowserSelectionAction, _ urls: [URL]) -> WindowlessOperation? {
            WindowlessOperation(FinderMenuRequest(action: action, urls: urls))
        }
        #expect(operation(.open, [archive]) == nil)
        #expect(operation(.extractHere, [archive]) == .extract([archive], to: .here))
        #expect(operation(.extractNamed, [archive] + volumes) == .extract([archive, volumes[0]], to: .named),
                "A split archive is extracted once")
        #expect(operation(.extractChoose, [archive]) == .extract([archive], to: .choose))
        #expect(operation(.validate, volumes) == .validate([volumes[0]]))
        #expect(operation(.compress, [note]) == .compress([note], custom: false))
        #expect(operation(.compressCustom, [note]) == .compress([note], custom: true))
        #expect(operation(.addToArchive, [note]) == .addToArchive([note]))
        let windowless = FinderMenuPolicy.offeredActions.filter { operation($0, [archive]) != nil }
        #expect(windowless == FinderMenuPolicy.offeredActions.subtracting([.open]))
    }

    @Test("The Finder fixture launch uses the fixture grants, like its windows; every other launch the stored ones")
    func grantStoreForLaunch() {
        #expect(WindowlessOperationCoordinator.grantStore(arguments: ["Zforge", "--ui-finder-fixtures"])
            is UIFixtureAccessGrantStore, "The fixture folder is in Zforge's own container, which needs no grant")
        #expect(WindowlessOperationCoordinator.grantStore(arguments: ["Zforge"]) is AccessGrantStore)
        #expect(WindowlessOperationCoordinator.grantStore(arguments: ["Zforge", "--ui-finder-archive-opening", "ask"])
            is AccessGrantStore, "The archive-opening UI test answers the real folder question")
    }

    // MARK: Extract

    @Test("Extract Here writes beside the archive, shows only progress and reports the result")
    func extractHere() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.zip(named: "Bundle.zip")
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.extract([archive], to: .here))
        await coordinator.waitUntilIdle()
        #expect(try String(contentsOf: fixture.root.appendingPathComponent("Readme.txt"), encoding: .utf8) == "readme")
        #expect(FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("Folder/Inner.txt").path))
        #expect(fixture.presenter.events == ["show Bundle.zip", "hide", "success Bundle.zip"])
        #expect(fixture.presenter.activities == [.extracting("Bundle.zip")])
        let success = try #require(fixture.presenter.successes.first)
        #expect(success.message == "Archives extracted successfully.")
        #expect(success.reveal == [archive], "Finder shows the archive among the extracted items")
        #expect(coordinator.isIdle)
    }

    @Test("Extract to Name extracts several archives in one operation, with one notification")
    func extractNamedSeveral() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let first = try await fixture.zip(named: "First.zip")
        let second = try await fixture.zip(named: "Second.zip")
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.extract([first, second], to: .named))
        await coordinator.waitUntilIdle()
        let folders = ["First", "Second"].map { fixture.root.appendingPathComponent($0, isDirectory: true) }
        for folder in folders {
            #expect(try String(contentsOf: folder.appendingPathComponent("Readme.txt"), encoding: .utf8) == "readme")
        }
        #expect(fixture.presenter.successes.count == 1)
        #expect(fixture.presenter.successes.first?.title == "First.zip and Second.zip")
        #expect(fixture.presenter.successes.first?.reveal == folders)
    }

    @Test("Extract… asks for the folder first; cancelling the panel does nothing", arguments: [true, false])
    func extractChoose(chooses: Bool) async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.zip(named: "Bundle.zip")
        let destination = fixture.container.appendingPathComponent("Chosen", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        fixture.presenter.extractionFolder = chooses ? destination : nil
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.extract([archive], to: .choose))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.events.first == "choose-folder")
        #expect(FileManager.default.fileExists(atPath: destination.appendingPathComponent("Readme.txt").path) == chooses)
        if chooses {
            #expect(fixture.presenter.successes.first?.reveal == [destination])
        } else {
            #expect(fixture.presenter.events == ["choose-folder"], "No progress, alert or notification")
        }
    }

    @Test("Cancel stops the whole extraction: no other archive, no alert, no notification")
    func extractionCancelStopsBatch() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let first = try await fixture.zip(named: "First.zip")
        let second = try await fixture.zip(named: "Second.zip")
        let existing = fixture.root.appendingPathComponent("First", isDirectory: true)
        try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: existing.appendingPathComponent("Readme.txt"))
        fixture.presenter.conflictDecision = .cancel
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.extract([first, second], to: .named))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.events.contains("conflict Readme.txt"))
        #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("Second").path))
        #expect(fixture.presenter.failures.isEmpty && fixture.presenter.successes.isEmpty)
    }

    @Test("A damaged archive is reported in an alert, without a notification")
    func extractionFailure() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.damagedZip(named: "Broken.zip")
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.extract([archive], to: .here))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.failures.map(\.kind) == [.extract])
        #expect(fixture.presenter.failures.first?.subject == "Broken.zip")
        #expect(fixture.presenter.successes.isEmpty)
    }

    // MARK: Validate

    @Test("Validate reports a valid archive in a notification, asking for its password with the validate wording")
    func validateValid() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.encrypted7z(named: "Secret.7z", password: "right")
        fixture.presenter.passwords = ["right"]
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.validate([archive]))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.passwordPurposes == [.validate])
        #expect(fixture.presenter.activities.allSatisfy { $0 == .validating("Secret.7z") })
        let success = try #require(fixture.presenter.successes.first)
        #expect(success.message == "Archives validated successfully.")
        #expect(success.reveal == [archive])
        #expect(fixture.presenter.reports.isEmpty)
    }

    @Test("Validate tests every archive and lists the invalid ones in one alert, without a notification")
    func validateInvalid() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let broken = try await fixture.damagedZip(named: "Broken.zip")
        let valid = try await fixture.zip(named: "Valid.zip")
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.validate([broken, valid]))
        await coordinator.waitUntilIdle()
        let report = try #require(fixture.presenter.reports.first)
        #expect(report.failures.map(\.name) == ["Broken.zip"])
        #expect(report.archiveCount == 2 && report.testedCount == 2)
        #expect(fixture.presenter.successes.isEmpty)
        #expect(fixture.presenter.activities == [.validating("Broken.zip"), .validating("Valid.zip")])
    }

    @Test("Cancelling a password stops Validate without an alert or a notification")
    func validateCancelled() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.encrypted7z(named: "Secret.7z", password: "right")
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.validate([archive]))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.events.contains("password Secret.7z retry=false"))
        #expect(fixture.presenter.reports.isEmpty && fixture.presenter.successes.isEmpty && fixture.presenter.failures.isEmpty)
    }

    // MARK: Compress

    @Test("Compress uses the default profile beside the items and reports the new archive")
    func compressDefault() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let (preferences, suite) = try Self.preferences()
        defer { UserDefaults(suiteName: suite)?.removeTestSuite(named: suite) }
        let note = try fixture.file(named: "Note.txt", contents: "Finder compression")
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]), preferences: preferences)
        coordinator.perform(.compress([note], custom: false))
        await coordinator.waitUntilIdle()
        let output = fixture.root.appendingPathComponent(
            "Note.\(preferences.defaultCompressionProfile.options.format.fileExtension)")
        #expect(try await fixture.contents(of: output) == ["Note.txt"])
        #expect(fixture.presenter.activities == [.compressing(output.lastPathComponent)])
        #expect(fixture.presenter.successes == [WindowlessSuccess(
            title: output.lastPathComponent, message: "Archive created successfully.", reveal: [output])])
    }

    @Test("A default profile that requires a password asks once per session")
    func compressDefaultPassword() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let (preferences, suite) = try Self.preferences()
        defer { UserDefaults(suiteName: suite)?.removeTestSuite(named: suite) }
        var options = CompressionOptions(format: .sevenZip)
        options.requiresPassword = true
        let profile = CompressionProfile(name: "Protected", options: options)
        preferences.compressionProfiles.append(profile)
        preferences.defaultCompressionProfileID = profile.id
        fixture.presenter.compressionPasswordAnswer = "secret"
        let note = try fixture.file(named: "Note.txt")
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]), preferences: preferences)
        coordinator.perform(.compress([note], custom: false))
        coordinator.perform(.compress([note], custom: false))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.events.filter { $0 == "compression-password" }.count == 1)
        #expect(try await fixture.contents(of: fixture.root.appendingPathComponent("Note.7z"), password: "secret") == ["Note.txt"])
        #expect(FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("Note 2.7z").path))
        #expect(fixture.presenter.successes.count == 2)
    }

    @Test("Compress Custom… creates the archive with the chosen name, options and tags")
    func compressCustom() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let first = try fixture.file(named: "One.txt")
        let second = try fixture.file(named: "Two.txt")
        var suggested: (sources: [URL], directory: URL)?
        fixture.presenter.customChoice = { sources, directory in
            suggested = (sources, directory)
            return WindowlessCompressionChoice(
                options: CompressionOptions(format: .zip), password: nil,
                outputURL: directory.appendingPathComponent("Pair.zip"), tags: ["Red"])
        }
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.compress([first, second], custom: true))
        await coordinator.waitUntilIdle()
        #expect(suggested?.sources == [first, second])
        #expect(suggested?.directory == fixture.root.standardizedFileURL)
        let output = fixture.root.appendingPathComponent("Pair.zip")
        #expect(try await fixture.contents(of: output) == ["One.txt", "Two.txt"])
        #expect(try output.resourceValues(forKeys: [.tagNamesKey]).tagNames == ["Red"])
        #expect(fixture.presenter.successes.first?.reveal == [output])
    }

    @Test("Compress Custom…: Cancel does nothing; an existing name is refused in an alert")
    func compressCustomRefusals() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let note = try fixture.file(named: "Note.txt")
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.compress([note], custom: true))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.events == ["custom"])

        let existing = try fixture.file(named: "Taken.zip")
        fixture.presenter.customChoice = { _, _ in
            WindowlessCompressionChoice(options: CompressionOptions(format: .zip), password: nil,
                                        outputURL: existing, tags: [])
        }
        coordinator.perform(.compress([note], custom: true))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.failures == [WindowlessFailure(
            kind: .compress, subject: "Taken.zip", reason: "An archive with that name already exists.")])
        #expect(try String(contentsOf: existing, encoding: .utf8) == "note", "The existing file is untouched")
        #expect(fixture.presenter.successes.isEmpty)
    }

    // MARK: Add to Archive

    @Test("Add to Archive… adds the items after the confirmation; declining leaves the archive as it was",
          arguments: [true, false])
    func addToArchive(confirms: Bool) async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.zip(named: "Bundle.zip")
        let note = try fixture.file(named: "Note.txt")
        fixture.presenter.archiveToAddTo = archive
        fixture.presenter.confirmsAddition = confirms
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.addToArchive([note]))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.events.prefix(2) == ["choose-archive", "confirm 1 Bundle.zip"])
        let expected = ["Folder/Inner.txt", "Readme.txt"] + (confirms ? ["Note.txt"] : [])
        #expect(try await fixture.contents(of: archive) == expected.sorted())
        #expect(fixture.presenter.successes == (confirms ? [WindowlessSuccess(
            title: "Bundle.zip", message: "Items added to archive successfully.", reveal: [archive])] : []))
        #expect(fixture.presenter.activities == (confirms ? [.adding("Bundle.zip")] : []))
    }

    @Test("Add to Archive… refuses an archive Zforge cannot update before asking to confirm")
    func addToUnsupportedArchive() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let archive = try fixture.file(named: "Backup.tar.gz")
        let note = try fixture.file(named: "Note.txt")
        fixture.presenter.archiveToAddTo = archive
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        coordinator.perform(.addToArchive([note]))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.events == ["choose-archive", "failure Backup.tar.gz"])
        #expect(fixture.presenter.failures.first?.kind == .add)
        #expect(fixture.presenter.failures.first?.reason == "Only ZIP and 7z archives can be updated.")
    }

    // MARK: Access and order

    @Test("Without access to the items' folder the user grants it; declining does nothing", arguments: [true, false])
    func folderAccess(grants: Bool) async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let note = try fixture.file(named: "Note.txt")
        let store = FixedGrants(granted: [])
        fixture.presenter.accessAnswer = grants ? fixture.root : nil
        let coordinator = fixture.coordinator(grants: store)
        coordinator.perform(.compress([note], custom: false))
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.events.first == "access Downloads")
        #expect(fixture.presenter.successes.count == (grants ? 1 : 0))
        #expect(fixture.presenter.failures.isEmpty, "Declining is not an error")
        #expect(await store.stored == (grants ? [fixture.root.standardizedFileURL] : []))
    }

    @Test("Operations run one at a time, in order, and the coordinator says when the last one ends")
    func serialOperations() async throws {
        let fixture = try WindowlessFixture()
        defer { fixture.cleanUp() }
        let archive = try await fixture.zip(named: "Bundle.zip")
        let note = try fixture.file(named: "Note.txt")
        let coordinator = fixture.coordinator(grants: FixedGrants(granted: [fixture.root]))
        var idleCalls = 0
        coordinator.onIdle = { idleCalls += 1 }
        coordinator.perform(.validate([archive]))
        coordinator.perform(.compress([note], custom: false))
        #expect(!coordinator.isIdle)
        await coordinator.waitUntilIdle()
        #expect(fixture.presenter.events.filter { $0.hasPrefix("show") || $0 == "hide" }
            == ["show Bundle.zip", "hide", "show \(fixture.presenter.activities.last?.subject ?? "")", "hide"])
        #expect(idleCalls == 1)
    }

    // MARK: Quitting

    @Test("A Finder request that launched Zforge quits it when the windowless work ends")
    func quitsAfterLaunchingRequest() throws {
        let harness = try QuitHarness(launched: false)
        defer { harness.cleanUp() }
        try harness.submit(.compress)
        harness.delegate.launchDidFinish()
        #expect(harness.performed.count == 1)
        harness.idle = false
        harness.delegate.windowlessWorkDidEnd()
        #expect(harness.terminations == 0, "Not while an operation is still running")
        harness.idle = true
        harness.delegate.windowlessWorkDidEnd()
        #expect(harness.terminations == 1)
        harness.delegate.windowlessWorkDidEnd()
        #expect(harness.terminations == 1, "Only once")
    }

    @Test("A request delivered after launching ends still quits Zforge when it never showed a browser window")
    func quitsAfterLateRequest() throws {
        // macOS may deliver the request that launched Zforge after launching ends.
        let late = try QuitHarness(launched: true)
        defer { late.cleanUp() }
        try late.submit(.compress)
        late.delegate.windowlessWorkDidEnd()
        #expect(late.terminations == 1)

        // Another window (Settings) was open when the first operation ended; it was then closed.
        let settings = try QuitHarness(launched: false)
        defer { settings.cleanUp() }
        try settings.submit(.compress)
        settings.delegate.launchDidFinish()
        settings.visible = true
        settings.delegate.windowlessWorkDidEnd()
        #expect(settings.terminations == 0)
        settings.visible = false
        try settings.submit(.validate)
        settings.delegate.windowlessWorkDidEnd()
        #expect(settings.terminations == 1, "Still no browser window: the next windowless operation quits")
    }

    @Test("Zforge stays open when it was already running with a window, or when a window is open")
    func staysOpen() throws {
        let running = try QuitHarness(launched: true)
        defer { running.cleanUp() }
        // A launch from the Dock shows a window; the user then closed it.
        running.delegate.registerBrowserWindow(NSWindow())
        try running.submit(.validate)
        running.delegate.windowlessWorkDidEnd()
        #expect(running.terminations == 0)

        let withWindow = try QuitHarness(launched: false)
        defer { withWindow.cleanUp() }
        try withWindow.submit(.compress)
        withWindow.delegate.launchDidFinish()
        withWindow.visible = true
        withWindow.delegate.windowlessWorkDidEnd()
        #expect(withWindow.terminations == 0)
        withWindow.visible = false
        withWindow.delegate.windowlessWorkDidEnd()
        #expect(withWindow.terminations == 0, "Once the user had a window, Zforge stays open as usual")
    }

    @Test("Open from Finder launches into a window that keeps Zforge open")
    func openKeepsZforgeOpen() throws {
        let harness = try QuitHarness(launched: false)
        defer { harness.cleanUp() }
        try harness.submit(.open)
        harness.delegate.launchDidFinish()
        #expect(harness.performed.isEmpty)
        harness.delegate.windowlessWorkDidEnd()
        #expect(harness.terminations == 0, "The window request is still waiting")
        _ = harness.delegate.takePendingArchiveRequests()
        harness.delegate.registerBrowserWindow(NSWindow())
        harness.delegate.windowlessWorkDidEnd()
        #expect(harness.terminations == 0)
    }

    // MARK: Notification and alerts

    @Test("The notification names the item, says what completed and shows the result in Finder when clicked")
    func notificationContent() {
        let output = URL(fileURLWithPath: "/Users/test/Downloads/Photos.zip")
        let content = WindowlessNotifications.content(for: WindowlessSuccess(
            title: "Photos.zip", message: "Archive created successfully.", reveal: [output]))
        #expect(content.title == "Photos.zip")
        #expect(content.body == "Archive created successfully.")
        #expect(content.sound == nil, "A completion is silent")
        #expect(WindowlessNotifications.revealedURLs(content.userInfo) == [output])
        #expect(WindowlessNotifications.revealedURLs([WindowlessNotifications.revealKey: ["relative", "/a"]])
            == [URL(fileURLWithPath: "/a")])
    }

    @Test("Progress panel titles and sentences, failure titles and the other alerts")
    func panelTexts() {
        let english = Locale(identifier: "en")
        let texts: [(WindowlessActivity, String, String)] = [
            (.extracting("A.zip"), "Extracting Archive", "Extracting “A.zip”…"),
            (.validating("A.zip"), "Validating Archive", "Validating “A.zip”…"),
            (.compressing("A.zip"), "Creating Archive", "Creating “A.zip”…"),
            (.adding("A.zip"), "Adding to Archive", "Adding items to “A.zip”…"),
        ]
        for (activity, title, text) in texts {
            #expect(WindowlessOperationPanelPresenter.progressTitle(activity, locale: english) == title)
            #expect(WindowlessOperationPanelPresenter.progressText(activity, locale: english) == text)
        }
        let titles: [(WindowlessFailure.Kind, String)] = [
            (.extract, "“A.zip” couldn’t be extracted."), (.validate, "“A.zip” couldn’t be validated."),
            (.compress, "“A.zip” couldn’t be created."), (.add, "Items couldn’t be added to “A.zip”."),
        ]
        for (kind, title) in titles {
            let alert = WindowlessOperationPanelPresenter.makeFailureAlert(
                WindowlessFailure(kind: kind, subject: "A.zip", reason: "Reason."), locale: english)
            #expect(alert.messageText == title)
            #expect(alert.informativeText == "Reason.")
        }
        #expect(WindowlessOperationPanelPresenter.makePasswordAlert(
            archive: "A.zip", purpose: .validate, retry: false, locale: english).alert.informativeText
            == "Enter the password to validate “A.zip”.")
        #expect(WindowlessOperationPanelPresenter.makePasswordAlert(
            archive: "A.zip", purpose: .update, retry: false, locale: english).alert.informativeText
            == "Enter the password to update this archive.")
        let addition = WindowlessOperationPanelPresenter.makeAdditionAlert(itemCount: 2, archive: "A.zip", locale: english)
        #expect(addition.messageText == "Modify Archive?")
        #expect(addition.informativeText == "Add 2 items to A.zip? The archive will be modified.")
        #expect(addition.buttons.map(\.title) == ["Add to Archive", "Cancel"])
        let report = ArchiveValidationReport(
            failures: [.init(url: URL(fileURLWithPath: "/a/Broken.zip"), reason: "Data error.")],
            archiveCount: 2, testedCount: 2)
        let validation = WindowlessOperationPanelPresenter.makeValidationAlert(report, locale: english)
        #expect(validation.messageText == "1 Invalid Archive")
        #expect(validation.informativeText == "Broken.zip: Data error.\n\nEvery other archive is valid.")
    }

    @Test("Portuguese progress and failure texts")
    func portugueseTexts() {
        let portuguese = Locale(identifier: "pt-BR")
        #expect(WindowlessOperationPanelPresenter.progressTitle(.compressing("A.zip"), locale: portuguese)
            == "Criando Arquivo Compactado")
        #expect(WindowlessOperationPanelPresenter.failureTitle(
            WindowlessFailure(kind: .add, subject: "A.zip", reason: ""), locale: portuguese)
            == "Não foi possível adicionar os itens a “A.zip”.")
    }

    // MARK: Support

    private static func preferences() throws -> (FileBrowserPreferences, String) {
        let suite = "ZforgeTestSuite.WindowlessOperation-\(UUID().uuidString)"
        return (FileBrowserPreferences(defaults: try #require(UserDefaults(suiteName: suite))), suite)
    }
}

/// An app delegate whose windowless operations, windows and termination the test controls.
@MainActor
private final class QuitHarness {
    let delegate = AppDelegate()
    let inbox: FinderRequestInbox
    let suite = "ZforgeTestSuite.WindowlessQuit-\(UUID().uuidString)"
    private(set) var performed: [WindowlessOperation] = []
    private(set) var terminations = 0
    var idle = true
    var visible = false

    init(launched: Bool) throws {
        inbox = FinderRequestInbox(directory: TestFixtures.root
            .appendingPathComponent("ZforgeWindowlessQuit-\(UUID().uuidString)", isDirectory: true))
        if launched { delegate.launchDidFinish() }
        delegate.archiveOpening = FinderArchiveOpeningEnvironment(
            preferences: FileBrowserPreferences(defaults: try #require(UserDefaults(suiteName: suite))),
            opensByDefault: { _ in false }, ask: { _ in nil }, extract: { _ in },
            perform: { [unowned self] in performed.append($0) },
            isIdle: { [unowned self] in idle })
        delegate.hasVisibleWindow = { [unowned self] in visible }
        delegate.terminate = { [unowned self] in terminations += 1 }
    }

    /// Finder submits a request for `action` and wakes Zforge.
    func submit(_ action: BrowserSelectionAction) throws {
        try inbox.submit(FinderMenuRequest(action: action, urls: [URL(fileURLWithPath: "/Files/A.zip")]))
        delegate.receiveFinderRequests(from: inbox)
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: inbox.directory)
        UserDefaults(suiteName: suite)?.removeTestSuite(named: suite)
    }
}
