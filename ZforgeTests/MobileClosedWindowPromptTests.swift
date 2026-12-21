#if os(iOS)
import Foundation
import Testing
import UIKit
@testable import Zforge

/// An operation runs in the model while the user closes its window (iPad: the window's scene is
/// disconnected, and the scene lets its window go). The model and its operation outlive the
/// window, so a prompt the operation needs afterwards (a password, a conflict, the folder
/// permission and its picker, Open or Extract, Compress Custom…) has nowhere to appear. The user
/// expects the operation to end as if that prompt had been cancelled: nothing more is written,
/// the archive is let go, and nothing keeps running.
///
/// D-125: `MobilePresenter.present` dropped a controller when no window showed one, without
/// resolving the continuation the prompt was waiting on, so the operation stayed suspended for
/// good and never reached the code that releases the archive's security scope.
///
/// The first tests let the window go before the prompt is asked for: the presenter holds its
/// window weakly, so this is the state it finds after a scene was disconnected. The last ones
/// close the window (`MobileAppModel.windowDidClose`, from `sceneDidDisconnect`) while the
/// operation runs. `MobilePresenterTransitionTests` covers prompts already on screen.
@MainActor
@Suite("Mobile prompts after the window closed", .serialized)
struct MobileClosedWindowPromptTests {
    private static let suiteName = "ZforgeTestSuite.MobileClosedWindowPrompt"
    /// Only bounds a failure. Once the window is gone nothing can answer the prompt, so an
    /// operation that has not ended by then never will; one that ends does so at once.
    private static let hangBound: Duration = .seconds(3)

    /// A presenter whose window was let go, as a disconnected scene lets it go. The window is
    /// neither shown nor taken out of the test host's scene: taking it out (`windowScene = nil`)
    /// disturbed the presentations of suites running alongside (`MobilePresenterTransitionTests`),
    /// and the presenter finds the same state either way, a weak window that is nil. UIKit can
    /// release a window a moment later, not at once; `hangBound` only bounds a failure to release it.
    private static func presenterWhoseWindowClosed() async throws -> MobilePresenter {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        var window: UIWindow? = UIWindow(windowScene: scene)
        weak let closedWindow = window
        window?.rootViewController = UIViewController()
        let presenter = MobilePresenter(window: try #require(window))
        window = nil
        let deadline = ContinuousClock.now + hangBound
        while closedWindow != nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(closedWindow == nil, "The test window is still alive")
        return presenter
    }

    /// `body`'s result, or nil when it has not ended within `hangBound`. A body that never ends
    /// stays suspended after the test; nothing can resume it.
    private static func endsInTime<T: Sendable>(_ body: @escaping @MainActor () async -> T) async -> T? {
        await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            let once = ResumeOnce(continuation)
            Task { @MainActor in once.resume(with: await body()) }
            Task { @MainActor in
                try? await Task.sleep(for: hangBound)
                once.resume(with: nil)
            }
        }
    }

    @MainActor
    private final class ResumeOnce<T: Sendable> {
        private var continuation: CheckedContinuation<T?, Never>?
        init(_ continuation: CheckedContinuation<T?, Never>) { self.continuation = continuation }
        func resume(with value: T?) {
            continuation?.resume(returning: value)
            continuation = nil
        }
    }

    /// Each prompt the model can wait on, with the answer its Cancel button gives.
    enum Prompt: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case password, conflict, folderAccess, folderPicker, openOrExtract, compressCustom

        var testDescription: String { rawValue }

        var cancelledAnswer: String {
            switch self {
            case .password, .folderPicker, .compressCustom: "nil"
            case .conflict: "cancel"
            case .folderAccess: "false"
            case .openOrExtract: "ask"
            }
        }

