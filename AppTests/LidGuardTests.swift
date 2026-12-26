import XCTest
import NOVACore
import NOVASystem
@testable import NOVA

/// The start guard: a keep-awake start waits until the user decides about lid-closed protection, and the
/// protection status only reads "active" when macOS confirms it.
@MainActor
final class LidGuardTests: XCTestCase {
    private func harness(notSetUp: Bool) -> TestHarness {
        let harness = TestHarness()
        harness.environment.dashboard.lidProtectionNotSetUp = { notSetUp }
        return harness
    }

    func testAStartIsHeldUntilTheUserDecidesWhenProtectionIsNotSetUp() {
        let harness = harness(notSetUp: true)
        XCTAssertFalse(harness.environment.dashboard.start())
        XCTAssertTrue(harness.environment.dashboard.lidDecisionPending)
        XCTAssertFalse(harness.environment.dashboard.isSessionActive, "nothing starts without the user's choice")
    }

    func testStartWithoutProtectionStartsTheSessionTheUserAsked() {
        let harness = harness(notSetUp: true)
        _ = harness.environment.dashboard.start()
        XCTAssertTrue(harness.environment.dashboard.startWithoutLidProtection())
        XCTAssertTrue(harness.environment.dashboard.isSessionActive)
        XCTAssertFalse(harness.environment.dashboard.lidDecisionPending)
    }

    func testCancellingLeavesNothingRunning() {
        let harness = harness(notSetUp: true)
        _ = harness.environment.dashboard.start()
        harness.environment.dashboard.cancelLidDecision()
        XCTAssertFalse(harness.environment.dashboard.lidDecisionPending)
        XCTAssertFalse(harness.environment.dashboard.isSessionActive)
    }

    func testAPresetWaitsAndKeepsItsNameForWhenTheUserStartsAnyway() throws {
        let harness = harness(notSetUp: true)
        let preset = try XCTUnwrap(PowerPreset.builtIns.first)
        XCTAssertFalse(harness.environment.dashboard.applyPreset(preset))
        XCTAssertTrue(harness.environment.dashboard.lidDecisionPending)
        XCTAssertNil(harness.environment.dashboard.activePresetName)
        XCTAssertTrue(harness.environment.dashboard.startWithoutLidProtection())
        XCTAssertEqual(harness.environment.dashboard.activePresetName, preset.name)
    }

    func testWhenProtectionIsSetUpTheStartIsNotHeld() {
        let harness = harness(notSetUp: false)
        XCTAssertTrue(harness.environment.dashboard.start())
        XCTAssertFalse(harness.environment.dashboard.lidDecisionPending)
    }

    func testAnActiveSessionIsNeverHeldByTheGuard() {
        let harness = harness(notSetUp: false)
        XCTAssertTrue(harness.environment.dashboard.start())
        harness.environment.dashboard.lidProtectionNotSetUp = { true }
        _ = harness.environment.dashboard.start()
        XCTAssertFalse(harness.environment.dashboard.lidDecisionPending, "the guard does not raise a dialog for a running session")
    }

    // MARK: - Status

    func testStatusIsNotSetUpWithoutThePermission() {
        let harness = TestHarness()
        XCTAssertEqual(harness.environment.lidClosed.protection, .notSetUp)
        XCTAssertTrue(harness.environment.lidClosed.protection.message.contains("not set up"))
    }

    func testTheGuardIsOnlyInTheLiveEnvironment() {
        let harness = TestHarness()
        XCTAssertFalse(harness.environment.dashboard.lidDecisionPending)
        XCTAssertTrue(harness.environment.dashboard.start(), "tests and UI tests are not held by the guard")
    }
}
