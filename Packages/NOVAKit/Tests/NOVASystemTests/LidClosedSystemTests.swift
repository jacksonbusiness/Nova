import Foundation
import XCTest
import NOVACore
@testable import NOVASystem

/// Records every command and answers from a script. Nothing real runs.
final class FakeRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(path: String, arguments: [String])] = []
    /// Answers keyed by "path arg1 arg2 ...". Unmatched commands succeed with empty output.
    var answers: [String: CommandResult] = [:]
    /// Used for `pmset -g` and changes when the answer depends on earlier calls.
    var sleepDisabled: Bool?

    func run(_ path: String, _ arguments: [String]) -> CommandResult {
        lock.withLock { calls.append((path, arguments)) }
        let key = ([path] + arguments).joined(separator: " ")
        if let answer = answers[key] { return answer }
        if path == LidClosed.pmsetPath, arguments == ["-g"] {
            let value = sleepDisabled.map { $0 ? "1" : "0" } ?? "missing"
            return CommandResult(status: 0, output: "AC Power:\n SleepDisabled\t\t\(value)\n")
        }
        if path == LidClosed.sudoPath, arguments.first == "-n", arguments.contains("disablesleep") {
            sleepDisabled = arguments.last == "1"
        }
        return CommandResult(status: 0, output: "")
    }

    var recorded: [(path: String, arguments: [String])] { lock.withLock { calls } }

    func commands(containing text: String) -> [(path: String, arguments: [String])] {
        recorded.filter { ([$0.path] + $0.arguments).joined(separator: " ").contains(text) }
    }
}

final class LidClosedSystemTests: XCTestCase {
    private var directory: URL!
    private var runner: FakeRunner!

    override func setUpWithError() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lid-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        runner = FakeRunner()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func system(userID: uid_t = 501) -> LidClosedSystem {
        LidClosedSystem(runner: runner, supportDirectory: directory.appendingPathComponent("support"),
                        launchAgentsDirectory: directory.appendingPathComponent("agents"), userID: userID)
    }

    // MARK: - Permission probe and sleep flag

    func testPermissionIsDetectedWithoutPrompting() {
        runner.answers["/usr/bin/sudo -n -l /usr/bin/pmset -a disablesleep 1"] = CommandResult(status: 1, output: "")
        XCTAssertFalse(system().permissionInstalled())
        XCTAssertNotNil(runner.commands(containing: "-n -l").first)
        XCTAssertTrue(runner.commands(containing: "osascript").isEmpty, "the probe never asks for an admin password")
    }

    func testSettingSleepOnRunsTheExactCommandAndConfirmsTheReading() {
        XCTAssertTrue(system().setSleepDisabled(true))
        XCTAssertEqual(runner.commands(containing: "sudo").first?.arguments,
                       ["-n", "/usr/bin/pmset", "-a", "disablesleep", "1"])
    }

    func testAFailedSudoCallIsNotReportedAsSuccess() {
        runner.answers["/usr/bin/sudo -n /usr/bin/pmset -a disablesleep 1"] = CommandResult(status: 1, output: "no")
        XCTAssertFalse(system().setSleepDisabled(true))
    }

    func testAReadingThatDoesNotMatchIsNotReportedAsSuccess() {
        // sudo succeeds, but the system still reports sleep as enabled.
        runner.answers["/usr/bin/sudo -n /usr/bin/pmset -a disablesleep 1"] = CommandResult(status: 0, output: "")
        runner.answers["/usr/bin/pmset -g"] = CommandResult(status: 0, output: " SleepDisabled\t\t0\n")
        XCTAssertFalse(system().setSleepDisabled(true))
    }

    // MARK: - Install and remove (admin prompt)

    func testInstallRefusesABadUserNameWithoutRunningAnything() {
        let result = system().installPermission(user: "x; rm -rf /")
        XCTAssertFalse(result.ok)
        XCTAssertTrue(runner.recorded.isEmpty, "nothing runs for an invalid user name")
    }

