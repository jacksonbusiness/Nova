import Foundation
import NOVACore
import Observation

/// Errors for requests the session controller refuses. Refused requests change nothing.
public enum SessionControllerError: Error, Equatable, Sendable {
    /// A start was requested while a session is active.
    case sessionAlreadyActive
    /// Battery protection would end a session immediately, so the start is refused.
    case batteryProtectionBlocksStart(batteryPercent: Int?)
    /// The session model refused the request (duration or limit).
    case session(SessionError)
    /// The system activity could not be established. The session was not started.
    case activityUnavailable(ActivityError)
}

/// A change of session state that the rest of the app may record (history, notifications).
public enum SessionEvent: Equatable, Sendable {
    case started(KeepAwakeSession)
    case ended(CompletedSession)
}

/// The single owner of the active keep-awake session and its system activity.
///
/// Invariant (checked by `isConsistent`): a system activity is held if and only if the session
/// machine has an active session. Every path that ends a session goes through `releaseAfterEnd()`,
/// which ends the activity exactly once.
///
/// Confinement: the controller is main-actor isolated. Timers, notifications, and power callbacks
/// reach it only through main-actor closures, and generation numbers stop stale callbacks from
/// affecting a newer session.
///
/// Time: every deadline is monotonic (`ContinuousClock`, which keeps counting during sleep), so
/// wall-clock changes cannot extend or shorten a session. Wall-clock time is kept for history only.
/// See docs/ARCHITECTURE.md, 2.3, for the full clock and sleep behavior.
@MainActor
@Observable
public final class SessionController {
    /// Re-check interval while a session is active. A safety net: it bounds how late an expiry or
    /// battery check can be if a wakeup or power notification is lost. Not a product setting.
    public static let heartbeatInterval: Duration = .seconds(60)

    private static let activityReason = "NOVA keep-awake session"

    private var machine: SessionMachine
    public var state: SessionState { machine.state }
    public private(set) var batteryProtection: BatteryProtection

    private var activityToken: NSObjectProtocol?
    private var wakeups: [ScheduledWakeup] = []
    /// Incremented whenever a session starts or ends. Wakeups from an older generation are ignored.
    private var generation: UInt64 = 0

    private let activity: any ActivityProviding
    private let clock: any SessionClock
    private let scheduler: any WakeupScheduler
    private let readPowerState: @MainActor () -> PowerState

    /// Receives session starts and ends. Observers record them; they never change session state.
    public var eventSink: (@MainActor (SessionEvent) -> Void)?

    public init(
        limits: SessionLimits = ProductDefaults.sessionLimits,
        batteryProtection: BatteryProtection = ProductDefaults.batteryProtection,
        activity: any ActivityProviding,
        clock: any SessionClock,
        scheduler: any WakeupScheduler,
        readPowerState: @escaping @MainActor () -> PowerState
    ) {
        self.machine = SessionMachine(limits: limits)
        self.batteryProtection = batteryProtection
        self.activity = activity
        self.clock = clock
        self.scheduler = scheduler
        self.readPowerState = readPowerState
    }

    /// Whether the activity and the session state agree. Used by tests and diagnostics.
    public var isConsistent: Bool {
        (activityToken != nil) == machine.isActive
    }

    /// Whether a system activity is currently held.
    public var holdsActivity: Bool { activityToken != nil }

    // MARK: - Commands

    /// Starts a session.
    ///
    /// Order: reject if a session is active; read power; refuse if battery protection requires it;
    /// create the session in the model (validating duration and limit); begin the system activity.
    /// The session is reported active only after the activity has been established. If the activity
    /// fails, the candidate session is discarded and the state is unchanged.
    @discardableResult
    public func startSession(displayMode: DisplayMode, duration: SessionDuration) throws -> SessionOutcome {
        let prepared = try prepareStart(displayMode: displayMode, duration: duration)

        let token: NSObjectProtocol
        do {
            token = try activity.beginActivity(
                preventDisplaySleep: displayMode.preventsDisplaySleep,
                reason: Self.activityReason)
        } catch let error as ActivityError {
            throw SessionControllerError.activityUnavailable(error)
        } catch {
            throw SessionControllerError.activityUnavailable(.unavailable)
        }

        machine = prepared.candidate
        activityToken = token
        generation &+= 1
        armWakeups()
        if let session = machine.activeSession { eventSink?(.started(session)) }
        return prepared.outcome
    }

