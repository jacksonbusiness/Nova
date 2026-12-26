import Foundation
import NOVACore

/// The result of running one command.
public struct CommandResult: Equatable, Sendable {
    public let status: Int32
    public let output: String

    public init(status: Int32, output: String) {
        self.status = status
        self.output = output
    }
}

/// Runs a command with explicit arguments. There is no shell: arguments are passed as they are.
public protocol CommandRunning: Sendable {
    func run(_ path: String, _ arguments: [String]) -> CommandResult
}

public struct ProcessCommandRunner: CommandRunning {
    /// Longest time one command may take. Admin prompts can wait for the user, so the install path passes a longer one.
    public let timeoutSeconds: TimeInterval

    public init(timeoutSeconds: TimeInterval = 20) {
        self.timeoutSeconds = timeoutSeconds
    }

    public func run(_ path: String, _ arguments: [String]) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        do {
            try process.run()
        } catch {
            return CommandResult(status: -1, output: "")
        }
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            process.terminate()
            return CommandResult(status: -2, output: "The command took too long.")
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return CommandResult(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }
}

/// The admin scripts. They run once, as root, through macOS's own authorization prompt. The script is embedded as
/// base64, so no quoting problem can occur, and the only variable part, the user name, is validated first.
public enum LidAdminScript {
    public static func install(user: String) throws -> String {
        let rule = try LidClosed.sudoersContent(user: user)
        return """
        set -eu
        /bin/mkdir -p /etc/sudoers.d
        tmp=$(/usr/bin/mktemp /private/tmp/nova-sudoers.XXXXXX)
        trap '/bin/rm -f "$tmp"' EXIT
        cat > "$tmp" <<'NOVA_RULE'
        \(rule)NOVA_RULE
        /usr/sbin/visudo -cf "$tmp" >/dev/null
        /usr/bin/install -o root -g wheel -m 0440 "$tmp" \(LidClosed.sudoersPath)
        if ! /usr/sbin/visudo -c >/dev/null 2>&1; then
          /bin/rm -f \(LidClosed.sudoersPath)
          echo "sudoers check failed; nothing was installed" >&2
          exit 1
        fi
        """
    }

    /// Turns sleep back on, then removes the rule. Safe to run when nothing is installed.
    public static let remove = """
    set -u
    /usr/bin/pmset -a disablesleep 0
    /bin/rm -f \(LidClosed.sudoersPath)
    exit 0
    """
}

/// Everything lid-closed mode does to the system. Each operation is small and uses the injected runner, so tests
/// never run pmset, sudo, or launchctl.
public struct LidClosedSystem: Sendable {
    public let runner: CommandRunning
    public let supportDirectory: URL
    public let launchAgentsDirectory: URL
    public let userID: uid_t

    public init(
        runner: CommandRunning = ProcessCommandRunner(),
        supportDirectory: URL = LidClosedSystem.defaultSupportDirectory,
        launchAgentsDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents"),
        userID: uid_t = getuid()
    ) {
        self.runner = runner
        self.supportDirectory = supportDirectory
        self.launchAgentsDirectory = launchAgentsDirectory
        self.userID = userID
    }