    func testInstallRunsTheValidatedScriptThroughTheAdminPrompt() throws {
        runner.answers["/usr/bin/sudo -n -l /usr/bin/pmset -a disablesleep 1"] = CommandResult(status: 0, output: "")
        let result = system().installPermission(user: "jackson")
        XCTAssertTrue(result.ok)
        let osascript = try XCTUnwrap(runner.commands(containing: "osascript").first)
        let script = osascript.arguments.joined(separator: " ")
        XCTAssertTrue(script.contains("with administrator privileges"))
        let encoded = try XCTUnwrap(script.components(separatedBy: "echo ").dropFirst().first?.components(separatedBy: " ").first)
        let decoded = String(decoding: try XCTUnwrap(Data(base64Encoded: encoded)), as: UTF8.self)
        XCTAssertTrue(decoded.contains("visudo -cf"), "the rule is checked before it is installed")
        XCTAssertTrue(decoded.contains("/etc/sudoers.d/nova-lid"))
        XCTAssertTrue(decoded.contains("jackson ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1"))
    }

    func testACancelledPromptChangesNothingAndSaysSo() {
        let cancelled = FakeCancellingRunner()
        let sys = LidClosedSystem(runner: cancelled, supportDirectory: directory, launchAgentsDirectory: directory, userID: 501)
        let result = sys.installPermission(user: "jackson")
        XCTAssertFalse(result.ok)
        XCTAssertTrue(result.message.contains("cancelled"))
    }

    func testRemoveRunsOneAdminScriptAndSucceedsWhenTheRuleIsGoneAndSleepReadsNormal() {
        // The fake does not run the admin script, so the state after it is set here.
        runner.sleepDisabled = false
        runner.answers["/usr/bin/sudo -n -l /usr/bin/pmset -a disablesleep 1"] = CommandResult(status: 1, output: "")
        let result = system().removePermission()
        XCTAssertTrue(result.ok, result.message)
        XCTAssertEqual(runner.commands(containing: "osascript").count, 1)
    }

    func testRemoveIsNotReportedAsDoneWhileSleepStillReadsDisabled() {
        runner.sleepDisabled = true
        runner.answers["/usr/bin/sudo -n -l /usr/bin/pmset -a disablesleep 1"] = CommandResult(status: 1, output: "")
        XCTAssertFalse(system().removePermission().ok)
    }

    // MARK: - Heartbeat

    func testHeartbeatRoundTripsAndClears() {
        let sys = system()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertNil(sys.heartbeatDate())
        sys.writeHeartbeat(now: now)
        XCTAssertEqual(sys.heartbeatDate()?.timeIntervalSince1970 ?? 0, now.timeIntervalSince1970, accuracy: 0.001)
        sys.clearHeartbeat()
        XCTAssertNil(sys.heartbeatDate())
    }

    // MARK: - Watchdog

    func testWatchdogResetsSleepWhenNOVAStoppedUpdating() {
        runner.sleepDisabled = true
        let sys = system()
        sys.writeHeartbeat(now: Date(timeIntervalSince1970: 1_000))
        XCTAssertTrue(sys.runWatchdog(now: Date(timeIntervalSince1970: 1_500)))
        XCTAssertEqual(runner.sleepDisabled, false)
        XCTAssertNil(sys.heartbeatDate())
    }

    func testAWatchdogResetLeavesACrashNoticeForTheNextLaunch() {
        runner.sleepDisabled = true
        let sys = system()
        sys.writeHeartbeat(now: Date(timeIntervalSince1970: 1_000))
        XCTAssertTrue(sys.runWatchdog(now: Date(timeIntervalSince1970: 1_500)))
        XCTAssertEqual(sys.takePendingNotice(), .crash)
        XCTAssertNil(sys.takePendingNotice(), "a notice is delivered once")
    }

    func testPendingNoticeIsReplacedNotStacked() {
        let sys = system()
        sys.writePendingNotice(.heat)
        sys.writePendingNotice(.quit)
        XCTAssertEqual(sys.takePendingNotice(), .quit)
    }

