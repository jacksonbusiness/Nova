import Foundation
import NOVACore
import NOVASystem
import Observation

/// Everything the dashboard and menu bar show, derived from the controller's state at one moment.
/// Pure value: built by `DashboardSnapshot.make`, which takes only inputs, so it is testable.
struct DashboardSnapshot: Equatable {
    enum Phase: Equatable {
        case ready
        case active
        case ended(SessionEndReason)
    }

    let phase: Phase
    let displayMode: DisplayMode?
    let totalDuration: Duration?
    let remaining: Duration?
    let power: PowerState
    let protection: BatteryProtection
    /// Why Start is unavailable right now, in words for the user. `nil` when Start is allowed.
    let startBlockedReason: String?

    var isActive: Bool { phase == .active }

    /// Share of the session that has passed, from 0 to 1. `nil` when no finite session is active.
    var elapsedFraction: Double? {
        guard let total = totalDuration, let remaining, phase == .active else { return nil }
        let totalSeconds = DurationFormat.seconds(of: total)
        guard totalSeconds > 0 else { return nil }
        let left = DurationFormat.seconds(of: remaining)
        return min(max(1 - left / totalSeconds, 0), 1)
    }

    static func make(
        state: SessionState,
        remaining: Duration?,
        power: PowerState,
        protection: BatteryProtection,
        startBlockedReason: String?
    ) -> DashboardSnapshot {
        switch state {
        case .inactive:
            return DashboardSnapshot(phase: .ready, displayMode: nil, totalDuration: nil, remaining: nil,
                                     power: power, protection: protection, startBlockedReason: startBlockedReason)
        case .active(let session):
            return DashboardSnapshot(phase: .active, displayMode: session.displayMode,
                                     totalDuration: session.duration.length, remaining: remaining,
                                     power: power, protection: protection, startBlockedReason: nil)
        case .completed(let completed):
            return DashboardSnapshot(phase: .ended(completed.endReason), displayMode: nil, totalDuration: nil,
                                     remaining: nil, power: power, protection: protection,
                                     startBlockedReason: startBlockedReason)
        }
    }
}

/// Presentation model for the dashboard and menu bar. Owns no session state: it reads the single
/// `SessionController` and sends it commands. Also holds the editable setup, which is persisted.
@MainActor
@Observable
final class DashboardModel {
    /// The preset that started the current session, if any. Cleared by a manual start or a stop.
    private(set) var activePresetName: String?

    private(set) var setup: SessionSetup
    /// A message shown after a refused command. Cleared by the next successful command or by dismissal.
    private(set) var lastError: String?
    /// Incremented when power may have changed (power-source notification, wake). Power is not
    /// observable state, so this lets views that show power refresh without a timer.
    private(set) var powerRevision = 0

    private let controller: SessionController
    private let readPowerState: @MainActor () -> PowerState
    private let preferences: AppPreferences

    init(controller: SessionController, readPowerState: @escaping @MainActor () -> PowerState, preferences: AppPreferences) {
        self.controller = controller
        self.readPowerState = readPowerState
        self.preferences = preferences
        self.setup = preferences.setup
    }

    /// The current picture, computed on demand. Views call this from a timeline, so it runs once per tick.
    /// True while a session is active. Views use this to run the once-per-second refresh only then.
    var isSessionActive: Bool { controller.state.isActiveForUI }

    /// Call when power may have changed. Views that read `snapshot()` update.
    func notePowerChanged() {
        powerRevision &+= 1
    }

    func snapshot() -> DashboardSnapshot {
        _ = powerRevision   // Establishes the dependency, so power changes invalidate views.
        let power = readPowerState()
        let state = controller.state
        // Only an inactive dashboard can start a session, so the start preflight runs only then.
        // This avoids a controller check on every tick while a session runs.
        let blocked = state.isActiveForUI ? nil : startBlockedReason()
        return DashboardSnapshot.make(
            state: state,
            remaining: controller.remainingTime(),
            power: power,
            protection: controller.batteryProtection,
            startBlockedReason: blocked
        )
    }

    /// The reason Start is unavailable: a setup problem first, then whatever the controller would refuse.
    private func startBlockedReason() -> String? {
        do {
            let duration = try setup.validatedDuration()
            return controller.startRefusal(displayMode: setup.displayMode, duration: duration).map(Copy.sessionError)
        } catch let error as SessionSetup.ValidationError {
            return Copy.setupError(error)
        } catch {
            return "Choose a valid duration."
        }
    }

