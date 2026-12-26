import XCTest
@testable import NOVACore

final class BatteryProtectionTests: XCTestCase {
    func testEndsOnBatteryAtOrBelowThreshold() {
        let rule = BatteryProtection(isEnabled: true, thresholdPercent: 20)
        XCTAssertTrue(rule.shouldEndSession(for: PowerState(source: .battery, batteryPercent: 20)))
        XCTAssertTrue(rule.shouldEndSession(for: PowerState(source: .battery, batteryPercent: 5)))
    }

    func testDoesNotEndOnBatteryAboveThreshold() {
        let rule = BatteryProtection(isEnabled: true, thresholdPercent: 20)
        XCTAssertFalse(rule.shouldEndSession(for: PowerState(source: .battery, batteryPercent: 21)))
    }

    func testNeverEndsOnACPower() {
        let rule = BatteryProtection(isEnabled: true, thresholdPercent: 50)
        XCTAssertFalse(rule.shouldEndSession(for: PowerState(source: .ac, batteryPercent: 1)))
    }

    func testNeverEndsWhenSourceIsUnknown() {
        let rule = BatteryProtection(isEnabled: true, thresholdPercent: 50)
        XCTAssertFalse(rule.shouldEndSession(for: PowerState(source: .unknown, batteryPercent: 1)))
    }

    func testNeverEndsWithoutBatteryReading() {
        let rule = BatteryProtection(isEnabled: true, thresholdPercent: 50)
        XCTAssertFalse(rule.shouldEndSession(for: PowerState(source: .battery, batteryPercent: nil)))
    }

    func testDisabledRuleNeverEnds() {
        let rule = BatteryProtection(isEnabled: false, thresholdPercent: 50)
        XCTAssertFalse(rule.shouldEndSession(for: PowerState(source: .battery, batteryPercent: 1)))
    }

    func testThresholdIsClampedToAllowedRange() {
        XCTAssertEqual(BatteryProtection(isEnabled: true, thresholdPercent: 0).thresholdPercent,
                       BatteryProtection.allowedThresholds.lowerBound)
        XCTAssertEqual(BatteryProtection(isEnabled: true, thresholdPercent: 99).thresholdPercent,
                       BatteryProtection.allowedThresholds.upperBound)
    }
}
