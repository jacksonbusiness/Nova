import Foundation

/// Lid-closed keep-awake: pure rules, parsing, and generated text. Nothing here runs a command or touches a file.
///
/// Lid-closed mode uses `pmset -a disablesleep`, a setting that `pmset(1)` does not document. It is shown in
/// `pmset -g` as `SleepDisabled`. macOS may change or remove it. Every use is labelled that way in the app and docs.
public enum LidClosed {
    public static let pmsetPath = "/usr/bin/pmset"
    public static let sudoPath = "/usr/bin/sudo"
    public static let sudoersFileName = "nova-lid"
    public static let sudoersPath = "/etc/sudoers.d/nova-lid"
    public static let watchdogLabel = "com.jacksonbusiness.nova.lidwatchdog"
    /// The app updates its heartbeat this often while lid-closed mode is on.
    public static let heartbeatIntervalSeconds: TimeInterval = 15
    /// A heartbeat older than this means NOVA is no longer running, so the watchdog resets sleep.
    public static let heartbeatStaleSeconds: TimeInterval = 90
    /// How often the watchdog LaunchAgent runs.
    public static let watchdogIntervalSeconds = 60
    public static let batteryThresholdRange: ClosedRange<Int> = 5...50
    public static let defaultBatteryThreshold = 20

    /// The only commands the sudoers rule allows. Exact arguments: no wildcards.
    public static func sudoArguments(disableSleep: Bool) -> [String] {
        ["-n", pmsetPath, "-a", "disablesleep", disableSleep ? "1" : "0"]
    }

    /// The arguments used to check whether the rule is installed, without running pmset.
    public static func permissionCheckArguments() -> [String] {
        ["-n", "-l", pmsetPath, "-a", "disablesleep", "1"]
    }

    /// Reads `SleepDisabled` from `pmset -g` output. Returns nil when the line is missing or malformed.
    public static func parseSleepDisabled(_ output: String) -> Bool? {
        for line in output.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2, parts[0] == "SleepDisabled" else { continue }
            switch parts[1] {
            case "0": return false
            case "1": return true
            default: return nil
            }
        }
        return nil
    }

    public static func isValidUserName(_ name: String) -> Bool {
        name.range(of: #"^[a-z_][a-z0-9_-]{0,31}$"#, options: .regularExpression) != nil
    }

    public enum GenerationError: Error, Equatable {
        case invalidUserName
    }

    /// The sudoers rule: exactly two commands for this user, with no password, and nothing else.
    public static func sudoersContent(user: String) throws -> String {
        guard isValidUserName(user) else { throw GenerationError.invalidUserName }
        return """
        # NOVA lid-closed mode. Installed by NOVA. Remove it from NOVA's Remove permission button.
        # Allows only these two exact commands, without a password.
        \(user) ALL=(root) NOPASSWD: \(pmsetPath) -a disablesleep 1, \(pmsetPath) -a disablesleep 0

        """
    }

    /// Thermal states that stop lid-closed mode. These match `ProcessInfo.ThermalState`.
    public enum Thermal: Equatable, Sendable {
        case nominal, fair, serious, critical
    }

    public enum StopReason: Equatable, Sendable {
        case lowBattery(percent: Int?)
        case heat
    }

    /// Why lid-closed mode should stop now, or nil to keep it on.
    /// On battery at or below the threshold stops it, and so does a serious or critical thermal state. A battery
    /// reading that is missing while on battery also stops it, because the safe default is to restore sleep.
    public static func stopReason(power: PowerState, thermal: Thermal, batteryThreshold: Int) -> StopReason? {
        if thermal == .serious || thermal == .critical { return .heat }
        if power.source == .battery {
            guard let percent = power.batteryPercent, percent > batteryThreshold else {
                return .lowBattery(percent: power.batteryPercent)
            }
        }
        return nil
    }

    /// The watchdog resets sleep only when it is still disabled and NOVA has stopped updating its heartbeat.
    public static func watchdogShouldReset(sleepDisabled: Bool, heartbeat: Date?, now: Date) -> Bool {
        guard sleepDisabled else { return false }
        guard let heartbeat else { return true }
        return now.timeIntervalSince(heartbeat) > heartbeatStaleSeconds
    }

    /// A LaunchAgent that runs this app's binary with `--lid-watchdog` at a fixed interval.
    public static func launchAgentPlist(executable: String) throws -> Data {
        let plist: [String: Any] = [
            "Label": watchdogLabel,
            "ProgramArguments": [executable, "--lid-watchdog"],
            "StartInterval": watchdogIntervalSeconds,
            "RunAtLoad": true,
            "ProcessType": "Background",
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }
}
