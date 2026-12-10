import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// An archive as a document. The engine reads the file itself, so the document never loads
/// its contents and is never saved.
final class ArchiveDocument: UIDocument {
    override func read(from url: URL) throws {}
    override func load(fromContents contents: Any, ofType typeName: String?) throws {}
    override func contents(forType typeName: String) throws -> Any { Data() }
}

/// The root of a window. Without an open archive it shows the system's document launch scene:
/// Zforge's branded area over the system document browser, whose menus carry Zforge's actions.
/// With one, it shows Zforge's archive screen.
final class ArchiveDocumentViewController: UIDocumentViewController, UIDocumentBrowserViewControllerDelegate {
    private let model: MobileAppModel
    private let browser = UIDocumentBrowserViewController(forOpening: [.item])

    init(model: MobileAppModel) {
        self.model = model
        // UIDocumentViewController's own initializer goes through init(nibName:bundle:).
        super.init(nibName: nil, bundle: nil)
        model.closeDocument = { [weak self] in self?.closeArchive() }
        configureLaunch()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var archiveHost: UIViewController?


    /// Zforge's archive screen, shown only while an archive is open, over the document target view.
    private func showArchiveScreen() {
        guard archiveHost == nil else { return }
        let host = UIHostingController(rootView: MobileArchiveView().environment(model))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
        archiveHost = host
    }

    private func hideArchiveScreen() {
        archiveHost?.willMove(toParent: nil)
        archiveHost?.view.removeFromSuperview()
        archiveHost?.removeFromParent()
        archiveHost = nil
    }

    private func configureLaunch() {
        browser.delegate = self
        browser.allowsDocumentCreation = false
        browser.allowsPickingMultipleItems = false
        browser.customActions = MobileBrowserActions.make(model: model)
        // Zforge's settings live in its page of the system Settings app; the gear opens it.
        let settings = UIBarButtonItem(
            image: UIImage(systemName: "gear"),
            primaryAction: UIAction { _ in
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            })
        settings.accessibilityLabel = AppLocalization.string("Settings")
        browser.additionalTrailingNavigationBarButtonItems = [settings]
        launchOptions.browserViewController = browser
        launchOptions.title = "Zforge"
        launchOptions.foregroundAccessoryView = BrandMarkView()
        var background = UIBackgroundConfiguration.clear()
        background.image = Self.brandGradient
        background.imageContentMode = .scaleToFill
        launchOptions.background = background
    }

    /// The two colors of the app icon's own gradient (`zforge_icon.icon`), light at the top.
    private static let brandGradient: UIImage = {
        let size = CGSize(width: 4, height: 256)
        return UIGraphicsImageRenderer(size: size).image { context in
            let colors = [
                UIColor(displayP3Red: 1, green: 0.912, blue: 0.654, alpha: 1).cgColor,
                UIColor(displayP3Red: 0.343, green: 0.471, blue: 0.518, alpha: 1).cgColor
            ] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.displayP3), colors: colors, locations: [0, 1])!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }()

    // MARK: - Opening

    func documentBrowser(_ controller: UIDocumentBrowserViewController, didPickDocumentsAt documentURLs: [URL]) {
        guard let url = documentURLs.first else { return }
        if ArchiveFormatRegistry.recognizes(url.lastPathComponent) {
            openArchive(at: url)
        } else {
            model.previewFile(url)
        }
    }

    /// An archive handed over by Files or another app: shown in the browser, then opened.
    /// What happens to it follows Settings › Archives from Other Apps.
    func openExternal(_ url: URL) {
        browser.revealDocument(at: url, importIfNeeded: true) { [weak self] revealed, _ in
            guard let self else { return }
            let target = revealed ?? url
            Task {
                var choice = MobileSettings.openFromOtherApps
                if choice == .ask { choice = await self.model.presenter.askOpenOrExtract(target.lastPathComponent) }
                switch choice {
                case .open: self.openArchive(at: target)
                case .extract: await self.model.extractHere([target])
                case .ask: break
                }
            }
        }
    }

    private func openArchive(at url: URL) {
        document = ArchiveDocument(fileURL: url)
    }

    override func documentDidOpen() {
        super.documentDidOpen()
        guard let url = document?.fileURL else { return }
        showArchiveScreen()
        Task { await model.openDocument(url) }
    }

    private func closeArchive() {
        let closing = document
        hideArchiveScreen()
        document = nil
        closing?.close(completionHandler: nil)
    }
}

/// The app icon over the top edge of the launch scene's title card. The scene lays the
/// accessory out over the whole window, so the icon is placed from the top safe area.
private final class BrandMarkView: UIView {
    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        let icon = UIImageView(image: UIImage(named: "ZforgeMark"))
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.layer.shadowColor = UIColor.black.cgColor
        icon.layer.shadowOpacity = 0.22
        icon.layer.shadowRadius = 14
        icon.layer.shadowOffset = CGSize(width: 0, height: 8)
        addSubview(icon)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 92),
            icon.heightAnchor.constraint(equalToConstant: 92),
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 4)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Zforge's actions in the system browser's menus, next to the system's own.
enum MobileBrowserActions {
    static let archiveTypes: [String] = [
        "public.zip-archive", "org.7-zip.7-zip-archive", "com.rarlab.rar-archive", "public.tar-archive",
        "org.gnu.gnu-zip-archive", "public.bzip2-archive", "org.tukaani.xz-archive", "public.iso-image",
        "public.archive"
    ]

    static func make(model: MobileAppModel) -> [UIDocumentBrowserAction] {
        func action(_ id: String, _ title: String, _ symbol: String, types: [String],
                    _ run: @escaping ([URL]) async -> Void) -> UIDocumentBrowserAction {
            let action = UIDocumentBrowserAction(
                identifier: "io.libor.Zforge.\(id)",
                localizedTitle: title,
                availability: [.menu, .navigationBar]
            ) { urls in Task { await run(urls) } }
            action.image = UIImage(systemName: symbol)
            action.supportedContentTypes = types
            action.supportsMultipleItems = true
            return action
        }
        return [
            action("extract-here", AppLocalization.string("Extract Here"), "arrow.up.doc", types: archiveTypes) { await model.extractHere($0) },
            action("validate", AppLocalization.string("Validate"), "checkmark.seal", types: archiveTypes) { await model.validate($0) },
            action("compress", AppLocalization.string("Compress"), "archivebox", types: ["public.item"]) { await model.compress($0, custom: false) },
            action("compress-custom", AppLocalization.string("Compress Custom…"), "archivebox", types: ["public.item"]) { await model.compress($0, custom: true) }
        ]
    }
}
