import XCTest
@testable import NOVACore

final class NotificationPolicyTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    func testDefaultsEnableOnlyTheWarningCategories() {
        let prefs = NotificationPreferences()
        XCTAssertTrue(prefs.isEnabled(.lowBattery))
        XCTAssertTrue(prefs.isEnabled(.batteryProtectionActivated))
        XCTAssertTrue(prefs.isEnabled(.assertionFailed))
        XCTAssertTrue(prefs.isEnabled(.guardianApprovalRequired))
        XCTAssertFalse(prefs.isEnabled(.scheduleStarted))
        XCTAssertFalse(prefs.isEnabled(.sessionEndingSoon))
    }

    func testSettingACategoryChangesOnlyThatCategory() {
        var prefs = NotificationPreferences()
        prefs.setEnabled(.scheduleStarted, true)
        prefs.setEnabled(.lowBattery, false)
        XCTAssertTrue(prefs.isEnabled(.scheduleStarted))
        XCTAssertFalse(prefs.isEnabled(.lowBattery))
        XCTAssertTrue(prefs.isEnabled(.assertionFailed))
    }

    func testPreferencesRoundTripThroughCodable() throws {
        var prefs = NotificationPreferences()
        prefs.setEnabled(.sessionEnded, true)
        let data = try JSONEncoder().encode(prefs)
        XCTAssertEqual(try JSONDecoder().decode(NotificationPreferences.self, from: data), prefs)
    }

    func testDeniedAuthorizationNeverPostsEvenWhenEnabled() {
        var gate = NotificationGate()
        var prefs = NotificationPreferences()
        prefs.setEnabled(.scheduleStarted, true)
        XCTAssertFalse(gate.shouldPost(.scheduleStarted, at: start, preferences: prefs, authorized: false))
    }

    func testDisabledCategoryDoesNotPost() {
        var gate = NotificationGate()
        XCTAssertFalse(gate.shouldPost(.scheduleStarted, at: start, preferences: NotificationPreferences(), authorized: true))
    }

    func testRepeatedWithinIntervalIsSuppressed() {
        var gate = NotificationGate()
        let prefs = NotificationPreferences()
        XCTAssertTrue(gate.shouldPost(.lowBattery, at: start, preferences: prefs, authorized: true))
        XCTAssertFalse(gate.shouldPost(.lowBattery, at: start.addingTimeInterval(60), preferences: prefs, authorized: true))
        XCTAssertTrue(gate.shouldPost(.lowBattery, at: start.addingTimeInterval(15 * 60), preferences: prefs, authorized: true))
    }

    func testCategoriesAreSuppressedIndependently() {
        var gate = NotificationGate()
        let prefs = NotificationPreferences()
        XCTAssertTrue(gate.shouldPost(.lowBattery, at: start, preferences: prefs, authorized: true))
        XCTAssertTrue(gate.shouldPost(.assertionFailed, at: start, preferences: prefs, authorized: true))
    }

    func testCategoryWithoutIntervalPostsEachTime() {
        var gate = NotificationGate()
        var prefs = NotificationPreferences()
        prefs.setEnabled(.scheduleStarted, true)
        XCTAssertTrue(gate.shouldPost(.scheduleStarted, at: start, preferences: prefs, authorized: true))
        XCTAssertTrue(gate.shouldPost(.scheduleStarted, at: start, preferences: prefs, authorized: true))
    }

    func testDeniedAttemptDoesNotStartTheInterval() {
        var gate = NotificationGate()
        let prefs = NotificationPreferences()
        XCTAssertFalse(gate.shouldPost(.lowBattery, at: start, preferences: prefs, authorized: false))
        XCTAssertTrue(gate.shouldPost(.lowBattery, at: start.addingTimeInterval(1), preferences: prefs, authorized: true))
    }
}
