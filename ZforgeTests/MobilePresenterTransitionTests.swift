#if os(iOS)
import Testing
import UIKit
@testable import Zforge

/// The presenter shows the progress panel, alerts, pickers and sheets of the iPhone and iPad app
/// over whatever the window shows. UIKit runs one presentation or dismissal at a time and drops,
/// or misdirects, one started during another. On the user's iPad (2026-12-10) a Compress that
/// failed at once left its progress panel on screen for good: the panel was told to close while
/// it was still appearing, the error alert was presented over it, and nothing closed it again.
///
/// These tests drive the real presenter in a window of the test host and read what is presented.
@MainActor
@Suite("Mobile presenter transitions", .serialized)
struct MobilePresenterTransitionTests {
    /// A window of its own in the test host's scene, with a plain root.
    private static func makeWindow() throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        return window
    }

    /// The controllers presented over the window's root, bottom to top.
    private static func presented(in window: UIWindow) -> [UIViewController] {
        var chain: [UIViewController] = []
        var controller = window.rootViewController
        while let next = controller?.presentedViewController {
            chain.append(next)
            controller = next
        }
        return chain
    }

    private static func isSettled(_ window: UIWindow) -> Bool {
        presented(in: window).allSatisfy { !$0.isBeingPresented && !$0.isBeingDismissed }
    }

    /// Whether the window comes to rest showing exactly the alerts titled `titles`, bottom to
    /// top, and nothing else. Polls the presentation state; `timeout` only bounds a failure.
    private static func comesToRest(_ window: UIWindow, showingAlerts titles: [String],
                                    timeout: Duration = .seconds(5)) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        var restingSince: ContinuousClock.Instant?
        while ContinuousClock.now < deadline {
            let chain = presented(in: window)
            let matches = isSettled(window)
                && chain.count == titles.count
                && zip(chain, titles).allSatisfy { ($0 as? UIAlertController)?.title == $1 }
            if matches {
                // The state has to hold: a transition queued behind this one would change it.
                let since = restingSince ?? ContinuousClock.now
                restingSince = since
                if ContinuousClock.now - since >= .milliseconds(700) { return true }
            } else {
                restingSince = nil
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    private static func describe(_ window: UIWindow) -> String {
        presented(in: window).map { ($0 as? UIAlertController)?.title.map { "alert “\($0)”" } ?? "\(type(of: $0))" }
            .joined(separator: ", ")
    }

    /// Closes the top alert as its button does.
    private static func closeTopAlert(in window: UIWindow, animated: Bool = true) throws {
        let alert = try #require(presented(in: window).last as? UIAlertController)
        alert.presentingViewController?.dismiss(animated: animated)
    }

    @Test("An operation that fails at once ends with its error alone, and nothing after it")
    func failureBeforeTheProgressPanelAppeared() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)

        let progress = presenter.showProgress("Compressing…") {}
        presenter.hideProgress(progress)
        presenter.showMessage("Not permitted")

        #expect(await Self.comesToRest(window, showingAlerts: ["Not permitted"]),
                "Presented: \(Self.describe(window))")
        try Self.closeTopAlert(in: window)
        #expect(await Self.comesToRest(window, showingAlerts: []),
                "Presented after OK: \(Self.describe(window))")
    }

    @Test("An operation that fails after its progress panel appeared ends with its error alone")
    func failureAfterTheProgressPanelAppeared() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)

        let progress = presenter.showProgress("Compressing…") {}
        let deadline = ContinuousClock.now + .seconds(5)
        while Self.presented(in: window).count != 1 || !Self.isSettled(window), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(Self.presented(in: window).count == 1, "The progress panel did not appear")
        presenter.hideProgress(progress)
        presenter.showMessage("Not permitted")

        #expect(await Self.comesToRest(window, showingAlerts: ["Not permitted"]),
                "Presented: \(Self.describe(window))")
        try Self.closeTopAlert(in: window)
        #expect(await Self.comesToRest(window, showingAlerts: []),
                "Presented after OK: \(Self.describe(window))")
    }

    @Test("An operation that ends at once leaves nothing on screen")
    func successBeforeTheProgressPanelAppeared() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)

        let progress = presenter.showProgress("Compressing…") {}
        presenter.hideProgress(progress)

        #expect(await Self.comesToRest(window, showingAlerts: []), "Presented: \(Self.describe(window))")
    }

    @Test("A prompt during an operation sits over the progress panel, which still closes afterwards")
    func promptWhileTheProgressPanelAppears() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)

        let progress = presenter.showProgress("Extracting…") {}
        presenter.showMessage("Replace existing item?")

        let deadline = ContinuousClock.now + .seconds(5)
        while !(Self.presented(in: window).count == 2 && Self.isSettled(window)), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let chain = Self.presented(in: window)
        try #require(chain.count == 2, "Presented: \(Self.describe(window))")
        #expect(!(chain[0] is UIAlertController), "The progress panel is under the prompt")
        #expect((chain[1] as? UIAlertController)?.title == "Replace existing item?")

        try Self.closeTopAlert(in: window)
        presenter.hideProgress(progress)
        #expect(await Self.comesToRest(window, showingAlerts: []), "Presented: \(Self.describe(window))")
    }

    @Test("A message shown while another alert is closing is still presented")
    func messageWhileAnAlertCloses() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)

        presenter.showMessage("First")
        try #require(await Self.comesToRest(window, showingAlerts: ["First"]), "Presented: \(Self.describe(window))")
        try Self.closeTopAlert(in: window)
        presenter.showMessage("Second")

        #expect(await Self.comesToRest(window, showingAlerts: ["Second"]), "Presented: \(Self.describe(window))")
        try Self.closeTopAlert(in: window, animated: false)
    }

    @Test("Several operations failing in a row each end with their error, in order")
    func consecutiveFailures() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)

        for title in ["First failure", "Second failure"] {
            let progress = presenter.showProgress("Validating…") {}
            presenter.hideProgress(progress)
            presenter.showMessage(title)
            #expect(await Self.comesToRest(window, showingAlerts: [title]), "Presented: \(Self.describe(window))")
            try Self.closeTopAlert(in: window)
        }
        #expect(await Self.comesToRest(window, showingAlerts: []), "Presented: \(Self.describe(window))")
    }

    // MARK: - Prompts that go without an answer (D-124, D-125)

    /// What a prompt asked for in a task of its own was answered with, once it was.
    @MainActor
    private final class Asked<Answer: Sendable> {
        private(set) var answer: Answer?
        private(set) var task: Task<Void, Never>!

        init(_ ask: @escaping @MainActor () async -> Answer) {
            task = Task { self.answer = await ask() }
        }

        /// Whether the answer came; `timeout` only bounds a failure.
        func isAnswered(timeout: Duration = .seconds(5)) async -> Bool {
            let deadline = ContinuousClock.now + timeout
            while answer == nil, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(20))
            }
            return answer != nil
        }
    }

    private static let encryptedTitle = AppLocalization.string("Encrypted Archive")
    private static let folderTitle = AppLocalization.string("Allow Zforge to Access This Folder")

    @Test("A password prompt on screen closes, answered as cancelled, when its operation is cancelled")
    func cancellingTheOperationClosesItsPrompt() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)
        let asked = Asked { await presenter.askPassword(archiveName: "Secret.7z", isRetry: false) ?? "cancelled" }
        try #require(await Self.comesToRest(window, showingAlerts: [Self.encryptedTitle]),
                     "Presented: \(Self.describe(window))")

        asked.task.cancel()

        #expect(await asked.isAnswered())
        #expect(asked.answer == "cancelled")
        #expect(await Self.comesToRest(window, showingAlerts: []), "Presented: \(Self.describe(window))")
    }

    @Test("A prompt dismissed without any of its buttons is answered as cancelled")
    func promptDismissedWithoutAnAnswer() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)
        let asked = Asked { await presenter.askFolderAccess() }
        try #require(await Self.comesToRest(window, showingAlerts: [Self.folderTitle]),
                     "Presented: \(Self.describe(window))")

        // As when what it was presented over is dismissed.
        window.rootViewController?.dismiss(animated: false)

        #expect(await asked.isAnswered())
        #expect(asked.answer == false)
    }

    @Test("Closing the window answers the prompt on screen and the one waiting for its turn as cancelled")
    func closingTheWindowAnswersItsPrompts() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)
        let shown = Asked { await presenter.askFolderAccess() }
        try #require(await Self.comesToRest(window, showingAlerts: [Self.folderTitle]),
                     "Presented: \(Self.describe(window))")
        let waiting = Asked { await presenter.askOpenOrExtract("Archive.zip") }
        await Task.yield()

        presenter.windowDidClose()

        #expect(await shown.isAnswered())
        #expect(shown.answer == false)
        #expect(await waiting.isAnswered())
        #expect(waiting.answer == .ask)
        window.rootViewController?.dismiss(animated: false)
    }

    @Test("A second archive from another app closes the first one's password prompt and is the one shown")
    func secondArchiveClosesTheFirstPrompt() async throws {
        let window = try Self.makeWindow()
        let suite = "ZforgeTestSuite.MobilePresenterTransition"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MobileAppModel(
            presenter: MobilePresenter(window: window), folders: MobileFolderAccess(defaults: defaults),
            profiles: MobileCompressionProfiles(defaults: defaults))
        var documentClosings = 0
        model.closeDocument = { documentClosings += 1 }
        let second = TestFixtures.directory.appendingPathComponent("sample.zip")
        let first = Asked { await model.openDocument(TestFixtures.directory.appendingPathComponent("encrypted.7z")) }
        try #require(await Self.comesToRest(window, showingAlerts: [Self.encryptedTitle]),
                     "Presented: \(Self.describe(window))")

        await model.openDocument(second)

        #expect(await first.isAnswered(), "The first opening is still waiting")
        #expect(await Self.comesToRest(window, showingAlerts: []), "Presented: \(Self.describe(window))")
        #expect(model.archiveURL == second)
        #expect(!model.isOpening)
        #expect(documentClosings == 0)
        model.close()
    }
}
#endif
