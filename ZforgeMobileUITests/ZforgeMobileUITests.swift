import XCTest

/// iOS UI tests on the Simulator (ZF-108). They prove only what the in-process tests cannot:
/// touches delivered by the system to the archive screen and to the system browser's bar, and
/// typing into a real alert. What the app does with them (extraction, password retry, Cancel,
/// conflicts, accessibility) is proven by `ZforgeMobileTests`. Each launch opens its fixture
/// with `--ui-open-fixture` (`MobileUITestFixture`) and keeps the user's preferences untouched.
final class ZforgeMobileUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments + ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                           "-appLanguagePreference", "english"]
        app.launch()
        addTeardownBlock { app.terminate() }
        return app
    }

    @MainActor
    private func waitUntil(_ element: XCUIElement, _ predicate: String, timeout: TimeInterval = 15) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: element)],
                       timeout: timeout) == .completed
    }

    @MainActor
    private func row(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.cells.containing(.staticText, identifier: name).firstMatch
    }

    /// Edit mode by touch: tapping rows checks them, the bar's Extract follows the selection,
    /// and Extract writes the checked items next to the archive (the app's own folder).
    @MainActor
    func testEditModeChecksRowsByTouchAndExtractsThem() {
        let app = launch(["--ui-open-fixture", "sample"])
        XCTAssertTrue(app.staticTexts["Alpha.txt"].waitForExistence(timeout: 30), "the fixture archive opens")

        app.buttons["Edit"].tap()
        let extract = app.toolbars.buttons["Extract"]
        XCTAssertTrue(extract.waitForExistence(timeout: 5))
        XCTAssertFalse(extract.isEnabled, "nothing is checked yet")

        app.staticTexts["Alpha.txt"].tap()
        app.staticTexts["Beta.txt"].tap()
        XCTAssertTrue(waitUntil(row("Alpha.txt", in: app), "selected == true"))
        XCTAssertTrue(waitUntil(row("Beta.txt", in: app), "selected == true"))
        XCTAssertTrue(waitUntil(extract, "enabled == true"))

        app.staticTexts["Beta.txt"].tap()
        XCTAssertTrue(waitUntil(row("Beta.txt", in: app), "selected == false"), "a second tap unchecks")
        XCTAssertTrue(row("Alpha.txt", in: app).isSelected)

        extract.tap()
        XCTAssertTrue(app.staticTexts["Items extracted successfully."].waitForExistence(timeout: 30))
        XCTAssertFalse(app.alerts.firstMatch.exists, "the app's own folder asks for no permission")
    }

    /// The password alert takes typing: a wrong password asks again, the right one extracts.
    @MainActor
    func testPasswordAlertTakesTypingAndAsksAgainAfterAWrongPassword() {
        let app = launch(["--ui-open-fixture", "encrypted"])
        XCTAssertTrue(app.staticTexts["Alpha.txt"].waitForExistence(timeout: 30), "names are readable")

        app.buttons["Edit"].tap()
        app.staticTexts["Alpha.txt"].tap()
        let extract = app.toolbars.buttons["Extract"]
        XCTAssertTrue(waitUntil(extract, "enabled == true"))
        extract.tap()

        let alert = app.alerts["Encrypted Archive"]
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        XCTAssertTrue(alert.staticTexts["Locked.7z"].exists, "the alert names the archive")
        let field = alert.secureTextFields.firstMatch
        field.tap()
        field.typeText("wrong password")
        alert.buttons["Unlock"].tap()

        XCTAssertTrue(app.alerts["Encrypted Archive"].staticTexts["Incorrect password. Try again."]
            .waitForExistence(timeout: 30))
        let retry = app.alerts["Encrypted Archive"].secureTextFields.firstMatch
        retry.tap()
        retry.typeText("zforge-ui")
        app.alerts["Encrypted Archive"].buttons["Unlock"].tap()

        XCTAssertTrue(app.staticTexts["Items extracted successfully."].waitForExistence(timeout: 30))
    }

    /// The gear Zforge adds to the system browser's bar opens Zforge's Settings, and Close
    /// returns to the browser.
    @MainActor
    func testSettingsGearInTheSystemBrowserOpensZforgeSettings() {
        let app = launch(["--ui-launch-scene"])
        let gear = app.navigationBars.buttons["Settings"].firstMatch
        XCTAssertTrue(gear.waitForExistence(timeout: 30))
        gear.tap()

        let settings = app.navigationBars["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Extract To"].exists || app.staticTexts["EXTRACT TO"].exists)
        settings.buttons["Close"].tap()
        XCTAssertTrue(waitUntil(settings, "exists == false"))
        XCTAssertTrue(gear.waitForExistence(timeout: 10))
    }
}
