import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// One operation in progress, shown in a panel with an indeterminate indicator and Cancel.
@MainActor
final class MobileProgress {
    let title: String
    let cancel: () -> Void

    init(title: String, cancel: @escaping () -> Void) {
        self.title = title
        self.cancel = cancel
    }
}

/// What the Compress Custom… sheet returns.
struct MobileCompressionChoice {
    var name: String
    var options: CompressionOptions
    var password: String?
}

/// Presents prompts, progress, results, previews and system pickers over whatever the window
/// shows, the launch scene included, so browser actions and the archive screen share them.
/// Tests of the model's flows answer its prompts with a subclass.
@MainActor
class MobilePresenter: NSObject {
    private weak var window: UIWindow?
    /// The panels of the operations in progress.
    private var progressControllers: [ObjectIdentifier: UIViewController] = [:]
    /// Presentations and dismissals waiting for their turn (see `enqueue`).
    private var pendingTransitions: [(_ done: @escaping () -> Void) -> Void] = []
    private var isTransitioning = false
    /// Whether no presentation or dismissal it was asked for is waiting or running. Tests wait
    /// on it instead of a fixed time: under load a transition takes longer, which is no failure.
    var isIdle: Bool { !isTransitioning && pendingTransitions.isEmpty }
    private var folderPicker: FolderPickerDelegate?
    private var previewSource: PreviewSource?
    private var toastView: UIView?
    /// The confirmation's horizontal and vertical constraints, replaced when the fold changes.
    private var toastPlacement: [NSLayoutConstraint] = []
    /// The fold dividing the window (iPhone Duo); the panels and the archive screen follow it.
    let foldState = DuoFoldState()
    /// Zforge's sheets on screen, placed around the fold, with the detents they were given.
    private var foldPlacedSheets: [FoldPlacedSheet] = []

    private struct FoldPlacedSheet {
        weak var controller: UIViewController?
        /// The sheet's own detents and preferred size, put back when the fold goes.
        let detents: [UISheetPresentationController.Detent]
        let contentSize: CGSize
    }

    /// Speaks a result to VoiceOver, which also shows it on a braille display.
    private let announce: @MainActor (String) -> Void

    init(window: UIWindow, announce: @escaping @MainActor (String) -> Void = MobilePresenter.postAnnouncement) {
        self.window = window
        self.announce = announce
    }

    /// Posts `text` as an announcement no other speech interrupts, so the speech that follows a
    /// panel closing does not cut it off.
    static func postAnnouncement(_ text: String) {
        let announcement = NSAttributedString(string: text, attributes: [
            .accessibilitySpeechAnnouncementPriority: UIAccessibilityPriority.high.rawValue
        ])
        UIAccessibility.post(notification: .announcement, argument: announcement)
    }

    // MARK: - Fold (iPhone Duo)

    /// The window's root controller reports the fold dividing it, nil without one. The sheets
    /// and the confirmation on screen move with it; the progress panel and the archive screen
    /// read `foldState`.
    func foldDidChange(to fold: DuoFold?) {
        guard fold != foldState.fold else { return }
        foldState.fold = fold
        foldPlacedSheets.removeAll { $0.controller?.presentingViewController == nil }
        for sheet in foldPlacedSheets { place(sheet, animated: true) }
        placeToast()
    }

    /// Presents one of Zforge's sheets (Settings, Compress Custom…) placed around the fold: on
    /// the leading half when the halves are side by side, under the fold when they are stacked
    /// and the device is partially open. Without a fold the sheet is the system's, untouched.
    private func presentSheet(_ controller: UIViewController) {
        guard let sheet = controller.sheetPresentationController else { return present(controller) }
        let placed = FoldPlacedSheet(
            controller: controller, detents: sheet.detents, contentSize: controller.preferredContentSize)
        foldPlacedSheets.removeAll { $0.controller == nil }
        foldPlacedSheets.append(placed)
        if foldState.fold != nil { place(placed, animated: false) }
        present(controller)
    }

