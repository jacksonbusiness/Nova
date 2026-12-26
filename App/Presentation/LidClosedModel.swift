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
    /// True while a setup or removal is waiting for the administrator prompt.
    private(set) var isBusy = false

    private let system: LidClosedSystem
    private let preferences: AppPreferences
    private let executablePath: String
    private let readPower: @MainActor () -> PowerState
    private let readThermal: @MainActor () -> LidClosed.Thermal
    private var monitor: Task<Void, Never>?

    init(
        system: LidClosedSystem,
        preferences: AppPreferences,
        executablePath: String = Bundle.main.executablePath ?? "",
        readPower: @escaping @MainActor () -> PowerState = { PowerSourceReader.currentState() },
        readThermal: @escaping @MainActor () -> LidClosed.Thermal = { LidClosedModel.currentThermal() }
    ) {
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
        system.writeHeartbeat(now: Date())
        startMonitoring()
        message = "Lid-closed mode is on. It turns off at \(batteryThreshold)% on battery, when the Mac gets hot, or when NOVA quits."
        refresh()
    }

    /// The user turned the switch off, or a safety rule did. Always restores sleep.
    func turnOff(because reason: String? = nil) {
        monitor?.cancel()
        monitor = nil
        let restored = system.setSleepDisabled(false)
        system.clearHeartbeat()
        isActive = false
        if restored {
            message = reason ?? "Lid-closed mode is off. Sleep is back to normal."
        } else {
            message = "Lid-closed mode is off, but macOS did not confirm that sleep is back on. Check the status above."
        }
        refresh()
    }

    /// Called when NOVA is quitting. Synchronous, so the setting is restored before the process exits.
    func terminate() {
        guard isActive else { return }
        turnOff(because: "Lid-closed mode turned off because NOVA quit.")
    }

    private func restoreSleepAfterStaleState() {
        if permissionInstalled {
            if system.setSleepDisabled(false) {
                message = "Sleep had been left disabled by an earlier run. NOVA restored it."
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
    func checkOnce(now: Date = Date()) {
        guard isActive else { return }
        system.writeHeartbeat(now: now)
        if let reason = LidClosed.stopReason(power: readPower(), thermal: readThermal(), batteryThreshold: batteryThreshold) {
            switch reason {
            case .lowBattery(let percent):
                let level = percent.map { "\($0)%" } ?? "unknown"
                turnOff(because: "Sleep is back on because the battery is low (\(level)).")
            case .heat:
                turnOff(because: "Sleep is back on because the Mac is hot. Let it cool before closing the lid.")
            }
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
        turnOff(because: nil)
        isBusy = true
        let system = self.system
        let result = await Task.detached { system.removePermission() }.value
        system.removeWatchdog()
        isBusy = false
        message = result.message
        refresh()
    }
}
