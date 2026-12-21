#if os(iOS)
import Foundation
import Testing
import UIKit
@testable import Zforge

/// Holds every password prompt open until the test answers it, and records the messages the
/// model shows. Nothing is presented.
@MainActor
final class HeldPasswordPresenter: MobilePresenter {
    /// The archives whose password was asked for, in order.
    private(set) var passwordPrompts: [String] = []
    private(set) var messages: [String] = []
    private var pendingAnswers: [CheckedContinuation<String?, Never>] = []
    private var promptWaiters: [CheckedContinuation<Void, Never>] = []

    override func askPassword(archiveName: String, isRetry: Bool) async -> String? {
        passwordPrompts.append(archiveName)
        let waiters = promptWaiters
        promptWaiters = []
        waiters.forEach { $0.resume() }
        return await withCheckedContinuation { pendingAnswers.append($0) }
    }

    override func showMessage(_ title: String) {
        messages.append(title)
    }

    /// Returns once a password prompt is open.
    func passwordPromptIsOpen() async {
        guard pendingAnswers.isEmpty else { return }
        await withCheckedContinuation { promptWaiters.append($0) }
    }

    /// Answers the oldest open password prompt; nil is its Cancel button.
    func answerPassword(_ answer: String?) {
        pendingAnswers.removeFirst().resume(returning: answer)
    }
}

/// Files or another app (“Open in Zforge”) hands an archive to the window; the window opens it
/// as its document and the model opens it in the engine (`ArchiveDocumentViewController.openExternal`,
/// `documentDidOpen`, `MobileAppModel.openDocument`). A second archive can arrive while the first
/// is still opening: here the first is encrypted, so it waits on its password prompt while the
/// second, a plain ZIP, opens. The window's document is then the second archive, and the user
/// expects to see it, whatever happens to the first.
///
/// D-124: the openings had no identity and were not cancelled, so the first one, ending last,
/// published its result over the second archive, or closed the second document when it failed.
/// `MobilePresenterTransitionTests` covers the first archive's password prompt leaving the screen.
@MainActor
@Suite("Mobile archives opened from other apps one after another", .serialized)
struct MobileExternalOpeningTests {
    private static let suiteName = "ZforgeTestSuite.MobileExternalOpening"
    private static let password = "zforge-test"

    @MainActor
    final class Fixture {
        let root: URL
        /// Encrypted names and contents (`encrypted.7z`): it asks for its password to open.
        let first: URL
        /// A plain ZIP (`sample.zip`): it opens at once.
        let second: URL
        let presenter: HeldPasswordPresenter
        let model: MobileAppModel
        /// How many times the model closed the window's document (back to the launch scene).
        private(set) var documentClosings = 0

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("MobileExternalOpening-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            first = root.appendingPathComponent("First.7z")
            second = root.appendingPathComponent("Second.zip")
            try FileManager.default.copyItem(at: TestFixtures.directory.appendingPathComponent("encrypted.7z"), to: first)
            try FileManager.default.copyItem(at: TestFixtures.directory.appendingPathComponent("sample.zip"), to: second)
            let defaults = try #require(UserDefaults(suiteName: MobileExternalOpeningTests.suiteName))
            defaults.removePersistentDomain(forName: MobileExternalOpeningTests.suiteName)
            // The presenter presents nothing; its window is never shown.
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            presenter = HeldPasswordPresenter(window: UIWindow(windowScene: scene))
            model = MobileAppModel(presenter: presenter, folders: MobileFolderAccess(defaults: defaults),
                                   profiles: MobileCompressionProfiles(defaults: defaults), extractTo: { .nextToArchive })
            model.closeDocument = { [unowned self] in documentClosings += 1 }
        }

        /// The names the archive screen lists at the archive's root.
        func rootNames() async throws -> [String] {
            let root = try #require(model.rootLocation, "No archive is open")
            return try await model.items(at: root).map(\.name)
        }

