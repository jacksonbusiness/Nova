import XCTest
@testable import NOVACore

final class BatteryWarningTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 3_000_000)
    private func battery(_ percent: Int?) -> PowerState { PowerState(source: .battery, batteryPercent: percent) }

    func testDefaultsWarnAtTwentyOnceWithoutRepeating() {
        let settings = BatteryWarningSettings()
        XCTAssertEqual(settings.thresholdPercent, 20)
        XCTAssertFalse(settings.repeatsWhileLow)
    }

    func testThresholdIsClampedToAllowedRange() {
        XCTAssertEqual(BatteryWarningSettings(thresholdPercent: 1).thresholdPercent, 5)
        XCTAssertEqual(BatteryWarningSettings(thresholdPercent: 99).thresholdPercent, 50)
    }

    func testWarnsOnceWhenBatteryDropsToThreshold() {
        var policy = BatteryWarningPolicy()
        XCTAssertFalse(policy.shouldWarn(for: battery(25), at: t0))
        XCTAssertTrue(policy.shouldWarn(for: battery(20), at: t0))
        XCTAssertFalse(policy.shouldWarn(for: battery(19), at: t0.addingTimeInterval(60)))
    }

    func testNoWarningOnAC() {
        var policy = BatteryWarningPolicy()
        XCTAssertFalse(policy.shouldWarn(for: PowerState(source: .ac, batteryPercent: 5), at: t0))
    }

    func testNoWarningWhenSourceUnknown() {
        var policy = BatteryWarningPolicy()
        XCTAssertFalse(policy.shouldWarn(for: PowerState(source: .unknown, batteryPercent: 5), at: t0))
    }

    func testNoWarningWithoutBatteryReading() {
        var policy = BatteryWarningPolicy()
        XCTAssertFalse(policy.shouldWarn(for: battery(nil), at: t0))
    }

    func testConnectingPowerResetsTheLowPeriod() {
        var policy = BatteryWarningPolicy()
        XCTAssertTrue(policy.shouldWarn(for: battery(15), at: t0))
        XCTAssertFalse(policy.shouldWarn(for: PowerState(source: .ac, batteryPercent: 15), at: t0.addingTimeInterval(60)))
        XCTAssertTrue(policy.shouldWarn(for: battery(15), at: t0.addingTimeInterval(120)))
    }

    func testRepeatingWarnsAgainAfterTheInterval() {
        var policy = BatteryWarningPolicy(settings: BatteryWarningSettings(thresholdPercent: 20, repeatsWhileLow: true))
        XCTAssertTrue(policy.shouldWarn(for: battery(10), at: t0))
        XCTAssertFalse(policy.shouldWarn(for: battery(10), at: t0.addingTimeInterval(60)))
        XCTAssertTrue(policy.shouldWarn(for: battery(10), at: t0.addingTimeInterval(BatteryWarningSettings.repeatInterval)))
    }

    func testChangingSettingsTakesEffectWithoutRestart() {
        var policy = BatteryWarningPolicy(settings: BatteryWarningSettings(thresholdPercent: 10))
        XCTAssertFalse(policy.shouldWarn(for: battery(15), at: t0))
        policy.updateSettings(BatteryWarningSettings(thresholdPercent: 20))
        XCTAssertTrue(policy.shouldWarn(for: battery(15), at: t0))
    }

    func testWarningSettingsRoundTripThroughCodable() throws {
        let settings = BatteryWarningSettings(thresholdPercent: 30, repeatsWhileLow: true)
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(BatteryWarningSettings.self, from: data), settings)
    }
}
