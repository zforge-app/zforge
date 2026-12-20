#if os(iOS)
import Darwin
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Zforge

/// Accessibility and layout of the iPhone and iPad interface: the archive screen
/// (`MobileArchiveView`) and Zforge's Settings sheet (`MobileSettingsView`), hosted in a window
/// of the test host with the traits a user sets: Dynamic Type at the accessibility sizes,
/// right-to-left layout, the dark appearance, a turned device and the iPad's narrower windows.
///
/// The checks read what VoiceOver reads (the accessibility elements and their labels, traits
/// and frames) and what is drawn (pixels of the rendered window); they are numeric, so they need
/// no reference image. Why not XCUITest: the iOS app has no UI test target, and these contracts
/// are about layout and labels, which a hosted view proves without driving the window server
/// (AGENTS.md, “Test layers”). A turned device and the iPad's narrower windows are the window's
/// new size and size class; the scene of the test host refuses to turn (`requestGeometryUpdate`
/// reports “Supported: portrait” although every controller supports landscape), so turning the
/// real Simulator was reviewed with the device tools (REGRESSION-COVERAGE.md).
@MainActor
@Suite("Mobile interface accessibility and layout", .serialized)
struct MobileInterfaceAccessibilityTests {
    // MARK: - Fixture

    /// `Contents.zip`: a folder `Docs` with `Contract.txt`, and `Notes.txt`; names visible,
    /// contents encrypted (ZIP AES-256), so the rows show the lock. Open in a model whose
    /// presenter shows nothing but Settings.
    @MainActor
    final class OpenArchive {
        static let password = "interface-secret"
        let root: URL
        let archive: URL
        let model: MobileAppModel
        let presenter: MobilePresenter
        let window: UIWindow
        private let defaults: UserDefaults
        private let suite = "ZforgeTestSuite.MobileInterfaceAccessibility-\(UUID().uuidString)"

        init(size: CGSize) async throws {
            try MobileInterfaceAccessibilityTests.enableAccessibility()
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("MobileInterfaceAccessibility-\(UUID().uuidString)", isDirectory: true)
            let input = root.appendingPathComponent("Input", isDirectory: true)
            let docs = input.appendingPathComponent("Docs", isDirectory: true)
            try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
            try Data("Contract terms".utf8).write(to: docs.appendingPathComponent("Contract.txt"))
            try Data("Meeting notes".utf8).write(to: input.appendingPathComponent("Notes.txt"))
            var options = CompressionOptions(format: .zip)
            options.requiresPassword = true
            options.encryptFileNames = false
            options.zipEncryption = .aes256
            archive = root.appendingPathComponent("Contents.zip")
            try await NativeSevenZipArchiveEngine().createArchive(
                from: [docs, input.appendingPathComponent("Notes.txt")], outputURL: archive, options: options,
                password: Self.password, progress: { _ in })

            defaults = try #require(UserDefaults(suiteName: suite))
            defaults.removePersistentDomain(forName: suite)
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: size)
            presenter = MobilePresenter(window: window)
            model = MobileAppModel(presenter: presenter, folders: MobileFolderAccess(defaults: defaults),
                                   profiles: MobileCompressionProfiles(defaults: defaults))
            await model.openDocument(archive)
            _ = try #require(model.rootLocation, "The fixture did not open")
        }

        /// Shows the archive screen in the window with `traits`.
        func showArchiveScreen(_ traits: Traits) {
            traits.apply(to: window)
            window.rootViewController = UIHostingController(rootView: MobileArchiveView().environment(model))
            window.isHidden = false
        }

