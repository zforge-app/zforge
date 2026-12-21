import AppKit
import UserNotifications

/// The alert asking whether an extracted item replaces an existing one; shared by the
/// browser and windowless operations.
@MainActor
enum ArchiveConflictAlert {
    static func make(_ conflict: ArchiveConflict, locale: Locale?) -> (alert: NSAlert, applyToAll: NSButton) {
        let alert = NSAlert()
        alert.messageText = AppLocalization.string("Replace existing item?", locale: locale)
        alert.informativeText = conflict.destinationURL.path
        alert.addButton(withTitle: AppLocalization.string("Replace", locale: locale))
        alert.addButton(withTitle: AppLocalization.string("Keep", locale: locale))
        alert.addButton(withTitle: AppLocalization.string("Cancel", locale: locale))
        let applyToAll = NSButton(
            checkboxWithTitle: AppLocalization.string("Apply this decision to all conflicts", locale: locale),
            target: nil, action: nil)
        alert.accessoryView = applyToAll
        return (alert, applyToAll)
    }

    static func decision(for response: NSApplication.ModalResponse, applyToAll: Bool) -> ArchiveConflictDecision {
        switch response {
        case .alertFirstButtonReturn: .replace(applyToAll: applyToAll)
        case .alertSecondButtonReturn: .keep(applyToAll: applyToAll)
        default: .cancel
        }
    }

    static func run(_ conflict: ArchiveConflict, locale: Locale?) -> ArchiveConflictDecision {
        let (alert, applyToAll) = make(conflict, locale: locale)
        let response = alert.runModal()
        return decision(for: response, applyToAll: applyToAll.state == .on)
    }
}

/// The password asked when a compression profile requires one; shared by the browser and
/// windowless operations.
@MainActor
enum CompressionPasswordAlert {
    static func make(locale: Locale?) -> (alert: NSAlert, password: NSSecureTextField, confirmation: NSSecureTextField) {
        let alert = NSAlert()
        alert.messageText = AppLocalization.string("Password for Compression", locale: locale)
        alert.informativeText = AppLocalization.string(
            "Enter and confirm a password. It remains in memory for this session.", locale: locale
        )
        alert.addButton(withTitle: AppLocalization.string("Continue", locale: locale))
        alert.addButton(withTitle: AppLocalization.string("Cancel", locale: locale))
        let passwordField = NSSecureTextField(frame: NSRect(x: 0, y: 32, width: 300, height: 24))
        passwordField.placeholderString = AppLocalization.string("Password", locale: locale)
        let confirmationField = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        confirmationField.placeholderString = AppLocalization.string("Confirm password", locale: locale)
        let fields = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 56))
        fields.addSubview(passwordField)
        fields.addSubview(confirmationField)
        alert.accessoryView = fields
        return (alert, passwordField, confirmationField)
    }

    /// The confirmed password; nil when cancelled. A mismatch beeps and asks again.
    static func run(locale: Locale?) -> String? {
        let (alert, password, confirmation) = make(locale: locale)
        while alert.runModal() == .alertFirstButtonReturn {
            let value = password.stringValue
            if !value.isEmpty && value == confirmation.stringValue { return value }
            NSSound.beep()
        }
        return nil
    }
}

/// App-level progress panel, questions and alerts for windowless operations, and the
/// notification that reports their completion.
@MainActor
final class WindowlessOperationPanelPresenter: WindowlessOperationPresenting {
    private var panel: NSPanel?
    private var label: NSTextField?
    private var indicator: NSProgressIndicator?
    private var cancelAction: (@MainActor () -> Void)?
    private let notifications: WindowlessNotifications

    init(notifications: WindowlessNotifications = .shared) {
        self.notifications = notifications
    }

    private var locale: Locale? { FileBrowserPreferences.shared.language.locale }

