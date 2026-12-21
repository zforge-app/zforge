//
//  ZforgeUITests.swift
//  ZforgeUITests
//
//  Created by Felipe Libório on 12/07/26.
//

import XCTest
import AppKit

final class ZforgeUITests: XCTestCase {

    @MainActor
    private func waitForSelected(_ element: XCUIElement) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "selected == true"), object: element
        )], timeout: 3) == .completed
    }

    /// Real menu bar, Option alternate, ⌃⌥⌘N/⇧⌘N delivery and inline editor in
    /// List. Parity across the four modes is covered offscreen by
    /// `FolderWithSelectionFlowTests` and `FolderWithSelectionTests`.
    @MainActor
    func testNewFolderWithSelectionMenuAndShortcutInListMode() throws {
        let mode = "list"
        do {
            for activation in ["shortcut", "menu"] {
                let app = XCUIApplication()
                app.launchArguments = ["--ui-archive-drag-fixtures", "--ui-window-width", "1100",
                    "--ui-view-mode", mode, "-appLanguagePreference", "english", "-ApplePersistenceIgnoreState", "YES"]
                addTeardownBlock { app.terminate() }
                launchWithBrowserWindow(app)
                defer { app.terminate() }
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.75)).click()

                let local = app.descendants(matching: .any).matching(identifier: "browser-item-Local.txt").firstMatch.staticTexts["Local.txt"].firstMatch
                let archive = app.descendants(matching: .any).matching(identifier: "browser-item-Sample.zip").firstMatch.staticTexts["Sample.zip"].firstMatch
                XCTAssertTrue(local.waitForExistence(timeout: 8), mode)
                let localCell = app.descendants(matching: .any).matching(identifier: "browser-item-Local.txt").firstMatch
                let archiveCell = app.descendants(matching: .any).matching(identifier: "browser-item-Sample.zip").firstMatch
                local.click()
                XCTAssertTrue(waitForSelected(localCell), mode)
                XCUIElement.perform(withKeyModifiers: .command) {
                    archive.click()
                    XCTAssertTrue(waitForSelected(archiveCell), mode)
                }
                XCTAssertTrue(localCell.isSelected, mode)

                if activation == "menu" {
                    XCUIElement.perform(withKeyModifiers: .option) {
                        app.menuBars.menuBarItems["File"].click()
                        let action = app.menuItems["New Folder with Selection"]
                        XCTAssertTrue(action.isEnabled, mode)
                        let enabledMenu = XCTAttachment(screenshot: app.screenshot())
                        enabledMenu.name = "Enabled selection alternate - \(mode)"
                        enabledMenu.lifetime = .keepAlways
                        add(enabledMenu)
                        action.hover()
                        app.typeKey(.return, modifierFlags: .option)
                    }
                } else {
                    app.typeKey("n", modifierFlags: [.control, .option, .command])
                }

                let editor = app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH %@", "rename-field-")).firstMatch
                XCTAssertTrue(editor.waitForExistence(timeout: 8), app.debugDescription)
                XCTAssertEqual(editor.value as? String, "untitled folder", mode)
                editor.typeText("Grouped Items")
                app.typeKey(.return, modifierFlags: [])
                let folder = app.descendants(matching: .any).matching(identifier: "browser-item-Grouped Items").firstMatch.staticTexts["Grouped Items"].firstMatch
                XCTAssertTrue(folder.waitForExistence(timeout: 8), app.debugDescription)
                folder.doubleClick()
                XCTAssertTrue(app.windows["Grouped Items"].firstMatch.waitForExistence(timeout: 8), mode)
                XCTAssertTrue(local.waitForExistence(timeout: 8), mode)
                XCTAssertTrue(archive.waitForExistence(timeout: 8), mode)
                app.buttons["Back"].firstMatch.click()
                XCTAssertTrue(folder.waitForExistence(timeout: 8), mode)
                XCTAssertFalse(local.exists, "Grouped file must be removed from its original folder in \(mode)")
                XCTAssertFalse(archive.exists, "Grouped archive must be removed from its original folder in \(mode)")
                app.typeKey("n", modifierFlags: [.shift, .command])
                XCTAssertTrue(editor.waitForExistence(timeout: 8), "The original New Folder shortcut must still work in \(mode)")
                app.typeKey(.escape, modifierFlags: [])
            }
        }
    }

    /// Real Option alternation in the menu bar, in List. The native alternate
    /// pairing is characterized by `FileMenuCommandTests` and the disabled state
    /// without a selection in every mode by `FolderWithSelectionFlowTests`.
    @MainActor
    func testFolderSelectionMenuAlternatesWithOptionInListMode() throws {
        let mode = "list"
        do {
            let app = XCUIApplication()
            app.launchArguments = ["--ui-archive-drag-fixtures", "--ui-window-width", "1100",
                "--ui-view-mode", mode, "-appLanguagePreference", "english", "-ApplePersistenceIgnoreState", "YES"]
            addTeardownBlock { app.terminate() }
            launchWithBrowserWindow(app)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.75)).click()
            let selectedCells = app.descendants(matching: .any).matching(NSPredicate(
                format: "identifier BEGINSWITH %@ AND selected == true", "browser-item-"
            ))
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "count == 0"), object: selectedCells
            )], timeout: 3), .completed, mode)
            app.menuBars.menuBarItems["File"].click()
            XCTAssertTrue(app.menuItems["New Folder"].exists, mode)
            let normal = XCTAttachment(screenshot: app.screenshot())
            normal.name = "File menu without Option - \(mode)"
            normal.lifetime = .keepAlways
            add(normal)
            XCUIElement.perform(withKeyModifiers: .option) {
                let alternate = app.menuItems["New Folder with Selection"]
                XCTAssertTrue(alternate.exists, mode)
                XCTAssertFalse(alternate.isEnabled, mode)
                let capture = XCTAttachment(screenshot: app.screenshot())
                capture.name = "File menu with Option - \(mode)"
                capture.lifetime = .keepAlways
                add(capture)
            }
            let released = XCTAttachment(screenshot: app.screenshot())
            released.name = "File menu after releasing Option - \(mode)"
            released.lifetime = .keepAlways
            add(released)
            app.terminate()
        }
    }

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testViewModeIsPerWindowAndLastClosedWindowRestoresIt() throws {
        // Per-mode parity of window isolation and of both close orders lives in
        // WindowViewModeTests; this keeps the real shortcut, toolbar, close, Quit
        // and relaunch path for one representative sequence.
        let app = XCUIApplication()
        app.launchEnvironment["ZFORGE_UI_PREFERENCES_SUITE"] = "ZforgeTestSuite.ZforgeViewRelaunch-\(UUID().uuidString)"
        app.launchArguments = [
            "--ui-fixtures", "--ui-window-width", "1100", "--ui-view-mode", "icons",
            "-appLanguagePreference", "english"
        ]
        launchWithBrowserWindow(app)
        app.activate()
        defer { app.terminate() }
        let content = { (mode: String) in
            app.descendants(matching: .any).matching(identifier: "browser-mode-\(mode)")
        }
        XCTAssertTrue(content("icons").firstMatch.waitForExistence(timeout: 5))
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(content("list").firstMatch.waitForExistence(timeout: 5))
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(content("icons").firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.windows.count, 2)
        XCTAssertEqual(content("list").count, 1)

        // Commands target the focused scene and leave the first window in List.
        for (key, mode) in [("3", "columns"), ("4", "gallery"), ("1", "icons")] {
            app.typeKey(key, modifierFlags: .command)
            XCTAssertTrue(content(mode).firstMatch.waitForExistence(timeout: 5))
            XCTAssertEqual(content("list").count, 1)
        }
        // Exercise the toolbar binding in the window that is still in Icons.
        let iconsWindow = app.windows.containing(.any, identifier: "browser-mode-icons").firstMatch
        let gallery = iconsWindow.descendants(matching: .any)["view-mode-gallery"]
        XCTAssertTrue(gallery.exists)
        gallery.click()
        XCTAssertTrue(content("gallery").firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(content("list").count, 1)
        XCTAssertEqual(content("icons").count, 0)

        // Close the most recently changed window first: the last window closed,
        // not the latest change, supplies the next mode.
        let listWindow = app.windows.containing(.any, identifier: "browser-mode-list").firstMatch
        let galleryWindow = app.windows.containing(.any, identifier: "browser-mode-gallery").firstMatch
        galleryWindow.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(listWindow.exists)
        listWindow.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(app.windows.firstMatch.waitForNonExistence(timeout: 5))
        // Opening again in the same process must also use the saved mode.
        app.typeKey("n", modifierFlags: .command)
        let restored = app.descendants(matching: .any)["browser-mode-list"].firstMatch
        XCTAssertTrue(restored.waitForExistence(timeout: 5))
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
        app.launchArguments = ["--ui-fixtures", "--ui-window-width", "1100",
            "-appLanguagePreference", "english"]
        launchWithBrowserWindow(app)
        XCTAssertTrue(restored.waitForExistence(timeout: 5), "Relaunch must restore list")
    }

    /// Real File menu presentation and the Open With submenu in List. Order
    /// and alternates of the native menu are characterized by `FileMenuCommandTests`,
    /// which also covers availability for every mode.
    @MainActor
    func testFileOpenPrecedesOpenWithAndTracksSelectionInListMode() throws {
        let mode = "list"
        do {
            let app = XCUIApplication()
            app.launchArguments = [
                "--ui-fixtures", "--ui-window-width", "1100", "--ui-view-mode", mode,
                "-appLanguagePreference", "english"
            ]
            launchWithBrowserWindow(app)
            defer { app.terminate() }

            let welcome = app.descendants(matching: .any)
                .matching(identifier: "browser-item-Welcome.txt").firstMatch
                .staticTexts["Welcome.txt"].firstMatch
            let another = app.descendants(matching: .any)
                .matching(identifier: "browser-item-Another.txt").firstMatch
                .staticTexts["Another.txt"].firstMatch
            XCTAssertTrue(welcome.waitForExistence(timeout: 5), mode)
            XCTAssertTrue(another.exists, mode)

            // Establish the empty-selection precondition by clicking the background.
            let content = app.descendants(matching: .any)["browser-mode-\(mode)"].firstMatch
            let area = content.frame
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                dx: area.minX - window.frame.minX + area.width * 0.2,
                dy: area.minY - window.frame.minY + area.height * 0.8
            )).click()
            let emptyMenu = openFileMenu(in: app)
            assertOpenPrecedesOpenWith(in: emptyMenu, open: "Open", openWith: "Open With", context: mode)
            XCTAssertFalse(emptyMenu.menuItems["Open"].isEnabled, "Empty selection: \(mode)")
            assertOpenWithAvailability(in: emptyMenu, app: app, enabled: false, context: "Empty selection: \(mode)")
            app.typeKey(.escape, modifierFlags: [])

            welcome.click()
            let selectedMenu = openFileMenu(in: app)
            XCTAssertTrue(selectedMenu.menuItems["Open"].isEnabled, "Single selection: \(mode)")
            assertOpenWithAvailability(in: selectedMenu, app: app, enabled: true, context: "Single selection: \(mode)")
            app.typeKey(.escape, modifierFlags: [])

            XCUIElement.perform(withKeyModifiers: [.command]) { another.click() }
            let multipleMenu = openFileMenu(in: app)
            XCTAssertTrue(multipleMenu.menuItems["Open"].isEnabled, "Multiple selection: \(mode)")
            assertOpenWithAvailability(in: multipleMenu, app: app, enabled: true, context: "Multiple selection: \(mode)")
            assertOpenPrecedesOpenWith(in: multipleMenu, open: "Open", openWith: "Open With", context: mode)
            _ = openFileMenu(in: app)
            let capture = XCTAttachment(screenshot: app.screenshot())
            capture.name = "File menu Open With multiple selection: \(mode)"
            capture.lifetime = .keepAlways
            add(capture)
            app.typeKey(.escape, modifierFlags: [])
        }
    }

    /// Real File ▸ Open click in Columns, whose Command-click selection does not
    /// expand the container. Navigation in every mode is covered offscreen by
    /// `FileMenuCommandTests`.
    @MainActor
    func testFileOpenNavigatesSelectedFolderAndArchiveInColumnsMode() throws {
        let mode = "columns"
        do {
            let app = XCUIApplication()
            app.launchArguments = [
                "--ui-archive-drag-fixtures", "--ui-window-width", "1100", "--ui-view-mode", mode,
                "-appLanguagePreference", "english"
            ]
            launchWithBrowserWindow(app)
            defer { app.terminate() }
            let folder = app.descendants(matching: .any)
                .matching(identifier: "browser-item-Dropped").firstMatch
                .staticTexts["Dropped"].firstMatch
            XCTAssertTrue(folder.waitForExistence(timeout: 8), mode)
            // The window shows Recents until its fixture folder opens; read the title once
            // the fixture's rows are listed (it was read before, racing the fixture setup).
            let initialTitle = app.windows.firstMatch.title
            // Command-click selects a container without expanding it in Columns.
            // Navigation below therefore has to come from the File command.
            XCUIElement.perform(withKeyModifiers: [.command]) { folder.click() }
            XCTAssertEqual(app.windows.firstMatch.title, initialTitle, mode)
            let folderMenu = openFileMenu(in: app)
            XCTAssertTrue(folderMenu.menuItems["Open"].isEnabled, mode)
            assertOpenWithAvailability(in: folderMenu, app: app, enabled: false, context: mode)
            // Left Arrow left the app menu open (the keyboard was at the menu bar level). Close it and
            // wait until no menu is open, as the List-mode test does before its next menu command;
            // clicking File ▸ Open while the app menu was still switching raced XCTest's traversal.
            app.typeKey(.escape, modifierFlags: [])
            let openMenuBarItem = app.menuBars.menuBarItems.matching(NSPredicate(format: "selected == true")).firstMatch
            XCTAssertTrue(openMenuBarItem.waitForNonExistence(timeout: 5), "A menu is still open: \(mode)")
            folderMenu.menuItems["Open"].click()
            XCTAssertTrue(app.windows["Dropped"].firstMatch.waitForExistence(timeout: 8), mode)

            app.buttons["Back"].firstMatch.click()
            XCTAssertTrue(app.windows[initialTitle].firstMatch.waitForExistence(timeout: 8), mode)
            let archive = app.descendants(matching: .any)
                .matching(identifier: "browser-item-Sample.zip").firstMatch
                .staticTexts["Sample.zip"].firstMatch
            XCTAssertTrue(archive.waitForExistence(timeout: 8), mode)
            XCUIElement.perform(withKeyModifiers: [.command]) { archive.click() }
            XCTAssertEqual(app.windows.firstMatch.title, initialTitle, mode)
            let archiveMenu = openFileMenu(in: app)
            XCTAssertTrue(archiveMenu.menuItems["Open"].isEnabled, mode)
            archiveMenu.menuItems["Open"].click()
            XCTAssertTrue(app.windows["Sample.zip"].firstMatch.waitForExistence(timeout: 8), mode)
            XCTAssertTrue(app.descendants(matching: .any)
                .matching(identifier: "browser-item-Inside").firstMatch
                .staticTexts["Inside"].firstMatch.waitForExistence(timeout: 8), mode)
            let capture = XCTAttachment(screenshot: app.windows["Sample.zip"].firstMatch.screenshot())
            capture.name = "File Open navigated into archive: \(mode)"
            capture.lifetime = .keepAlways
            add(capture)
        }
    }

    @MainActor
    private func openFileMenu(in app: XCUIApplication) -> XCUIElement {
        app.activate()
        // AX exposes closed menus too; close any previous popup before presenting File.
        app.typeKey(.escape, modifierFlags: [])
        let file = app.menuBars.menuBarItems["File"].firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 2))
        file.click()
        let menu = file.menus.firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 2))
        XCTAssertTrue(menu.menuItems["New Zforge Window"].isHittable, "File menu must be visible")
        return menu
    }

    @MainActor
    private func assertOpenWithAvailability(in menu: XCUIElement, app: XCUIApplication, enabled: Bool, context: String) {
        // SwiftUI disables the submenu's actions, while its parent remains enabled in AX.
        menu.menuItems["Open With"].click()
        let other = menu.menuItems["Open With"].menus.firstMatch.menuItems["Other…"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 2), context)
        XCTAssertEqual(other.isEnabled, enabled, context)
        app.typeKey(.leftArrow, modifierFlags: [])
    }

    @MainActor
    private func assertOpenPrecedesOpenWith(
        in menu: XCUIElement, open: String, openWith: String, context: String
    ) {
        // Native menu items expose title rather than label. Direct children keep
        // the order check independent of dynamically populated submenus.
        let entries = menu.children(matching: .menuItem).allElementsBoundByAccessibilityElement.map(\.title)
        XCTAssertEqual(entries.filter { $0 == open }.count, 1, "Unique File Open: \(context), entries: \(entries)")
        XCTAssertEqual(entries.filter { $0 == openWith }.count, 1, "Unique File Open With: \(context)")
        guard let openIndex = entries.firstIndex(of: open),
              let openWithIndex = entries.firstIndex(of: openWith) else {
            XCTFail("Missing File Open or Open With: \(context)")
            return
        }
        XCTAssertEqual(openIndex + 1, openWithIndex, "File Open must immediately precede Open With: \(context)")
    }

    @MainActor
    func testBlankAreaUsesMoreMenuInEveryView() throws {
        for mode in ["icons", "list", "columns", "gallery"] {
            let app = XCUIApplication()
            app.launchArguments = ["--ui-fixtures", "--ui-window-width", "1100", "--ui-view-mode", mode, "-appLanguagePreference", "english"]
            launchWithBrowserWindow(app)
            app.activate()
            // Preview titles can repeat the file name. Keep every interaction
            // on the actual browser cell when selection opens its preview.
            let file = app.descendants(matching: .any)
                .matching(identifier: "browser-item-Welcome.txt").firstMatch
                .staticTexts["Welcome.txt"].firstMatch
            XCTAssertTrue(file.waitForExistence(timeout: 5), mode)
            let content = app.descendants(matching: .any)["browser-mode-\(mode)"].firstMatch
            XCTAssertTrue(content.exists, mode)
            let area = content.frame
            let window = app.windows.firstMatch
            let popup = window.menus.firstMatch
            let blank = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                // Gallery's inspector inherits the mode identifier. Anchor the
                // empty strip to the actual cell's vertical position instead.
                dx: mode == "gallery" ? window.frame.width - 26 : area.minX - window.frame.minX + area.width * 0.2,
                dy: mode == "gallery" ? file.frame.midY - window.frame.minY : area.minY - window.frame.minY + area.height * 0.8
            ))
            let more = app.buttons["toolbar-more-menu"]
            XCTAssertTrue(more.exists, mode)
            let editTags = app.buttons["edit-tags-action"]
            for selected in [false, true] {
                if selected { file.click(); file.click() } else { blank.click() }
                // The menus' contents for every selection and mode are compared offscreen
                // (BrowserMenuParityTests); one mode keeps the real More button's parity.
                var expected: [String]?
                if mode == "list" {
                    more.click()
                    XCTAssertTrue(popup.menuItems["Open"].waitForExistence(timeout: 2), mode)
                    XCTAssertEqual(popup.menuItems["Open"].isEnabled, selected, mode)
                    expected = popup.menuItems.allElementsBoundByIndex.map { "\($0.label):\($0.isEnabled)" }
                    app.typeKey(.escape, modifierFlags: [])
                }
                blank.rightClick()
                XCTAssertTrue(popup.menuItems["Open"].waitForExistence(timeout: 2), "\(mode), selected: \(selected)")
                XCTAssertEqual(popup.menuItems["Open"].isEnabled, selected, "\(mode), selected: \(selected)")
                XCTAssertFalse(popup.menuItems["Open With"].exists, "A blank area must show the More menu, not an item's menu: \(mode)")
                // As in Finder's blank-area menu, New Folder comes first (ZF-85).
                XCTAssertEqual(popup.menuItems.element(boundBy: 0).title, "New Folder", "\(mode), selected: \(selected)")
                if let expected {
                    XCTAssertEqual(popup.menuItems.allElementsBoundByIndex.map { "\($0.label):\($0.isEnabled)" }, expected, mode)
                }
                app.typeKey(.escape, modifierFlags: [])
            }
            // The blank-area monitor must leave the item-specific menu intact, and right-clicking
            // the selected item must keep the selection the toolbar acts on.
            XCTAssertTrue(editTags.isEnabled, mode)
            file.rightClick()
            XCTAssertTrue(popup.menuItems["Open With"].waitForExistence(timeout: 2), mode)
            XCTAssertTrue(popup.menuItems["Edit Tags"].exists, mode)
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "quick-tag-")).count, 7, mode)
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(editTags.isEnabled, "Right-clicking the selected item must keep the selection in \(mode)")
            app.terminate()
        }
    }

    /// The frame of the frontmost ordinary window at a screen point (top-left origin,
    /// like XCUIElement frames), read from the window server.
    private func frontmostWindowFrame(at point: CGPoint) -> CGRect? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in windows where (info[kCGWindowLayer as String] as? Int) == 0 {
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { continue }
            if frame.contains(point) { return frame }
        }
        return nil
    }

    /// The Zforge under test (not an installed copy in /Applications).
    nonisolated private static func zforgeProcesses() -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: "io.libor.Zforge")
            .filter { $0.bundleURL?.path != "/Applications/Zforge.app" }
    }

    /// Zforge, launched by a request from Finder with no window open, quits after its work (ZF-114).
    private func waitForZforgeToQuit(file: StaticString = #filePath, line: UInt = #line) {
        let quit = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            Self.zforgeProcesses().allSatisfy(\.isTerminated)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [quit], timeout: 15), .completed, "Zforge quits after its windowless work",
                       file: file, line: line)
    }

    /// Normal-level windows of the Zforge under test that draw on screen (alpha above zero);
    /// the user's own Zforge in /Applications is not counted. A veiled launch window is still
    /// an accessibility window, so only the window server tells whether it shows (ZF-78).
    private func visibleZforgeWindowCount() -> Int {
        let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "io.libor.Zforge")
            .filter { $0.bundleURL?.path != "/Applications/Zforge.app" }.map(\.processIdentifier))
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.filter { info in
            (info[kCGWindowLayer as String] as? Int) == 0
                && pids.contains((info[kCGWindowOwnerPID as String] as? Int32) ?? -1)
                && ((info[kCGWindowAlpha as String] as? Double) ?? 1) > 0
        }.count
    }

    @MainActor
    private func launchWithBrowserWindow(_ app: XCUIApplication) {
        // Saved windows from a previous test must not cover the fixture or change
        // the initial window count required by the interaction scenarios.
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO"]
        app.launch(); app.activate()
        // macOS can restore an application with no browser window. Create the
        // fixture's window before looking for rows; this is test setup only.
        let browser = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browser-")).firstMatch
        if !browser.waitForExistence(timeout: 3) {
            // XCTest may not target synthesized keys when no window exists.
            // Establish the fixture's first window through its native menu.
            app.menuBars.menuBarItems["File"].click()
            app.menuItems["New Zforge Window"].click()
        }
        XCTAssertTrue(browser.waitForExistence(timeout: 8), app.debugDescription)
    }

    /// D-98: in Columns, clicking an archive stored inside an archive (within the preview limit)
    /// shows its contents in the next column of the same window, like a folder. The sessions,
    /// copies, limits and write-back are covered offscreen (`NestedArchiveTests`); only a real
    /// run proves that the click reaches the row inside the archive's column and that the
    /// window shows the new column without opening another window.
    @MainActor
    func testClickInnerArchiveInColumnsShowsItsContents() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-archive-drag-fixtures", "--ui-inner-archive-fixtures", "--ui-window-width", "1100",
                               "--ui-view-mode", "columns", "-appLanguagePreference", "english"]
        launchWithBrowserWindow(app)
        defer { app.terminate() }
        let archive = app.descendants(matching: .any).matching(identifier: "browser-item-Sample.zip").firstMatch
            .staticTexts["Sample.zip"].firstMatch
        XCTAssertTrue(archive.waitForExistence(timeout: 8))
        archive.click()
        let inner = app.descendants(matching: .any).matching(identifier: "browser-item-Inner.zip").firstMatch
            .staticTexts["Inner.zip"].firstMatch
        XCTAssertTrue(inner.waitForExistence(timeout: 8))
        inner.click()
        let payload = app.descendants(matching: .any).matching(identifier: "browser-item-InnerPayload.txt").firstMatch
        XCTAssertTrue(payload.waitForExistence(timeout: 8), app.debugDescription)
        let browsers = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browser-"))
        XCTAssertEqual(browsers.count, 1, "The archive inside the archive opens in the same window")
        XCTAssertTrue(app.windows["Inner.zip"].firstMatch.waitForExistence(timeout: 8), "The window shows where it is")
    }

    /// ZF-77 / D-95: an archive that launches Zforge (Finder double click, Open With) is shown
    /// in the launch window, as the root of its columns, and no second window opens. Only a
    /// real LaunchServices launch delivers the file as the launch event, after SwiftUI has
    /// created the launch window and while it is still settling; no offscreen layer
    /// reproduces that order. The root and history are covered by `InitialWindowLocationTests`.
    @MainActor
    func testArchiveThatLaunchesZforgeOpensInOneWindowAsColumnsRoot() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZforgeLaunchArchive-\(UUID().uuidString)", isDirectory: true)
        let payload = directory.appendingPathComponent("Payload", isDirectory: true)
        try FileManager.default.createDirectory(at: payload, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("readme".utf8).write(to: payload.appendingPathComponent("Readme.txt"))
        let archive = directory.appendingPathComponent("Launch.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", payload.path, archive.path]
        try ditto.run(); ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0)

        let app = XCUIApplication()
        // Open whether or not Zforge is the default app for ZIP on this Mac (ZF-78).
        app.launchArguments = ["--ui-view-mode", "columns", "--ui-finder-archive-opening", "open",
                               "-appLanguagePreference", "english",
                               "-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO"]
        app.open(archive)
        defer { app.terminate() }
        let window = app.windows["Launch.zip"].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10), app.debugDescription)
        let firstColumn = window.descendants(matching: .any).matching(identifier: "browser-column-0").firstMatch
        XCTAssertTrue(firstColumn.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(firstColumn.descendants(matching: .any).matching(identifier: "browser-item-Readme.txt").firstMatch
            .waitForExistence(timeout: 8), "The archive's items fill the first column: \(app.debugDescription)")
        XCTAssertFalse(window.buttons["Back"].firstMatch.isEnabled, "The window starts at the archive")
        // A second window would appear right after the first; give it the time the launch takes.
        let browsers = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browser-"))
        let second = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count > 1"), object: browsers)
        XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 3), .timedOut, "A second window opened: \(app.debugDescription)")
        XCTAssertEqual(browsers.count, 1)
        XCTAssertFalse(app.windows["Recents"].exists, "No launch window stays behind the archive")
    }

    /// ZF-78: an archive whose type Zforge opens by default, launching Zforge from Finder, asks
    /// whether to open or extract it; Extract with “Don’t ask again” asks for the folder once,
    /// extracts next to the archive and shows no browser window; the next archive is extracted
    /// without asking. Routing, the dialog's contents, passwords and conflicts are covered by
    /// `FinderArchiveOpeningTests`; only a LaunchServices launch delivers the file as Finder
    /// does, and the alert, the out-of-process folder panel and the hidden launch window are
    /// real window-server state.
    @MainActor
    func testArchiveOpenedFromFinderAsksAndExtractsWithoutWindow() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZforgeFinderExtract-\(UUID().uuidString)", isDirectory: true)
        let payload = directory.appendingPathComponent("Payload", isDirectory: true)
        try FileManager.default.createDirectory(at: payload, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("readme".utf8).write(to: payload.appendingPathComponent("Readme.txt"))
        // ARJ is a type Zforge opens by default unless another app claims it; the engine
        // recognizes the ZIP content by its signature.
        func archive(named name: String) throws -> URL {
            let url = directory.appendingPathComponent(name)
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-c", "-k", payload.path, url.path]
            try ditto.run(); ditto.waitUntilExit()
            XCTAssertEqual(ditto.terminationStatus, 0)
            return url
        }
        let first = try archive(named: "First.arj")
        let second = try archive(named: "Second.arj")
        let handler = NSWorkspace.shared.urlForApplication(toOpen: first).flatMap { Bundle(url: $0)?.bundleIdentifier }
        guard handler == "io.libor.Zforge" else {
            throw XCTSkip("Zforge is not the default app for ARJ on this Mac (\(handler ?? "none")).")
        }
        let zipProbe = directory.appendingPathComponent("Probe.zip")
        try FileManager.default.copyItem(at: first, to: zipProbe)
        let zipHandler = NSWorkspace.shared.urlForApplication(toOpen: zipProbe).flatMap { Bundle(url: $0)?.bundleIdentifier }
        guard zipHandler != "io.libor.Zforge" else {
            throw XCTSkip("Zforge is the default app for ZIP on this Mac; the last step needs another one.")
        }

        let app = XCUIApplication()
        // An instance left running by an earlier test would receive the archive with its
        // windows open; this scenario starts with Zforge closed.
        app.terminate()
        let leftovers = NSRunningApplication.runningApplications(withBundleIdentifier: "io.libor.Zforge")
            .filter { $0.bundleURL?.path != "/Applications/Zforge.app" }
        leftovers.forEach { $0.forceTerminate() }
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in leftovers.allSatisfy(\.isTerminated) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed, "Zforge is closed before the launch")
        app.launchArguments = ["--ui-finder-archive-opening", "ask", "-appLanguagePreference", "english",
                               "-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO"]
        app.open(first)
        defer { app.terminate() }
        let question = app.staticTexts["Open or extract “First.arj”?"]
        XCTAssertTrue(question.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(visibleZforgeWindowCount(), 0, "Nothing shows behind the question")
        app.checkBoxes["Don’t ask again"].click()
        app.buttons["Extract"].click()

        let access = app.dialogs["Allow Zforge to Access This Folder"]
        XCTAssertTrue(access.waitForExistence(timeout: 10), app.debugDescription)
        access.buttons["Open"].click()
        let firstOutput = directory.appendingPathComponent("First/Readme.txt")
        let extracted = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            FileManager.default.fileExists(atPath: firstOutput.path) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [extracted], timeout: 15), .completed)
        XCTAssertEqual(try String(contentsOf: firstOutput, encoding: .utf8), "readme")
        XCTAssertEqual(visibleZforgeWindowCount(), 0, "Extracting shows no browser window")
        // The archive launched Zforge and no window is open: it quits once done (ZF-114).
        let bundleURL = try XCTUnwrap(Self.zforgeProcesses().first?.bundleURL)
        waitForZforgeToQuit()

        // The saved choice extracts the next archive without asking; the folder is granted.
        // LaunchServices launches Zforge for it, as from Finder, and it quits again after it.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        let handedOver = expectation(description: "LaunchServices hands the archive to Zforge")
        NSWorkspace.shared.open([second], withApplicationAt: bundleURL, configuration: configuration) { _, error in
            XCTAssertNil(error)
            handedOver.fulfill()
        }
        wait(for: [handedOver], timeout: 10)
        let secondOutput = directory.appendingPathComponent("Second/Readme.txt")
        let extractedAgain = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            FileManager.default.fileExists(atPath: secondOutput.path) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [extractedAgain], timeout: 15), .completed)
        XCTAssertFalse(app.staticTexts["Open or extract “Second.arj”?"].exists)
        XCTAssertEqual(visibleZforgeWindowCount(), 0)
        waitForZforgeToQuit()

        // An archive Zforge only opens (ZIP's default app is another one, or Open With) gets
        // one window of its own, and SwiftUI adds no other.
        let zip = directory.appendingPathComponent("Third.zip")
        try FileManager.default.copyItem(at: first, to: zip)
        let opened = expectation(description: "LaunchServices hands the ZIP to Zforge")
        NSWorkspace.shared.open([zip], withApplicationAt: bundleURL, configuration: configuration) { _, error in
            XCTAssertNil(error)
            opened.fulfill()
        }
        wait(for: [opened], timeout: 10)
        XCTAssertTrue(app.windows["Third.zip"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.windows["Third.zip"].descendants(matching: .any).matching(identifier: "browser-item-Readme.txt")
            .firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(visibleZforgeWindowCount(), 1, "Only the archive's window opens")
    }

    /// Real Option-drag inside an archive in Columns, with Escape and Return in the
    /// native confirmation. Per-mode reveal, duplicate counts, history and the move
    /// variants are characterized offscreen by `ArchiveDragDropTests`.
    @MainActor
    func testArchiveInternalCopyConfirmationKeepsHistoryAndAncestorColumns() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-archive-drag-fixtures", "--ui-archive-navigation-fixtures",
            "--ui-window-width", "1300", "--ui-view-mode", "columns", "-appLanguagePreference", "english"]
        launchWithBrowserWindow(app)
        let initialTitle = app.windows.firstMatch.title
        for name in ["Sample.zip", "Inside", "Deep"] {
            let label = app.descendants(matching: .any).matching(identifier: "browser-item-\(name)").firstMatch.staticTexts[name].firstMatch
            XCTAssertTrue(label.waitForExistence(timeout: 8), app.debugDescription)
            label.click()
        }
        XCTAssertTrue(app.windows["Deep"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        let payload = app.descendants(matching: .any).matching(identifier: "browser-item-DeepPayload.txt").firstMatch.staticTexts["DeepPayload.txt"].firstMatch
        let leaf = app.descendants(matching: .any).matching(identifier: "browser-item-Leaf").firstMatch.staticTexts["Leaf"].firstMatch
        XCTAssertTrue(payload.waitForExistence(timeout: 8)); XCTAssertTrue(leaf.exists)
        let copies = app.descendants(matching: .any).matching(identifier: "browser-item-DeepPayload.txt")
        // Escape cancels the confirmation: the archive and the view stay unchanged.
        XCUIElement.perform(withKeyModifiers: [.option]) { payload.dragAndDrop(onto: leaf) }
        XCTAssertTrue(app.staticTexts["Modify the Original Archive?"].firstMatch.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
            object: app.staticTexts["Modify the Original Archive?"].firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed, app.debugDescription)
        XCTAssertTrue(app.windows["Deep"].firstMatch.exists, app.debugDescription)
        XCTAssertTrue(payload.exists)
        XCTAssertEqual(copies.count, 1, app.debugDescription)
        // Return confirms the copy.
        XCUIElement.perform(withKeyModifiers: [.option]) { payload.dragAndDrop(onto: leaf) }
        XCTAssertTrue(app.staticTexts["Modify the Original Archive?"].firstMatch.waitForExistence(timeout: 5))
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.windows["Leaf"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        let duplicate = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 2"), object: copies)
        XCTAssertEqual(XCTWaiter.wait(for: [duplicate], timeout: 8), .completed, app.debugDescription)
        for (index, name) in ["Sample.zip", "Inside", "Deep", "Leaf", "DeepPayload.txt"].enumerated() {
            let column = app.descendants(matching: .any).matching(identifier: "browser-column-\(index)").firstMatch
            XCTAssertTrue(column.staticTexts[name].firstMatch.exists, "Missing ancestor \(name): \(app.debugDescription)")
        }
        let capture = XCTAttachment(screenshot: app.screenshot()); capture.name = "Mutation hierarchy columns"; capture.lifetime = .keepAlways; add(capture)
        for title in ["Deep", "Inside", "Sample.zip", initialTitle] {
            app.buttons["Back"].firstMatch.click()
            XCTAssertTrue(app.windows[title].firstMatch.waitForExistence(timeout: 8), "Back skipped \(title): \(app.debugDescription)")
        }
        app.buttons["Forward"].firstMatch.click()
        XCTAssertTrue(app.windows["Sample.zip"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
    }

    /// Real archive drag from Icons onto a sidebar folder. The copy semantics in
    /// every mode are characterized offscreen by `ArchiveDragDropTests`.
    @MainActor
    func testArchiveDragCopiesIntoSidebarFolder() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-archive-drag-fixtures", "--ui-window-width", "1100",
            "--ui-view-mode", "icons", "-appLanguagePreference", "english"]
        launchWithBrowserWindow(app)
        app.activate()
        let archive = app.staticTexts["Sample.zip"].firstMatch
        XCTAssertTrue(archive.waitForExistence(timeout: 8), app.debugDescription)
        archive.doubleClick()
        let inside = app.staticTexts["Inside"].firstMatch
        XCTAssertTrue(inside.waitForExistence(timeout: 5))
        inside.doubleClick()
        let payload = app.descendants(matching: .any).matching(identifier: "browser-item-Payload.txt").firstMatch.staticTexts["Payload.txt"].firstMatch
        XCTAssertTrue(payload.waitForExistence(timeout: 5))
        let destination = app.descendants(matching: .any).matching(identifier: "sidebar-fixture-drop").firstMatch
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        payload.dragAndDrop(onto: destination)
        let picture = XCTAttachment(screenshot: app.screenshot()); picture.name = "Archive copy icons"; picture.lifetime = .keepAlways; add(picture)
        destination.click()
        XCTAssertTrue(app.windows["Dropped"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "browser-item-Payload.txt").firstMatch.waitForExistence(timeout: 8), app.debugDescription)
    }

    @MainActor
    func testArchiveCopyIntoAnotherZforgeWindow() throws {
        let app = XCUIApplication()
        // Side by side: the source window at the leading edge, the new one at the trailing
        // edge, so neither covers the other's rows (D-70).
        app.launchArguments = ["--ui-archive-drag-fixtures", "--ui-window-width", "780", "--ui-window-side-by-side",
            "--ui-view-mode", "list", "-appLanguagePreference", "english"]
        launchWithBrowserWindow(app)
        let firstTitle = app.windows.firstMatch.title
        let sourceWindow = app.windows.matching(NSPredicate(format: "title == %@", firstTitle)).firstMatch
        let archive = sourceWindow.descendants(matching: .any).matching(identifier: "browser-item-Sample.zip").firstMatch
        XCTAssertTrue(archive.waitForExistence(timeout: 8)); archive.buttons.firstMatch.click()
        let inside = sourceWindow.descendants(matching: .any).matching(identifier: "browser-item-Inside").firstMatch
        XCTAssertTrue(inside.waitForExistence(timeout: 5)); inside.buttons.firstMatch.click()
        let payload = sourceWindow.descendants(matching: .any).matching(identifier: "browser-item-Payload.txt").firstMatch
        XCTAssertTrue(payload.waitForExistence(timeout: 5))
        app.typeKey("n", modifierFlags: [.command])
        let second = app.windows.matching(NSPredicate(format: "title != %@ AND title BEGINSWITH %@", firstTitle, "ArchiveDragFixture-")).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 8), app.debugDescription)
        // The fixture places the new window asynchronously after it appears.
        let apart = NSPredicate { _, _ in !second.frame.intersects(sourceWindow.frame) }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: apart, object: nil)], timeout: 5),
                       .completed, "The windows overlap: \(sourceWindow.frame) and \(second.frame)")
        // Drop onto a directory row in the new window, then inspect its contents.
        let target = second.descendants(matching: .any).matching(identifier: "browser-item-Dropped").firstMatch.staticTexts["Dropped"].firstMatch
        payload.staticTexts["Payload.txt"].firstMatch.dragAndDrop(onto: target)
        target.doubleClick()
        let dropped = app.windows["Dropped"].firstMatch
        XCTAssertTrue(dropped.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(dropped.descendants(matching: .any).matching(identifier: "browser-item-Payload.txt").firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(payload.exists)
    }

    /// Real local-file drags in List: Option-copy onto a folder row, then a drop
    /// onto an archive row confirmed through the SwiftUI dialog. Move without
    /// modifiers and the addition semantics are characterized by `ArchiveDragDropTests`.
    @MainActor
    func testLocalDragsOptionCopyAndConfirmAdditionToArchive() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-archive-drag-fixtures", "--ui-view-mode", "list", "-appLanguagePreference", "english"]
        launchWithBrowserWindow(app)
        let localRows = app.descendants(matching: .any).matching(identifier: "browser-item-Local.txt")
        let local = localRows.firstMatch.staticTexts["Local.txt"].firstMatch
        XCTAssertTrue(local.waitForExistence(timeout: 8))
        let archive = app.descendants(matching: .any).matching(identifier: "browser-item-Sample.zip").firstMatch
        local.dragAndDrop(onto: archive.staticTexts["Sample.zip"].firstMatch)
        let addButton = app.windows.firstMatch.buttons["Add to Archive"].firstMatch
        XCTAssertTrue(addButton.waitForExistence(timeout: 5), app.debugDescription)
        addButton.click()
        archive.buttons.firstMatch.click()
        let added = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 2"), object: localRows)
        XCTAssertEqual(XCTWaiter.wait(for: [added], timeout: 8), .completed, app.debugDescription)
        // Collapse the archive so the only Local.txt row is the local file (an archive
        // entry with Option would be moved out of the archive); Option copies it into Dropped.
        archive.buttons.firstMatch.click()
        let collapsed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: localRows)
        XCTAssertEqual(XCTWaiter.wait(for: [collapsed], timeout: 8), .completed, app.debugDescription)
        let destination = app.descendants(matching: .any).matching(identifier: "browser-item-Dropped").firstMatch
        let target = destination.staticTexts["Dropped"].firstMatch
        XCUIElement.perform(withKeyModifiers: [.option]) {
            local.dragAndDrop(onto: target)
        }
        destination.buttons.firstMatch.click()
        let copied = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 2"), object: localRows)
        XCTAssertEqual(XCTWaiter.wait(for: [copied], timeout: 8), .completed, app.debugDescription)
        target.doubleClick()
        XCTAssertTrue(app.windows["Dropped"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(local.waitForExistence(timeout: 5))
    }

    @MainActor
    func testArchivePromisesPublishIntoFinderBeforeRemovingOriginal() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ZforgeFinderDrag-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-archive-drag-fixtures", "--ui-window-width", "780", "--ui-window-leading", "--ui-view-mode", "list", "-appLanguagePreference", "english"]
        launchWithBrowserWindow(app)
        let archive = app.descendants(matching: .any).matching(identifier: "browser-item-Sample.zip").firstMatch
        XCTAssertTrue(archive.waitForExistence(timeout: 8)); archive.buttons.firstMatch.click()
        let inside = app.descendants(matching: .any).matching(identifier: "browser-item-Inside").firstMatch
        XCTAssertTrue(inside.waitForExistence(timeout: 5)); inside.buttons.firstMatch.click()
        let payload = app.descendants(matching: .any).matching(identifier: "browser-item-Payload.txt").firstMatch.staticTexts["Payload.txt"].firstMatch
        XCTAssertTrue(payload.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch
        let origin = window.coordinate(withNormalizedOffset: .zero)
        window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -2, dy: -2))
            .click(forDuration: 0.2, thenDragTo: origin.withOffset(CGVector(dx: 780, dy: 720)))
        let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        finder.activate(); finder.typeKey(.escape, modifierFlags: [])
        // Open only the test-owned fixture directory. Gestures and assertions below
        // still use the native Finder receiver through XCTest.
        XCTAssertTrue(NSWorkspace.shared.open(directory))
        let finderWindow = finder.windows.matching(NSPredicate(format: "title CONTAINS %@", directory.lastPathComponent)).firstMatch
        XCTAssertTrue(finderWindow.waitForExistence(timeout: 5), finder.debugDescription)
        defer { finder.activate(); finder.typeKey("w", modifierFlags: [.command]) }
        let finderOrigin = finderWindow.coordinate(withNormalizedOffset: .zero)
        let titlePoint = finderOrigin.withOffset(CGVector(dx: 300, dy: 14))
        let desiredTitle = finderOrigin.withOffset(CGVector(dx: 1200 - finderWindow.frame.minX, dy: 74 - finderWindow.frame.minY))
        titlePoint.click(forDuration: 0.2, thenDragTo: desiredTitle)
        app.activate()
        // Moving Finder by its title is best effort: where its title bar is free
        // depends on the user's Finder sidebar width, and where Zforge opens and the
        // user's other Finder windows lie depend on the screen. Drop only on a point
        // of this test's Finder content that is frontmost on screen, so a drop can
        // never land on Zforge or on another window (or sidebar) of the user.
        let finderFrame = finderWindow.frame
        let content = finderWindow.scrollViews.allElementsBoundByIndex.map(\.frame)
            .filter { $0.width > 0 && $0.height > 0 }.max { $0.minX < $1.minX } ?? finderFrame
        func exposedDropPoint() -> CGPoint? {
            for fy in [0.65, 0.5, 0.8] {
                for fx in stride(from: 0.1, through: 0.9, by: 0.1) {
                    let point = CGPoint(x: content.minX + content.width * fx, y: content.minY + content.height * fy)
                    if let front = frontmostWindowFrame(at: point), front.equalTo(finderFrame, tolerance: 2) { return point }
                }
            }
            return nil
        }
        print("Source \(window.frame), Finder \(finderFrame), content \(content), payload \(payload.frame)")
        let arrangement = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); arrangement.name = "Finder drop arrangement"; arrangement.lifetime = .keepAlways; add(arrangement)
        let dropPoint = try XCTUnwrap(exposedDropPoint(), "No point of the test's Finder window is exposed: source \(window.frame), Finder \(finderFrame)")
        let drop = finderWindow.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: dropPoint.x - finderFrame.minX, dy: dropPoint.y - finderFrame.minY))
        payload.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).dragAndDrop(onto: drop)
        let published = directory.appendingPathComponent("Payload.txt")
        let written = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in FileManager.default.fileExists(atPath: published.path) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [written], timeout: 10), .completed)
        XCTAssertEqual(try String(contentsOf: published, encoding: .utf8), "payload")
        app.activate(); XCTAssertTrue(payload.exists)
        try FileManager.default.removeItem(at: published)
        let stillExposed = try XCTUnwrap(frontmostWindowFrame(at: dropPoint))
        XCTAssertTrue(stillExposed.equalTo(finderFrame, tolerance: 2), "The drop point is no longer on the test's Finder window")
        XCUIElement.perform(withKeyModifiers: [.option]) {
            payload.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).dragAndDrop(onto: drop)
        }
        XCTAssertTrue(app.staticTexts["Modify the Original Archive?"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        app.typeKey(.return, modifierFlags: [])
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in FileManager.default.fileExists(atPath: published.path) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 10), .completed)
        XCTAssertEqual(try String(contentsOf: published, encoding: .utf8), "payload")
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: payload)
        XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 10), .completed)
    }

    @MainActor
    func testTagEditorIsSharedByToolbarAndContextMenu() throws {
        let app = XCUIApplication()
        // Saved windows (from any earlier launch of the app) must not cover the fixture (D-95).
        app.launchArguments = ["--ui-fixtures", "--ui-window-width", "1100", "--ui-view-mode", "list", "-appLanguagePreference", "english",
                               "-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO"]
        app.launch()
        app.activate()
        openFixtureBrowserIfNeeded(app)
        let file = app.staticTexts["Welcome.txt"].firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 5))
        let rowFrame = file.frame
        let window = app.windows.firstMatch
        let rowPoint = window.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: rowFrame.midX - window.frame.minX, dy: rowFrame.midY - window.frame.minY)
        )
        file.click()
        file.click()
        let tags = app.buttons["edit-tags-action"]
        XCTAssertTrue(tags.exists)
        XCTAssertTrue(tags.isEnabled)
        tags.click()
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["New Tag"].exists)
        let name = app.textFields["Tag name"]
        name.click()
        name.typeText("UI draft tag")
        app.buttons["Add"].click()
        XCTAssertTrue(app.buttons["UI draft tag"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.typeKey(.escape, modifierFlags: [])
        let dismissed = NSPredicate(format: "exists == false")
        expectation(for: dismissed, evaluatedWith: app.sheets.firstMatch)
        waitForExpectations(timeout: 3)
        rowPoint.rightClick()
        // The editor item is found by identifier because hovering a circle retitles it with the tag name.
        let edit = app.menuItems["edit-tags"]
        XCTAssertTrue(edit.waitForExistence(timeout: 3))
        XCTAssertEqual(edit.title, "Edit Tags")
        // The circles (up to ten, 12 pt) and the applied Red mark are checked offscreen
        // (BrowserMenuParityTests); this test keeps the real hover and sheet.
        let applied = app.buttons["quick-tag-Red"]
        XCTAssertTrue(applied.exists)
        let contextCapture = XCTAttachment(screenshot: app.screenshot())
        contextCapture.name = "Quick tag circles"
        contextCapture.lifetime = .keepAlways
        add(contextCapture)
        applied.hover()
        let hover = XCTAttachment(screenshot: app.screenshot())
        hover.name = "Applied tag hover"
        hover.lifetime = .keepAlways
        add(hover)
        XCTAssertEqual(edit.title, "Red")
        edit.hover()
        XCTAssertEqual(edit.title, "Edit Tags")
        edit.click()
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["UI draft tag"].exists)
        app.buttons["Cancel"].click()
    }

    @MainActor
    func testCustomCompressionPanelOpensFolderChooser() throws {
        // The panel's fields, alignment, password expansion and name preservation are
        // checked offscreen (CompressionPanelLayoutTests); the real menu, sheet and
        // folder chooser stay here.
        let app = XCUIApplication()
        // Saved windows (from any earlier launch of the app) must not cover the fixture (D-95).
        app.launchArguments = [
            "--ui-fixtures", "--ui-view-mode", "list",
            "-appLanguagePreference", "english",
            "-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO"
        ]
        app.launch()
        app.activate()
        let file = app.staticTexts["Welcome.txt"]
        if !file.waitForExistence(timeout: 5) {
            app.typeKey("n", modifierFlags: .command)
        }
        XCTAssertTrue(file.waitForExistence(timeout: 5))
        file.rightClick()
        let custom = app.menuItems["Compress Custom…"]
        XCTAssertTrue(custom.waitForExistence(timeout: 3))
        custom.click()
        let panel = app.sheets.firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 5), app.debugDescription)
        let whereButton = app.buttons["compression-save-where"]
        XCTAssertTrue(whereButton.waitForExistence(timeout: 5), app.debugDescription)
        let compactScreenshot = XCTAttachment(screenshot: panel.screenshot())
        compactScreenshot.name = "Compress Custom compact"
        compactScreenshot.lifetime = .keepAlways
        add(compactScreenshot)
        whereButton.click()
        let folderChooser = app.dialogs["Choose Folder…"]
        XCTAssertTrue(folderChooser.waitForExistence(timeout: 5), app.debugDescription)
        folderChooser.buttons["Cancel"].click()
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testColumnPreviewRefitsAfterUserScrollsLeft() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-fixtures", "--ui-window-width", "1200", "--ui-view-mode", "columns",
            "-browser.finderColumnWidth", "600", "-browser.scale", "1",
            "-browser.previewVisible.columns", "YES", "-appLanguagePreference", "english"
        ]
        launchWithBrowserWindow(app)

        let rootColumn = app.descendants(matching: .any)["browser-column-0"]
        let window = app.windows.firstMatch
        XCTAssertTrue(rootColumn.waitForExistence(timeout: 5))
        XCTAssertTrue(window.exists)
        let initialTitle = window.title
        rootColumn.staticTexts["Welcome.txt"].click()

        let preview = app.descendants(matching: .any)["column-preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let firstWidth = preview.frame.width

        rootColumn.staticTexts["Sample.zip"].click()
        let childColumn = app.descendants(matching: .any)["browser-column-1"]
        XCTAssertTrue(childColumn.waitForExistence(timeout: 5))
        rootColumn.staticTexts["Welcome.txt"].click()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let expandedWidth = preview.frame.width
        XCTAssertGreaterThan(expandedWidth, firstWidth)

        let scrolledRootX = rootColumn.frame.minX
        rootColumn.scroll(byDeltaX: 400, deltaY: 0)
        if rootColumn.frame.minX <= scrolledRootX + 10 {
            rootColumn.scroll(byDeltaX: -800, deltaY: 0)
        }
        XCTAssertEqual(window.title, initialTitle)
        XCTAssertGreaterThan(rootColumn.frame.minX, scrolledRootX + 10)
        XCTAssertGreaterThan(preview.frame.maxX, window.frame.maxX + 10)
        XCTAssertEqual(preview.frame.width, expandedWidth, accuracy: 1)

        rootColumn.staticTexts["Another.txt"].click()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertLessThan(preview.frame.width, expandedWidth)
        XCTAssertGreaterThanOrEqual(preview.frame.width, 240)
        XCTAssertLessThanOrEqual(preview.frame.maxX, window.frame.maxX)

        rootColumn.staticTexts["Sample.zip"].click()
        XCTAssertTrue(childColumn.waitForExistence(timeout: 5))
        XCTAssertEqual(childColumn.frame.width, expandedWidth, accuracy: 1)
        XCTAssertLessThanOrEqual(childColumn.frame.maxX, window.frame.maxX)
    }

    /// ZF-89 (user recording 2026-11-19): in Columns the sidebar divider's hit area reaches over the
    /// first column's rows, and a press there with the resize pointer dragged the file under it.
    /// Offscreen tests cover the drag source's refusal (`dividerPressStartsNoItemDrag`); only real
    /// events prove the split view then tracks the gesture and resizes the sidebar.
    @MainActor
    func testSidebarDividerOverColumnsRowResizesWithoutDraggingTheFile() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-fixtures", "--ui-window-width", "1100", "--ui-view-mode", "columns",
            "-appLanguagePreference", "english"]
        launchWithBrowserWindow(app)
        let window = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browser-")).firstMatch
        let row = window.descendants(matching: .any)["browser-item-Welcome.txt"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        let sidebar = window.descendants(matching: .any)["browser-sidebar"].firstMatch
        XCTAssertTrue(sidebar.waitForExistence(timeout: 2))
        let sidebarWidth = sidebar.frame.width
        let edge = sidebar.frame.maxX
        XCTAssertLessThanOrEqual(row.frame.minX, edge + 2, "The first column's row starts at the divider")

        // Press on the divider at the row's height, where the pointer shows the resize cursor.
        let origin = window.coordinate(withNormalizedOffset: .zero)
        let divider = origin.withOffset(CGVector(dx: edge - window.frame.minX, dy: row.frame.midY - window.frame.minY))
        divider.click(forDuration: 0.1, thenDragTo: divider.withOffset(CGVector(dx: 60, dy: 0)))

        let resized = NSPredicate { _, _ in abs(sidebar.frame.width - (sidebarWidth + 60)) <= 4 }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: resized, object: nil)], timeout: 5),
                       .completed, "The sidebar follows the divider: \(sidebarWidth) → \(sidebar.frame.width)")
        XCTAssertTrue(row.exists, "The file stays where it was")
        XCTAssertFalse(app.dialogs.firstMatch.exists || app.sheets.firstMatch.exists, "No transfer started")
    }

    /// Real drags on the List header: the divider resizes without starting the
    /// header's column-reorder drag, and the header body still reorders. Width limits
    /// and scaling are covered offscreen by `BrowserResizeGeometry` and preference tests.
    @MainActor
    func testListHeaderDividerResizesAndHeaderBodyReorders() throws {
        let app = XCUIApplication()
        app.launchEnvironment["ZFORGE_UI_PREFERENCES_SUITE"] = "ZforgeTestSuite.ZforgeListHeaderUI-\(UUID().uuidString)"
        app.launchArguments = ["--ui-fixtures", "--ui-window-width", "1100", "--ui-view-mode", "list",
            "-appLanguagePreference", "english"]
        launchWithBrowserWindow(app)
        let window = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browser-")).firstMatch
        func header(_ title: String) -> XCUIElement { window.buttons[title].firstMatch }
        let titles = ["Name", "Date Modified", "Size", "Kind"]
        func order() -> [String] { titles.sorted { header($0).frame.minX < header($1).frame.minX } }
        XCTAssertTrue(header("Kind").waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(order(), titles)

        // Drag the Name | Date Modified divider 60 pt right, as a user grabs the line.
        // (The fixture's Name column starts at its 168 pt minimum.)
        let dateStart = header("Date Modified").frame.minX
        let divider = header("Name").coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -3, dy: 0))
        divider.click(forDuration: 0.1, thenDragTo: divider.withOffset(CGVector(dx: 60, dy: 0)))
        XCTAssertEqual(order(), titles, "A divider drag must not move a column")
        XCTAssertEqual(header("Date Modified").frame.minX, dateStart + 60, accuracy: 2,
                       "The divider follows the pointer")

        // Same for a fixed-width column's divider, dragged to the right.
        let sizeStart = header("Size").frame.minX
        let dateDivider = header("Date Modified").coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -3, dy: 0))
        dateDivider.click(forDuration: 0.1, thenDragTo: dateDivider.withOffset(CGVector(dx: 40, dy: 0)))
        XCTAssertEqual(order(), titles, "A divider drag must not move a column")
        XCTAssertEqual(header("Size").frame.minX, sizeStart + 40, accuracy: 2)

        // Dragging the header body still reorders: Size takes Date Modified's place.
        header("Size").coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .click(forDuration: 0.1, thenDragTo: header("Date Modified")
                .coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)))
        let reordered = NSPredicate { _, _ in order() == ["Name", "Size", "Date Modified", "Kind"] }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: reordered, object: nil)], timeout: 5),
                       .completed, "Order after the header drag: \(order())")
    }

    @MainActor
    func testListKeyboardZoomAndArrowNavigationAfterChangingView() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-fixtures",
            "--ui-window-width", "1100",
            "--ui-view-mode", "list",
            "-appLanguagePreference", "english"
        ]
        launchWithBrowserWindow(app)
        // Recents lists files only; a folder cannot be its readiness signal.
        XCTAssertTrue(app.staticTexts["Welcome.txt"].firstMatch.waitForExistence(timeout: 5))

        // Zoom shortcuts reach the active view (steps: ZoomStepTests.zoomSteps).
        let browser = app.descendants(matching: .any)["browser-mode-list"]
        XCTAssertTrue(browser.waitForExistence(timeout: 5))
        app.typeKey("0", modifierFlags: .command)
        XCTAssertEqual(browser.value as? String, "100%")
        app.typeKey("=", modifierFlags: .command)
        XCTAssertEqual(browser.value as? String, "110%")
        app.typeKey("-", modifierFlags: .command)
        XCTAssertEqual(browser.value as? String, "100%")

        selectView(named: "Icons", in: app)
        selectView(named: "List", in: app)
        app.typeKey("h", modifierFlags: [.command, .shift])
        let movedFromRecents = NSPredicate(format: "label != %@", "Recents")
        expectation(for: movedFromRecents, evaluatedWith: app.windows.firstMatch)
        waitForExpectations(timeout: 3)

        let contextualAction = app.buttons["archive-contextual-action"]
        XCTAssertTrue(contextualAction.waitForExistence(timeout: 2))
        XCTAssertFalse(contextualAction.isEnabled)

        app.typeKey(.downArrow, modifierFlags: [])

        let enabled = NSPredicate(format: "enabled == true")
        expectation(for: enabled, evaluatedWith: contextualAction)
        waitForExpectations(timeout: 2)
    }

    @MainActor
    func testCompactToolbarMenusOpenFromTheirToolbarButtons() throws {
        // Which controls each width (650/720/860 pt) shows and which titles its
        // menu offers are covered offscreen by BrowserWindowLayoutTests and
        // ToolbarOverflowMenuTests. The pop-up menus need a real click event.
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-fixtures",
            "--ui-window-width", "720",
            "-appLanguagePreference", "english"
        ]
        launchWithBrowserWindow(app)
        XCTAssertTrue(app.staticTexts["Welcome.txt"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["view-mode-selector-compact"].waitForExistence(timeout: 2))

        let overflowButton = app.buttons["toolbar-overflow-menu"]
        XCTAssertTrue(overflowButton.waitForExistence(timeout: 2))
        XCTAssertEqual(overflowButton.value as? String, "Collapsed")
        overflowButton.click()
        XCTAssertEqual(overflowButton.value as? String, "Expanded")
        XCTAssertFalse(app.menuItems["View"].exists)
        for title in ["Compress Selected", "Share", "Open", "Quick Look", "Get Info"] {
            XCTAssertTrue(app.menuItems[title].exists, "Missing \(title) from the toolbar overflow")
        }

        app.typeKey(.escape, modifierFlags: [])
        let collapsed = NSPredicate(format: "value == %@", "Collapsed")
        expectation(for: collapsed, evaluatedWith: overflowButton)
        waitForExpectations(timeout: 2)

        selectView(named: "List", in: app)
        let listBrowser = app.descendants(matching: .any)["browser-mode-list"]
        XCTAssertTrue(listBrowser.waitForExistence(timeout: 2))
    }

    @MainActor
    func testKeyboardShortcutHelpOpensAndFilters() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-fixtures",
            "-appLanguagePreference", "english"
        ]
        addTeardownBlock { app.terminate() }
        launchWithBrowserWindow(app)
        XCTAssertTrue(app.staticTexts["Welcome.txt"].waitForExistence(timeout: 5))

        app.typeKey("/", modifierFlags: .command)

        // The window is titled by the selected category and opens on All Shortcuts (ZF-59).
        let shortcutsWindow = app.windows["All Shortcuts"]
        XCTAssertTrue(shortcutsWindow.waitForExistence(timeout: 3))
        app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browser-")).firstMatch
            .buttons[XCUIIdentifierCloseWindow].click()
        let searchField = shortcutsWindow.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 2))
        searchField.click()
        searchField.typeText("Rename")

        XCTAssertTrue(shortcutsWindow.staticTexts["Rename"].waitForExistence(timeout: 2))
        XCTAssertFalse(shortcutsWindow.staticTexts["New Folder"].exists)
    }

    /// Zforge ▸ Acknowledgments… opens the notices window on Zforge; choosing 7-Zip shows its
    /// version, the bridge's license note and its license texts (D-93). The menu item and the
    /// window's opening are real menu and window behavior; the page's content and layout are
    /// covered offscreen by AcknowledgmentsTests.
    @MainActor
    func testAcknowledgmentsOpenFromTheAppMenu() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-fixtures",
            "-appLanguagePreference", "english"
        ]
        addTeardownBlock { app.terminate() }
        launchWithBrowserWindow(app)
        XCTAssertTrue(app.staticTexts["Welcome.txt"].waitForExistence(timeout: 5))

        app.menuBars.menuBarItems["Zforge"].click()
        let item = app.menuBars.menuItems["Acknowledgments…"]
        XCTAssertTrue(item.waitForExistence(timeout: 2))
        // One item, although several scenes share the menu bar.
        XCTAssertEqual(app.menuBars.menuBarItems["Zforge"].menuItems.matching(identifier: "Acknowledgments…").count, 1)
        item.click()

        let window = app.windows["Zforge"]
        XCTAssertTrue(window.waitForExistence(timeout: 3))
        XCTAssertTrue(window.staticTexts["MIT License"].waitForExistence(timeout: 2))
        let sevenZip = window.descendants(matching: .any)["acknowledgment-7zip"]
        XCTAssertTrue(sevenZip.waitForExistence(timeout: 2))
        sevenZip.click()
        XCTAssertTrue(app.windows["7-Zip"].waitForExistence(timeout: 2))
        let note = app.windows["7-Zip"].staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", "Zforge contains 7-Zip")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 2))
    }

    @MainActor
    private func selectView(named name: String, in app: XCUIApplication) {
        let identifier = "view-mode-\(name.lowercased())"
        let segment = app.descendants(matching: .any)[identifier]
        if segment.exists {
            segment.click()
            return
        }

        let compactButton = app.buttons["view-mode-selector-compact"]
        if compactButton.exists {
            compactButton.click()
            let menuItem = app.windows.firstMatch.menuItems[name].firstMatch
            XCTAssertTrue(menuItem.waitForExistence(timeout: 2))
            menuItem.click()
            return
        }

        let overflowButton = app.buttons["toolbar-overflow-menu"]
        XCTAssertTrue(overflowButton.waitForExistence(timeout: 2))
        overflowButton.click()
        let viewItem = app.menuItems["View"]
        XCTAssertTrue(viewItem.waitForExistence(timeout: 2))
        viewItem.click()
        let menuItem = app.windows.firstMatch.menuItems[name].firstMatch
        XCTAssertTrue(menuItem.waitForExistence(timeout: 2))
        menuItem.click()
    }

    @MainActor
    private func openFixtureBrowserIfNeeded(_ app: XCUIApplication) {
        // macOS may restore a windowless application after the preceding runner.
        // Tag tests exercise browser interactions, not automatic scene creation.
        if app.windows.count == 0 {
            app.typeKey("n", modifierFlags: [.command])
            XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
        }
    }

}

private extension CGRect {
    func equalTo(_ other: CGRect, tolerance: CGFloat) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}
