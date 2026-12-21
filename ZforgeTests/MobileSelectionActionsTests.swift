#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import Zforge

/// Zforge's commands in the iPhone and iPad document browser (user decisions, 2026-12-21,
/// ZF-119): one Zforge button replaces every Zforge command of the top bar, the Settings gear
/// included, in and out of Select mode. It opens a sheet with the selected items, Zforge's
/// actions and, last, Settings. The long-press menu keeps the actions as native menu items.
/// Before, every action was also a top-bar button, and the system gathered all but the last in
/// a second “…” next to its own.
@MainActor
@Suite("Mobile selection actions", .serialized)
struct MobileSelectionActionsTests {
    private static let prefix = "io.libor.Zforge."

    /// A folder of its own with the named items; a name ending in "/" is a folder.
    private static func makeItems(_ names: [String]) throws -> (root: URL, items: [URL]) {
        let root = TestFixtures.root
            .appendingPathComponent("MobileSelectionActionsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let items = try names.map { name -> URL in
            if name.hasSuffix("/") {
                let url = root.appendingPathComponent(String(name.dropLast()), isDirectory: true)
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                return url
            }
            let url = root.appendingPathComponent(name, isDirectory: false)
            try Data("fixture".utf8).write(to: url)
            return url
        }
        return (root, items)
    }

