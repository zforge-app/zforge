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

    private static func presented(in window: UIWindow) -> [UIViewController] {
        MobilePresentationWait.presented(in: window)
    }

    private static func isSettled(_ window: UIWindow) -> Bool {
        MobilePresentationWait.isSettled(window)
    }

    /// Whether the window comes to rest showing exactly the alerts titled `titles`, bottom to
    /// top, and nothing else, and stays so. The wait lasts while a transition is waiting or
    /// running, however slow (`MobilePresentationWait`); it fails once everything is at rest
    /// showing something else.
    private static func comesToRest(_ window: UIWindow, presenter: MobilePresenter,
                                    showingAlerts titles: [String]) async -> Bool {
        await MobilePresentationWait.comesToRest(window, presenter: presenter) {
            let chain = presented(in: window)
            return chain.count == titles.count
                && zip(chain, titles).allSatisfy { ($0 as? UIAlertController)?.title == $1 }
        }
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

        #expect(await Self.comesToRest(window, presenter: presenter, showingAlerts: ["Not permitted"]),
                "Presented: \(Self.describe(window))")
        try Self.closeTopAlert(in: window)
        #expect(await Self.comesToRest(window, presenter: presenter, showingAlerts: []),
                "Presented after OK: \(Self.describe(window))")
    }

    @Test("An operation that fails after its progress panel appeared ends with its error alone")
    func failureAfterTheProgressPanelAppeared() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)

        let progress = presenter.showProgress("Compressing…") {}
        _ = await MobilePresentationWait.until(window, presenter: presenter) {
            Self.presented(in: window).count == 1 && Self.isSettled(window)
        }
        try #require(Self.presented(in: window).count == 1, "The progress panel did not appear")
        presenter.hideProgress(progress)
        presenter.showMessage("Not permitted")

        #expect(await Self.comesToRest(window, presenter: presenter, showingAlerts: ["Not permitted"]),
                "Presented: \(Self.describe(window))")
        try Self.closeTopAlert(in: window)
        #expect(await Self.comesToRest(window, presenter: presenter, showingAlerts: []),
                "Presented after OK: \(Self.describe(window))")
    }

    @Test("An operation that ends at once leaves nothing on screen")
    func successBeforeTheProgressPanelAppeared() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)

        let progress = presenter.showProgress("Compressing…") {}
        presenter.hideProgress(progress)

        #expect(await Self.comesToRest(window, presenter: presenter, showingAlerts: []), "Presented: \(Self.describe(window))")
    }

    @Test("A prompt during an operation sits over the progress panel, which still closes afterwards")
    func promptWhileTheProgressPanelAppears() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)

        let progress = presenter.showProgress("Extracting…") {}
        presenter.showMessage("Replace existing item?")

        _ = await MobilePresentationWait.until(window, presenter: presenter) {
            Self.presented(in: window).count == 2 && Self.isSettled(window)
        }
        let chain = Self.presented(in: window)
        try #require(chain.count == 2, "Presented: \(Self.describe(window))")
        #expect(!(chain[0] is UIAlertController), "The progress panel is under the prompt")
        #expect((chain[1] as? UIAlertController)?.title == "Replace existing item?")

        try Self.closeTopAlert(in: window)
        presenter.hideProgress(progress)
        #expect(await Self.comesToRest(window, presenter: presenter, showingAlerts: []), "Presented: \(Self.describe(window))")
    }

    @Test("A message shown while another alert is closing is still presented")
    func messageWhileAnAlertCloses() async throws {
        let window = try Self.makeWindow()
        let presenter = MobilePresenter(window: window)

        presenter.showMessage("First")
        try #require(await Self.comesToRest(window, presenter: presenter, showingAlerts: ["First"]), "Presented: \(Self.describe(window))")
        try Self.closeTopAlert(in: window)
        presenter.showMessage("Second")

        #expect(await Self.comesToRest(window, presenter: presenter, showingAlerts: ["Second"]), "Presented: \(Self.describe(window))")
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
            #expect(await Self.comesToRest(window, presenter: presenter, showingAlerts: [title]), "Presented: \(Self.describe(window))")
            try Self.closeTopAlert(in: window)
        }
        #expect(await Self.comesToRest(window, presenter: presenter, showingAlerts: []), "Presented: \(Self.describe(window))")
    }
}
#endif