        func ask(_ presenter: MobilePresenter, profiles: MobileCompressionProfiles) async -> String {
            let folder = FileManager.default.temporaryDirectory
            switch self {
            case .password:
                return await presenter.askPassword(archiveName: "Secret.7z", isRetry: false) ?? "nil"
            case .conflict:
                let conflict = ArchiveConflict(
                    path: "hello.txt", destinationURL: folder.appendingPathComponent("hello.txt"), isDirectory: false)
                return switch await presenter.askConflict(conflict) {
                case .replace: "replace"
                case .keep: "keep"
                case .cancel: "cancel"
                }
            case .folderAccess:
                return String(await presenter.askFolderAccess())
            case .folderPicker:
                return await presenter.pickFolder(startingAt: folder)?.lastPathComponent ?? "nil"
            case .openOrExtract:
                return switch await presenter.askOpenOrExtract("Archive.zip") {
                case .open: "open"
                case .extract: "extract"
                case .ask: "ask"
                }
            case .compressCustom:
                return await presenter.compressionChoice(suggestedName: "Archive", profiles: profiles)?.name ?? "nil"
            }
        }
    }

    @Test("A prompt asked for after its window closed is answered as cancelled", arguments: Prompt.allCases)
    func promptAfterTheWindowClosed(_ prompt: Prompt) async throws {
        let defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defer { defaults.removePersistentDomain(forName: Self.suiteName) }
        let presenter = try await Self.presenterWhoseWindowClosed()
        let profiles = MobileCompressionProfiles(defaults: defaults)

        let answer = await Self.endsInTime { await prompt.ask(presenter, profiles: profiles) }

        #expect(answer == prompt.cancelledAnswer,
                "\(prompt.rawValue): \(answer.map { "answered \($0)" } ?? "still waiting after \(Self.hangBound)")")
    }

    /// The model, with the real presenter of a window that closed, and an archive in a folder
    /// standing for another app's.
    @MainActor
    final class Fixture {
        let root: URL
        let model: MobileAppModel

        init() async throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("MobileClosedWindowPrompt-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let defaults = try #require(UserDefaults(suiteName: MobileClosedWindowPromptTests.suiteName))
            defaults.removePersistentDomain(forName: MobileClosedWindowPromptTests.suiteName)
            model = MobileAppModel(
                presenter: try await MobileClosedWindowPromptTests.presenterWhoseWindowClosed(),
                folders: MobileFolderAccess(defaults: defaults), profiles: MobileCompressionProfiles(defaults: defaults),
                extractTo: { .nextToArchive })
        }

        func copy(_ fixture: String, as name: String) throws -> URL {
            let url = root.appendingPathComponent(name)
            try FileManager.default.copyItem(at: TestFixtures.directory.appendingPathComponent(fixture), to: url)
            return url
        }

        func names() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).sorted()
        }

        func cleanUp() {
            Task { [engine = model.engine] in await engine.closeAllSessions() }
            try? FileManager.default.removeItem(at: root)
            UserDefaults(suiteName: MobileClosedWindowPromptTests.suiteName)?
                .removePersistentDomain(forName: MobileClosedWindowPromptTests.suiteName)
        }
    }

    @Test("Opening an encrypted archive after its window closed ends without opening it")
    func openingAnEncryptedArchive() async throws {
        let fixture = try await Fixture()
        defer { fixture.cleanUp() }
        let archive = try fixture.copy("encrypted.7z", as: "Secret.7z")

        let ended = await Self.endsInTime { await fixture.model.openDocument(archive) } != nil

        #expect(ended, "Opening is still waiting for its password prompt after \(Self.hangBound)")
        #expect(!fixture.model.isOpening)
        #expect(fixture.model.archiveURL == nil)
        #expect(fixture.model.rootLocation == nil)
    }

    @Test("Extract Here from a window that closed before the folder was asked for ends without writing")
    func extractHereNeedingTheFolder() async throws {
        let fixture = try await Fixture()
        defer { fixture.cleanUp() }
        let archive = try fixture.copy("sample.zip", as: "Sample.zip")

        let ended = await Self.endsInTime { await fixture.model.extractHere([archive]) } != nil

        #expect(ended, "Extract Here is still waiting for the folder prompt after \(Self.hangBound)")
        #expect(fixture.names() == ["Sample.zip"])
        #expect(fixture.model.folders.folders.isEmpty)
    }

    @Test("Closing the window closes its archive, and nothing opens or is written for it afterwards")
    func closingTheWindowClosesItsArchive() async throws {
        let fixture = try await Fixture()
        defer { fixture.cleanUp() }
        var documentClosings = 0
        fixture.model.closeDocument = { documentClosings += 1 }
        let archive = try fixture.copy("sample.zip", as: "Sample.zip")
        fixture.model.folders.add(fixture.root)
        await fixture.model.openDocument(archive)
        try #require(fixture.model.archiveURL == archive)

        fixture.model.windowDidClose()
        #expect(fixture.model.archiveURL == nil)
        #expect(fixture.model.rootLocation == nil)
        #expect(documentClosings == 1)

        // Allowed folder, no prompt needed: what was about to start is not started.
        await fixture.model.extractHere([archive])
        await fixture.model.openDocument(archive)
        #expect(fixture.names() == ["Sample.zip"])
        #expect(fixture.model.archiveURL == nil)
        #expect(!fixture.model.isOpening)
    }
}
#endif
