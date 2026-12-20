#if os(iOS)
import UIKit
@testable import Zforge

/// Waits for what the presenter shows to come to rest, however long its transitions take.
///
/// A fixed deadline fails a correct presenter on a loaded machine (the Mac's load average at
/// 125–440, 2026-12-11 and 2026-12-14): its alerts and sheets animate more slowly, and a queued
/// transition waits for the one before it. So the wait lasts while the presenter has a
/// transition waiting or running, or the window has a controller being presented or
/// dismissed. Once both are at rest, nothing is left to change the window by itself: the
/// condition gets `restingTurns` more turns of the main actor, then the wait fails. `limit`
/// bounds only a transition that never ends, which is a failure of its own.
@MainActor
enum MobilePresentationWait {
    /// The controllers presented over the window's root, bottom to top.
    static func presented(in window: UIWindow) -> [UIViewController] {
        var chain: [UIViewController] = []
        var controller = window.rootViewController
        while let next = controller?.presentedViewController {
            chain.append(next)
            controller = next
        }
        return chain
    }

    /// Nothing over the window's root is being presented or dismissed.
    static func isSettled(_ window: UIWindow) -> Bool {
        presented(in: window).allSatisfy { !$0.isBeingPresented && !$0.isBeingDismissed }
    }

    /// Neither the presenter nor UIKit has a transition waiting or running in the window.
    static func isAtRest(_ window: UIWindow, presenter: MobilePresenter) -> Bool {
        presenter.isIdle && isSettled(window)
    }

    /// Whether `condition` holds once the presentations come to rest, or while they run.
    static func until(_ window: UIWindow, presenter: MobilePresenter, limit: Duration = .seconds(120),
                      restingTurns: Int = 25, _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + limit
        var restingFor = 0
        while ContinuousClock.now < deadline {
            if condition() { return true }
            restingFor = isAtRest(window, presenter: presenter) ? restingFor + 1 : 0
            if restingFor > restingTurns { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// Whether the window comes to rest with `condition` holding, and it keeps holding for
    /// `holding`: a transition queued behind the one that just ended would change it.
    static func comesToRest(_ window: UIWindow, presenter: MobilePresenter, limit: Duration = .seconds(120),
                            holding: Duration = .milliseconds(700), restingTurns: Int = 25,
                            _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + limit
        var restingSince: ContinuousClock.Instant?
        var restingFor = 0
        while ContinuousClock.now < deadline {
            let atRest = isAtRest(window, presenter: presenter)
            if atRest && condition() {
                let since = restingSince ?? ContinuousClock.now
                restingSince = since
                if ContinuousClock.now - since >= holding { return true }
            } else {
                restingSince = nil
            }
            restingFor = atRest && !condition() ? restingFor + 1 : 0
            if restingFor > restingTurns { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }
}
#endif