    private func place(_ placed: FoldPlacedSheet, animated: Bool) {
        guard let controller = placed.controller, let sheet = controller.sheetPresentationController,
              let window else { return }
        let rightToLeft = window.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let placement = DuoOverlayLayout.sheetPlacement(fold: foldState.fold, rightToLeft: rightToLeft)
        let changes = {
            var isLeading = false
            if case let .leadingHalf(width) = placement {
                isLeading = true
                // The sheet takes its width from the content's preferred size; its height stays
                // the detent's.
                controller.preferredContentSize = CGSize(width: width, height: window.bounds.height)
            } else {
                controller.preferredContentSize = placed.contentSize
            }
            if #available(iOS 27.0, *) {
                sheet.preferredPlacement = isLeading ? .leading : .automatic
            }
            if case let .belowFold(top) = placement {
                let height = DuoOverlayLayout.sheetDetent(
                    top: top, windowHeight: window.bounds.height, bottomSafeArea: window.safeAreaInsets.bottom)
                sheet.detents = [.custom(identifier: Self.belowFoldDetent) { _ in height }]
                sheet.prefersGrabberVisible = true
            } else {
                sheet.detents = placed.detents
                sheet.prefersGrabberVisible = false
            }
        }
        if animated { sheet.animateChanges(changes) } else { changes() }
    }

    private static let belowFoldDetent = UISheetPresentationController.Detent.Identifier("io.libor.Zforge.belowFold")

    private var top: UIViewController? {
        var controller = window?.rootViewController
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        return controller
    }

    // MARK: - Prompts

    func askPassword(archiveName: String, isRetry: Bool) async -> String? {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(
                title: AppLocalization.string("Encrypted Archive"),
                message: isRetry ? AppLocalization.string("Incorrect password. Try again.") : archiveName,
                preferredStyle: .alert)
            alert.addTextField { field in
                field.isSecureTextEntry = true
                field.placeholder = AppLocalization.string("Archive Password")
            }
            alert.addAction(UIAlertAction(title: AppLocalization.string("Cancel"), style: .cancel) { _ in
                continuation.resume(returning: nil)
            })
            let unlock = UIAlertAction(title: AppLocalization.string("Unlock"), style: .default) { [weak alert] _ in
                continuation.resume(returning: alert?.textFields?.first?.text ?? "")
            }
            alert.addAction(unlock)
            alert.preferredAction = unlock
            present(alert)
        }
    }

    func askConflict(_ conflict: ArchiveConflict) async -> ArchiveConflictDecision {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(
                title: AppLocalization.string("Replace existing item?"),
                message: conflict.path,
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: AppLocalization.string("Replace"), style: .destructive) { _ in
                continuation.resume(returning: .replace(applyToAll: false))
            })
            alert.addAction(UIAlertAction(title: AppLocalization.string("Keep"), style: .default) { _ in
                continuation.resume(returning: .keep(applyToAll: false))
            })
            alert.addAction(UIAlertAction(title: AppLocalization.string("Cancel"), style: .cancel) { _ in
                continuation.resume(returning: .cancel)
            })
            present(alert)
        }
    }

    func askFolderAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(
                title: AppLocalization.string("Allow Zforge to Access This Folder"),
                message: AppLocalization.string("Zforge needs your permission to access a folder."),
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: AppLocalization.string("Cancel"), style: .cancel) { _ in
                continuation.resume(returning: false)
            })
            let allow = UIAlertAction(title: AppLocalization.string("Allow Folder…"), style: .default) { _ in
                continuation.resume(returning: true)
            }
            alert.addAction(allow)
            alert.preferredAction = allow
            present(alert)
        }
    }

    /// Settings › Archives from Other Apps › Ask Each Time; `.ask` means cancelled.
    func askOpenOrExtract(_ archiveName: String) async -> MobileSettings.OpenFromOtherApps {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: archiveName, message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: AppLocalization.string("Open in Zforge"), style: .default) { _ in
                continuation.resume(returning: .open)
            })
            alert.addAction(UIAlertAction(title: AppLocalization.string("Extract"), style: .default) { _ in
                continuation.resume(returning: .extract)
            })
            alert.addAction(UIAlertAction(title: AppLocalization.string("Cancel"), style: .cancel) { _ in
                continuation.resume(returning: .ask)
            })
            present(alert)
        }
    }

    func showMessage(_ title: String) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppLocalization.string("OK"), style: .default))
        present(alert)
    }

    /// The system folder picker, opened on `folder`.
    func pickFolder(startingAt folder: URL) async -> URL? {
        await withCheckedContinuation { continuation in
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            picker.directoryURL = folder
            let delegate = FolderPickerDelegate { [weak self] url in
                self?.folderPicker = nil
                continuation.resume(returning: url)
            }
            folderPicker = delegate
            picker.delegate = delegate
            present(picker)
        }
    }

    /// Compress Custom…: a profile to start from, its options for this archive, a password.
    func compressionChoice(suggestedName: String, profiles: MobileCompressionProfiles) async -> MobileCompressionChoice? {
        await withCheckedContinuation { continuation in
            var controller: UIViewController?
            let view = MobileCompressOptionsView(suggestedName: suggestedName, profiles: profiles) { choice in
                controller?.dismiss(animated: true)
                continuation.resume(returning: choice)
            }
            let host = UIHostingController(rootView: view)
            host.isModalInPresentation = true
            if let sheet = host.sheetPresentationController {
                sheet.detents = [.large()]
            }
            controller = host
            presentSheet(host)
        }
    }

    /// Zforge's Settings, as a sheet over whatever the window shows.
    func showSettings(model: MobileAppModel) {
        var controller: UIViewController?
        let view = MobileSettingsView { controller?.dismiss(animated: true) }.environment(model)
        let host = UIHostingController(rootView: view)
        controller = host
        presentSheet(host)
    }

    // MARK: - Progress and results

    func showProgress(_ title: String, cancel: @escaping () -> Void) -> MobileProgress {
        let progress = MobileProgress(title: title, cancel: cancel)
        let host = UIHostingController(rootView: MobileProgressPanel(progress: progress, foldState: foldState))
        host.view.backgroundColor = .clear
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        let key = ObjectIdentifier(progress)
        progressControllers[key] = host
        // An operation that ended before the panel's turn came never shows it.
        present(host) { [weak self] in self?.progressControllers[key] != nil }
        return progress
    }

    func hideProgress(_ progress: MobileProgress) {
        guard let host = progressControllers.removeValue(forKey: ObjectIdentifier(progress)) else { return }
        enqueue { done in
            guard let presenting = host.presentingViewController else { return done() }
            presenting.dismiss(animated: true, completion: done)
        }
    }

    /// A short confirmation above the bottom bars, gone after a few seconds. VoiceOver announces
    /// it once every presentation asked for before it, the operation's progress panel closing
    /// included, has ended: the confirmation itself is gone before a VoiceOver user could reach it.
    func toast(_ title: String, detail: String?) {
        let spoken = [title, detail].compactMap { $0 }.joined(separator: "\n")
        enqueue { [weak self] done in
            self?.announce(spoken)
            done()
        }
        guard let window else { return }
        toastView?.removeFromSuperview()
        let host = UIHostingController(rootView: MobileToast(title: title, detail: detail))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(host.view)
        host.view.widthAnchor.constraint(lessThanOrEqualTo: window.widthAnchor, constant: -32).isActive = true
        host.view.alpha = 0
        UIView.animate(withDuration: 0.25) { host.view.alpha = 1 }
        guard let shown = host.view else { return }
        toastView = shown
        toastPlacement = []
        placeToast()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            UIView.animate(withDuration: 0.3, animations: { shown.alpha = 0 }) { _ in
                shown.removeFromSuperview()
                if self?.toastView === shown { self?.toastView = nil }
            }
        }
    }

    /// Centers the confirmation above the bottom bars; in a window the fold divides side by
    /// side, in the list's column at the bottom of the window, where no bar is (the bar is
    /// vertical there).
    private func placeToast() {
        guard let window, let toast = toastView, toast.superview === window else { return }
        NSLayoutConstraint.deactivate(toastPlacement)
        let rightToLeft = window.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let trailingInset = rightToLeft ? window.safeAreaInsets.left : window.safeAreaInsets.right
        if let center = DuoOverlayLayout.toastCenter(
            fold: foldState.fold, trailingInset: trailingInset, rightToLeft: rightToLeft) {
            toastPlacement = [
                toast.centerXAnchor.constraint(equalTo: window.leadingAnchor, constant: center),
                toast.bottomAnchor.constraint(equalTo: window.safeAreaLayoutGuide.bottomAnchor)
            ]
        } else {
            toastPlacement = [
                toast.centerXAnchor.constraint(equalTo: window.centerXAnchor),
                toast.bottomAnchor.constraint(equalTo: window.safeAreaLayoutGuide.bottomAnchor, constant: -84)
            ]
        }
        NSLayoutConstraint.activate(toastPlacement)
    }

    func preview(_ url: URL) {
        let source = PreviewSource(url: url)
        previewSource = source
        let controller = QLPreviewController()
        controller.dataSource = source
        present(controller)
    }

    func share(_ urls: [URL]) {
        let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        if let popover = controller.popoverPresentationController, let view = top?.view {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 80, width: 1, height: 1)
        }
        present(controller)
    }

    /// Presents `controller` over whatever the window shows when its turn comes, unless
    /// `isStillWanted` says by then that it is no longer needed.
    private func present(_ controller: UIViewController, if isStillWanted: @escaping () -> Bool = { true }) {
        enqueue { [weak self] done in
            // UIKit presents, and calls back, only over a controller that is on screen.
            guard isStillWanted(), let top = self?.top, top.viewIfLoaded?.window != nil else { return done() }
            top.present(controller, animated: true, completion: done)
        }
    }

    // MARK: - One transition at a time

    /// Runs `transition` after every transition asked for before it has ended, and after any
    /// the system or the user started (an alert closing on its button, a sheet being closed).
    /// `transition` calls `done` when its own animation has ended.
    ///
    /// UIKit runs one presentation or dismissal at a time on a window: one started during
    /// another is dropped or lands on the wrong controller. An operation that failed while its
    /// progress panel was still appearing left the panel on screen for good that way, under
    /// the error alert (iPad, 2026-12-10).
    private func enqueue(_ transition: @escaping (_ done: @escaping () -> Void) -> Void) {
        pendingTransitions.append(transition)
        runNextTransition()
    }

    private func runNextTransition() {
        guard !isTransitioning, !pendingTransitions.isEmpty else { return }
        isTransitioning = true
        let transition = pendingTransitions.removeFirst()
        whenSettled { [weak self] in
            transition {
                self?.isTransitioning = false
                self?.runNextTransition()
            }
        }
    }

    /// Calls `body` once nothing over the window's root is being presented or dismissed.
    private func whenSettled(_ body: @escaping () -> Void) {
        var controller = window?.rootViewController
        while let presented = controller?.presentedViewController {
            if presented.isBeingPresented || presented.isBeingDismissed,
               let coordinator = presented.transitionCoordinator,
               coordinator.animate(alongsideTransition: nil, completion: { [weak self] _ in self?.whenSettled(body) }) {
                return
            }
            controller = presented
        }
        body()
    }
}

