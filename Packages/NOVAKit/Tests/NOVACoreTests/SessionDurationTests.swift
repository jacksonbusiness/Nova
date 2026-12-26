import XCTest
@testable import NOVACore

final class SessionDurationTests: XCTestCase {
    func testLimitedDurationKeepsItsLength() throws {
        XCTAssertEqual(try SessionDuration.limited(seconds: 90).length, .seconds(90))
        XCTAssertFalse(try SessionDuration.limited(seconds: 90).isIndefinite)
    }

    func testIndefiniteHasNoLength() {
        XCTAssertNil(SessionDuration.indefinite.length)
        XCTAssertTrue(SessionDuration.indefinite.isIndefinite)
    }

    func testRejectsZeroNegativeNaNAndInfinite() {
        XCTAssertThrowsError(try SessionDuration.limited(seconds: 0)) {
            XCTAssertEqual($0 as? SessionError, .invalidDuration)
        }
        XCTAssertThrowsError(try SessionDuration.limited(seconds: -1))
        XCTAssertThrowsError(try SessionDuration.limited(seconds: .nan))
        XCTAssertThrowsError(try SessionDuration.limited(seconds: .infinity))
    }

    func testRejectsValuesThatRoundToZeroAtDurationPrecision() {
        // Duration stores attoseconds, so this positive Double becomes zero. It must not produce an
        // empty session.
        XCTAssertThrowsError(try SessionDuration.limited(seconds: .leastNonzeroMagnitude))
    }

    func testAcceptsOneAttosecondLikeValues() throws {
        XCTAssertEqual(try SessionDuration.limited(seconds: 1e-9).length, .seconds(1e-9))
    }

    func testProductMaximumIsTwentyFourHours() {
        XCTAssertEqual(SessionDuration.twentyFourHours.length, .seconds(86_400))
    }
}
