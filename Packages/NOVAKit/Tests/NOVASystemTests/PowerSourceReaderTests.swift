import XCTest
import NOVACore
@testable import NOVASystem

final class PowerSourceReaderTests: XCTestCase {
    // Environment-independent: CI runners and desktop Macs have no internal battery,
    // so only invariants are asserted. Live values are checked in docs/TECHNICAL_VALIDATION.md.
    func testReadingIsWithinValidRange() {
        let state = PowerSourceReader.currentState()
        if let percent = state.batteryPercent {
            XCTAssertTrue((0...100).contains(percent))
        }
        if state.source == .battery {
            XCTAssertNotNil(state.batteryPercent, "On battery power a charge reading is expected.")
        }
    }
}
