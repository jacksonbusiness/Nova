import XCTest

/// End-to-end checks of the dashboard and settings through the real UI.
/// The app runs with `NOVA_UI_TESTING=1`: power is fixed at AC 100%, preferences use a separate
/// suite, and launch-at-login is in memory. A developer's real settings are never touched.
///
/// The menu bar status item is not covered here. XCUITest cannot reliably open a `MenuBarExtra`
/// on this macOS version, so menu commands are covered by model tests and by a manual check
/// (docs/TECHNICAL_VALIDATION.md, section 13).
final class NOVAUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["NOVA_UI_TESTING"] = "1"
        app.launch()
    }

    override func tearDown() {
        app.terminate()
        app = nil
    }

    private var primaryButton: XCUIElement {
        app.buttons["primaryActionButton"]
    }

    private var statusTitle: XCUIElement {
        app.staticTexts["statusTitle"]
    }

    func testDashboardStartsAndStopsASession() throws {
        XCTAssertTrue(primaryButton.waitForExistence(timeout: 10), "the dashboard's primary button should appear")
        XCTAssertTrue(statusTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(statusTitle.value as? String == nil || (statusTitle.value as? String ?? "").hasPrefix("Ready"),
                      "the app should start in the ready state")

        primaryButton.click()
        XCTAssertTrue(app.buttons["Stop Keeping Awake"].waitForExistence(timeout: 5),
                      "the primary action becomes stop")
        XCTAssertTrue((statusTitle.value as? String ?? "").hasPrefix("Keeping your Mac awake"))
        XCTAssertTrue(app.otherElements["remainingTime"].waitForExistence(timeout: 5)
                      || app.staticTexts["remainingTime"].waitForExistence(timeout: 5),
                      "remaining time should be shown while active")

        app.buttons["Stop Keeping Awake"].click()
        XCTAssertTrue(primaryButton.waitForExistence(timeout: 5), "the start action returns after stopping")
        XCTAssertTrue((statusTitle.value as? String ?? "").hasPrefix("Session ended"))
    }

    func testZeroDurationDisablesStartWithAnExplanation() throws {
        XCTAssertTrue(primaryButton.waitForExistence(timeout: 10))
        let hours = app.popUpButtons["hoursPicker"]
        XCTAssertTrue(hours.waitForExistence(timeout: 5))
        hours.click()
        app.menuItems["0 hours"].click()
        app.popUpButtons["minutesPicker"].click()
        app.menuItems["0 min"].click()

        XCTAssertFalse(primaryButton.isEnabled, "Start must be disabled for a zero duration")
        let reason = app.descendants(matching: .any)["startBlockedReason"]
        XCTAssertTrue(reason.waitForExistence(timeout: 5), "the reason for the disabled Start should be shown")
        XCTAssertTrue((reason.value as? String ?? reason.label).contains("at least one minute"))
    }

    func testPickersHaveSingleAccessibleLabels() throws {
        // Regression: an explicit label duplicated the picker title, so VoiceOver said "Hours, Hours".
        XCTAssertTrue(primaryButton.waitForExistence(timeout: 10))
        XCTAssertEqual(app.popUpButtons["hoursPicker"].label, "Hours")
        XCTAssertEqual(app.popUpButtons["minutesPicker"].label, "Minutes")
    }

    func testRemainingTimeIsLabelledWhileActive() throws {
        XCTAssertTrue(primaryButton.waitForExistence(timeout: 10))
        primaryButton.click()
        XCTAssertTrue(app.buttons["Stop Keeping Awake"].waitForExistence(timeout: 5))
        let remaining = app.descendants(matching: .any)["remainingTime"]
        XCTAssertTrue(remaining.waitForExistence(timeout: 5))
        XCTAssertEqual(remaining.label, "Time remaining")
        app.buttons["Stop Keeping Awake"].click()
    }

    func testMainWindowShowsTheRealDashboardNotAPlaceholder() throws {
        // Regression: an old placeholder ("Keep Awake controls will appear here.") was once shown
        // because a stale copy of the app was launched. The real dashboard must be what appears.
        XCTAssertTrue(primaryButton.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["sessionDial"].waitForExistence(timeout: 5),
                      "the idle dial should be shown")
        XCTAssertFalse(app.staticTexts["Keep Awake controls will appear here."].exists)
        XCTAssertTrue(app.staticTexts["NOVA"].exists, "the brand header should be shown")
    }

    func testSettingsWindowOpensFromTheAppMenuAndBatteryToggleChanges() throws {
        XCTAssertTrue(primaryButton.waitForExistence(timeout: 10))
        let appMenu = app.menuBars.menuBarItems["NOVA"]
        appMenu.click()
        appMenu.menus.menuItems["Settings…"].click()

        app.activate()
        let toggle = app.descendants(matching: .any)["batteryProtectionToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "the battery protection toggle should appear in settings")
        let wasOn = (toggle.value as? String) == "1"
        // Click the switch itself, near its trailing edge, not the label text.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).click()
        let changed = NSPredicate(format: "value != %@", wasOn ? "1" : "0")
        let expectation = XCTNSPredicateExpectation(predicate: changed, object: toggle)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 5), .completed,
                       "the toggle should change state")
    }

    func testClosingTheMainWindowKeepsTheAppRunningAndTheMenuBarItem() throws {
        // Closing the window must not quit NOVA: the menu bar item stays, and an active session would too.
        XCTAssertTrue(primaryButton.waitForExistence(timeout: 10))
        let close = app.windows.firstMatch.buttons["_XCUI:CloseWindow"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.click()
        XCTAssertTrue(app.menuBars.menuBarItems["NOVA"].waitForExistence(timeout: 5),
                      "the menu bar item must remain after the main window closes")
        XCTAssertNotEqual(app.state, .notRunning, "closing the window must not quit NOVA")
    }
}
