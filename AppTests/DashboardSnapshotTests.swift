import XCTest
import NOVACore
@testable import NOVA

/// The pure snapshot builder. No controller, no clock, no views.
final class DashboardSnapshotTests: XCTestCase {
    private let rule = BatteryProtection(isEnabled: true, thresholdPercent: 20)
    private let power = PowerState(source: .ac, batteryPercent: 100)
    private let origin = TimeReading(monotonic: ContinuousClock().now, wall: Date(timeIntervalSinceReferenceDate: 0))

    private func active(minutes: Double) throws -> SessionState {
        .active(KeepAwakeSession(start: origin, displayMode: .keepDisplayOn,
                                 duration: try .limited(seconds: minutes * 60)))
    }

    func testInactiveSnapshotIsReadyAndNotActive() {
        let snapshot = DashboardSnapshot.make(state: .inactive, remaining: nil, power: power,
                                              protection: rule, startBlockedReason: nil)
        XCTAssertEqual(snapshot.phase, .ready)
        XCTAssertFalse(snapshot.isActive)
        XCTAssertNil(snapshot.elapsedFraction)
    }

    func testActiveSnapshotCarriesModeDurationAndRemaining() throws {
        let snapshot = DashboardSnapshot.make(state: try active(minutes: 10), remaining: .seconds(300),
                                              power: power, protection: rule, startBlockedReason: nil)
        XCTAssertTrue(snapshot.isActive)
        XCTAssertEqual(snapshot.displayMode, .keepDisplayOn)
        XCTAssertEqual(snapshot.totalDuration, .seconds(600))
        XCTAssertEqual(snapshot.remaining, .seconds(300))
    }

    func testElapsedFractionIsHalfwayAtHalfRemaining() throws {
        let snapshot = DashboardSnapshot.make(state: try active(minutes: 10), remaining: .seconds(300),
                                              power: power, protection: rule, startBlockedReason: nil)
        XCTAssertEqual(snapshot.elapsedFraction ?? -1, 0.5, accuracy: 1e-9)
    }

    func testElapsedFractionIsClampedToUnitRange() throws {
        let full = DashboardSnapshot.make(state: try active(minutes: 10), remaining: .seconds(9_999),
                                          power: power, protection: rule, startBlockedReason: nil)
        XCTAssertEqual(full.elapsedFraction, 0)
        let done = DashboardSnapshot.make(state: try active(minutes: 10), remaining: .zero,
                                          power: power, protection: rule, startBlockedReason: nil)
        XCTAssertEqual(done.elapsedFraction, 1)
    }

    func testActiveSnapshotHidesStartBlockedReason() throws {
        let snapshot = DashboardSnapshot.make(state: try active(minutes: 10), remaining: .seconds(60),
                                              power: power, protection: rule, startBlockedReason: "stale")
        XCTAssertNil(snapshot.startBlockedReason)
    }

    func testEndedSnapshotKeepsItsReason() throws {
        let completed = CompletedSession(
            session: KeepAwakeSession(start: origin, displayMode: .keepDisplayOn, duration: .indefinite),
            endedAt: origin, endReason: .batteryProtection)
        let snapshot = DashboardSnapshot.make(state: .completed(completed), remaining: nil, power: power,
                                              protection: rule, startBlockedReason: nil)
        XCTAssertEqual(snapshot.phase, .ended(.batteryProtection))
        XCTAssertFalse(snapshot.isActive)
    }
}
