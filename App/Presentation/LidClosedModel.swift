import Foundation
import NOVACore
import NOVASystem
import Observation

/// Runs nothing and reports nothing. Used by tests and UI tests so they can never change a real power setting.
struct InertCommandRunner: CommandRunning {
    func run(_ path: String, _ arguments: [String]) -> CommandResult {
        CommandResult(status: 1, output: "")
    }
}

/// Lid-closed keep-awake: the state the UI shows and the only code that turns it on or off.
///
/// Turning it on requires the one-time permission. Turning it off, by the user, by the battery or heat rule, or by
/// quitting, always restores sleep. A heartbeat and a LaunchAgent watchdog restore it if NOVA crashes.
@MainActor
@Observable
final class LidClosedModel {
    /// The rule is installed and `sudo -n` accepts NOVA's exact commands.
    private(set) var permissionInstalled: Bool = false
    /// What macOS reports right now, from `pmset -g`. Nil when it cannot be read.
    private(set) var systemSleepDisabled: Bool?
    /// NOVA's own state: lid-closed mode is on and NOVA is monitoring it.
    private(set) var isActive: Bool = false
    /// The last thing that happened, in plain words.
    private(set) var message: String?
    /// Shown before the macOS administrator prompt. Presented by a turn on, when the permission is missing.
    var isSetupPresented = false
    /// What the user can rely on right now. Derived from the rule, the switch, and what macOS reports.
    var protection: LidClosed.Protection {
        LidClosed.protection(permissionInstalled: permissionInstalled, modeOn: isActive,
                             systemReportsDisabled: systemSleepDisabled)
    }

    /// True while a setup or removal is waiting for the administrator prompt.
    private(set) var isBusy = false

    private let system: LidClosedSystem
    private let preferences: AppPreferences
    private let executablePath: String
    private let readPower: @MainActor () -> PowerState
    private let readThermal: @MainActor () -> LidClosed.Thermal
    private let now: @MainActor () -> ContinuousClock.Instant
    private let onRestore: @MainActor (LidClosed.RestoreReason) -> Void
    /// Tells the app why sleep was restored, so it can notify the user. Passed in at creation, so it is set before
    /// the first check, including the one at launch.
    /// When lid-closed mode turned on. Monotonic, so time asleep still counts against the limit.
    private var startedAt: ContinuousClock.Instant?
    private var monitor: Task<Void, Never>?

