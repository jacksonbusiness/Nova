import XCTest
import NOVACore
import NOVASystem
@testable import NOVA

@MainActor
final class ManualAssertionFailureTests: XCTestCase {
    func testRefusedManualStartIsRecordedAndSaysNoSessionStarted() {
        let harness = TestHarness()
        harness.activity.failNextBegin = true
        let dashboard = harness.environment.dashboard

        XCTAssertFalse(dashboard.start(), "the refused start must not look like a session")
        XCTAssertFalse(dashboard.isSessionActive)
        XCTAssertNotNil(dashboard.lastError)

        let entries = harness.environment.powerLog.entries
        XCTAssertEqual(entries.map(\.kind), [.assertionFailed], "the refusal is recorded in history")
        XCTAssertTrue(entries.first?.message.contains("no session started") ?? false)
    }

    func testRefusedPresetStartIsRecordedToo() throws {
        let harness = TestHarness()
        harness.activity.failNextBegin = true
        let preset = try XCTUnwrap(PowerPreset.builtIns.first)
        XCTAssertFalse(harness.environment.dashboard.applyPreset(preset))
        XCTAssertEqual(harness.environment.powerLog.entries.map(\.kind), [.assertionFailed])
        XCTAssertNil(harness.environment.dashboard.activePresetName)
    }

    func testSuccessfulStartRecordsNoAssertionFailure() {
        let harness = TestHarness()
        XCTAssertTrue(harness.environment.dashboard.start())
        XCTAssertFalse(harness.environment.powerLog.entries.contains { $0.kind == .assertionFailed })
    }

    func testFailureCallbackFiresOnceForOneRefusal() {
        let harness = TestHarness()
        harness.activity.failNextBegin = true
        var messages: [String] = []
        harness.environment.dashboard.onAssertionFailure = { messages.append($0) }
        _ = harness.environment.dashboard.start()
        XCTAssertEqual(messages.count, 1)
    }
}