    public static var defaultSupportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NOVA", isDirectory: true)
    }

    public var heartbeatURL: URL { supportDirectory.appendingPathComponent("lid-heartbeat") }
    public var pendingNoticeURL: URL { supportDirectory.appendingPathComponent("lid-pending-notice") }
    public var watchdogPlistURL: URL { launchAgentsDirectory.appendingPathComponent("\(LidClosed.watchdogLabel).plist") }

    // MARK: - Reading state (no privileges needed)

    /// The system's own value, from `pmset -g`. Nil when it cannot be read.
    public func readSleepDisabled() -> Bool? {
        let result = runner.run(LidClosed.pmsetPath, ["-g"])
        guard result.status == 0 else { return nil }
        return LidClosed.parseSleepDisabled(result.output)
    }

    /// True when the sudoers rule allows NOVA's exact pmset commands without a password. Prompts nothing.
    public func permissionInstalled() -> Bool {
        runner.run(LidClosed.sudoPath, LidClosed.permissionCheckArguments()).status == 0
    }

    // MARK: - Changing state

    /// Sets the system's sleep flag, then reads it back. Returns true only when the reading matches.
    @discardableResult
    public func setSleepDisabled(_ disabled: Bool) -> Bool {
        let result = runner.run(LidClosed.sudoPath, LidClosed.sudoArguments(disableSleep: disabled))
        guard result.status == 0 else { return false }
        return readSleepDisabled() == disabled
    }

    /// Installs the rule through the macOS administrator prompt. Returns the result; a cancelled prompt is a failure
    /// with nothing changed.
    public func installPermission(user: String) -> (ok: Bool, message: String) {
        let script: String
        do {
            script = try LidAdminScript.install(user: user)
        } catch {
            return (false, "The user name could not be used for the rule, so nothing was changed.")
        }
        let result = runAdmin(script)
        if result.status == 0 && permissionInstalled() {
            return (true, "Permission installed. Lid-closed mode can now be turned on without a password.")
        }
        if result.output.contains("-128") || result.output.lowercased().contains("canceled") {
            return (false, "Setup was cancelled. Nothing was changed.")
        }
        return (false, "Setup did not finish, so nothing was kept. Check the file at \(LidClosed.sudoersPath) is absent and try again.")
    }

    /// Turns sleep back on and removes the rule through the administrator prompt.
    public func removePermission() -> (ok: Bool, message: String) {
        let result = runAdmin(LidAdminScript.remove)
        if result.status == 0 && !permissionInstalled() && readSleepDisabled() != true {
            return (true, "Permission removed. Sleep is back to normal.")
        }
        if result.output.contains("-128") || result.output.lowercased().contains("canceled") {
            return (false, "Removal was cancelled. Permission is still in place.")
        }
        return (false, "Removal did not finish. Permission may still be in place.")
    }

    private func runAdmin(_ script: String) -> CommandResult {
        let encoded = Data(script.utf8).base64EncodedString()
        let appleScript = "do shell script \"echo \(encoded) | /usr/bin/base64 -D | /bin/sh\" with administrator privileges"
        return runner.run("/usr/bin/osascript", ["-e", appleScript])
    }

    // MARK: - Heartbeat (the app writes it while lid-closed mode is on)

    public func writeHeartbeat(now: Date) {
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        try? String(now.timeIntervalSince1970).write(to: heartbeatURL, atomically: true, encoding: .utf8)
    }

    public func clearHeartbeat() {
        try? FileManager.default.removeItem(at: heartbeatURL)
    }

    public func heartbeatDate() -> Date? {
        guard let text = try? String(contentsOf: heartbeatURL, encoding: .utf8),
              let seconds = TimeInterval(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    // MARK: - Watchdog

    /// Records why sleep was restored, for the app to show at its next launch. Replaces any earlier notice.
    public func writePendingNotice(_ reason: LidClosed.RestoreReason) {
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        try? reason.code.write(to: pendingNoticeURL, atomically: true, encoding: .utf8)
    }

    /// Returns and deletes the pending notice, if there is one.
    public func takePendingNotice() -> LidClosed.RestoreReason? {
        guard let code = try? String(contentsOf: pendingNoticeURL, encoding: .utf8) else { return nil }
        try? FileManager.default.removeItem(at: pendingNoticeURL)
        return LidClosed.RestoreReason(code: code.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// One watchdog pass: if sleep is disabled and NOVA has stopped updating its heartbeat, turn sleep back on and
    /// leave a notice for the next launch. Returns true when it reset sleep.
    ///
    /// The notice is not posted from here. The watchdog runs without the app's notification setup, and delivery
    /// from it has not been verified. The app delivers the notice when it next opens.
    @discardableResult
    public func runWatchdog(now: Date) -> Bool {
        guard let disabled = readSleepDisabled() else { return false }
        guard LidClosed.watchdogShouldReset(sleepDisabled: disabled, heartbeat: heartbeatDate(), now: now) else {
            return false
        }
        _ = setSleepDisabled(false)
        clearHeartbeat()
        writePendingNotice(.crash)
        return true
    }

    /// Writes the LaunchAgent and loads it. Replaces an earlier copy.
    public func installWatchdog(executable: String) throws {
        try FileManager.default.createDirectory(at: launchAgentsDirectory, withIntermediateDirectories: true)
        let data = try LidClosed.launchAgentPlist(executable: executable)
        try data.write(to: watchdogPlistURL, options: .atomic)
        _ = runner.run("/bin/launchctl", ["bootout", "gui/\(userID)/\(LidClosed.watchdogLabel)"])
        _ = runner.run("/bin/launchctl", ["bootstrap", "gui/\(userID)", watchdogPlistURL.path])
    }

    /// Unloads the LaunchAgent and deletes its file. Safe when nothing is loaded.
    public func removeWatchdog() {
        _ = runner.run("/bin/launchctl", ["bootout", "gui/\(userID)/\(LidClosed.watchdogLabel)"])
        try? FileManager.default.removeItem(at: watchdogPlistURL)
    }
}

/// Recognises `--lid-watchdog`, which the LaunchAgent passes. The app runs one watchdog pass and exits.
public enum LidWatchdogInvocation {
    public static func isRequested(_ arguments: [String]) -> Bool {
        arguments.contains("--lid-watchdog")
    }

    @discardableResult
    public static func runIfRequested(arguments: [String], system: LidClosedSystem = LidClosedSystem()) -> Bool {
        guard isRequested(arguments) else { return false }
        system.runWatchdog(now: Date())
        return true
    }
}
