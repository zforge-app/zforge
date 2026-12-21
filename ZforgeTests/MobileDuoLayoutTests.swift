#if os(iOS)
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Zforge

/// iPhone Duo, direction A “In Place” (user decision, 2026-12-11).
///
/// Every adaptation is gated on the fold dividing the window (`DuoFold`), never on a width, a
/// size class, an idiom or a device model. Without a fold the app is laid out as before: the
/// first two groups of tests hold that line. With one, the list keeps to the trailing or lower
/// half and the other half is the stage; the expected numbers are the round-2 mock's, computed
/// from the division region the iPhone Duo Simulator reports (iOS 27.2): 40 points wide,
/// centered 475.5 points into a 951-point side, in a window 951 × 669 (halves side by side) or
/// 669 × 951 (halves stacked).
@MainActor
@Suite("Mobile iPhone Duo fold layout", .serialized)
struct MobileDuoLayoutTests {
    private static let wide = CGRect(x: 0, y: 0, width: 951, height: 669)
    private static let tall = CGRect(x: 0, y: 0, width: 669, height: 951)
    private static let wideRegion = CGRect(x: 455.5, y: 0, width: 40, height: 669)
    private static let tallRegion = CGRect(x: 0, y: 455.5, width: 669, height: 40)

    private static func fold(_ bounds: CGRect, _ region: CGRect, active: Bool) throws -> DuoFold {
        try #require(DuoFold.dividing(bounds, regions: [.init(frame: region, isActive: active)]))
    }

    private static func wideFold(active: Bool = false) throws -> DuoFold { try fold(wide, wideRegion, active: active) }
    private static func tallFold(active: Bool = false) throws -> DuoFold { try fold(tall, tallRegion, active: active) }

    private static func hostScene() throws -> UIWindowScene {
        try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    }

    /// Polls `condition`; `timeout` only bounds a failure.
    private static func eventually(timeout: Duration = .seconds(5), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private static func isClose(_ actual: CGFloat, _ expected: CGFloat, tolerance: CGFloat = 0.5) -> Bool {
        abs(actual - expected) <= tolerance
    }

    private static func isClose(_ actual: CGRect, _ expected: CGRect) -> Bool {
        isClose(actual.minX, expected.minX) && isClose(actual.minY, expected.minY)
            && isClose(actual.width, expected.width) && isClose(actual.height, expected.height)
    }

    // MARK: - The gate

    @Test("A window without a division region has no fold",
          arguments: [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402), CGSize(width: 834, height: 1210),
                      CGSize(width: 1210, height: 834), CGSize(width: 466, height: 678), CGSize(width: 951, height: 669)])
    func noRegionNoFold(size: CGSize) {
        #expect(DuoFold.dividing(CGRect(origin: .zero, size: size), regions: []) == nil)
    }

    @Test("The inner display's region is a fold, flat or partially open, side by side or stacked")
    func measuredRegions() throws {
        for active in [false, true] {
            let side = try Self.wideFold(active: active)
            #expect(side.axis == .vertical)
            #expect(side.position == 475.5)
            #expect(side.extent == 951)
            #expect(side.halfBand == 20)
            #expect(side.isActive == active)

            let stacked = try Self.tallFold(active: active)
            #expect(stacked.axis == .horizontal)
            #expect(stacked.position == 475.5)
            #expect(stacked.extent == 951)
            #expect(stacked.halfBand == 20)
            #expect(stacked.isActive == active)
        }
    }

    @Test("A region reported in another window's geometry is not a fold")
    func staleRegion() {
        // Measured while the device closes: the outer display's window, 466 × 678, is briefly
        // handed the inner display's region.
        let outer = CGRect(x: 0, y: 0, width: 466, height: 678)
        #expect(DuoFold.dividing(outer, regions: [.init(frame: Self.tallRegion, isActive: true)]) == nil)
        #expect(DuoFold.dividing(outer, regions: [.init(frame: Self.wideRegion, isActive: true)]) == nil)
    }