private final class FolderPickerDelegate: NSObject, UIDocumentPickerDelegate {
    private let completion: (URL?) -> Void

    init(completion: @escaping (URL?) -> Void) {
        self.completion = completion
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        completion(urls.first)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        completion(nil)
    }
}

private final class PreviewSource: NSObject, QLPreviewControllerDataSource {
    let url: URL

    init(url: URL) {
        self.url = url
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        url as NSURL
    }
}

private struct MobileProgressPanel: View {
    let progress: MobileProgress
    let foldState: DuoFoldState
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            if let fold = foldState.fold {
                // iPhone Duo: centered in the window over a flat fold, in one half beside an
                // active one (`DuoOverlayLayout.progressCenter`).
                GeometryReader { proxy in
                    let rightToLeft = layoutDirection == .rightToLeft
                    if let center = DuoOverlayLayout.progressCenter(fold: fold, size: proxy.size, rightToLeft: rightToLeft) {
                        // `center` is measured from the leading edge; `position` from the left.
                        panel.position(x: rightToLeft ? proxy.size.width - center.x : center.x, y: center.y)
                    }
                }
                .ignoresSafeArea()
            } else {
                panel
            }
        }
    }

    private var panel: some View {
        VStack(spacing: 14) {
            Text(progress.title)
                .font(.headline)
                .multilineTextAlignment(.center)
            ProgressView()
            Button("Cancel", role: .cancel) { progress.cancel() }
                .buttonStyle(.glass)
        }
        .padding(24)
        .frame(maxWidth: 320)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(32)
    }
}