    private static func makeModel() throws -> (MobileAppModel, UIWindow) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        return (MobileAppModel(presenter: MobilePresenter(window: window)), window)
    }

    // MARK: - Browser actions

    @Test("The long-press menu keeps Extract Here, Validate, Compress and Compress Custom…, as menu items only")
    func menuActions() throws {
        let (model, window) = try Self.makeModel()
        defer { window.isHidden = true }
        let menu = MobileBrowserActions.make(model: model).filter { $0.availability.contains(.menu) }

        #expect(menu.map(\.identifier) == ["extract-here", "validate", "compress", "compress-custom"].map { Self.prefix + $0 })
        #expect(menu.allSatisfy { $0.availability == [.menu] }, "A menu action that is also a bar action brings back the second “…”")
        #expect(menu.map(\.localizedTitle) == ["Extract Here", "Validate", "Compress", "Compress Custom…"].map { AppLocalization.string(String.LocalizationValue($0)) })
        #expect(menu[0].supportedContentTypes == MobileBrowserActions.archiveTypes)
        #expect(menu[1].supportedContentTypes == MobileBrowserActions.archiveTypes)
        #expect(menu[2].supportedContentTypes == ["public.item"])
        #expect(menu[3].supportedContentTypes == ["public.item"])
        #expect(menu.allSatisfy { $0.supportsMultipleItems && $0.image != nil })
    }

    @Test("Select mode gets one Zforge button, with the Forge press template glyph, for any items")
    func barAction() throws {
        let (model, window) = try Self.makeModel()
        defer { window.isHidden = true }
        let bar = MobileBrowserActions.make(model: model).filter { $0.availability.contains(.navigationBar) }

        try #require(bar.count == 1, "More than one bar action makes the system add a second “…”")
        #expect(bar[0].identifier == Self.prefix + "actions")
        #expect(bar[0].availability == [.navigationBar])
        #expect(bar[0].localizedTitle == AppLocalization.string("Zforge"))
        #expect(bar[0].supportedContentTypes == ["public.item"])
        #expect(bar[0].supportsMultipleItems)
        let image = try #require(bar[0].image)
        #expect(image.renderingMode == .alwaysTemplate)
        #expect(image.pngData() == MobileBrowserActions.forgePressImage?.pngData())
    }

    /// iOS 27 leaves out of Select mode's bar a browser action whose image it does not take: the
    /// Zforge button was nowhere on the user's iPhone (iOS 27.3) and in the iOS 27.2 Simulator
    /// with the asset catalog's image, and with the glyph drawn at its own 20 × 20 points, in a
    /// grayscale or an sRGB bitmap. It showed with a system symbol, with the badged Compress
    /// Custom… glyph, and with the glyph drawn in sRGB on the Compress glyph's canvas.
    @Test("The Forge press glyph is drawn into an sRGB bitmap the size of the Compress glyph")
    func barImageIsDrawn() throws {
        let image = try #require(MobileBrowserActions.forgePressImage)
        let archive = try NSKeyedArchiver.archivedData(withRootObject: image, requiringSecureCoding: true)
        #expect(archive.range(of: Data("ZforgeActions".utf8)) == nil, "The image refers to the catalog asset by name")
        let bitmap = try #require(image.cgImage)
        #expect(bitmap.colorSpace?.model == .rgb, "A grayscale bitmap is left out too")
        #expect(image.renderingMode == .alwaysTemplate)
        #expect(image.size == MenuSymbolUIImage.image(for: .compress)?.size, "At 20 × 20 points it is left out too")
    }

    @Test("Outside Select mode the top bar has one Zforge item, with the bar action's glyph, and no gear")
    func topBarItems() throws {
        let (model, window) = try Self.makeModel()
        defer { window.isHidden = true }
        let items = MobileBrowserActions.navigationBarItems(model: model)
        try #require(items.count == 1, "The Zforge button replaces the Settings gear")
        #expect(items[0].accessibilityLabel == AppLocalization.string("Zforge"))
        let bar = try #require(MobileBrowserActions.make(model: model).first { $0.availability.contains(.navigationBar) })
        #expect(items[0].image?.pngData() == bar.image?.pngData())
    }

    @Test("The sheet's actions have the menu's titles and symbols")
    func parityWithMenu() throws {
        let (model, window) = try Self.makeModel()
        defer { window.isHidden = true }
        let menu = MobileBrowserActions.make(model: model).filter { $0.availability.contains(.menu) }
        let actions: [MobileSelectionAction] = [.extractHere, .validate, .compress, .compressCustom]
        #expect(menu.map(\.localizedTitle) == actions.map(\.title))
        #expect(menu.map { $0.image?.pngData() } == actions.map { $0.image?.pngData() })
        #expect(MobileSelectionAction.settings.title == AppLocalization.string("Settings"))
        #expect(MobileSelectionAction.settings.image != nil)
    }

    // MARK: - What the sheet offers

    @Test("Archives get the archive actions first, then compression, then Settings")
    func archiveGroups() throws {
        let (root, items) = try Self.makeItems(["nested.7z", "Notes.zip", "Backup.tar.gz"])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(MobileSelectionAction.groups(for: items) == [[.extractHere, .validate], [.compress, .compressCustom], [.settings]])
        #expect(MobileSelectionAction.groups(for: [items[0]]) == [[.extractHere, .validate], [.compress, .compressCustom], [.settings]])
    }

    @Test("A selection that is not all archives offers compression and Settings",
          arguments: [["Notes.txt"], ["Notes.zip", "Notes.txt"], ["Photos/"], ["Notes.zip", "Photos/"]])
    func otherGroups(names: [String]) throws {
        let (root, items) = try Self.makeItems(names)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(MobileSelectionAction.groups(for: items) == [[.compress, .compressCustom], [.settings]])
    }

    @Test("With nothing selected only Settings appears, without an item section")
    func noSelection() {
        #expect(MobileSelectionAction.groups(for: []) == [[.settings]])
        #expect(Array(MobileSelectionAction.groups(for: []).joined()) == [.settings])
        #expect(MobileBrowserSelectionSummary.title(for: []) == AppLocalization.string("Zforge"))
        #expect(MobileBrowserSelectionSummary.rows(for: []).isEmpty)
    }

    @Test("A mixed selection lists only the three applicable actions")
    func availableWithItems() throws {
        let (root, items) = try Self.makeItems(["Notes.zip", "Notes.txt"])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(Array(MobileSelectionAction.groups(for: items).joined()) == [.compress, .compressCustom, .settings])
    }

    @Test("A folder named like an archive is a folder")
    func folderNamedLikeArchive() throws {
        let (root, items) = try Self.makeItems(["Photos.zip/"])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(!MobileSelectionAction.isArchive(items[0]))
        #expect(MobileSelectionAction.groups(for: items) == [[.compress, .compressCustom], [.settings]])
    }

    @Test("The sheet is titled with the item's name, or the number of items")
    func title() throws {
        let (root, items) = try Self.makeItems(["nested.7z", "Notes.zip"])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(MobileBrowserSelectionSummary.rows(for: [items[0]]).isEmpty, "The title already names the single item")
        #expect(MobileBrowserSelectionSummary.title(for: [items[0]]) == "nested.7z")
        #expect(MobileBrowserSelectionSummary.title(for: items) == AppLocalization.string("\(2) items"))
    }

    @Test("Two or three items are listed one per row and more are joined in one row")
    func rows() throws {
        let (root, items) = try Self.makeItems(["a.zip", "b.zip", "c/", "d.txt"])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(MobileBrowserSelectionSummary.rows(for: Array(items.prefix(3))) == [
            .item(name: "a.zip", kind: .archive), .item(name: "b.zip", kind: .archive), .item(name: "c", kind: .folder)
        ])
        let joined = ListFormatter.localizedString(byJoining: ["a.zip", "b.zip", "c", "d.txt"])
        #expect(MobileBrowserSelectionSummary.rows(for: items) == [.joined(joined)])
    }

    // MARK: - The sheet in the window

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

    /// Polls until `condition` holds with no transition in progress; `timeout` only bounds a failure.
    private static func settles(_ window: UIWindow, timeout: Duration = .seconds(5),
                                _ condition: ([UIViewController]) -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            let chain = presented(in: window)
            if chain.allSatisfy({ !$0.isBeingPresented && !$0.isBeingDismissed }), condition(chain) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// A compact-width window, as on iPhone, whatever device runs the tests (the iPad
    /// Simulator's window is regular width).
    private static func makeCompactModel() throws -> (MobileAppModel, UIWindow) {
        let (model, window) = try makeModel()
        window.traitOverrides.horizontalSizeClass = .compact
        window.updateTraitsIfNeeded()
        return (model, window)
    }

    @Test("The Zforge button opens the actions sheet, which can grow to full height")
    func presentsSheet() async throws {
        let (model, window) = try Self.makeCompactModel()
        defer { window.isHidden = true }
        let (root, items) = try Self.makeItems(["nested.7z", "Notes.zip"])
        defer { try? FileManager.default.removeItem(at: root) }

        model.presenter.showSelectionActions(for: items, model: model)
        #expect(await Self.settles(window) { $0.count == 1 && $0[0] is UIHostingController<MobileSelectionActionsView> })
        let sheet = try #require(Self.presented(in: window).first?.sheetPresentationController)
        #expect(sheet.detents.contains(.large()))
        #expect(sheet.detents.count == 2, "A detent sized to the content, and the full height")
    }

    /// On the user's iPad the sheet was a narrow panel at the bottom that could be dragged to the
    /// top, unlike Settings (2026-12-21).
    @Test("In a regular-width window the actions sheet is presented like Settings")
    func regularWidthLikeSettings() async throws {
        let (model, window) = try Self.makeModel()
        defer { window.isHidden = true }
        window.traitOverrides.horizontalSizeClass = .regular
        window.updateTraitsIfNeeded()
        let (root, items) = try Self.makeItems(["Notes.zip"])
        defer { try? FileManager.default.removeItem(at: root) }

        model.presenter.showSettings(model: model)
        #expect(await Self.settles(window) { $0.count == 1 })
        let settings = try #require(Self.presented(in: window).first)
        let settingsDetents = try #require(settings.sheetPresentationController).detents.map(\.identifier)
        let settingsSize = settings.preferredContentSize
        settings.dismiss(animated: false)
        #expect(await Self.settles(window) { $0.isEmpty })

        model.presenter.showSelectionActions(for: items, model: model)
        #expect(await Self.settles(window) { $0.count == 1 && $0[0] is UIHostingController<MobileSelectionActionsView> })
        let actions = try #require(Self.presented(in: window).first)
        #expect(actions.modalPresentationStyle == settings.modalPresentationStyle)
        #expect(try #require(actions.sheetPresentationController).detents.map(\.identifier) == settingsDetents)
        #expect(actions.preferredContentSize == settingsSize)
    }

    @Test("The Zforge button opens the sheet with nothing selected")
    func presentsSheetWithoutSelection() async throws {
        let (model, window) = try Self.makeModel()
        defer { window.isHidden = true }
        model.presenter.showSelectionActions(for: [], model: model)
        #expect(await Self.settles(window) { $0.count == 1 && $0[0] is UIHostingController<MobileSelectionActionsView> })
    }

    /// A quick second tap on the gear stacked a second Settings over the first (user's video,
    /// iOS 27.2 Simulator, 2026-12-21).
    @Test("A second request while Settings or the Zforge sheet is open or opening shows nothing more")
    func noDuplicateSheets() async throws {
        let (model, window) = try Self.makeModel()
        defer { window.isHidden = true }

        model.presenter.showSettings(model: model)
        model.presenter.showSettings(model: model)
        #expect(await Self.settles(window) { $0.count == 1 })
        model.presenter.showSettings(model: model)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(await Self.settles(window) { $0.count == 1 }, "Settings on screen: a new request is dropped")
        Self.presented(in: window).first?.dismiss(animated: false)
        #expect(await Self.settles(window) { $0.isEmpty })
        model.presenter.showSettings(model: model)
        #expect(await Self.settles(window) { $0.count == 1 }, "Once closed, Settings opens again")
        Self.presented(in: window).first?.dismiss(animated: false)
        #expect(await Self.settles(window) { $0.isEmpty })

        model.presenter.showSelectionActions(for: [], model: model)
        model.presenter.showSelectionActions(for: [], model: model)
        #expect(await Self.settles(window) { $0.count == 1 })
        try? await Task.sleep(for: .milliseconds(300))
        #expect(Self.presented(in: window).count == 1)
    }

    @Test("Closing the sheet runs nothing")
    func closing() async throws {
        let (model, window) = try Self.makeModel()
        defer { window.isHidden = true }
        let (root, items) = try Self.makeItems(["Notes.zip"])
        defer { try? FileManager.default.removeItem(at: root) }

        model.presenter.showSelectionActions(for: items, model: model)
        #expect(await Self.settles(window) { $0.count == 1 })
        let host = try #require(Self.presented(in: window).first as? UIHostingController<MobileSelectionActionsView>)
        host.rootView.finish(nil)
        #expect(await Self.settles(window) { $0.isEmpty })
    }

    /// The sheet closed and Settings opened as a second sheet, which looked discontinuous
    /// (user decision, 2026-12-21: Settings opens in the same sheet).
    @Test("Settings opens as a page of the same sheet, which grows to full height and shrinks back")
    func settingsPage() async throws {
        #expect(MobileSelectionAction.settings.opensPage)
        #expect(!MobileSelectionAction.menuActions.contains { $0.opensPage })

        let (model, window) = try Self.makeCompactModel()
        defer { window.isHidden = true }
        model.presenter.showSelectionActions(for: [], model: model)
        #expect(await Self.settles(window) { $0.count == 1 })
        let host = try #require(Self.presented(in: window).first as? UIHostingController<MobileSelectionActionsView>)
        let sheet = try #require(host.sheetPresentationController)
        #expect(sheet.selectedDetentIdentifier != .large)

        // The sheet is asked to grow, then the page is pushed; on Back the page leaves first and
        // the sheet shrinks after (user's iPhone, 2026-12-21: the page slid in cut short, then
        // the rest appeared at once).
        var pushed = false
        host.rootView.pageWillShow { pushed = true }
        #expect(sheet.selectedDetentIdentifier == .large)
        #expect(pushed, "The page is pushed with the growth under way")
        #expect(Self.presented(in: window).count == 1, "No second sheet")
        host.rootView.pageDidHide()
        #expect(await Self.eventually { sheet.selectedDetentIdentifier == nil }, "Back to the height of the actions")
    }

    /// On iPad the sheet is Settings' own size already, so the page is pushed with nothing to
    /// change (user's iPad, 2026-12-21).
    @Test("In a regular-width window Settings opens as a page and the sheet keeps its size")
    func settingsPageInRegularWidth() async throws {
        let (model, window) = try Self.makeModel()
        defer { window.isHidden = true }
        window.traitOverrides.horizontalSizeClass = .regular
        window.updateTraitsIfNeeded()
        model.presenter.showSelectionActions(for: [], model: model)
        #expect(await Self.settles(window) { $0.count == 1 })
        let host = try #require(Self.presented(in: window).first as? UIHostingController<MobileSelectionActionsView>)
        let sheet = try #require(host.sheetPresentationController)
        let detents = sheet.detents.map(\.identifier)
        let selected = sheet.selectedDetentIdentifier

        var pushed = false
        host.rootView.pageWillShow { pushed = true }
        #expect(pushed)
        #expect(sheet.detents.map(\.identifier) == detents)
        #expect(sheet.selectedDetentIdentifier == selected)
        #expect(Self.presented(in: window).count == 1, "No second sheet")
        host.rootView.pageDidHide()
        #expect(sheet.selectedDetentIdentifier == selected)
    }

    /// After Settings and Back, a one-pixel strip at the sheet's bottom showed the hosting
    /// view's own background, not the list's (user's iPhone, 2026-12-21).
    @Test("The sheet's own background is the list's, so no strip of another color shows")
    func sheetBackground() async throws {
        let (model, window) = try Self.makeModel()
        defer { window.isHidden = true }
        model.presenter.showSelectionActions(for: [], model: model)
        #expect(await Self.settles(window) { $0.count == 1 })
        let host = try #require(Self.presented(in: window).first as? UIHostingController<MobileSelectionActionsView>)
        #expect(host.view.backgroundColor == .systemGroupedBackground)
    }

    private static func eventually(timeout: Duration = .seconds(3), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }
}
#endif