    @Test("A region that does not divide the window in two is not a fold")
    func regionsThatDoNotDivide() {
        func fold(_ frame: CGRect) -> DuoFold? {
            DuoFold.dividing(Self.wide, regions: [.init(frame: frame, isActive: true)])
        }
        // At an edge: nothing on one side of it.
        #expect(fold(CGRect(x: 0, y: 0, width: 40, height: 669)) == nil)
        #expect(fold(CGRect(x: 911, y: 0, width: 40, height: 669)) == nil)
        // Leaving less than a third of the window on one side.
        #expect(fold(CGRect(x: 280, y: 0, width: 40, height: 669)) == nil)
        // Not from edge to edge.
        #expect(fold(CGRect(x: 455.5, y: 100, width: 40, height: 400)) == nil)
        #expect(fold(.zero) == nil)
        // The first region that divides the window is the fold.
        let both = DuoFold.dividing(Self.wide, regions: [
            .init(frame: CGRect(x: 0, y: 0, width: 40, height: 669), isActive: true),
            .init(frame: Self.wideRegion, isActive: false)
        ])
        #expect(both?.position == 475.5)
        #expect(both?.isActive == false)
    }

    @Test("A view of the test host, and a view in no window, have no fold")
    func viewsWithoutFold() throws {
        #expect(DuoFold.current(in: UIView(frame: Self.wide)) == nil)
        let window = UIWindow(windowScene: try Self.hostScene())
        window.frame = Self.wide
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        #expect(DuoFold.current(in: try #require(window.rootViewController?.view)) == nil)
    }

    // MARK: - Without a fold: today's layout

    @Test("Without a fold nothing is placed around one")
    func noFoldPlacesNothing() {
        #expect(DuoLaunchLayout.markCenter(fold: nil) == nil)
        #expect(DuoOverlayLayout.sheetPlacement(fold: nil) == .system)
        #expect(DuoOverlayLayout.progressCenter(fold: nil, size: Self.wide.size) == nil)
        #expect(DuoOverlayLayout.toastCenter(fold: nil, trailingInset: 0) == nil)
    }