    func showProgress(_ activity: WindowlessActivity, cancel: @escaping @MainActor () -> Void) {
        cancelAction = cancel
        if panel == nil {
            let parts = ArchiveWriteBackPanelPresenter.makePanel(
                title: "", locale: locale, target: self, action: #selector(cancelOperation))
            (panel, label, indicator) = (parts.panel, parts.label, parts.indicator)
        }
        panel?.title = Self.progressTitle(activity, locale: locale)
        label?.stringValue = Self.progressText(activity, locale: locale)
        updateProgress(nil)
        panel?.center()
        NSApp.activate()
        panel?.makeKeyAndOrderFront(nil)
    }

    func updateProgress(_ fraction: Double?) {
        guard let indicator else { return }
        Self.setProgress(fraction, on: indicator)
    }

    /// A known fraction fills the bar; an unknown one animates it.
    static func setProgress(_ fraction: Double?, on indicator: NSProgressIndicator) {
        if let fraction {
            indicator.stopAnimation(nil)
            indicator.isIndeterminate = false
            indicator.minValue = 0
            indicator.maxValue = 1
            indicator.doubleValue = min(max(fraction, 0), 1)
        } else {
            indicator.isIndeterminate = true
            indicator.startAnimation(nil)
        }
    }

    func hideProgress() {
        indicator?.stopAnimation(nil)
        panel?.orderOut(nil)
        cancelAction = nil
    }

    static func progressTitle(_ activity: WindowlessActivity, locale: Locale?) -> String {
        switch activity {
        case .extracting: AppLocalization.string("Extracting Archive", locale: locale)
        case .validating: AppLocalization.string("Validating Archive", locale: locale)
        case .compressing: AppLocalization.string("Creating Archive", locale: locale)
        case .adding: AppLocalization.string("Adding to Archive", locale: locale)
        }
    }

    static func progressText(_ activity: WindowlessActivity, locale: Locale?) -> String {
        switch activity {
        case let .extracting(name): AppLocalization.string("Extracting “\(name)”…", locale: locale)
        case let .validating(name): AppLocalization.string("Validating “\(name)”…", locale: locale)
        case let .compressing(name): AppLocalization.string("Creating “\(name)”…", locale: locale)
        case let .adding(name): AppLocalization.string("Adding items to “\(name)”…", locale: locale)
        }
    }

    @objc private func cancelOperation() {
        cancelAction?()
    }

    // MARK: Questions

    func folderAccess(for folder: URL) async -> URL? {
        let panel = UITestLaunchIsolation.openPanel()
        panel.title = AppLocalization.string("Allow Zforge to Access This Folder", locale: locale)
        panel.message = AppLocalization.string("Choose the requested folder or one of its parents.", locale: locale)
        panel.directoryURL = folder
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url : nil
    }

    func chooseExtractionFolder(startingAt folder: URL) async -> URL? {
        let panel = UITestLaunchIsolation.openPanel()
        panel.directoryURL = folder
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = AppLocalization.string("Extract", locale: locale)
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url : nil
    }

    func chooseArchive(startingAt folder: URL) async -> URL? {
        let panel = UITestLaunchIsolation.openPanel()
        panel.title = AppLocalization.string("Choose an Archive", locale: locale)
        panel.prompt = AppLocalization.string("Choose", locale: locale)
        panel.directoryURL = folder
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func makeAdditionAlert(itemCount: Int, archive: String, locale: Locale?) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = AppLocalization.string("Modify Archive?", locale: locale)
        let template: String.LocalizationValue = itemCount == 1
            ? "Add %lld item to %@? The archive will be modified."
            : "Add %lld items to %@? The archive will be modified."
        alert.informativeText = String(format: AppLocalization.string(template, locale: locale), Int64(itemCount), archive)
        alert.addButton(withTitle: AppLocalization.string("Add to Archive", locale: locale))
        alert.addButton(withTitle: AppLocalization.string("Cancel", locale: locale))
        return alert
    }

    func confirmAddition(itemCount: Int, archive: String) async -> Bool {
        NSApp.activate()
        return Self.makeAdditionAlert(itemCount: itemCount, archive: archive, locale: locale).runModal()
            == .alertFirstButtonReturn
    }

    static func makePasswordAlert(archive: String, purpose: WindowlessPasswordPurpose, retry: Bool,
                                  locale: Locale?) -> (alert: NSAlert, field: NSSecureTextField) {
        let alert = NSAlert()
        alert.messageText = AppLocalization.string("Archive Password", locale: locale)
        alert.informativeText = if retry {
            AppLocalization.string("Incorrect password. Try again.", locale: locale)
        } else {
            switch purpose {
            case .extract: AppLocalization.string("Enter the password of “\(archive)” to extract it.", locale: locale)
            case .validate: AppLocalization.string("Enter the password to validate “\(archive)”.", locale: locale)
            case .update: AppLocalization.string("Enter the password to update this archive.", locale: locale)
            }
        }
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: AppLocalization.string("OK", locale: locale))
        alert.addButton(withTitle: AppLocalization.string("Cancel", locale: locale))
        alert.window.initialFirstResponder = field
        return (alert, field)
    }