    func testAnUnreadableNoticeIsIgnored() throws {
        let sys = system()
        try FileManager.default.createDirectory(at: sys.supportDirectory, withIntermediateDirectories: true)
        try "garbage".write(to: sys.pendingNoticeURL, atomically: true, encoding: .utf8)
        XCTAssertNil(sys.takePendingNotice())
    }

    func testWatchdogLeavesAliveNOVAAlone() {
        runner.sleepDisabled = true
        let sys = system()
        sys.writeHeartbeat(now: Date(timeIntervalSince1970: 1_000))
        XCTAssertFalse(sys.runWatchdog(now: Date(timeIntervalSince1970: 1_010)))
        XCTAssertEqual(runner.sleepDisabled, true)
    }

    func testWatchdogDoesNothingWhenSleepIsNormal() {
        runner.sleepDisabled = false
        XCTAssertFalse(system().runWatchdog(now: Date()))
        XCTAssertTrue(runner.commands(containing: "disablesleep 0").isEmpty)
    }

    // MARK: - LaunchAgent

    func testWatchdogAgentIsWrittenAndLoadedForThisUser() throws {
        let sys = system(userID: 501)
        try sys.installWatchdog(executable: "/Applications/NOVA.app/Contents/MacOS/NOVA")
        XCTAssertTrue(FileManager.default.fileExists(atPath: sys.watchdogPlistURL.path))
        let boots = runner.commands(containing: "launchctl bootstrap")
        XCTAssertEqual(boots.first?.arguments, ["bootstrap", "gui/501", sys.watchdogPlistURL.path])
        XCTAssertFalse(runner.commands(containing: "launchctl bootout").isEmpty, "an earlier copy is unloaded first")
    }

    func testRemovingTheWatchdogUnloadsAndDeletesIt() throws {
        let sys = system()
        try sys.installWatchdog(executable: "/x")
        sys.removeWatchdog()
        XCTAssertFalse(FileManager.default.fileExists(atPath: sys.watchdogPlistURL.path))
        XCTAssertEqual(runner.commands(containing: "launchctl bootout").last?.arguments.first, "bootout")
    }

    func testWatchdogInvocationIsRecognised() {
        XCTAssertTrue(LidWatchdogInvocation.isRequested(["NOVA", "--lid-watchdog"]))
        XCTAssertFalse(LidWatchdogInvocation.isRequested(["NOVA"]))
    }

    // MARK: - Generated admin script

    func testTheInstallScriptIsValidShell() throws {
        let script = try LidAdminScript.install(user: "jackson")
        let file = directory.appendingPathComponent("install.sh")
        try script.write(to: file, atomically: true, encoding: .utf8)
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/bin/sh")
        check.arguments = ["-n", file.path]
        try check.run()
        check.waitUntilExit()
        XCTAssertEqual(check.terminationStatus, 0, "sh -n must accept the script; it is not run")
    }

    func testTheRuleItWritesPassesVisudo() throws {
        let rule = try LidClosed.sudoersContent(user: "jackson")
        let file = directory.appendingPathComponent("nova-lid")
        try rule.write(to: file, atomically: true, encoding: .utf8)
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/usr/sbin/visudo")
        check.arguments = ["-cf", file.path]
        try check.run()
        check.waitUntilExit()
        XCTAssertEqual(check.terminationStatus, 0, "visudo -cf must accept the rule")
    }

    func testTheRemoveScriptIsValidShell() throws {
        let file = directory.appendingPathComponent("remove.sh")
        try LidAdminScript.remove.write(to: file, atomically: true, encoding: .utf8)
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/bin/sh")
        check.arguments = ["-n", file.path]
        try check.run()
        check.waitUntilExit()
        XCTAssertEqual(check.terminationStatus, 0)
    }
}

/// Answers the admin prompt the way macOS does when the user presses Cancel.
final class FakeCancellingRunner: CommandRunning, @unchecked Sendable {
    func run(_ path: String, _ arguments: [String]) -> CommandResult {
        if path == "/usr/bin/osascript" {
            return CommandResult(status: 1, output: "execution error: User canceled. (-128)")
        }
        return CommandResult(status: 1, output: "")
    }
}
