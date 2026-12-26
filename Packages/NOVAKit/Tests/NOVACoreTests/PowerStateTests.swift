import XCTest
@testable import NOVACore

final class PowerStateTests: XCTestCase {
    func testBatteryPercentIsClampedToZeroThroughHundred() {
        XCTAssertEqual(PowerState(source: .battery, batteryPercent: 140).batteryPercent, 100)
        XCTAssertEqual(PowerState(source: .battery, batteryPercent: -3).batteryPercent, 0)
        XCTAssertNil(PowerState(source: .ac, batteryPercent: nil).batteryPercent)
    }
}

final class DisplayModeTests: XCTestCase {
    func testDisplayModeMapsToDisplaySleepPrevention() {
        XCTAssertTrue(DisplayMode.keepDisplayOn.preventsDisplaySleep)
        XCTAssertFalse(DisplayMode.allowDisplaySleep.preventsDisplaySleep)
    }
}
