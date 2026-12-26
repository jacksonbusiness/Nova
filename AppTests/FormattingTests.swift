import XCTest
import NOVACore
import NOVASystem
@testable import NOVA

final class FormattingTests: XCTestCase {
    func testClockFormatUnderAnHour() {
        XCTAssertEqual(DurationFormat.clock(.seconds(0)), "0:00")
        XCTAssertEqual(DurationFormat.clock(.seconds(65)), "1:05")
        XCTAssertEqual(DurationFormat.clock(.seconds(3599)), "59:59")
    }

    func testClockFormatWithHours() {
        XCTAssertEqual(DurationFormat.clock(.seconds(3600)), "1:00:00")
        XCTAssertEqual(DurationFormat.clock(.seconds(3723)), "1:02:03")
        XCTAssertEqual(DurationFormat.clock(.seconds(86_400)), "24:00:00")
    }

    func testClockFormatClampsNegativeToZero() {
        XCTAssertEqual(DurationFormat.clock(.seconds(-5)), "0:00")
    }

    func testSpokenFormIsReadableAndPluralised() {
        XCTAssertEqual(DurationFormat.spoken(.seconds(3600)), "1 hour")
        XCTAssertEqual(DurationFormat.spoken(.seconds(300)), "5 minutes")
        XCTAssertEqual(DurationFormat.spoken(.seconds(3900)), "1 hour, 5 minutes")
        XCTAssertEqual(DurationFormat.spoken(.seconds(1)), "1 second")
    }

    func testSessionErrorCopyExistsForEveryCase() {
        let cases: [SessionControllerError] = [
            .sessionAlreadyActive,
            .batteryProtectionBlocksStart(batteryPercent: 12),
            .batteryProtectionBlocksStart(batteryPercent: nil),
            .session(.durationExceedsLimit(maximumSeconds: 86_400)),
            .session(.indefiniteNotAllowed),
            .session(.invalidDuration),
            .session(.alreadyActive),
            .session(.timeBeforeStart),
            .activityUnavailable(.unavailable),
        ]
        for error in cases {
            XCTAssertFalse(Copy.sessionError(error).isEmpty, "\(error)")
        }
    }

    func testBatteryCopyNamesTheChargeAndThreshold() {
        let copy = Copy.sessionError(.batteryProtectionBlocksStart(batteryPercent: 12))
        XCTAssertTrue(copy.contains("12%"))
        XCTAssertEqual(Copy.endReason(.batteryProtection, thresholdPercent: 20), "Stopped because the battery reached 20%.")
    }

    func testPowerSummaryDescribesSourceAndCharge() {
        XCTAssertEqual(Copy.power(PowerState(source: .battery, batteryPercent: 87)), "On battery · 87%")
        XCTAssertEqual(Copy.power(PowerState(source: .ac, batteryPercent: nil)), "Plugged in")
        XCTAssertEqual(Copy.power(PowerState(source: .unknown, batteryPercent: nil)), "Power source unknown")
    }

    func testProtectionSummary() {
        XCTAssertEqual(Copy.protection(BatteryProtection(isEnabled: true, thresholdPercent: 20)),
                       "Stops below 20% on battery")
        XCTAssertEqual(Copy.protection(BatteryProtection(isEnabled: false, thresholdPercent: 20)), "Off")
    }

    func testBatterySymbolFollowsCharge() {
        XCTAssertEqual(Copy.batterySymbol(for: PowerState(source: .battery, batteryPercent: 5)), "battery.0")
        XCTAssertEqual(Copy.batterySymbol(for: PowerState(source: .battery, batteryPercent: 50)), "battery.50")
        XCTAssertEqual(Copy.batterySymbol(for: PowerState(source: .battery, batteryPercent: 100)), "battery.100")
        XCTAssertEqual(Copy.batterySymbol(for: PowerState(source: .ac, batteryPercent: 100)), "powerplug.fill")
    }
}
