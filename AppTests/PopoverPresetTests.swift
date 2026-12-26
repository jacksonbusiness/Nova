import XCTest
import NOVACore
@testable import NOVA

@MainActor
final class PopoverPresetTests: XCTestCase {
    func testApplyingAPresetStartsASessionAndNamesIt() throws {
        let harness = TestHarness()
        let dashboard = harness.environment.dashboard
        let work = try XCTUnwrap(PowerPreset.builtIns.first)
        XCTAssertTrue(dashboard.applyPreset(work))
        XCTAssertTrue(dashboard.isSessionActive)
        XCTAssertEqual(dashboard.activePresetName, work.name)
    }

    func testStoppingClearsThePresetName() throws {
        let harness = TestHarness()
        let dashboard = harness.environment.dashboard
        _ = dashboard.applyPreset(try XCTUnwrap(PowerPreset.builtIns.first))
        dashboard.stop()
        XCTAssertNil(dashboard.activePresetName)
        XCTAssertFalse(dashboard.isSessionActive)
    }

    func testAManualStartClearsThePresetName() throws {
        let harness = TestHarness()
        let dashboard = harness.environment.dashboard
        _ = dashboard.applyPreset(try XCTUnwrap(PowerPreset.builtIns.first))
        dashboard.stop()
        _ = dashboard.start()
        XCTAssertNil(dashboard.activePresetName, "a manual session is not a preset")
    }

    func testABlockedPresetRecordsNothing() throws {
        let harness = TestHarness(power: PowerState(source: .battery, batteryPercent: 5))
        let dashboard = harness.environment.dashboard
        XCTAssertFalse(dashboard.applyPreset(try XCTUnwrap(PowerPreset.builtIns.first)))
        XCTAssertNil(dashboard.activePresetName)
        XCTAssertNotNil(dashboard.lastError, "the refusal is shown, not silent")
    }
}
