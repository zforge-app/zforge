import Observation
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The progress of one operation, shown in a panel with Cancel.
@MainActor
@Observable
final class MobileProgress {
    let title: String
    var fraction: Double?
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
@MainActor
final class MobilePresenter: NSObject {
    private weak var window: UIWindow?
    /// Progress panels, and whether each has finished appearing (a panel hidden before then
    /// is dismissed as soon as it has).
    private var progressControllers: [ObjectIdentifier: (controller: UIViewController, shown: Bool)] = [:]
    private var hiddenEarly: Set<ObjectIdentifier> = []
    private var folderPicker: FolderPickerDelegate?
    private var previewSource: PreviewSource?
    private var toastView: UIView?

    init(window: UIWindow) {
        self.window = window
    }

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
            present(host)
        }
    }

    /// Zforge's Settings, as a sheet over whatever the window shows.
    func showSettings(model: MobileAppModel) {
        var controller: UIViewController?
        let view = MobileSettingsView { controller?.dismiss(animated: true) }.environment(model)
        let host = UIHostingController(rootView: view)
        controller = host
        present(host)
    }

    // MARK: - Progress and results

    func showProgress(_ title: String, cancel: @escaping () -> Void) -> MobileProgress {
        let progress = MobileProgress(title: title, cancel: cancel)
        let host = UIHostingController(rootView: MobileProgressPanel(progress: progress))
        host.view.backgroundColor = .clear
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        let key = ObjectIdentifier(progress)
        progressControllers[key] = (host, false)
        present(host) { [weak self] in
            guard let self else { return }
            if self.hiddenEarly.remove(key) != nil {
                host.dismiss(animated: true)
            } else {
                self.progressControllers[key]?.shown = true
            }
        }
        return progress
    }

    func hideProgress(_ progress: MobileProgress) {
        let key = ObjectIdentifier(progress)
        guard let entry = progressControllers.removeValue(forKey: key) else { return }
        if entry.shown {
            entry.controller.dismiss(animated: true)
        } else {
            hiddenEarly.insert(key)
        }
    }

    /// A short confirmation above the bottom bars, gone after a few seconds.
    func toast(_ title: String, detail: String?) {
        guard let window else { return }
        toastView?.removeFromSuperview()
        let host = UIHostingController(rootView: MobileToast(title: title, detail: detail))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.centerXAnchor.constraint(equalTo: window.centerXAnchor),
            host.view.widthAnchor.constraint(lessThanOrEqualTo: window.widthAnchor, constant: -32),
            host.view.bottomAnchor.constraint(equalTo: window.safeAreaLayoutGuide.bottomAnchor, constant: -84)
        ])
        host.view.alpha = 0
        UIView.animate(withDuration: 0.25) { host.view.alpha = 1 }
        guard let shown = host.view else { return }
        toastView = shown
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            UIView.animate(withDuration: 0.3, animations: { shown.alpha = 0 }) { _ in
                shown.removeFromSuperview()
                if self?.toastView === shown { self?.toastView = nil }
            }
        }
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

    private func present(_ controller: UIViewController, completion: (() -> Void)? = nil) {
        top?.present(controller, animated: true, completion: completion)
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

    var body: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(progress.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if let fraction = progress.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView()
                }
                Button("Cancel", role: .cancel) { progress.cancel() }
                    .buttonStyle(.glass)
            }
            .padding(24)
            .frame(maxWidth: 320)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
            .padding(32)
        }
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
