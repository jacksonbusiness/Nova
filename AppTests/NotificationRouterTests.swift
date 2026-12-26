import XCTest
import NOVACore
import NOVASystem
@testable import NOVA

/// Records deliveries and reports a fixed authorization. Never touches the real Notification Center.
@MainActor
final class RecordingNotificationCenter: NotificationCenterClient {
    var status: NotificationAuthorization
    private(set) var delivered: [(identifier: String, title: String)] = []

    init(status: NotificationAuthorization = .authorized) { self.status = status }

    func authorization() async -> NotificationAuthorization { status }
    func requestAuthorization() async throws -> Bool { status = .authorized; return true }
    func deliver(identifier: String, title: String, body: String) async throws {
        delivered.append((identifier, title))
    }
}

@MainActor
final class NotificationRouterTests: XCTestCase {
    private var center: RecordingNotificationCenter!
    private var power: PowerState!
    private var router: NotificationRouter!

    override func setUp() async throws {
        center = RecordingNotificationCenter()
        power = PowerState(source: .battery, batteryPercent: 80)
        let manager = NotificationManager(center: center, preferences: NotificationPreferences(), persist: { _ in })
        await manager.refreshAuthorization()
        router = NotificationRouter(
            manager: manager,
            batterySettings: BatteryWarningSettings(),
            readPowerState: { [unowned self] in self.power },
            persistBattery: { _ in })
    }

    private var identifiers: [String] { center.delivered.map(\.identifier) }

    /// Notifications are posted from tasks; wait until the expected count arrives or the time runs out.
    private func waitForDeliveries(_ count: Int, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<200 where center.delivered.count < count {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(center.delivered.count, count, file: file, line: line)
    }

    private func session(minutes: Double) throws -> KeepAwakeSession {
        let start = TimeReading(monotonic: ContinuousClock.now, wall: Date())
        return KeepAwakeSession(start: start, displayMode: .allowDisplaySleep,
                                duration: try .limited(seconds: minutes * 60))
    }

    private func completed(_ reason: SessionEndReason) throws -> CompletedSession {
        let s = try session(minutes: 60)
        return CompletedSession(session: s, endedAt: TimeReading(monotonic: ContinuousClock.now, wall: Date()),
                                endReason: reason)
    }

    // MARK: - Session events

    func testManualSessionEndIsSilentByDefault() async throws {
        router.sessionEnded(try completed(.userStopped))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(identifiers.isEmpty, "session-ended is off by default")
    }

    func testBatteryProtectionStopIsNotifiedByDefault() async throws {
        router.sessionEnded(try completed(.batteryProtection))
        await waitForDeliveries(1)
        XCTAssertEqual(identifiers, ["battery.protection"])
    }

    func testQuitDoesNotNotify() async throws {
        router.sessionEnded(try completed(.quit))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(identifiers.isEmpty)
    }

    func testEndingSoonFiresForAShortSessionWhenEnabled() async throws {
        let manager = router.manager
        await manager.setEnabled(.sessionEndingSoon, true)
        router.sessionStarted(try session(minutes: 2))
        await waitForDeliveries(1)
        XCTAssertEqual(identifiers, ["session.endingSoon"])
    }

    func testEndingSoonIsCancelledWhenTheSessionEnds() async throws {
        await router.manager.setEnabled(.sessionEndingSoon, true)
        router.sessionStarted(try session(minutes: 60))
        router.sessionEnded(try completed(.userStopped))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(identifiers.contains("session.endingSoon"))
    }

    // MARK: - Schedule and assertion events

    func testScheduleActivationNotifiesOnlyWhenEnabled() async throws {
        router.powerActivity(.scheduleActivated, message: "Work started.")
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(identifiers.isEmpty, "schedule-started is off by default")

        await router.manager.setEnabled(.scheduleStarted, true)
        router.powerActivity(.scheduleActivated, message: "Work started.")
        await waitForDeliveries(1)
        XCTAssertEqual(identifiers, ["schedule.started"])
    }

    func testAssertionFailureNotifiesByDefault() async throws {
        router.powerActivity(.assertionFailed, message: "macOS refused the request.")
        await waitForDeliveries(1)
        XCTAssertEqual(identifiers, ["assertion.failed"])
    }

    func testRepeatedAssertionFailureIsRateLimited() async throws {
        router.powerActivity(.assertionFailed, message: "refused")
        router.powerActivity(.assertionFailed, message: "refused")
        await waitForDeliveries(1)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(identifiers.count, 1, "the same event must not spam")
    }

    // MARK: - Battery

    func testLowBatteryWarningFiresOnceAtThreshold() async {
        power = PowerState(source: .battery, batteryPercent: 15)
        router.evaluateBattery()
        router.evaluateBattery()
        await waitForDeliveries(1)
        XCTAssertEqual(identifiers, ["battery.low"])
    }

    func testNoLowBatteryWarningOnAC() async {
        power = PowerState(source: .ac, batteryPercent: 5)
        router.evaluateBattery()
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(identifiers.isEmpty)
    }

    func testRaisingThresholdWarnsWithoutWaitingForTheNextTick() async {
        power = PowerState(source: .battery, batteryPercent: 30)
        router.evaluateBattery()
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(identifiers.isEmpty)
        router.updateBatterySettings(BatteryWarningSettings(thresholdPercent: 35))
        await waitForDeliveries(1)
        XCTAssertEqual(identifiers, ["battery.low"])
    }

    // MARK: - Denied permission

    func testDeniedPermissionPostsNothing() async throws {
        center.status = .denied
        await router.manager.refreshAuthorization()
        await router.manager.setEnabled(.scheduleStarted, true)
        router.powerActivity(.scheduleActivated, message: "Work started.")
        power = PowerState(source: .battery, batteryPercent: 5)
        router.evaluateBattery()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(identifiers.isEmpty)
    }
}
