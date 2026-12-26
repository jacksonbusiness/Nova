import Foundation
import NOVACore
import NOVASystem
@testable import NOVA

/// Records activity begin and end. Can be told to fail the next begin.
@MainActor
final class FakeActivity: ActivityProviding {
    private(set) var beginCount = 0
    private(set) var endCount = 0
    private(set) var lastPreventDisplaySleep: Bool?
    var failNextBegin = false

    func beginActivity(preventDisplaySleep: Bool, reason: String) throws -> NSObjectProtocol {
        if failNextBegin {
            failNextBegin = false
            throw ActivityError.unavailable
        }
        beginCount += 1
        lastPreventDisplaySleep = preventDisplaySleep
        return NSObject()
    }

    func endActivity(_ token: NSObjectProtocol) {
        endCount += 1
    }
}

/// A clock the test advances by hand.
final class FakeClock: SessionClock {
    private(set) var reading = TimeReading(monotonic: ContinuousClock().now,
                                           wall: Date(timeIntervalSinceReferenceDate: 50_000))

    func advance(seconds: Double) {
        reading = TimeReading(monotonic: reading.monotonic.advanced(by: .seconds(seconds)),
                              wall: reading.wall.addingTimeInterval(seconds))
    }
}

/// Wakeups never fire in these tests. Expiry is exercised in the package tests.
@MainActor
final class NoopScheduler: WakeupScheduler {
    private struct Handle: ScheduledWakeup { func cancel() {} }

    func schedule(at deadline: ContinuousClock.Instant, perform: @escaping @MainActor () -> Void) -> ScheduledWakeup {
        Handle()
    }
}

/// Power state the test sets directly.
@MainActor
final class FakePower {
    var state: PowerState

    init(_ state: PowerState) {
        self.state = state
    }
}

/// Launch-at-login stand-in with controllable failure and approval states.
@MainActor
final class FakeLoginItem: LoginItemControlling {
    private(set) var isEnabled = false
    var needsApproval = false
    var failNextChange = false

    func setEnabled(_ enabled: Bool) throws {
        if failNextChange {
            failNextChange = false
            throw CocoaError(.fileWriteUnknown)
        }
        isEnabled = enabled
    }
}

/// Builds a composition root with fakes and an isolated preferences suite.
@MainActor
struct TestHarness {
    let suiteName = "com.jacksonbusiness.nova.apptests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let preferences: AppPreferences
    let activity = FakeActivity()
    let clock = FakeClock()
    let power: FakePower
    let loginItem = FakeLoginItem()
    let environment: AppEnvironment

    init(power: PowerState = PowerState(source: .ac, batteryPercent: 100)) {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        self.defaults = defaults
        self.preferences = AppPreferences(defaults: defaults)
        let fakePower = FakePower(power)
        self.power = fakePower
        self.environment = AppEnvironment(
            activityProvider: activity,
            clock: clock,
            scheduler: NoopScheduler(),
            readPowerState: { fakePower.state },
            preferences: preferences,
            loginItem: loginItem
        )
    }

    /// A second environment over the same preferences, as after a relaunch.
    func relaunched() -> AppEnvironment {
        AppEnvironment(
            activityProvider: FakeActivity(),
            clock: FakeClock(),
            scheduler: NoopScheduler(),
            readPowerState: { [power] in power.state },
            preferences: AppPreferences(defaults: defaults),
            loginItem: FakeLoginItem()
        )
    }

    func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }
}
