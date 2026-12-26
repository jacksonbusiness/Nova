import XCTest
import NOVACore
@testable import NOVA

@MainActor
final class AppPreferencesTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = TestHarness()
    }

    override func tearDown() async throws {
        harness.tearDown()
    }

    func testFreshPreferencesUseProductDefaults() {
        XCTAssertEqual(harness.preferences.batteryProtection, ProductDefaults.batteryProtection)
        XCTAssertTrue(harness.preferences.batteryProtection.isEnabled)
        XCTAssertEqual(harness.preferences.batteryProtection.thresholdPercent, 20)
        XCTAssertEqual(harness.preferences.setup, SessionSetup.default)
    }

    func testSetupRoundTripsThroughDefaults() {
        harness.preferences.setup = SessionSetup(displayMode: .keepDisplayOn, minutes: 90)
        let reloaded = AppPreferences(defaults: harness.defaults).setup
        XCTAssertEqual(reloaded, SessionSetup(displayMode: .keepDisplayOn, minutes: 90))
    }

    func testBatteryRuleRoundTripsThroughDefaults() {
        harness.preferences.batteryProtection = BatteryProtection(isEnabled: false, thresholdPercent: 35)
        let reloaded = AppPreferences(defaults: harness.defaults).batteryProtection
        XCTAssertFalse(reloaded.isEnabled)
        XCTAssertEqual(reloaded.thresholdPercent, 35)
    }

    func testStoredMinutesOutOfRangeAreClampedOnRead() {
        harness.defaults.set(99_999, forKey: "session.minutes")
        XCTAssertEqual(harness.preferences.setup.minutes, SessionSetup.maximumMinutes)
        harness.defaults.set(-4, forKey: "session.minutes")
        XCTAssertEqual(harness.preferences.setup.minutes, SessionSetup.minimumMinutes)
    }

    func testUnknownStoredDisplayModeFallsBackToDefault() {
        harness.defaults.set("no-such-mode", forKey: "session.displayMode")
        XCTAssertEqual(harness.preferences.setup.displayMode, SessionSetup.defaultDisplayMode)
    }

    func testStoredThresholdOutOfRangeIsClampedByTheRule() {
        harness.defaults.set(99, forKey: "battery.thresholdPercent")
        XCTAssertEqual(harness.preferences.batteryProtection.thresholdPercent, 50)
    }

    func testPreferencesNeverStoreASession() {
        let keys = Set(harness.defaults.dictionaryRepresentation().keys)
        XCTAssertTrue(keys.isDisjoint(with: ["session.active", "session.startedAt", "activity", "wasActive"]))
    }
}
