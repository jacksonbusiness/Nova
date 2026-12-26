import XCTest
import NOVACore
@testable import NOVA

final class SessionSetupTests: XCTestCase {
    func testDefaultsAreOneHourAndAllowDisplaySleep() {
        XCTAssertEqual(SessionSetup.default.minutes, 60)
        XCTAssertEqual(SessionSetup.default.displayMode, .allowDisplaySleep)
    }

    func testMaximumMatchesTheProductSessionLimit() {
        // Keeps the UI maximum from drifting away from the limit the controller enforces.
        XCTAssertEqual(ProductDefaults.sessionLimits.maximum.length, .seconds(SessionSetup.maximumMinutes * 60))
        XCTAssertEqual(SessionSetup.maximumMinutes, 1_440)
    }

    func testZeroMinutesIsRejectedAsBelowMinimum() {
        let setup = SessionSetup(displayMode: .keepDisplayOn, minutes: 0)
        XCTAssertThrowsError(try setup.validatedDuration()) {
            XCTAssertEqual($0 as? SessionSetup.ValidationError, .belowMinimum)
        }
    }

    func testOneMinuteIsTheSmallestAcceptedDuration() throws {
        let duration = try SessionSetup(displayMode: .keepDisplayOn, minutes: 1).validatedDuration()
        XCTAssertEqual(duration.length, .seconds(60))
    }

    func testExactlyTwentyFourHoursIsAccepted() throws {
        let duration = try SessionSetup(displayMode: .keepDisplayOn, minutes: 1_440).validatedDuration()
        XCTAssertEqual(duration.length, .seconds(86_400))
    }

    func testOneMinuteOverTheMaximumIsRejected() {
        let setup = SessionSetup(displayMode: .keepDisplayOn, minutes: 1_441)
        XCTAssertThrowsError(try setup.validatedDuration()) {
            XCTAssertEqual($0 as? SessionSetup.ValidationError, .exceedsMaximum)
        }
    }

    func testHoursAndMinuteComponentsAreDerivedFromTotal() {
        let setup = SessionSetup(displayMode: .keepDisplayOn, minutes: 125)
        XCTAssertEqual(setup.hours, 2)
        XCTAssertEqual(setup.minuteComponent, 5)
    }
}