    // MARK: - Setup edits (validated and persisted at each change)

    func setDisplayMode(_ mode: DisplayMode) {
        setup.displayMode = mode
        preferences.setup = setup
    }

    /// Presets offered by the popover. The dashboard's hours and minutes pickers can set any value in range.
    static let durationPresetMinutes = [15, 30, 60, 120, 240, 480, 720, 1_440]

    /// Presets, plus the current value when it is not a preset, so the picker always shows the real choice.
    var durationChoices: [Int] {
        let presets = Self.durationPresetMinutes
        return presets.contains(setup.minutes) ? presets : (presets + [setup.minutes]).sorted()
    }

    /// Sets the duration in whole minutes. Stores any value; validation reports anything out of range.
    func setDurationMinutes(_ minutes: Int) {
        setMinutes(minutes)
    }

    func setHours(_ hours: Int) {
        setMinutes(hours * 60 + setup.minuteComponent)
    }

    func setMinuteComponent(_ minute: Int) {
        setMinutes(setup.hours * 60 + minute)
    }

    /// Stores any value, including one above the maximum. Validation reports it before Start is allowed.
    private func setMinutes(_ minutes: Int) {
        setup.minutes = max(minutes, 0)
        preferences.setup = setup
    }

    // MARK: - Commands

    /// Called when macOS refuses a manual session's power request. The app routes it to history and notifications.
    var onAssertionFailure: ((String) -> Void)?

    /// Reports whether lid-closed protection is not set up. Set by the composition root. Used to stop a keep-awake
    /// start until the user has chosen: set it up, or start without it.
    var lidProtectionNotSetUp: () -> Bool = { false }
    /// True when a start is waiting for the user's choice about lid-closed protection. The window shows a dialog.
    private(set) var lidDecisionPending = false
    private var lidDecisionAcknowledged = false
    private var pendingPresetName: String?

    /// Starts a session with the current setup. Validates input first, then asks the controller.
    /// Returns `true` if a session started.
    @discardableResult
    func start() -> Bool {
        if !isSessionActive && !lidDecisionAcknowledged && lidProtectionNotSetUp() {
            lidDecisionPending = true
            return false
        }
        lidDecisionAcknowledged = false
        lidDecisionPending = false
        lastError = nil
        activePresetName = nil
        let duration: SessionDuration
        do {
            duration = try setup.validatedDuration()
        } catch let error as SessionSetup.ValidationError {
            lastError = Copy.setupError(error)
            return false
        } catch {
            lastError = "Choose a valid duration."
            return false
        }
        do {
            try controller.startSession(displayMode: setup.displayMode, duration: duration)
            return true
        } catch let error as SessionControllerError {
            lastError = Copy.sessionError(error)
            if case .activityUnavailable = error {
                onAssertionFailure?("Could not keep the Mac awake. macOS did not allow the request, so no session started.")
            }
        } catch {
            lastError = Copy.sessionError(.activityUnavailable(.unavailable))
            onAssertionFailure?("Could not keep the Mac awake. macOS did not allow the request, so no session started.")
        }
        return false
    }

    func stop() {
        controller.stopSession()
        lastError = nil
        activePresetName = nil
    }

    /// Start if idle, stop if active. Used by the menu bar.
    func toggle() {
        if controller.state.isActiveForUI {
            stop()
        } else {
            start()
        }
    }

    /// Starts a power preset: the same mode and duration a manual session uses, through the same checks.
    @discardableResult
    func applyPreset(_ preset: PowerPreset) -> Bool {
        setup = SessionSetup(displayMode: preset.displayMode, minutes: preset.effectiveMinutes)
        preferences.setup = setup
        let started = start()
        activePresetName = started ? preset.name : nil
        pendingPresetName = lidDecisionPending ? preset.name : nil
        return started
    }

    /// The user chose to start without lid-closed protection. Starts the session they asked for.
    @discardableResult
    func startWithoutLidProtection() -> Bool {
        lidDecisionAcknowledged = true
        let started = start()
        if started {
            activePresetName = pendingPresetName
        }
        pendingPresetName = nil
        return started
    }

    /// The user chose to set up protection first. The start is not carried out.
    func cancelLidDecision() {
        lidDecisionPending = false
        pendingPresetName = nil
    }

    func dismissError() {
        lastError = nil
    }

}

private extension SessionState {
    var isActiveForUI: Bool {
        if case .active = self { return true }
        return false
    }
}
