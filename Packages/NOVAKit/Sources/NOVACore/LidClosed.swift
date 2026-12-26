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
    /// Time limit choices in minutes. `0` means no limit. The default is eight hours.
    public static let timeLimitChoicesMinutes = [60, 120, 240, 480, 720, 0]
    public static let defaultTimeLimitMinutes = 480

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

    /// What the user can rely on right now. Only `active` means closing the lid keeps the Mac awake, and that needs
    /// macOS to confirm the setting, not just NOVA's own switch.
    public enum Protection: Equatable, Sendable {
        case notSetUp
        case readyOff
        case active
        /// NOVA's switch is on, but macOS does not report sleep as disabled, or cannot be read.
        case unverified

        /// One plain sentence for the user.
        public var message: String {
            switch self {
            case .notSetUp:
                "Lid-closed protection is not set up. Closing the lid will let this Mac sleep."
            case .readyOff:
                "Lid-closed protection is set up but off. Closing the lid will let this Mac sleep."
            case .active:
                "Lid-closed protection is ON. macOS reports sleep is disabled, so closing the lid keeps this Mac awake."
            case .unverified:
                "Lid-closed protection is switched on in NOVA, but macOS does not report sleep as disabled. Closing the lid may still let this Mac sleep."
            }
        }

        public var isProtecting: Bool { self == .active }
    }

    public static func protection(permissionInstalled: Bool, modeOn: Bool, systemReportsDisabled: Bool?) -> Protection {
        if modeOn {
            return systemReportsDisabled == true ? .active : .unverified
        }
        return permissionInstalled ? .readyOff : .notSetUp
    }

    /// Thermal states that stop lid-closed mode. These match `ProcessInfo.ThermalState`.
    public enum Thermal: Equatable, Sendable {
        case nominal, fair, serious, critical
    }

    public enum StopReason: Equatable, Sendable {
        case timeLimit(minutes: Int)
        case lowBattery(percent: Int?)
        case heat
    }

    /// Why sleep was restored. Shown to the user, and stored as a pending notice when NOVA cannot show it itself.
    public enum RestoreReason: Equatable, Sendable {
        case timeLimit(minutes: Int)
        case lowBattery(percent: Int?)
        case heat
        case quit
        case crash
        case turnedOff

        /// A short code, stored in the pending-notice file. Only the cases above are valid.
        public var code: String {
            switch self {
            case .timeLimit(let minutes): "timeLimit:\(minutes)"
            case .lowBattery(let percent): "lowBattery:\(percent.map(String.init) ?? "unknown")"
            case .heat: "heat"
            case .quit: "quit"
            case .crash: "crash"
            case .turnedOff: "turnedOff"
            }
        }

        public init?(code: String) {
            let parts = code.split(separator: ":", maxSplits: 1).map(String.init)
            // Reasons with no value must not carry one.
            if parts.count == 2, !["timeLimit", "lowBattery"].contains(parts[0]) { return nil }
            switch parts.first {
            case "timeLimit":
                guard parts.count == 2, let minutes = Int(parts[1]), minutes >= 0 else { return nil }
                self = .timeLimit(minutes: minutes)
            case "lowBattery":
                guard parts.count == 2 else { return nil }
                self = .lowBattery(percent: Int(parts[1]))
            case "heat": self = .heat
            case "quit": self = .quit
            case "crash": self = .crash
            case "turnedOff": self = .turnedOff
            default: return nil
            }
        }

        public init(stop: StopReason) {
            switch stop {
            case .timeLimit(let minutes): self = .timeLimit(minutes: minutes)
            case .lowBattery(let percent): self = .lowBattery(percent: percent)
            case .heat: self = .heat
            }
        }
    }

    /// Plain-language title and body for a restore notice. Names the reason and says sleep is back to normal.
    public static func noticeText(for reason: RestoreReason) -> (title: String, body: String) {
        let title = "Lid-closed mode turned off"
        let normal = "Sleep is back to normal."
        switch reason {
        case .timeLimit(let minutes):
            return (title, "The time limit of \(durationPhrase(minutes)) was reached. \(normal)")
        case .lowBattery(let percent):
            let level = percent.map { "\($0)%" } ?? "an unknown level"
            return (title, "The battery is at \(level), at or below your limit. \(normal)")
        case .heat:
            return (title, "The Mac got hot, so NOVA turned sleep back on. Let it cool before closing the lid. \(normal)")
        case .quit:
            return (title, "NOVA quit, so it turned sleep back on. \(normal)")
        case .crash:
            return (title, "NOVA stopped unexpectedly, and a watchdog turned sleep back on. \(normal)")
        case .turnedOff:
            return (title, "You turned lid-closed mode off. \(normal)")
        }
    }

    /// "2 hours", "45 minutes", "1 hour". Used in the time-limit notice.
    public static func durationPhrase(_ minutes: Int) -> String {
        if minutes % 60 == 0 {
            let hours = minutes / 60
            return hours == 1 ? "1 hour" : "\(hours) hours"
        }
        return minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }

    /// Why lid-closed mode should stop now, or nil to keep it on.
    /// Checked in this order: serious or critical heat, battery at or below the limit (or on battery with no reading),
    /// then the time limit. `limitMinutes` of nil or 0 means no time limit.
    public static func stopReason(
        power: PowerState,
        thermal: Thermal,
        batteryThreshold: Int,
        elapsedSeconds: TimeInterval = 0,
        limitMinutes: Int? = nil
    ) -> StopReason? {
        if thermal == .serious || thermal == .critical { return .heat }
        if power.source == .battery {
            guard let percent = power.batteryPercent, percent > batteryThreshold else {
                return .lowBattery(percent: power.batteryPercent)
            }
        }
        if let limit = limitMinutes, limit > 0, elapsedSeconds >= TimeInterval(limit * 60) {
            return .timeLimit(minutes: limit)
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
