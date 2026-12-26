import XCTest
import NOVACore
@testable import NOVA

/// The dial's readiness and countdown, and the popover's duration choices. Pure logic, no views.
@MainActor
final class PopoverAndDialTests: XCTestCase {
    private let origin = TimeReading(monotonic: ContinuousClock().now, wall: Date(timeIntervalSinceReferenceDate: 0))

    private func snapshot(_ state: SessionState, remaining: Duration?) -> DashboardSnapshot {
        DashboardSnapshot.make(state: state, remaining: remaining,
                               power: PowerState(source: .ac, batteryPercent: 100),
                               protection: ProductDefaults.batteryProtection, startBlockedReason: nil)
    }

    func testIdleDialShowsReadinessNotACountdown() {
        let dial = SessionDialModel(snapshot: snapshot(.inactive, remaining: nil))
        XCTAssertFalse(dial.isActive)
        XCTAssertEqual(dial.remainingFraction, 1)
        XCTAssertEqual(dial.clock, "", "an idle dial must not show a countdown")
    }

    func testActiveDialShowsRemainingTimeAndDrainingRing() throws {
        let session = KeepAwakeSession(start: origin, displayMode: .keepDisplayOn,
                                       duration: try .limited(seconds: 3_600))
        let dial = SessionDialModel(snapshot: snapshot(.active(session), remaining: .seconds(2_700)))
        XCTAssertTrue(dial.isActive)
        XCTAssertEqual(dial.clock, "45:00")
        XCTAssertEqual(dial.remainingFraction, 0.75, accuracy: 1e-9)
        XCTAssertEqual(dial.spoken, "45 minutes")
    }

    func testRingIsClampedAtEmptyWhenExpiredAtTheInstant() throws {
        let session = KeepAwakeSession(start: origin, displayMode: .keepDisplayOn,
                                       duration: try .limited(seconds: 60))
        let dial = SessionDialModel(snapshot: snapshot(.active(session), remaining: .zero))
        XCTAssertEqual(dial.remainingFraction, 0)
        XCTAssertEqual(dial.clock, "0:00")
    }

    func testDurationChoicesIncludeTheCurrentValueWhenItIsNotAPreset() {
        let harness = TestHarness()
        defer { harness.tearDown() }
        let model = harness.environment.dashboard
        XCTAssertEqual(model.durationChoices, DashboardModel.durationPresetMinutes)
        model.setDurationMinutes(45)
        XCTAssertEqual(model.durationChoices, ([15, 30, 45, 60, 120, 240, 480, 720, 1_440]))
        XCTAssertEqual(model.setup.minutes, 45)
    }

    func testChoosingAPresetStoresItAndPersists() {
        let harness = TestHarness()
        defer { harness.tearDown() }
        harness.environment.dashboard.setDurationMinutes(1_440)
        XCTAssertEqual(AppPreferences(defaults: harness.defaults).setup.minutes, 1_440)
    }

    func testDurationLabels() {
        XCTAssertEqual(Copy.durationLabel(minutes: 15), "15 minutes")
        XCTAssertEqual(Copy.durationLabel(minutes: 60), "1 hour")
        XCTAssertEqual(Copy.durationLabel(minutes: 120), "2 hours")
        XCTAssertEqual(Copy.durationLabel(minutes: 90), "1 hour 30 minutes")
        XCTAssertEqual(Copy.durationLabel(minutes: 1_440), "24 hours")
    }
}