        func cleanUp() {
            Task { [engine = model.engine] in await engine.closeAllSessions() }
            try? FileManager.default.removeItem(at: root)
            UserDefaults(suiteName: MobileExternalOpeningTests.suiteName)?
                .removePersistentDomain(forName: MobileExternalOpeningTests.suiteName)
        }
    }

    @Test("A second archive opened while the first waits for its password stays on screen once the first is unlocked")
    func unlockingTheFirstKeepsTheSecond() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        let opening = Task { await fixture.model.openDocument(fixture.first) }
        await fixture.presenter.passwordPromptIsOpen()
        #expect(fixture.presenter.passwordPrompts == ["First.7z"])

        // The second archive arrives and opens while the first one's prompt is on screen.
        await fixture.model.openDocument(fixture.second)
        try #require(fixture.model.archiveURL == fixture.second, "The second archive did not open")
        try #require(try await fixture.rootNames() == ["Folder", "hello.txt"])

        // The user then unlocks the first one.
        fixture.presenter.answerPassword(Self.password)
        await opening.value
        let shownNames = try? await fixture.rootNames()

        #expect(fixture.model.archiveURL == fixture.second,
                "The window shows \(fixture.model.archiveURL?.lastPathComponent ?? "nothing")")
        #expect(shownNames == ["Folder", "hello.txt"])
        #expect(fixture.documentClosings == 0)
        #expect(fixture.presenter.messages.isEmpty)
        #expect(!fixture.model.isOpening)
    }

    @Test("A second archive opened while the first waits for its password stays open when that prompt is cancelled")
    func cancellingTheFirstKeepsTheSecond() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        let opening = Task { await fixture.model.openDocument(fixture.first) }
        await fixture.presenter.passwordPromptIsOpen()

        await fixture.model.openDocument(fixture.second)
        try #require(fixture.model.archiveURL == fixture.second, "The second archive did not open")

        // The user cancels the first archive's password prompt: only that opening ends.
        fixture.presenter.answerPassword(nil)
        await opening.value

        #expect(fixture.documentClosings == 0, "The window closed the second archive")
        #expect(fixture.model.archiveURL == fixture.second)
        #expect(try await fixture.rootNames() == ["Folder", "hello.txt"])
        #expect(fixture.presenter.messages.isEmpty)
        #expect(!fixture.model.isOpening)
    }

    @Test("Closing the window's archive while it waits for its password leaves nothing open once it is unlocked")
    func closingWhileOpening() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        let opening = Task { await fixture.model.openDocument(fixture.first) }
        await fixture.presenter.passwordPromptIsOpen()
        #expect(fixture.model.isOpening)
        fixture.model.close()
        #expect(!fixture.model.isOpening)

        fixture.presenter.answerPassword(Self.password)
        await opening.value

        #expect(fixture.model.archiveURL == nil)
        #expect(fixture.model.rootLocation == nil)
        #expect(fixture.documentClosings == 1)
        #expect(fixture.presenter.messages.isEmpty)
    }

    @Test("An archive inside the first one, unlocked after the second archive opened, does not open over it")
    func unlockingAnInnerArchiveOfTheFirst() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let outer = fixture.root.appendingPathComponent("Outer.zip")
        try await fixture.model.engine.createArchive(
            from: [fixture.first], outputURL: outer, options: CompressionOptions(), password: nil, progress: { _ in })
        await fixture.model.openDocument(outer)
        let root = try #require(fixture.model.rootLocation)
        let inner = try #require(try await fixture.model.items(at: root).first { $0.name == "First.7z" })

        let opening = Task { await fixture.model.activate(inner) }
        await fixture.presenter.passwordPromptIsOpen()
        await fixture.model.openDocument(fixture.second)
        fixture.presenter.answerPassword(Self.password)
        await opening.value

        #expect(fixture.model.archiveURL == fixture.second)
        #expect(fixture.model.path.isEmpty, "The window shows a level of the first archive")
        #expect(try await fixture.rootNames() == ["Folder", "hello.txt"])
        #expect(fixture.presenter.messages.isEmpty)
    }
}
#endif