    /// The reason a start would be refused right now, or `nil` if it would succeed. Changes no state.
    /// The UI uses this to explain a disabled Start button. `startSession` applies the same checks.
    public func startRefusal(displayMode: DisplayMode, duration: SessionDuration) -> SessionControllerError? {
        do {
            _ = try prepareStart(displayMode: displayMode, duration: duration)
            return nil
        } catch let error as SessionControllerError {
            return error
        } catch {
            return .activityUnavailable(.unavailable)
        }
    }

    /// Time left in the active session, measured on the monotonic clock. `nil` when no session is active
    /// or the session is indefinite.
    public func remainingTime() -> Duration? {
        machine.activeSession?.remaining(at: clock.reading.monotonic)
    }

    /// Every check before the activity is begun. Pure with respect to controller state: it works on a
    /// copy of the machine, and the caller decides whether to commit the copy.
    private func prepareStart(
        displayMode: DisplayMode,
        duration: SessionDuration
    ) throws -> (candidate: SessionMachine, outcome: SessionOutcome) {
        if machine.isActive { throw SessionControllerError.sessionAlreadyActive }

        let reading = clock.reading
        let power = readPowerState()
        if batteryProtection.shouldEndSession(for: power) {
            throw SessionControllerError.batteryProtectionBlocksStart(batteryPercent: power.batteryPercent)
        }

        var candidate = machine
        do {
            let outcome = try candidate.start(at: reading, displayMode: displayMode, duration: duration)
            return (candidate, outcome)
        } catch let error as SessionError {
            throw SessionControllerError.session(error)
        }
    }

    /// Stops the active session. Idempotent: with no active session, returns `.unchanged`.
    @discardableResult
    public func stopSession() -> SessionOutcome {
        endSession(.userStopped)
    }

    /// Called when the application is about to terminate. Ends any session with the `quit` reason.
    /// Safe to call more than once.
    public func handleApplicationWillTerminate() {
        endSession(.quit)
    }

    /// Called after the Mac wakes. Reconciles the session against its monotonic deadline (a deadline
    /// passed during sleep ends the session at that deadline) and re-checks battery protection.
    public func handleSystemDidWake() {
        reconcile()
    }

    /// Called when the power source may have changed. Re-checks battery protection. Switching to AC
    /// power never ends a session, because the rule applies only on battery.
    public func handlePowerSourceChanged() {
        reconcile()
    }

    /// Replaces the battery protection settings. Takes effect immediately if a session is active.
    public func updateBatteryProtection(_ rule: BatteryProtection) {
        batteryProtection = rule
        reconcile()
    }

    // MARK: - Internal transitions

    /// Evaluates expiry, then battery protection, then re-arms wakeups for a session that continues.
    private func reconcile() {
        let reading = clock.reading
        if case .ended(let completed) = machine.evaluateExpiry(at: reading) {
            releaseAfterEnd()
            eventSink?(.ended(completed))
            return
        }
        guard machine.isActive else { return }
        if batteryProtection.shouldEndSession(for: readPowerState()) {
            endSession(.batteryProtection)
            return
        }
        armWakeups()
    }

    @discardableResult
    private func endSession(_ reason: StopReason) -> SessionOutcome {
        let outcome: SessionOutcome
        do {
            outcome = try machine.stop(at: clock.reading, because: reason)
        } catch {
            // Unreachable with a monotonic clock: the reading is never earlier than the start, because
            // the start reading came from the same clock. Surfacing it as a crash flags a clock bug.
            assertionFailure("Monotonic clock reading precedes session start: \(error)")
            return .unchanged
        }
        if case .ended(let completed) = outcome {
            releaseAfterEnd()
            eventSink?(.ended(completed))
        }
        return outcome
    }

    /// The only place that ends the system activity. Also cancels every pending wakeup, so
    /// nothing scheduled for this session can run afterwards.
    private func releaseAfterEnd() {
        generation &+= 1
        cancelWakeups()
        if let token = activityToken {
            activityToken = nil
            activity.endActivity(token)
        }
    }

    private func armWakeups() {
        cancelWakeups()
        guard let session = machine.activeSession else { return }
        let owned = generation
        if let end = session.scheduledEnd {
            wakeups.append(scheduler.schedule(at: end) { [weak self] in
                self?.handleWakeup(generation: owned)
            })
        }
        let heartbeat = clock.reading.monotonic.advanced(by: Self.heartbeatInterval)
        wakeups.append(scheduler.schedule(at: heartbeat) { [weak self] in
            self?.handleWakeup(generation: owned)
        })
    }

    private func cancelWakeups() {
        wakeups.forEach { $0.cancel() }
        wakeups.removeAll()
    }

    /// Ignores wakeups from an older session, even if cancellation did not stop them.
    private func handleWakeup(generation owned: UInt64) {
        guard owned == generation, machine.isActive else { return }
        reconcile()
    }
}