    init(
        system: LidClosedSystem,
        preferences: AppPreferences,
        executablePath: String = Bundle.main.executablePath ?? "",
        readPower: @escaping @MainActor () -> PowerState = { PowerSourceReader.currentState() },
        readThermal: @escaping @MainActor () -> LidClosed.Thermal = { LidClosedModel.currentThermal() },
        now: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now },
        onRestore: @escaping @MainActor (LidClosed.RestoreReason) -> Void = { _ in }
    ) {
        self.now = now
        self.onRestore = onRestore
        self.system = system
        self.preferences = preferences
        self.executablePath = executablePath
        self.readPower = readPower
        self.readThermal = readThermal
        refresh()
        // A previous run may have left sleep disabled (for example after a crash). Restore it now.
        if systemSleepDisabled == true && !isActive {
            restoreSleepAfterStaleState()
        }
    }

    var batteryThreshold: Int {
        get { preferences.lidBatteryThreshold }
        set { preferences.lidBatteryThreshold = newValue }
    }

    /// Minutes, or 0 for no limit.
    var timeLimitMinutes: Int {
        get { preferences.lidTimeLimitMinutes }
        set { preferences.lidTimeLimitMinutes = newValue }
    }

    static func currentThermal() -> LidClosed.Thermal {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .serious
        }
    }

    func refresh() {
        permissionInstalled = system.permissionInstalled()
        systemSleepDisabled = system.readSleepDisabled()
    }

    // MARK: - Turning it on and off

    /// The user turned the switch on. Asks for setup first when the permission is missing.
    func requestOn() {
        refresh()
        guard permissionInstalled else {
            isSetupPresented = true
            return
        }
        turnOn()
    }

    private func turnOn() {
        guard system.setSleepDisabled(true) else {
            message = "macOS did not confirm the change, so lid-closed mode is still off."
            refresh()
            return
        }
        isActive = true
        startedAt = now()
        system.writeHeartbeat(now: Date())
        startMonitoring()
        let limit = timeLimitMinutes == 0 ? "no time limit" : "a \(LidClosed.durationPhrase(timeLimitMinutes)) time limit"
        message = "Lid-closed mode is on, with \(limit). It turns off at \(batteryThreshold)% on battery, when the Mac gets hot, or when NOVA quits."
        refresh()
    }

    /// Restores sleep and says why. Used for the user's switch, every safety rule, quitting, and a stale value.
    func turnOff(reason: LidClosed.RestoreReason = .turnedOff) {
        let wasActive = isActive
        monitor?.cancel()
        monitor = nil
        let restored = system.setSleepDisabled(false)
        system.clearHeartbeat()
        isActive = false
        startedAt = nil
        if restored {
            // Only a mode that was on has something to announce.
            message = wasActive ? LidClosed.noticeText(for: reason).body : "Sleep is back to normal."
            if wasActive { onRestore(reason) }
        } else {
            message = "Lid-closed mode is off, but macOS did not confirm that sleep is back on. Check the status above."
        }
        refresh()
    }

    /// Called when NOVA is quitting. Synchronous, so the setting is restored before the process exits.
    func terminate() {
        guard isActive else { return }
        turnOff(reason: .quit)
    }

    /// Shows the notice the watchdog left after a crash, if there is one. Called once at launch.
    func deliverPendingNotice() {
        guard let reason = system.takePendingNotice() else { return }
        message = LidClosed.noticeText(for: reason).body
        onRestore(reason)
    }

    private func restoreSleepAfterStaleState() {
        if permissionInstalled {
            if system.setSleepDisabled(false) {
                message = LidClosed.noticeText(for: .crash).body
                onRestore(.crash)
            }
        } else {
            message = "Sleep is disabled in macOS from an earlier run. Run 'sudo pmset -a disablesleep 0' in Terminal to restore it."
        }
        refresh()
    }

    // MARK: - Monitoring (battery, heat, heartbeat)

    private func startMonitoring() {
        monitor?.cancel()
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(LidClosed.heartbeatIntervalSeconds))
                guard !Task.isCancelled, let self else { return }
                self.checkOnce()
            }
        }
    }

    /// One monitoring pass. Public so tests can run it without waiting.
    func checkOnce(wall: Date = Date()) {
        guard isActive else { return }
        system.writeHeartbeat(now: wall)
        let elapsed = startedAt.map { now() - $0 } ?? .zero
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        if let stop = LidClosed.stopReason(power: readPower(), thermal: readThermal(), batteryThreshold: batteryThreshold,
                                           elapsedSeconds: seconds, limitMinutes: timeLimitMinutes) {
            turnOff(reason: LidClosed.RestoreReason(stop: stop))
        }
    }

    // MARK: - One-time permission (macOS asks for the password, not NOVA)

    /// Runs the setup after the user confirms the setup sheet. The macOS prompt appears; NOVA never sees the password.
    func performSetup() async {
        isSetupPresented = false
        isBusy = true
        let user = NSUserName()
        let system = self.system
        let result = await Task.detached { system.installPermission(user: user) }.value
        if result.ok {
            // If the watchdog cannot be installed, the heartbeat and the launch-time restore still apply.
            try? system.installWatchdog(executable: executablePath)
        }
        isBusy = false
        message = result.message
        refresh()
        if result.ok {
            turnOn()
        }
    }

    /// Turns sleep back on, removes the rule and the watchdog. Asks macOS for the administrator password.
    func removePermission() async {
        turnOff()
        isBusy = true
        let system = self.system
        let result = await Task.detached { system.removePermission() }.value
        system.removeWatchdog()
        isBusy = false
        message = result.message
        refresh()
    }
}
