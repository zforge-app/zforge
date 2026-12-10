import AppKit

/// The unit test host stays out of the user's way (RNF-Q08, 2026-11-02). XCTest launches Zforge
/// only to load the `Unit` plan while the user keeps working, so that launch opens no browser
/// window (which would also ask for folder access, since the host has no grants) and keeps the
/// app out of the Dock and the app switcher. UI test launches and ordinary launches are unchanged.
nonisolated enum UnitTestHostPresentation {
    static func isQuiet(arguments: [String], environment: [String: String]) -> Bool {
        ZforgeDefaults.isTestHost(environment: environment) && !ZforgeDefaults.isUITestLaunch(arguments: arguments)
    }

    static let isQuietLaunch = isQuiet(
        arguments: ProcessInfo.processInfo.arguments, environment: ProcessInfo.processInfo.environment)

    /// Called before launch finishes, so the Dock never keeps the host's icon.
    @MainActor
    static func applyIfNeeded(to app: NSApplication, quiet: Bool = isQuietLaunch) {
        guard quiet else { return }
        app.setActivationPolicy(.accessory)
    }
}

/// What AppKit itself keeps in the application's preferences: window and split-view frames
/// (autosave) and the open panel's last folder and size. Test launches (UI tests and the unit
/// test host) keep none of it in the user's preferences.
@MainActor
enum UITestLaunchIsolation {
    static let panelIdentifierPrefix = "ZforgeUITest"

    /// The open panel stores its state under its identifier; test launches use their own.
    static func panelIdentifier(for identifier: String?) -> String {
        [panelIdentifierPrefix, identifier].compactMap { $0 }.joined(separator: "-")
    }

    /// Gives a panel the test identifier in test launches; ordinary launches are unchanged.
    static func isolate(_ panel: NSSavePanel, isolated: Bool = ZforgeDefaults.isIsolatedLaunch) {
        guard isolated else { return }
        panel.identifier = NSUserInterfaceItemIdentifier(panelIdentifier(for: panel.identifier?.rawValue))
    }

    /// The app's open panels come from here, so test launches keep their state apart.
    static func openPanel(isolated: Bool = ZforgeDefaults.isIsolatedLaunch) -> NSOpenPanel {
        let panel = NSOpenPanel()
        isolate(panel, isolated: isolated)
        return panel
    }

    /// Stops a window and its split views from saving their frames. Split views that save
    /// frames (SwiftUI's sidebar split) sit near the top of the window; the search stops a few
    /// levels down so window updates stay cheap however many rows the content shows.
    static func disableFrameAutosave(in window: NSWindow) {
        if !window.frameAutosaveName.isEmpty { window.setFrameAutosaveName("") }
        if let content = window.contentView { disableSplitViewAutosave(in: content, depth: 0) }
    }

    static let splitViewSearchDepth = 8

    private static func disableSplitViewAutosave(in view: NSView, depth: Int) {
        if let splitView = view as? NSSplitView, splitView.autosaveName != nil { splitView.autosaveName = nil }
        guard depth < splitViewSearchDepth else { return }
        for subview in view.subviews { disableSplitViewAutosave(in: subview, depth: depth + 1) }
    }

    private static var updateObserver: NSObjectProtocol?
    static var isObservingWindows: Bool { updateObserver != nil }

    /// In test launches, turns autosave off in every window as SwiftUI creates and fills it.
    static func startIfNeeded(isolated: Bool = ZforgeDefaults.isIsolatedLaunch) {
        guard isolated, updateObserver == nil else { return }
        updateObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didUpdateNotification, object: nil, queue: .main
        ) { notification in
            guard let window = notification.object as? NSWindow else { return }
            MainActor.assumeIsolated { disableFrameAutosave(in: window) }
        }
        NSApp.windows.forEach(disableFrameAutosave)
    }
}