    /// A brand mark filling a window of `size` whose top safe area is 62 points.
    private static func hostedMark(size: CGSize) throws -> (window: UIWindow, mark: BrandMarkView) {
        let host = UIViewController()
        let mark = BrandMarkView()
        mark.translatesAutoresizingMaskIntoConstraints = false
        host.view.addSubview(mark)
        NSLayoutConstraint.activate([
            mark.topAnchor.constraint(equalTo: host.view.topAnchor),
            mark.bottomAnchor.constraint(equalTo: host.view.bottomAnchor),
            mark.leadingAnchor.constraint(equalTo: host.view.leadingAnchor),
            mark.trailingAnchor.constraint(equalTo: host.view.trailingAnchor)
        ])
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 62, left: 0, bottom: 0, right: 0)
        let window = UIWindow(windowScene: try hostScene())
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        return (window, mark)
    }

    private static func isAtTop(_ mark: BrandMarkView, in size: CGSize) -> Bool {
        let expected = CGRect(x: (size.width - 138) / 2, y: mark.safeAreaInsets.top + 40, width: 138, height: 138)
        return isClose(mark.icon.frame, expected)
            && isClose(mark.title.frame.minY, mark.icon.frame.maxY + 4)
            && isClose(mark.title.frame.midX, size.width / 2)
    }

    @Test("The brand mark stays at the top without a fold, and when the halves are stacked")
    func brandMarkAtTop() throws {
        let (window, mark) = try Self.hostedMark(size: Self.tall.size)
        defer { window.isHidden = true }
        try #require(mark.safeAreaInsets.top >= 62, "The view has no top safe area to be placed from")
        #expect(mark.fold == nil)
        #expect(Self.isAtTop(mark, in: Self.tall.size), "Icon \(mark.icon.frame), title \(mark.title.frame)")

        for active in [false, true] {
            mark.fold = try Self.tallFold(active: active)
            window.layoutIfNeeded()
            #expect(Self.isAtTop(mark, in: Self.tall.size), "Icon \(mark.icon.frame), title \(mark.title.frame)")
        }
    }

    @Test("The brand mark returns to the top when the fold goes")
    func brandMarkReturnsToTop() throws {
        let (window, mark) = try Self.hostedMark(size: Self.wide.size)
        defer { window.isHidden = true }
        #expect(Self.isAtTop(mark, in: Self.wide.size))
        mark.fold = try Self.wideFold()
        window.layoutIfNeeded()
        #expect(!Self.isAtTop(mark, in: Self.wide.size))
        mark.fold = nil
        window.layoutIfNeeded()
        #expect(Self.isAtTop(mark, in: Self.wide.size), "Icon \(mark.icon.frame), title \(mark.title.frame)")
    }

    /// A presenter that records what the model asks it to preview or report instead of showing it.
    @MainActor
    final class RecordingPresenter: MobilePresenter {
        private(set) var previewed: [String] = []
        private(set) var messages: [String] = []

        override func preview(_ url: URL) { previewed.append(url.lastPathComponent) }
        override func showMessage(_ title: String) { messages.append(title) }
    }

    /// `sample.zip` (a folder with one file, and a file) open in a model whose presenter records.
    @MainActor
    final class OpenArchive {
        let folder: URL
        let window: UIWindow
        let presenter: RecordingPresenter
        let model: MobileAppModel
        let root: BrowserLocation
        let items: [BrowserItem]

        init(windowSize: CGSize = CGSize(width: 951, height: 669)) async throws {
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("MobileDuoLayout-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let archive = folder.appendingPathComponent("sample.zip")
            try FileManager.default.copyItem(at: TestFixtures.directory.appendingPathComponent("sample.zip"), to: archive)
            window = UIWindow(windowScene: try MobileDuoLayoutTests.hostScene())
            window.frame = CGRect(origin: .zero, size: windowSize)
            presenter = RecordingPresenter(window: window)
            model = MobileAppModel(presenter: presenter)
            await model.openDocument(archive)
            root = try #require(model.rootLocation, "The fixture did not open: \(presenter.messages)")
            items = try await model.items(at: root)
        }

        func item(_ name: String) throws -> BrowserItem {
            try #require(items.first { $0.name == name }, "No item named \(name) in \(items.map(\.name))")
        }

        func cleanUp() {
            window.isHidden = true
            model.close()
            try? FileManager.default.removeItem(at: folder)
        }
    }

    @Test("Without a fold a tap on a file opens Quick Look and puts nothing on a stage")
    func tapWithoutFoldPreviews() async throws {
        let archive = try await OpenArchive()
        defer { archive.cleanUp() }
        #expect(archive.model.fold == nil)

        await archive.model.activate(try archive.item("hello.txt"))

        #expect(archive.presenter.previewed == ["hello.txt"])
        #expect(archive.model.focusedItem == nil)
        #expect(archive.presenter.messages.isEmpty)
    }

    /// The frame, in the window, of the navigation controller that draws the list and its bars.
    private static func listFrame(in window: UIWindow) -> (controller: UINavigationController, frame: CGRect)? {
        func find(_ controller: UIViewController) -> UINavigationController? {
            if let navigation = controller as? UINavigationController { return navigation }
            for child in controller.children {
                if let found = find(child) { return found }
            }
            return nil
        }
        guard let root = window.rootViewController, let navigation = find(root), navigation.view.window === window
        else { return nil }
        return (navigation, navigation.view.convert(navigation.view.bounds, to: window))
    }

    @Test("The list fills the window without a fold, keeps to the trailing half beside one, and stays the same list")
    func listPaneSideBySide() async throws {
        let archive = try await OpenArchive(windowSize: Self.wide.size)
        defer { archive.cleanUp() }
        let window = archive.window
        window.rootViewController = UIHostingController(rootView: MobileArchiveView().environment(archive.model))
        window.isHidden = false

        // Today's layout: the list and its bars take the whole window.
        #expect(await Self.eventually { Self.listFrame(in: window).map { Self.isClose($0.frame, Self.wide) } ?? false },
                "The list is at \(String(describing: Self.listFrame(in: window)?.frame))")
        let list = try #require(Self.listFrame(in: window)?.controller)

        // Flat: the list's card starts 20 points after the fold's line, 20 being the list's own margin.
        archive.presenter.foldDidChange(to: try Self.wideFold())
        let flat = CGRect(x: 475.5, y: 0, width: 475.5, height: 669)
        #expect(await Self.eventually { Self.listFrame(in: window).map { Self.isClose($0.frame, flat) } ?? false },
                "The list is at \(String(describing: Self.listFrame(in: window)?.frame))")

        // Partially open: 12 points more.
        archive.presenter.foldDidChange(to: try Self.wideFold(active: true))
        let active = CGRect(x: 487.5, y: 0, width: 463.5, height: 669)
        #expect(await Self.eventually { Self.listFrame(in: window).map { Self.isClose($0.frame, active) } ?? false },
                "The list is at \(String(describing: Self.listFrame(in: window)?.frame))")
        #expect(Self.listFrame(in: window)?.controller === list, "Unfolding replaced the list and its navigation")

        // Closed again: today's layout, and still the same list.
        archive.presenter.foldDidChange(to: nil)
        #expect(await Self.eventually { Self.listFrame(in: window).map { Self.isClose($0.frame, Self.wide) } ?? false },
                "The list is at \(String(describing: Self.listFrame(in: window)?.frame))")
        #expect(Self.listFrame(in: window)?.controller === list, "Folding replaced the list and its navigation")
    }

    @Test("The list keeps to the lower half when the halves are stacked")
    func listPaneStacked() async throws {
        let archive = try await OpenArchive(windowSize: Self.tall.size)
        defer { archive.cleanUp() }
        let window = archive.window
        window.rootViewController = UIHostingController(rootView: MobileArchiveView().environment(archive.model))
        window.isHidden = false
        #expect(await Self.eventually { Self.listFrame(in: window).map { Self.isClose($0.frame, Self.tall) } ?? false },
                "The list is at \(String(describing: Self.listFrame(in: window)?.frame))")

        // Flat: the list's bar starts 10 points under the fold's line, whatever the status bar's height.
        archive.presenter.foldDidChange(to: try Self.tallFold())
        let flat = CGRect(x: 0, y: 485.5, width: 669, height: 465.5)
        #expect(await Self.eventually { Self.listFrame(in: window).map { Self.isClose($0.frame, flat) } ?? false },
                "The list is at \(String(describing: Self.listFrame(in: window)?.frame))")

        // Partially open: 8 points under the reserved region.
        archive.presenter.foldDidChange(to: try Self.tallFold(active: true))
        let active = CGRect(x: 0, y: 503.5, width: 669, height: 447.5)
        #expect(await Self.eventually { Self.listFrame(in: window).map { Self.isClose($0.frame, active) } ?? false },
                "The list is at \(String(describing: Self.listFrame(in: window)?.frame))")
    }

    // MARK: - With a fold: the archive screen

    @Test("Side by side, the stage takes the leading half and both panes keep clear of the fold")
    func archiveLayoutSideBySide() throws {
        let flat = DuoArchiveLayout(fold: try Self.wideFold(), size: Self.wide.size, topSafeArea: 0)
        #expect(flat.axis == .vertical)
        #expect(flat.stage == CGRect(x: 24, y: 24, width: 431.5, height: 621))
        #expect(flat.listInset == 475.5)

        let active = DuoArchiveLayout(fold: try Self.wideFold(active: true), size: Self.wide.size, topSafeArea: 0)
        #expect(active.stage == CGRect(x: 24, y: 24, width: 419.5, height: 621))
        #expect(active.listInset == 487.5)
    }

    @Test("Stacked, the stage takes the upper half under the status bar and the list the lower one")
    func archiveLayoutStacked() throws {
        let flat = DuoArchiveLayout(fold: try Self.tallFold(), size: Self.tall.size, topSafeArea: 82)
        #expect(flat.axis == .horizontal)
        #expect(flat.stage == CGRect(x: 20, y: 82, width: 629, height: 381.5))
        #expect(flat.listInset == 485.5)

        let active = DuoArchiveLayout(fold: try Self.tallFold(active: true), size: Self.tall.size, topSafeArea: 82)
        #expect(active.stage == CGRect(x: 20, y: 82, width: 629, height: 369.5))
        #expect(active.listInset == 503.5)

        // Without a status bar the stage keeps its own margin from the top.
        let bare = DuoArchiveLayout(fold: try Self.tallFold(), size: Self.tall.size, topSafeArea: 0)
        #expect(bare.stage == CGRect(x: 20, y: 24, width: 629, height: 439.5))
    }

    @Test("Right to left, the halves swap: the stage is still the leading one")
    func archiveLayoutRightToLeft() throws {
        // A fold off the window's center tells leading from left.
        let bounds = CGRect(x: 0, y: 0, width: 900, height: 600)
        let fold = try Self.fold(bounds, CGRect(x: 380, y: 0, width: 40, height: 600), active: false)
        #expect(fold.line(rightToLeft: false) == 400)
        #expect(fold.line(rightToLeft: true) == 500)

        let layout = DuoArchiveLayout(fold: fold, size: bounds.size, topSafeArea: 0, rightToLeft: true)
        #expect(layout.stage == CGRect(x: 24, y: 24, width: 456, height: 552))
        #expect(layout.listInset == 500)
        #expect(DuoLaunchLayout.markCenter(fold: fold, rightToLeft: true) == 250)
        #expect(DuoOverlayLayout.sheetPlacement(fold: fold, rightToLeft: true) == .leadingHalf(width: 484))
        #expect(DuoOverlayLayout.toastCenter(fold: fold, trailingInset: 84, rightToLeft: true) == 668)
        #expect(DuoOverlayLayout.progressCenter(fold: try Self.fold(bounds, CGRect(x: 380, y: 0, width: 40, height: 600), active: true),
                                                size: bounds.size, rightToLeft: true) == CGPoint(x: 240, y: 300))
    }

    @Test("With a fold a tap on a file puts it on the stage instead of opening Quick Look")
    func tapWithFoldFocuses() async throws {
        let archive = try await OpenArchive()
        defer { archive.cleanUp() }
        let model = archive.model
        archive.presenter.foldDidChange(to: try Self.wideFold())
        #expect(model.fold == (try Self.wideFold()))
        let file = try archive.item("hello.txt")

        await model.activate(file)

        #expect(archive.presenter.previewed.isEmpty)
        #expect(model.focusedItem == file)
        #expect(model.stageContent == .item(file))

        // Quick Look stays one explicit action away.
        await model.preview(file)
        #expect(archive.presenter.previewed == ["hello.txt"])

        // Closed, the tap is today's again; the item is kept for when the device opens.
        archive.presenter.foldDidChange(to: nil)
        await model.activate(file)
        #expect(archive.presenter.previewed == ["hello.txt", "hello.txt"])
        #expect(model.focusedItem == file)
    }

    @Test("The stage shows the archive or the folder the list is in until an item is tapped")
    func stageLevelSummary() async throws {
        let archive = try await OpenArchive()
        defer { archive.cleanUp() }
        let model = archive.model
        archive.presenter.foldDidChange(to: try Self.wideFold())
        let english = Locale(identifier: "en")
        let archiveSize = try #require(
            (try archive.folder.appendingPathComponent("sample.zip").resourceValues(forKeys: [.fileSizeKey])).fileSize)

        guard case let .level(rootSummary)? = model.stageContent else {
            Issue.record("The stage shows \(String(describing: model.stageContent))")
            return
        }
        #expect(rootSummary.name == "sample.zip")
        #expect(!rootSummary.isFolder)
        #expect(rootSummary.size == Int64(archiveSize))
        #expect(rootSummary.itemCount == 2)
        #expect(rootSummary.detail(locale: english) == "Archive · \(AppLocalization.byteCount(Int64(archiveSize), locale: english))")
        #expect(rootSummary.countText(locale: english) == "2 items")

        // Opening a folder takes the tapped item off the stage and shows the folder.
        await model.activate(try archive.item("hello.txt"))
        let folder = try archive.item("Folder")
        await model.activate(folder)
        #expect(model.path == [folder.location])
        #expect(model.focusedItem == nil)
        _ = try await model.items(at: folder.location)
        guard case let .level(folderSummary)? = model.stageContent else {
            Issue.record("The stage shows \(String(describing: model.stageContent))")
            return
        }
        #expect(folderSummary.name == "Folder")
        #expect(folderSummary.isFolder)
        #expect(folderSummary.kind == "Folder")
        #expect(folderSummary.size == nil)
        #expect(folderSummary.itemCount == 1)
        #expect(folderSummary.countText(locale: english) == "1 item")

        // Back at the root the stage shows the archive again.
        model.path = []
        #expect(model.stageContent == .level(rootSummary))
    }

    @Test("In Edit mode the stage shows what is checked")
    func stageSelection() async throws {
        let archive = try await OpenArchive()
        defer { archive.cleanUp() }
        let model = archive.model
        archive.presenter.foldDidChange(to: try Self.wideFold())
        let file = try archive.item("hello.txt")
        let folder = try archive.item("Folder")
        let english = Locale(identifier: "en")

        await model.activate(file)
        model.editingSelection = []
        #expect(model.stageContent == .selection([]))
        #expect(MobileSelectionSummary(items: []).title(locale: english) == "No selected items")
        #expect(MobileSelectionSummary(items: []).totalSize == nil)

        // One checked item is named, as on the Mac; its size is shown.
        model.editingSelection = [file]
        #expect(model.stageContent == .selection([file]))
        #expect(MobileSelectionSummary(items: [file]).title(locale: english) == "hello.txt")
        #expect(MobileSelectionSummary(items: [file]).totalSize == 19)

        // Several are counted; a folder among them has no size to add.
        #expect(MobileSelectionSummary(items: [folder, file]).title(locale: english) == "2 items")
        #expect(MobileSelectionSummary(items: [folder, file]).totalSize == nil)
        #expect(MobileSelectionSummary(items: [file, file]).totalSize == 38)

        // Leaving Edit mode shows the tapped item again; leaving the level clears both.
        model.editingSelection = nil
        #expect(model.stageContent == .item(file))
        model.editingSelection = [file]
        await model.activate(folder)
        #expect(model.editingSelection == nil)
        #expect(model.focusedItem == nil)
    }

    @Test("The stage's preview is the item's file, extracted without a prompt")
    func stagePreviewFile() async throws {
        let archive = try await OpenArchive()
        defer { archive.cleanUp() }
        let url = try #require(await archive.model.stagePreview(of: try archive.item("hello.txt")))
        #expect(url.lastPathComponent == "hello.txt")
        #expect(try Data(contentsOf: url).count == 19)
        #expect(archive.presenter.messages.isEmpty)
    }

    @Test("A photo fills the stage's tile unless the tile would show too little of it")
    func pictureFillsTile() {
        // The tiles of the stage side by side and stacked, a photo held sideways and upright.
        let besideTile = CGSize(width: 431.5, height: 420), stackedTile = CGSize(width: 629, height: 300)
        let landscape = CGSize(width: 4032, height: 3024), portrait = CGSize(width: 3024, height: 4032)
        #expect(MobileStageTile.fills(picture: landscape, tile: besideTile))
        #expect(MobileStageTile.fills(picture: landscape, tile: stackedTile))
        #expect(MobileStageTile.fills(picture: portrait, tile: besideTile))
        // Filling would show about a third of it: it is shown whole.
        #expect(!MobileStageTile.fills(picture: portrait, tile: stackedTile))
        #expect(!MobileStageTile.fills(picture: CGSize(width: 9000, height: 3000), tile: besideTile))
        // The line is at 60% of the picture left visible, in either direction.
        let square = CGSize(width: 100, height: 100)
        #expect(MobileStageTile.fills(picture: CGSize(width: 100, height: 61), tile: square))
        #expect(!MobileStageTile.fills(picture: CGSize(width: 100, height: 59), tile: square))
        #expect(MobileStageTile.fills(picture: CGSize(width: 61, height: 100), tile: square))
        #expect(!MobileStageTile.fills(picture: CGSize(width: 59, height: 100), tile: square))
        #expect(!MobileStageTile.fills(picture: .zero, tile: square))
        #expect(!MobileStageTile.fills(picture: square, tile: .zero))
    }

    // MARK: - With a fold: launch scene, sheets, progress and confirmation

    @Test("Side by side, the brand mark is centered on the leading half, short of an active fold")
    func brandMarkOnLeadingHalf() throws {
        #expect(DuoLaunchLayout.markCenter(fold: try Self.wideFold()) == 237.75)
        #expect(DuoLaunchLayout.markCenter(fold: try Self.wideFold(active: true)) == 227.75)
        #expect(DuoLaunchLayout.markCenter(fold: try Self.tallFold()) == nil)
        #expect(DuoLaunchLayout.markCenter(fold: try Self.tallFold(active: true)) == nil)

        let (window, mark) = try Self.hostedMark(size: Self.wide.size)
        defer { window.isHidden = true }
        for (active, center) in [(false, 237.75), (true, 227.75)] {
            mark.fold = try Self.wideFold(active: active)
            window.layoutIfNeeded()
            let icon = mark.icon.frame, title = mark.title.frame
            #expect(Self.isClose(icon.midX, center), "Icon \(icon)")
            #expect(icon.size == CGSize(width: 138, height: 138))
            #expect(Self.isClose(title.midX, center), "Title \(title)")
            #expect(Self.isClose(title.minY, icon.maxY + 4))
            // The icon and the name, as one block, are centered in the safe area's height.
            let safe = mark.bounds.inset(by: mark.safeAreaInsets)
            #expect(Self.isClose((icon.minY + title.maxY) / 2, safe.midY), "Icon \(icon), title \(title), safe area \(safe)")
            #expect(title.width >= mark.title.intrinsicContentSize.width)
        }
    }

    @Test("Sheets go on the leading half beside the fold and under it when it is partially open and stacked")
    func sheetPlacement() throws {
        // 8 points from the window's edge to 8 points before the fold's line.
        #expect(DuoOverlayLayout.sheetPlacement(fold: try Self.wideFold()) == .leadingHalf(width: 459.5))
        // Partially open: up to the reserved region.
        #expect(DuoOverlayLayout.sheetPlacement(fold: try Self.wideFold(active: true)) == .leadingHalf(width: 447.5))
        #expect(DuoOverlayLayout.sheetPlacement(fold: try Self.tallFold()) == .system)
        #expect(DuoOverlayLayout.sheetPlacement(fold: try Self.tallFold(active: true)) == .belowFold(top: 503.5))
        // The detent leaves the bottom safe area and the system's 8 points under the sheet out.
        #expect(DuoOverlayLayout.sheetDetent(top: 503.5, windowHeight: 951, bottomSafeArea: 34) == 405.5)
    }

    @Test("The progress panel is centered over a flat fold and moves into one half of an active one")
    func progressCenter() throws {
        #expect(DuoOverlayLayout.progressCenter(fold: try Self.wideFold(), size: Self.wide.size) == CGPoint(x: 475.5, y: 334.5))
        #expect(DuoOverlayLayout.progressCenter(fold: try Self.tallFold(), size: Self.tall.size) == CGPoint(x: 334.5, y: 475.5))
        // The leading half, short of the region.
        #expect(DuoOverlayLayout.progressCenter(fold: try Self.wideFold(active: true), size: Self.wide.size)
                == CGPoint(x: 227.75, y: 334.5))
        // The lower half, next to the list.
        #expect(DuoOverlayLayout.progressCenter(fold: try Self.tallFold(active: true), size: Self.tall.size)
                == CGPoint(x: 334.5, y: 723.25))
    }

    @Test("Side by side, the confirmation is centered in the list's column")
    func toastCenter() throws {
        // Between the fold's clearance (495.5) and the vertical bar (951 − 84).
        #expect(DuoOverlayLayout.toastCenter(fold: try Self.wideFold(), trailingInset: 84) == 681.25)
        #expect(DuoOverlayLayout.toastCenter(fold: try Self.wideFold(active: true), trailingInset: 84) == 687.25)
        #expect(DuoOverlayLayout.toastCenter(fold: try Self.tallFold(), trailingInset: 0) == nil)
        #expect(DuoOverlayLayout.toastCenter(fold: try Self.tallFold(active: true), trailingInset: 0) == nil)
    }

    /// A window of its own in the test host's scene, with a plain root, and its presenter. The
    /// window is made key, as the app's window is when the presenter shows something there: left
    /// out of key, every transition waits on the launch scene's document browser
    /// (`MobilePresenterTransitionTests.makeWindow`).
    private static func presentingWindow(size: CGSize) throws -> (UIWindow, MobilePresenter) {
        let window = UIWindow(windowScene: try hostScene())
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        return (window, MobilePresenter(window: window))
    }

    private static func presentedSheet(in window: UIWindow) -> (UIViewController, UISheetPresentationController)? {
        guard let presented = window.rootViewController?.presentedViewController, !presented.isBeingPresented,
              let sheet = presented.sheetPresentationController else { return nil }
        return (presented, sheet)
    }

    @Test("Settings is the system's sheet without a fold and follows the fold when there is one")
    func settingsSheetFollowsFold() async throws {
        let (window, presenter) = try Self.presentingWindow(size: Self.wide.size)
        defer { window.isHidden = true }
        let model = MobileAppModel(presenter: presenter)

        presenter.showSettings(model: model)
        #expect(await MobilePresentationWait.until(window, presenter: presenter) { Self.presentedSheet(in: window) != nil })
        let (settings, sheet) = try #require(Self.presentedSheet(in: window))
        let systemDetents = sheet.detents.map(\.identifier)
        let systemSize = settings.preferredContentSize
        func isSystemSheet() -> Bool {
            var automatic = true
            if #available(iOS 27.0, *) { automatic = sheet.preferredPlacement == .automatic }
            return automatic && sheet.detents.map(\.identifier) == systemDetents && !sheet.prefersGrabberVisible
                && settings.preferredContentSize == systemSize
        }
        #expect(isSystemSheet())

        presenter.foldDidChange(to: try Self.wideFold())
        if #available(iOS 27.0, *) { #expect(sheet.preferredPlacement == .leading) }
        #expect(settings.preferredContentSize.width == 459.5)
        #expect(sheet.detents.map(\.identifier) == systemDetents)

        presenter.foldDidChange(to: try Self.wideFold(active: true))
        #expect(settings.preferredContentSize.width == 447.5)

        // Stacked and partially open: one detent whose top is 8 points under the reserved region.
        window.frame = Self.tall
        window.layoutIfNeeded()
        presenter.foldDidChange(to: try Self.tallFold(active: true))
        if #available(iOS 27.0, *) { #expect(sheet.preferredPlacement == .automatic) }
        #expect(settings.preferredContentSize == systemSize)
        #expect(sheet.detents.count == 1)
        #expect(sheet.detents.map(\.identifier) != systemDetents)
        #expect(sheet.prefersGrabberVisible)

        presenter.foldDidChange(to: try Self.tallFold())
        #expect(isSystemSheet())
        presenter.foldDidChange(to: nil)
        #expect(isSystemSheet())
    }

    @Test("A sheet presented beside the fold starts on the leading half")
    func settingsSheetStartsOnLeadingHalf() async throws {
        let (window, presenter) = try Self.presentingWindow(size: Self.wide.size)
        defer { window.isHidden = true }
        presenter.foldDidChange(to: try Self.wideFold())

        presenter.showSettings(model: MobileAppModel(presenter: presenter))
        #expect(await MobilePresentationWait.until(window, presenter: presenter) { Self.presentedSheet(in: window) != nil })
        let (settings, sheet) = try #require(Self.presentedSheet(in: window))
        if #available(iOS 27.0, *) { #expect(sheet.preferredPlacement == .leading) }
        #expect(settings.preferredContentSize.width == 459.5)
    }

    /// The confirmation's view: the presenter adds it to the window, over the root.
    private static func toastFrame(in window: UIWindow) -> CGRect? {
        window.layoutIfNeeded()
        return window.subviews.last { $0 !== window.rootViewController?.view && !$0.isHidden && $0.bounds.width > 0 }?.frame
    }

    @Test("The confirmation keeps its place without a fold and moves to the list's column beside one")
    func toastFollowsFold() throws {
        let (window, presenter) = try Self.presentingWindow(size: Self.wide.size)
        defer { window.isHidden = true }
        let safeBottom = window.bounds.height - window.safeAreaInsets.bottom

        presenter.toast("Items extracted successfully.", detail: nil)
        let plain = try #require(Self.toastFrame(in: window))
        #expect(Self.isClose(plain.midX, 475.5), "The confirmation is at \(plain)")
        #expect(Self.isClose(plain.maxY, safeBottom - 84), "The confirmation is at \(plain)")

        presenter.foldDidChange(to: try Self.wideFold())
        let column = try #require(DuoOverlayLayout.toastCenter(fold: try Self.wideFold(), trailingInset: window.safeAreaInsets.right))
        let beside = try #require(Self.toastFrame(in: window))
        #expect(Self.isClose(beside.midX, column), "The confirmation is at \(beside)")
        #expect(Self.isClose(beside.maxY, safeBottom), "The confirmation is at \(beside)")

        // Stacked halves, and no fold again: the place it has today.
        presenter.foldDidChange(to: nil)
        let again = try #require(Self.toastFrame(in: window))
        #expect(Self.isClose(again, plain), "The confirmation is at \(again), was at \(plain)")
    }
}
#endif