        func cleanUp() {
            window.rootViewController?.dismiss(animated: false)
            window.isHidden = true
            model.close()
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: suite)
        }
    }

    /// The traits a test sets on its window.
    struct Traits: CustomStringConvertible {
        var size: UIContentSizeCategory = .large
        var direction: UITraitEnvironmentLayoutDirection = .leftToRight
        var style: UIUserInterfaceStyle = .light
        var horizontalSizeClass: UIUserInterfaceSizeClass?

        @MainActor func apply(to window: UIWindow) {
            window.traitOverrides.preferredContentSizeCategory = size
            window.traitOverrides.layoutDirection = direction
            window.traitOverrides.userInterfaceStyle = style
            if let horizontalSizeClass { window.traitOverrides.horizontalSizeClass = horizontalSizeClass }
        }

        var description: String {
            "\(size.rawValue), \(direction == .rightToLeft ? "RTL" : "LTR"), \(style == .dark ? "dark" : "light")"
        }
    }

    /// The Dynamic Type sizes of Settings ▸ Accessibility ▸ Larger Text, the largest five.
    nonisolated static let accessibilitySizes: [UIContentSizeCategory] = [
        .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
        .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge
    ]

    nonisolated static let iPhone = CGSize(width: 402, height: 874)
    nonisolated static let iPhoneLandscape = CGSize(width: 874, height: 402)

    // MARK: - Reading what VoiceOver reads

    /// UIKit builds accessibility elements only while an assistive technology or UI automation
    /// is attached. The test host turns automation and application accessibility on, as
    /// XCUITest does, through the accessibility library of the Simulator's runtime, and loads
    /// UIKit's accessibility bundle (the approach of the open-source AccessibilitySnapshot).
    /// Test host only; the app never does this.
    static let accessibilityLoaded: Bool = {
        let root = ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT"] ?? ""
        guard let handle = dlopen(root + "/usr/lib/libAccessibility.dylib", RTLD_NOW) else { return false }
        typealias SetEnabled = @convention(c) (Int32) -> Void
        for name in ["_AXSSetAutomationEnabled", "_AXSApplicationAccessibilitySetEnabled"] {
            guard let symbol = dlsym(handle, name) else { return false }
            unsafeBitCast(symbol, to: SetEnabled.self)(1)
        }
        let bundle = Bundle(path: root + "/System/Library/AccessibilityBundles/UIKit.axbundle")
        return (try? bundle?.loadAndReturnError()) != nil
    }()

    static func enableAccessibility() throws {
        try #require(accessibilityLoaded, "The Simulator's accessibility support could not be loaded")
    }

    struct Element: CustomStringConvertible {
        let label: String
        let traits: UIAccessibilityTraits
        /// In the window's coordinates.
        let frame: CGRect
        /// What VoiceOver activates with a double tap.
        let object: NSObject

        var isButton: Bool { traits.contains(.button) }
        var description: String { "“\(label)” \(isButton ? "button " : "")\(frame.integral)" }
    }

    /// The accessibility elements under `view`, in the window's coordinates, as an assistive
    /// technology walks them: an element's children are not read.
    static func elements(in view: UIView) -> [Element] {
        var found: [Element] = []
        var visited = Set<ObjectIdentifier>()
        func walk(_ object: NSObject) {
            guard visited.insert(ObjectIdentifier(object)).inserted else { return }
            if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return }
            if object.isAccessibilityElement {
                let frame = object.accessibilityFrame
                let inWindow = view.window.map { $0.convert(frame, from: $0.screen.coordinateSpace) } ?? frame
                found.append(Element(label: object.accessibilityLabel ?? "", traits: object.accessibilityTraits,
                                     frame: inWindow, object: object))
                return
            }
            if let children = object.accessibilityElements as? [NSObject], !children.isEmpty {
                children.forEach(walk)
                return
            }
            let count = object.accessibilityElementCount()
            if count != NSNotFound, count > 0 {
                for index in 0..<count {
                    if let child = object.accessibilityElement(at: index) as? NSObject { walk(child) }
                }
                return
            }
            if let view = object as? UIView { view.subviews.forEach(walk) }
        }
        walk(view)
        return found
    }

    /// The elements under the window's top controller (the sheet when one is presented).
    static func visibleElements(in window: UIWindow) -> [Element] {
        var controller = window.rootViewController
        while let presented = controller?.presentedViewController { controller = presented }
        guard let view = controller?.view else { return [] }
        return elements(in: view)
    }

    /// Polls `condition`; `timeout` only bounds a failure.
    static func eventually(timeout: Duration = .seconds(5), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// Waits until the archive screen lists its rows, then returns its elements.
    static func loadedArchiveScreen(_ window: UIWindow) async -> [Element] {
        _ = await eventually {
            let labels = elements(in: window).map(\.label)
            return labels.contains { $0.contains("Notes.txt") } && labels.contains { $0.contains("Docs") }
        }
        // One more pass of layout after the rows arrived.
        window.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(100))
        return elements(in: window)
    }

    static func element(_ elements: [Element], labeled label: String) -> Element? {
        elements.first { $0.label == label }
    }

    static func row(_ elements: [Element], _ name: String) -> Element? {
        elements.first { $0.label.contains(name) }
    }

    /// The labels VoiceOver would read for a control that has no label of its own: SF Symbol
    /// names and empty labels.
    static func isUnlabeled(_ element: Element) -> Bool {
        let label = element.label.trimmingCharacters(in: .whitespaces)
        return label.isEmpty || label.contains(".fill") || label.hasPrefix("chevron") || label == "ellipsis"
    }

    // MARK: - VoiceOver labels

    @Test("The archive screen's controls and rows have labels VoiceOver reads")
    func archiveScreenLabels() async throws {
        let fixture = try await OpenArchive(size: Self.iPhone)
        defer { fixture.cleanUp() }
        fixture.showArchiveScreen(Traits())

        let elements = await Self.loadedArchiveScreen(fixture.window)

        for label in ["Close", "Edit", "More", "Extract All"] {
            let control = Self.element(elements, labeled: AppLocalization.string(String.LocalizationValue(label)))
            #expect(control?.isButton == true, "No “\(label)” button in \(elements)")
        }
        let notes = try #require(Self.row(elements, "Notes.txt"), "No row for Notes.txt in \(elements)")
        #expect(notes.isButton, "A row opens its item: it is a button")
        #expect(notes.label.contains(AppLocalization.string("Encrypted")), "The lock is read: “\(notes.label)”")
        let docs = try #require(Self.row(elements, "Docs"), "No row for Docs in \(elements)")
        #expect(docs.isButton)
        #expect(!docs.label.contains(AppLocalization.string("Encrypted")), "A folder is not encrypted: “\(docs.label)”")
        #expect(elements.filter(\.isButton).filter(Self.isUnlabeled).isEmpty,
                "Buttons without a label of their own: \(elements.filter(\.isButton).filter(Self.isUnlabeled))")
    }

    @Test("Edit mode's controls have labels VoiceOver reads")
    func editModeLabels() async throws {
        let fixture = try await OpenArchive(size: Self.iPhone)
        defer { fixture.cleanUp() }
        fixture.showArchiveScreen(Traits())
        let normal = await Self.loadedArchiveScreen(fixture.window)
        let normalLabels = Dictionary(uniqueKeysWithValues: ["Docs", "Notes.txt"].map { name in
            (name, Self.row(normal, name)?.label)
        })

        let edit = try #require(Self.editButton(in: fixture.window), "No Edit button")
        edit.sendActions(for: .touchUpInside)
        #expect(await Self.eventually { Self.element(Self.elements(in: fixture.window), labeled: AppLocalization.string("Extract")) != nil },
                "Edit mode shows no Extract button: \(Self.elements(in: fixture.window))")

        _ = await Self.eventually { Self.element(Self.elements(in: fixture.window), labeled: AppLocalization.string("Done")) != nil }
        let elements = Self.elements(in: fixture.window)
        #expect(Self.element(elements, labeled: AppLocalization.string("Done"))?.isButton == true, "No Done button in \(elements)")
        #expect(Self.element(elements, labeled: AppLocalization.string("Extract"))?.isButton == true)
        #expect(elements.filter(\.isButton).filter(Self.isUnlabeled).isEmpty,
                "Buttons without a label of their own: \(elements.filter(\.isButton).filter(Self.isUnlabeled))")

        // Each row is read as one element, with the label it has outside Edit mode, and its
        // symbols are not read on their own: the folder is not “Move”, the chevron not
        // “Forward” (D-123, corrected 2026-12-15).
        for name in ["Docs", "Notes.txt"] {
            let parts = elements.filter { $0.label.contains(name) }
            #expect(parts.count == 1 && parts[0].label.contains(","),
                    "“\(name)” is read in pieces in Edit mode: \(elements)")
            #expect(parts.first?.label == normalLabels[name] ?? nil,
                    "“\(name)” is not labeled as outside Edit mode: \(parts) vs \(String(describing: normalLabels[name]))")
            #expect(parts.first?.traits.contains(.selected) == false, "“\(name)” is read as checked before it was checked")
        }
        let symbols = elements.filter { ["Move", "Forward", "Plain Text"].contains($0.label) }
        #expect(symbols.isEmpty, "Decorative symbols read on their own in Edit mode: \(symbols)")

        // A double tap checks the row; VoiceOver then reads it as selected.
        let notes = try #require(Self.row(elements, "Notes.txt"))
        let activated = notes.object.accessibilityActivate()
        let checked = await Self.eventually {
            Self.row(Self.elements(in: fixture.window), "Notes.txt")?.traits.contains(.selected) == true
        }
        #expect(checked, "A checked row is not read as selected (activated: \(activated)): \(Self.elements(in: fixture.window))")
        // The bar follows the selection on a later update.
        let extractEnabled = await Self.eventually {
            Self.element(Self.elements(in: fixture.window), labeled: AppLocalization.string("Extract"))?
                .traits.contains(.notEnabled) == false
        }
        #expect(extractEnabled, "Extract is missing or stays dimmed with a row checked: \(Self.elements(in: fixture.window).map { "\($0) \($0.traits.rawValue)" })")

        // A second double tap unchecks it.
        let checkedRow = try #require(Self.row(Self.elements(in: fixture.window), "Notes.txt"))
        _ = checkedRow.object.accessibilityActivate()
        let unchecked = await Self.eventually {
            Self.row(Self.elements(in: fixture.window), "Notes.txt")?.traits.contains(.selected) == false
        }
        #expect(unchecked, "A second double tap did not uncheck the row: \(Self.elements(in: fixture.window))")
    }

    /// The bar's Edit button, as UIKit draws it.
    static func editButton(in window: UIWindow) -> UIControl? {
        func find(_ view: UIView) -> UIControl? {
            if let control = view as? UIControl, control.accessibilityLabel == AppLocalization.string("Edit") { return control }
            for subview in view.subviews { if let found = find(subview) { return found } }
            return nil
        }
        return find(window)
    }

    @Test("Settings' rows and Close have labels VoiceOver reads")
    func settingsLabels() async throws {
        let fixture = try await OpenArchive(size: Self.iPhone)
        defer { fixture.cleanUp() }
        Traits().apply(to: fixture.window)
        fixture.window.rootViewController = UIViewController()
        fixture.window.isHidden = false

        fixture.presenter.showSettings(model: fixture.model)
        let ready = await Self.eventually {
            Self.visibleElements(in: fixture.window).contains { $0.label.contains(AppLocalization.string("Compression")) }
        }
        try #require(ready, "Settings did not appear: \(Self.visibleElements(in: fixture.window))")

        let elements = Self.visibleElements(in: fixture.window)
        #expect(Self.element(elements, labeled: AppLocalization.string("Close"))?.isButton == true, "No Close button in \(elements)")
        for title in ["View Options", "Compression", "Allowed Folders", "System Options"] {
            let row = elements.first { $0.label.contains(AppLocalization.string(String.LocalizationValue(title))) }
            #expect(row?.isButton == true, "No “\(title)” button in \(elements)")
        }
        let compression = elements.first { $0.label.contains(AppLocalization.string("Compression")) }
        #expect(compression?.label.contains(fixture.model.profiles.defaultProfile.name) == true,
                "The Compression row reads the default profile: “\(compression?.label ?? "")”")
        #expect(elements.filter(\.isButton).filter(Self.isUnlabeled).isEmpty,
                "Buttons without a label of their own: \(elements.filter(\.isButton).filter(Self.isUnlabeled))")
    }

    // MARK: - Dynamic Type

    @Test("At every accessibility text size the archive screen keeps its rows and controls inside the window, without overlaps",
          arguments: accessibilitySizes)
    func archiveScreenAtAccessibilitySizes(size: UIContentSizeCategory) async throws {
        let fixture = try await OpenArchive(size: Self.iPhone)
        defer { fixture.cleanUp() }
        fixture.showArchiveScreen(Traits(size: size))

        let elements = await Self.loadedArchiveScreen(fixture.window)
        let bounds = fixture.window.bounds

        let notes = try #require(Self.row(elements, "Notes.txt"), "No row for Notes.txt in \(elements)")
        let docs = try #require(Self.row(elements, "Docs"), "No row for Docs in \(elements)")
        for control in ["Close", "Edit", "More", "Extract All"] {
            let element = try #require(Self.element(elements, labeled: AppLocalization.string(String.LocalizationValue(control))),
                                       "No “\(control)” at \(size.rawValue): \(elements)")
            #expect(bounds.contains(element.frame), "“\(control)” is outside the window at \(size.rawValue): \(element.frame)")
        }
        for row in [notes, docs] {
            #expect(row.frame.minX >= bounds.minX - 0.5 && row.frame.maxX <= bounds.maxX + 0.5,
                    "A row is wider than the window at \(size.rawValue): \(row)")
        }
        #expect(!notes.frame.intersects(docs.frame.insetBy(dx: 0, dy: 1)), "Rows overlap at \(size.rawValue): \(docs), \(notes)")
        let more = try #require(Self.element(elements, labeled: AppLocalization.string("More")))
        let extractAll = try #require(Self.element(elements, labeled: AppLocalization.string("Extract All")))
        #expect(!more.frame.intersects(extractAll.frame), "More and Extract All overlap at \(size.rawValue)")
    }

    @Test("Rows grow with the text size")
    func rowsFollowDynamicType() async throws {
        var heights: [CGFloat] = []
        for size in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
            let fixture = try await OpenArchive(size: Self.iPhone)
            fixture.showArchiveScreen(Traits(size: size))
            let elements = await Self.loadedArchiveScreen(fixture.window)
            heights.append(try #require(Self.row(elements, "Notes.txt")?.frame.height, "No row at \(size.rawValue): \(elements)"))
            fixture.cleanUp()
        }
        #expect(heights[1] > heights[0] * 1.5, "Row heights at Large and AX5: \(heights)")
    }

    @Test("At the largest text size Settings keeps its rows inside the sheet", arguments: [iPhone, iPhoneLandscape])
    func settingsAtLargestSize(windowSize: CGSize) async throws {
        let fixture = try await OpenArchive(size: windowSize)
        defer { fixture.cleanUp() }
        Traits(size: .accessibilityExtraExtraExtraLarge).apply(to: fixture.window)
        fixture.window.rootViewController = UIViewController()
        fixture.window.isHidden = false

        fixture.presenter.showSettings(model: fixture.model)
        let ready = await Self.eventually {
            Self.visibleElements(in: fixture.window).contains { $0.label.contains(AppLocalization.string("Compression")) }
        }
        try #require(ready, "Settings did not appear: \(Self.visibleElements(in: fixture.window))")
        try await Task.sleep(for: .milliseconds(600))

        let sheet = try #require(Self.topController(in: fixture.window)?.view)
        let sheetFrame = sheet.convert(sheet.bounds, to: fixture.window)
        let elements = Self.visibleElements(in: fixture.window)
        for element in elements where element.frame.height > 0 {
            #expect(element.frame.minX >= sheetFrame.minX - 0.5 && element.frame.maxX <= sheetFrame.maxX + 0.5,
                    "\(element) leaves the sheet \(sheetFrame.integral)")
        }
    }

    static func topController(in window: UIWindow) -> UIViewController? {
        var controller = window.rootViewController
        while let presented = controller?.presentedViewController { controller = presented }
        return controller
    }

    // MARK: - Right to left

    @Test("Right to left, the bars mirror: Close and More on the right, Edit and Extract All on the left")
    func rightToLeftMirrorsTheBars() async throws {
        for direction in [UITraitEnvironmentLayoutDirection.leftToRight, .rightToLeft] {
            let fixture = try await OpenArchive(size: Self.iPhone)
            fixture.showArchiveScreen(Traits(direction: direction))
            let elements = await Self.loadedArchiveScreen(fixture.window)
            let mid = fixture.window.bounds.midX
            let close = try #require(Self.element(elements, labeled: AppLocalization.string("Close")), "\(elements)")
            let edit = try #require(Self.element(elements, labeled: AppLocalization.string("Edit")), "\(elements)")
            let more = try #require(Self.element(elements, labeled: AppLocalization.string("More")), "\(elements)")
            let extractAll = try #require(Self.element(elements, labeled: AppLocalization.string("Extract All")), "\(elements)")
            let rightToLeft = direction == .rightToLeft
            #expect((close.frame.midX > mid) == rightToLeft, "Close at \(close.frame), \(direction == .rightToLeft ? "RTL" : "LTR")")
            #expect((edit.frame.midX < mid) == rightToLeft, "Edit at \(edit.frame)")
            #expect((more.frame.midX > mid) == rightToLeft, "More at \(more.frame)")
            #expect((extractAll.frame.midX < mid) == rightToLeft, "Extract All at \(extractAll.frame)")
            fixture.cleanUp()
        }
    }

    @Test("Right to left, a row's name starts at the right, after its symbol")
    func rightToLeftRows() async throws {
        let fixture = try await OpenArchive(size: Self.iPhone)
        defer { fixture.cleanUp() }
        fixture.showArchiveScreen(Traits(direction: .rightToLeft))
        let elements = await Self.loadedArchiveScreen(fixture.window)
        let notes = try #require(Self.row(elements, "Notes.txt"), "\(elements)")

        // The name is drawn at the row's right: dark pixels of the text appear in the right
        // half of the row and its left end holds only the lock.
        let image = Self.render(fixture.window)
        let rightInk = Self.inkFraction(in: image, rect: CGRect(x: notes.frame.midX, y: notes.frame.minY,
                                                                 width: notes.frame.width / 2 - 60, height: notes.frame.height))
        let leftInk = Self.inkFraction(in: image, rect: CGRect(x: notes.frame.minX + 60, y: notes.frame.minY,
                                                                width: notes.frame.width / 2 - 60, height: notes.frame.height))
        #expect(rightInk > leftInk, "Text right \(rightInk), left \(leftInk)")
    }

    // MARK: - Dark appearance

    @Test("In the dark appearance the archive screen is dark and its text stays legible", arguments: [UIUserInterfaceStyle.light, .dark])
    func appearance(style: UIUserInterfaceStyle) async throws {
        let fixture = try await OpenArchive(size: Self.iPhone)
        defer { fixture.cleanUp() }
        fixture.showArchiveScreen(Traits(style: style))
        let elements = await Self.loadedArchiveScreen(fixture.window)
        let notes = try #require(Self.row(elements, "Notes.txt"), "\(elements)")
        let image = Self.render(fixture.window)

        // The empty part of the list, under the last row.
        let below = CGRect(x: 40, y: notes.frame.maxY + 120, width: fixture.window.bounds.width - 80, height: 40)
        let background = Self.meanLuminance(in: image, rect: below)
        if style == .dark {
            #expect(background < 0.2, "The list's background is not dark: \(background)")
        } else {
            #expect(background > 0.8, "The list's background is not light: \(background)")
        }
        // The row's name contrasts with the row: its darkest and brightest pixels are far apart.
        let (low, high) = Self.luminanceRange(in: image, rect: notes.frame.insetBy(dx: 56, dy: 6))
        #expect(high - low > 0.5, "The row's text does not contrast with its background (\(low)–\(high)) in \(style == .dark ? "dark" : "light")")
    }

    // MARK: - Turning and the iPad's narrower windows with a sheet open

    @Test("With Settings open, the window turning or narrowing keeps the sheet and its rows inside the window",
          arguments: [
            [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402), CGSize(width: 402, height: 874)],
            [CGSize(width: 1210, height: 834), CGSize(width: 834, height: 1210), CGSize(width: 507, height: 834),
             CGSize(width: 375, height: 834), CGSize(width: 1210, height: 834)]
          ])
    func settingsSurvivesResizing(sizes: [CGSize]) async throws {
        let fixture = try await OpenArchive(size: sizes[0])
        defer { fixture.cleanUp() }
        Traits().apply(to: fixture.window)
        fixture.showArchiveScreen(Traits())
        _ = await Self.loadedArchiveScreen(fixture.window)
        fixture.presenter.showSettings(model: fixture.model)
        try #require(await Self.eventually {
            Self.visibleElements(in: fixture.window).contains { $0.label.contains(AppLocalization.string("Compression")) }
        }, "Settings did not appear")
        let settings = try #require(Self.topController(in: fixture.window))

        for size in sizes {
            fixture.window.frame = CGRect(origin: .zero, size: size)
            // A third of an iPad, or a turned iPhone, is compact.
            fixture.window.traitOverrides.horizontalSizeClass = size.width < 700 ? .compact : .regular
            fixture.window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(600))

            #expect(Self.topController(in: fixture.window) === settings, "Settings closed at \(size)")
            let sheetFrame = settings.view.convert(settings.view.bounds, to: fixture.window)
            #expect(fixture.window.bounds.insetBy(dx: -0.5, dy: -0.5).contains(sheetFrame),
                    "The sheet \(sheetFrame.integral) leaves the window \(size)")
            let elements = Self.visibleElements(in: fixture.window)
            let close = Self.element(elements, labeled: AppLocalization.string("Close"))
            #expect(close.map { fixture.window.bounds.contains($0.frame) } == true, "Close is not reachable at \(size): \(String(describing: close))")
            for title in ["View Options", "Compression"] {
                let row = elements.first { $0.label.contains(AppLocalization.string(String.LocalizationValue(title))) }
                #expect(row.map { sheetFrame.insetBy(dx: -0.5, dy: -0.5).contains($0.frame) } == true,
                        "“\(title)” is not inside the sheet at \(size): \(String(describing: row)), sheet \(sheetFrame.integral)")
            }
        }
    }

    // MARK: - Pixels

    static func render(_ window: UIWindow) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    /// The relative luminance of every pixel of `rect`.
    static func luminances(in image: UIImage, rect: CGRect) -> [CGFloat] {
        guard let source = image.cgImage else { return [] }
        let clipped = rect.intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height)).integral
        guard !clipped.isEmpty, let cropped = source.cropping(to: clipped) else { return [] }
        let width = cropped.width, height = cropped.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        return stride(from: 0, to: bytes.count, by: 4).map { (index: Int) -> CGFloat in
            let red = 0.2126 * CGFloat(bytes[index])
            let green = 0.7152 * CGFloat(bytes[index + 1])
            let blue = 0.0722 * CGFloat(bytes[index + 2])
            return (red + green + blue) / 255
        }
    }

    static func meanLuminance(in image: UIImage, rect: CGRect) -> CGFloat {
        let values = luminances(in: image, rect: rect)
        return values.isEmpty ? -1 : values.reduce(0, +) / CGFloat(values.count)
    }

    static func luminanceRange(in image: UIImage, rect: CGRect) -> (CGFloat, CGFloat) {
        let values = luminances(in: image, rect: rect)
        return (values.min() ?? 0, values.max() ?? 0)
    }

    /// The share of pixels of `rect` that differ from its median by more than a quarter: text
    /// and symbols over a plain background.
    static func inkFraction(in image: UIImage, rect: CGRect) -> CGFloat {
        let values = luminances(in: image, rect: rect).sorted()
        guard !values.isEmpty else { return 0 }
        let median = values[values.count / 2]
        return CGFloat(values.filter { abs($0 - median) > 0.25 }.count) / CGFloat(values.count)
    }
}
#endif