private struct MobileToast: View {
    let title: String
    let detail: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
        // One element read as a whole; the check mark is decoration.
        .accessibilityElement(children: .combine)
    }
}

/// Compress Custom…: the archive's name, a profile to start from and its options, which apply
/// to this archive only, and the password when the options require one (never saved).
private struct MobileCompressOptionsView: View {
    let suggestedName: String
    let profiles: MobileCompressionProfiles
    let finish: (MobileCompressionChoice?) -> Void

    @State private var name = ""
    @State private var profileID: UUID?
    @State private var options = CompressionOptions()
    @State private var password = ""
    @State private var confirmation = ""

    private var mismatch: Bool { options.requiresPassword && !confirmation.isEmpty && password != confirmation }
    private var canCompress: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && (!options.requiresPassword || (!password.isEmpty && password == confirmation))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Save As") {
                        TextField("Save As", text: $name)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("Compression profile", selection: $profileID) {
                        ForEach(profiles.profiles) { profile in
                            Text(verbatim: profile.name).tag(UUID?.some(profile.id))
                        }
                    }
                } footer: {
                    Text("Changes apply to this archive only.")
                }
                MobileCompressionFields(options: $options)
                if options.requiresPassword {
                    Section {
                        SecureField(String(localized: "Password"), text: $password)
                        SecureField(String(localized: "Confirm password"), text: $confirmation)
                    } footer: {
                        if mismatch { Text("Passwords do not match.").foregroundStyle(.red) }
                    }
                }
            }
            .navigationTitle("Compress Custom…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { finish(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Compress", role: .confirm) {
                        finish(MobileCompressionChoice(
                            name: name.trimmingCharacters(in: .whitespaces),
                            options: MobileCompressionProfiles.fitted(options),
                            password: options.requiresPassword ? password : nil))
                    }
                    .disabled(!canCompress)
                }
            }
            .onChange(of: profileID) { _, id in
                if let id, let profile = profiles.profile(id) { options = profile.options }
            }
        }
        .onAppear {
            name = suggestedName
            profileID = profiles.defaultID
            options = profiles.defaultProfile.options
        }
    }
}
