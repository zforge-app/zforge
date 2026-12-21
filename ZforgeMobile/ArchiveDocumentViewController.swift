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

    private let brandMark = BrandMarkView()

    /// The system lays the window out again when the iPhone Duo's fold appears in it, goes, or
    /// changes between flat and partially open: everything that follows the fold starts here.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let fold = DuoFold.current(in: view)
        model.presenter.foldDidChange(to: fold)
        brandMark.fold = fold
    }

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
        browser.additionalTrailingNavigationBarButtonItems = MobileBrowserActions.navigationBarItems(model: model)
        launchOptions.browserViewController = browser
        // The system draws its title leading-aligned and white, with no way to change either, so
        // the launch scene gets an empty title and BrandMarkView draws the name under the icon.
        launchOptions.title = ""
        launchOptions.foregroundAccessoryView = brandMark
        applyLaunchBackground()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (controller: Self, _: UITraitCollection) in
            controller.applyLaunchBackground()
        }
    }

    /// The launch scene takes its background as an image, which does not follow the appearance
    /// by itself: the gradient is assigned again whenever the appearance changes.
    private func applyLaunchBackground() {
        var background = UIBackgroundConfiguration.clear()
        background.image = LaunchBranding.gradient(for: traitCollection.userInterfaceStyle)
        background.imageContentMode = .scaleToFill
        launchOptions.background = background
    }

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

    /// Also used by UI test launches to open their fixture (`MobileUITestFixture`).
    func openArchive(at url: URL) {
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

/// The colors and measures of the launch scene's branded area (home screen revision approved on
/// 2026-12-10).
enum LaunchBranding {
    static let iconSide: CGFloat = 138
    /// From the top safe area to the icon.
    static let iconTopInset: CGFloat = 40
    /// From the icon to the title.
    static let titleSpacing: CGFloat = 4
    /// The size and weight of the system's own launch title.
    static let titleFont = UIFont.systemFont(ofSize: 56, weight: .semibold)

    /// Over the light gradient, the app icon's gradient extended down to the middle of the name,
    /// as if the icon went on to there (user request, 2026-12-21; the name's middle lies 1.51
    /// icon heights below the icon's top); the gradient's cream over the dark one.
    static let titleColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(displayP3Red: 1, green: 0.912, blue: 0.654, alpha: 1)
            : UIColor(displayP3Red: 0.008, green: 0.246, blue: 0.449, alpha: 1)
    }

    static func gradient(for style: UIUserInterfaceStyle) -> UIImage {
        style == .dark ? darkGradient : lightGradient
    }

    /// The two colors of the app icon's own gradient (`zforge_icon.icon`), light at the top.
    private static let lightGradient = gradient(
        top: UIColor(displayP3Red: 1, green: 0.912, blue: 0.654, alpha: 1),
        bottom: UIColor(displayP3Red: 0.343, green: 0.471, blue: 0.518, alpha: 1))

    /// The same two hues, darkened.
    private static let darkGradient = gradient(
        top: UIColor(displayP3Red: 0.290, green: 0.254, blue: 0.150, alpha: 1),
        bottom: UIColor(displayP3Red: 0.063, green: 0.108, blue: 0.125, alpha: 1))

    private static func gradient(top: UIColor, bottom: UIColor) -> UIImage {
        let size = CGSize(width: 4, height: 256)
        return UIGraphicsImageRenderer(size: size).image { context in
            let colors = [top.cgColor, bottom.cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.displayP3), colors: colors, locations: [0, 1])!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }
}

/// The app icon and, under it, the app's name, centered at the top of the launch scene. The
/// scene lays the accessory out over the whole window, so both are placed from the top safe area.
///
/// In a window the iPhone Duo's fold divides into halves side by side, the system browser's
/// sheet takes the trailing half and the mark is centered on the leading one (`DuoLaunchLayout`).
final class BrandMarkView: UIView {
    let icon = UIImageView(image: UIImage(named: "ZforgeMark"))
    let title = UILabel()

    /// The fold dividing the window; nil, the default, keeps the mark at the top.
    var fold: DuoFold? {
        didSet { if fold != oldValue { setNeedsUpdateConstraints() } }
    }