    func password(archive: String, purpose: WindowlessPasswordPurpose, retry: Bool) async -> String? {
        let (alert, field) = Self.makePasswordAlert(archive: archive, purpose: purpose, retry: retry, locale: locale)
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return nil }
        return field.stringValue
    }

    func resolveConflict(_ conflict: ArchiveConflict) async -> ArchiveConflictDecision {
        NSApp.activate()
        return ArchiveConflictAlert.run(conflict, locale: locale)
    }

    func compressionPassword() async -> String? {
        NSApp.activate()
        return CompressionPasswordAlert.run(locale: locale)
    }

    func customCompression(sources: [URL], directory: URL) async -> WindowlessCompressionChoice? {
        let preferences = FileBrowserPreferences.shared
        let draft = CompressionDraft(preferences: preferences)
        let suggestedName = ArchiveOutputNaming.uniqueURL(
            for: sources, in: directory, format: draft.options.format).lastPathComponent
        // A panel of its own, even when a browser window is open: the operation is not that window's.
        guard let selection = await CompressionSaveDialogSession.present(
            draft: draft, preferences: preferences, name: suggestedName, directory: directory,
            attachesToKeyWindow: false) else { return nil }
        let options = draft.options.normalized()
        var password: String?
        if options.requiresPassword {
            password = draft.passwordIsValid ? draft.password : CompressionPasswordAlert.run(locale: locale)
            guard password?.isEmpty == false else { return nil }
        }
        return WindowlessCompressionChoice(
            options: options, password: password,
            outputURL: ArchiveOutputNaming.customURL(
                named: selection.name, in: selection.directory, format: options.format, sources: sources),
            tags: selection.tags)
    }

    // MARK: Outcome

    static func failureTitle(_ failure: WindowlessFailure, locale: Locale?) -> String {
        let name = failure.subject
        return switch failure.kind {
        case .extract: AppLocalization.string("“\(name)” couldn’t be extracted.", locale: locale)
        case .validate: AppLocalization.string("“\(name)” couldn’t be validated.", locale: locale)
        case .compress: AppLocalization.string("“\(name)” couldn’t be created.", locale: locale)
        case .add: AppLocalization.string("Items couldn’t be added to “\(name)”.", locale: locale)
        }
    }

    static func makeFailureAlert(_ failure: WindowlessFailure, locale: Locale?) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = failureTitle(failure, locale: locale)
        alert.informativeText = failure.reason
        alert.addButton(withTitle: AppLocalization.string("OK", locale: locale))
        return alert
    }

    func reportFailure(_ failure: WindowlessFailure) async {
        NSApp.activate()
        Self.makeFailureAlert(failure, locale: locale).runModal()
    }

    /// The invalid archives by name and reason, then what the list does not say.
    static func makeValidationAlert(_ report: ArchiveValidationReport, locale: Locale?) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = report.title(locale: locale)
        let lines = report.failures.map { "\($0.name): \($0.reason)" }
        alert.informativeText = (lines + [report.summary(locale: locale)].compactMap { $0 }).joined(separator: "\n\n")
        alert.addButton(withTitle: AppLocalization.string("OK", locale: locale))
        return alert
    }

    func reportInvalidArchives(_ report: ArchiveValidationReport) async {
        NSApp.activate()
        Self.makeValidationAlert(report, locale: locale).runModal()
    }

    func reportSuccess(_ success: WindowlessSuccess) async {
        await notifications.post(success)
    }
}

/// The notification that reports a completed windowless operation: a banner by default,
/// as the user sets Zforge's notifications in System Settings. Clicking it shows the
/// result in Finder.
@MainActor
final class WindowlessNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = WindowlessNotifications()
    nonisolated static let revealKey = "reveal"

    private var center: UNUserNotificationCenter { .current() }

    /// Becomes the notification center's delegate; done while launching, so that a click
    /// that launches Zforge reaches it.
    func start() {
        center.delegate = self
    }

    /// Asks for permission the first time; posts nothing when the user declines. Test
    /// launches post nothing, so the user's Notification Center stays as it was.
    func post(_ success: WindowlessSuccess) async {
        guard !ZforgeDefaults.isIsolatedLaunch else { return }
        let center = center
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined:
            guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
        case .denied:
            return
        default:
            break
        }
        try? await center.add(UNNotificationRequest(
            identifier: UUID().uuidString, content: Self.content(for: success), trigger: nil))
    }

    nonisolated static func content(for success: WindowlessSuccess) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = success.title
        content.body = success.message
        content.threadIdentifier = "io.libor.Zforge.finder-operations"
        content.userInfo = [revealKey: success.reveal.map(\.path)]
        return content
    }

    /// The items a notification shows in Finder when clicked.
    nonisolated static func revealedURLs(_ userInfo: [AnyHashable: Any]) -> [URL] {
        (userInfo[revealKey] as? [String] ?? []).filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0) }
    }

    /// While Zforge is frontmost the banner still shows: its own panel was just closed.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let urls = Self.revealedURLs(response.notification.request.content.userInfo)
        guard !urls.isEmpty else { return }
        await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }
}
