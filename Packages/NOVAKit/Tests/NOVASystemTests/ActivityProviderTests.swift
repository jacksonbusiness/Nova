import XCTest
@testable import NOVASystem

@MainActor
final class ActivityProviderTests: XCTestCase {
    // Exercises the real ProcessInfo activity API. It creates and releases power assertions briefly
    // and needs no hardware. Assertion-level checks are manual (docs/TECHNICAL_VALIDATION.md).
    func testBeginAndEndBothDisplayModesDoNotThrow() throws {
        let provider = ProcessInfoActivityProvider()
        for preventDisplaySleep in [true, false] {
            let token = try provider.beginActivity(preventDisplaySleep: preventDisplaySleep,
                                                   reason: "NOVA unit test")
            provider.endActivity(token)
        }
    }
}