    /// The icon and the name as one block.
    private let mark = UILayoutGuide()
    private var topPlacement: [NSLayoutConstraint] = []
    private var halfPlacement: [NSLayoutConstraint] = []
    private var halfCenter: NSLayoutConstraint?

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.layer.shadowColor = UIColor.black.cgColor
        icon.layer.shadowOpacity = 0.22
        icon.layer.shadowRadius = 14
        icon.layer.shadowOffset = CGSize(width: 0, height: 8)
        addSubview(icon)
        title.text = AppLocalization.string("Zforge")
        title.font = LaunchBranding.titleFont
        title.textColor = LaunchBranding.titleColor
        title.textAlignment = .center
        // A window narrower than the name shrinks it instead of truncating it.
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.5
        // Stated, not left to UILabel's default: once UIKit's accessibility bundle is loaded the
        // default depends on the label being on screen.
        title.isAccessibilityElement = true
        title.accessibilityLabel = title.text
        title.accessibilityTraits = [.staticText, .header]
        title.translatesAutoresizingMaskIntoConstraints = false
        addSubview(title)
        addLayoutGuide(mark)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: LaunchBranding.iconSide),
            icon.heightAnchor.constraint(equalToConstant: LaunchBranding.iconSide),
            title.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: LaunchBranding.titleSpacing),
            title.centerXAnchor.constraint(equalTo: icon.centerXAnchor),
            title.leadingAnchor.constraint(greaterThanOrEqualTo: layoutMarginsGuide.leadingAnchor),
            title.trailingAnchor.constraint(lessThanOrEqualTo: layoutMarginsGuide.trailingAnchor),
            mark.topAnchor.constraint(equalTo: icon.topAnchor),
            mark.bottomAnchor.constraint(equalTo: title.bottomAnchor)
        ])
        topPlacement = [
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: LaunchBranding.iconTopInset)
        ]
        let halfCenter = icon.centerXAnchor.constraint(equalTo: leadingAnchor)
        self.halfCenter = halfCenter
        halfPlacement = [halfCenter, mark.centerYAnchor.constraint(equalTo: safeAreaLayoutGuide.centerYAnchor)]
        NSLayoutConstraint.activate(topPlacement)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func updateConstraints() {
        let rightToLeft = effectiveUserInterfaceLayoutDirection == .rightToLeft
        if let center = DuoLaunchLayout.markCenter(fold: fold, rightToLeft: rightToLeft) {
            NSLayoutConstraint.deactivate(topPlacement)
            halfCenter?.constant = center
            NSLayoutConstraint.activate(halfPlacement)
        } else {
            NSLayoutConstraint.deactivate(halfPlacement)
            NSLayoutConstraint.activate(topPlacement)
        }
        super.updateConstraints()
    }
}

/// Zforge's commands in the system browser, next to the system's own (ZF-119, user decisions
/// 2026-12-21): native items of the long-press menu, and one Zforge button in the top bar, in
/// and out of Select mode, that opens the actions sheet (Settings last). One bar action only:
/// with several, the system shows the last as a button and gathers the others in a second “…”
/// beside its own.
enum MobileBrowserActions {
    static let archiveTypes: [String] = [
        "public.zip-archive", "org.7-zip.7-zip-archive", "com.rarlab.rar-archive", "public.tar-archive",
        "org.gnu.gnu-zip-archive", "public.bzip2-archive", "org.tukaani.xz-archive", "public.iso-image",
        "public.archive"
    ]

    static func make(model: MobileAppModel) -> [UIDocumentBrowserAction] {
        let menu = MobileSelectionAction.menuActions.map { selectionAction in
            let action = UIDocumentBrowserAction(
                identifier: "io.libor.Zforge.\(selectionAction.rawValue)",
                localizedTitle: selectionAction.title,
                availability: [.menu]
            ) { urls in Task { await selectionAction.perform(on: urls, model: model) } }
            action.image = selectionAction.image
            action.supportedContentTypes = selectionAction.isForArchivesOnly ? archiveTypes : ["public.item"]
            action.supportsMultipleItems = true
            return action
        }
        // The system leaves Select mode as soon as a bar action runs, so the sheet names the
        // items it acts on.
        let bar = UIDocumentBrowserAction(
            identifier: "io.libor.Zforge.actions",
            localizedTitle: AppLocalization.string("Zforge"),
            availability: [.navigationBar]
        ) { urls in Task { @MainActor in model.presenter.showSelectionActions(for: urls, model: model) } }
        bar.image = forgePressImage
        bar.supportedContentTypes = ["public.item"]
        bar.supportsMultipleItems = true
        return menu + [bar]
    }

    /// The top bar's items outside Select mode: the Zforge button, which opens the same sheet
    /// with nothing selected (Settings among its rows). The system hides them in Select mode,
    /// where the bar action takes their place, so one Zforge button shows in either mode.
    static func navigationBarItems(model: MobileAppModel) -> [UIBarButtonItem] {
        let button = UIBarButtonItem(
            image: forgePressImage,
            primaryAction: UIAction { [model] _ in model.presenter.showSelectionActions(for: [], model: model) })
        button.accessibilityLabel = AppLocalization.string("Zforge")
        return [button]
    }

    /// The Forge press, the app icon's press on a Z, as a template glyph drawn into an sRGB
    /// bitmap the size of the Compress glyph, centered at its height. On iOS 27 the system's
    /// browser, in another process, leaves out of Select mode's bar an action whose image it does
    /// not take (iOS 27.2 Simulator, 2026-12-21): the asset catalog's image, which only names the
    /// asset; the glyph drawn at its own 20 × 20 points, in the grayscale bitmap the renderer
    /// picks for black-only content and in sRGB alike. The same glyph on the Compress glyph's
    /// canvas (23.7 × 19 points, sRGB) shows, as the badged glyphs and system symbols do.
    static var forgePressImage: UIImage? {
        guard let glyph = UIImage(named: "ZforgeActions"),
              let canvas = MenuSymbolUIImage.image(for: .compress)?.size else { return nil }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.preferredRange = .standard
        let side = canvas.height
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            glyph.withTintColor(.black).draw(in: CGRect(x: (canvas.width - side) / 2, y: 0, width: side, height: side))
        }.withRenderingMode(.alwaysTemplate)
    }
}
