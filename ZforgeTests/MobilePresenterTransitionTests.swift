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
    /// A window of its own in the test host's scene, with a plain root, made the key window as
    /// the app's window is when the presenter shows something there. Each test hides it at the end.
    ///
    /// Left out of key, the test host's launch scene stays key, and after a presentation or a
    /// dismissal UIKit collects the key window's keyboard shortcuts: the system document
    /// browser's took 0.65 seconds a call in the test host, a few calls per transition (iOS 27.2
    /// Simulator, Xcode 27.3, 2026-12-15), so the transitions took seconds and the tests missed
    /// their bounds. A window hidden at the end gives the key back to the previous one.
    private static func makeWindow() throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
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
        defer { window.isHidden = true }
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
        defer { window.isHidden = true }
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
        defer { window.isHidden = true }
        let presenter = MobilePresenter(window: window)

        let progress = presenter.showProgress("Compressing…") {}
        presenter.hideProgress(progress)

        #expect(await Self.comesToRest(window, showingAlerts: []), "Presented: \(Self.describe(window))")
    }

    @Test("A prompt during an operation sits over the progress panel, which still closes afterwards")
    func promptWhileTheProgressPanelAppears() async throws {
        let window = try Self.makeWindow()
        defer { window.isHidden = true }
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
        defer { window.isHidden = true }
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
        defer { window.isHidden = true }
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

    // MARK: - VoiceOver announcement of the confirmation

    /// What the presenter announced, with the number of controllers presented over the window's
    /// root at that moment.
    @MainActor
    private final class Announcements {
        var spoken: [(text: String, presentedCount: Int)] = []
    }

    private static func recordingPresenter(in window: UIWindow) -> (MobilePresenter, Announcements) {
        let announcements = Announcements()
        let presenter = MobilePresenter(window: window) { [weak window] text in
            announcements.spoken.append((text, window.map { presented(in: $0).count } ?? -1))
        }
        return (presenter, announcements)
    }

    /// Waits until `count` announcements were made, then for the queue to stay quiet, so that a
    /// second announcement of the same confirmation would be seen. `timeout` only bounds a failure.
    private static func waitForAnnouncements(_ announcements: Announcements, count: Int,
                                             timeout: Duration = .seconds(5)) async {
        let deadline = ContinuousClock.now + timeout
        while announcements.spoken.count < count, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        try? await Task.sleep(for: .milliseconds(700))
    }

    @Test("The confirmation of an operation is announced once, after its progress panel has closed")
    func confirmationAnnouncedAfterThePanelCloses() async throws {
        let window = try Self.makeWindow()
        defer { window.isHidden = true }
        let (presenter, announcements) = Self.recordingPresenter(in: window)

        let progress = presenter.showProgress("Compressing…") {}
        let deadline = ContinuousClock.now + .seconds(5)
        while Self.presented(in: window).count != 1 || !Self.isSettled(window), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(Self.presented(in: window).count == 1, "The progress panel did not appear")
        presenter.hideProgress(progress)
        presenter.toast("Archive created successfully.", detail: "Photos.zip")
        #expect(announcements.spoken.isEmpty, "Announced before the progress panel closed")

        await Self.waitForAnnouncements(announcements, count: 1)
        try #require(announcements.spoken.count == 1, "Announcements: \(announcements.spoken.map(\.text))")
        #expect(announcements.spoken[0].text == "Archive created successfully.\nPhotos.zip")
        #expect(announcements.spoken[0].presentedCount == 0, "The progress panel was still on screen")
    }

    @Test("An operation that ends before its panel appeared still announces its confirmation once")
    func confirmationAnnouncedWhenThePanelNeverAppeared() async throws {
        let window = try Self.makeWindow()
        defer { window.isHidden = true }
        let (presenter, announcements) = Self.recordingPresenter(in: window)

        let progress = presenter.showProgress("Validating archives…") {}
        presenter.hideProgress(progress)
        presenter.toast("Archives validated successfully.", detail: nil)

        await Self.waitForAnnouncements(announcements, count: 1)
        try #require(announcements.spoken.count == 1, "Announcements: \(announcements.spoken.map(\.text))")
        #expect(announcements.spoken[0].text == "Archives validated successfully.")
        #expect(announcements.spoken[0].presentedCount == 0)
    }

    @Test("Two confirmations in a row are each announced, in order")
    func consecutiveConfirmationsAnnounced() async throws {
        let window = try Self.makeWindow()
        defer { window.isHidden = true }
        let (presenter, announcements) = Self.recordingPresenter(in: window)

        for name in ["First.zip", "Second.zip"] {
            let progress = presenter.showProgress("Compressing…") {}
            presenter.hideProgress(progress)
            presenter.toast("Archive created successfully.", detail: name)
        }

        await Self.waitForAnnouncements(announcements, count: 2)
        #expect(announcements.spoken.map(\.text) == [
            "Archive created successfully.\nFirst.zip", "Archive created successfully.\nSecond.zip"
        ])
    }
}
#endif
