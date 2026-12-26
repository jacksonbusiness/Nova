import Foundation
import XCTest
import NOVACore
import NOVASystem
@testable import NOVA

/// Answers like macOS would, from a small state. Records every command. Decodes the admin script it is given.
final class ScriptedRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(path: String, arguments: [String])] = []
    var permission = false
    var sleepDisabled: Bool? = false
    var adminCancelled = false
    /// The last admin script that was decoded, so a test can check what would have run as root.
    var lastAdminScript: String?

    func run(_ path: String, _ arguments: [String]) -> CommandResult {
        lock.withLock { calls.append((path, arguments)) }
        switch path {
        case LidClosed.sudoPath where arguments.contains("-l"):
            return CommandResult(status: permission ? 0 : 1, output: "")
        case LidClosed.sudoPath:
            guard permission else { return CommandResult(status: 1, output: "a password is required") }
            if let last = arguments.last { sleepDisabled = last == "1" }
            return CommandResult(status: 0, output: "")
        case LidClosed.pmsetPath:
            let value = sleepDisabled.map { $0 ? "1" : "0" } ?? "missing"
            return CommandResult(status: 0, output: " SleepDisabled\t\t\(value)\n")
        case "/usr/bin/osascript":
            if adminCancelled {
                return CommandResult(status: 1, output: "execution error: User canceled. (-128)")
            }
            let script = arguments.joined(separator: " ")
            if let encoded = script.components(separatedBy: "echo ").dropFirst().first?.components(separatedBy: " ").first,
               let data = Data(base64Encoded: encoded) {
                let text = String(decoding: data, as: UTF8.self)
                lastAdminScript = text
                if text.contains("visudo -cf") { permission = true }
                if text.contains("rm -f /etc/sudoers.d/nova-lid") && !text.contains("visudo") {
                    permission = false
                    sleepDisabled = false
                }
            }
            return CommandResult(status: 0, output: "")
        default:
            return CommandResult(status: 0, output: "")
        }
    }

    func commands(containing text: String) -> [(path: String, arguments: [String])] {
        lock.withLock { calls }.filter { ([$0.path] + $0.arguments).joined(separator: " ").contains(text) }
    }

    /// Commands that change the sleep setting. The permission probe (`sudo -n -l`) is excluded, because it only reads.
    func sleepChanges() -> [(path: String, arguments: [String])] {
        lock.withLock { calls }.filter { $0.path == LidClosed.sudoPath && !$0.arguments.contains("-l") }
    }
}

@MainActor
final class LidClosedModelTests: XCTestCase {
    private var directory: URL!
    private var runner: ScriptedRunner!
    private var preferences: AppPreferences!
    private var power: PowerState!
    private var thermal: LidClosed.Thermal!
    private var clock: ContinuousClock.Instant!
    private var restores: [LidClosed.RestoreReason] = []

    override func setUp() async throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lidm-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        runner = ScriptedRunner()
        let suite = "lid-tests-\(UUID().uuidString)"
        preferences = AppPreferences(defaults: UserDefaults(suiteName: suite)!)
        power = PowerState(source: .ac, batteryPercent: 100)
        thermal = .nominal
        clock = ContinuousClock.now
        restores = []
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func system() -> LidClosedSystem {
        LidClosedSystem(runner: runner, supportDirectory: directory.appendingPathComponent("support"),
                        launchAgentsDirectory: directory.appendingPathComponent("agents"), userID: 501)
    }

    private func makeModel() -> LidClosedModel {
        let model = LidClosedModel(system: system(), preferences: preferences, executablePath: "/Applications/NOVA.app/Contents/MacOS/NOVA",
                       readPower: { [unowned self] in self.power }, readThermal: { [unowned self] in self.thermal },
                       now: { [unowned self] in self.clock },
                       onRestore: { [unowned self] in self.restores.append($0) })
        return model
    }

    /// Moves the monotonic test clock forward, as time passing with the lid closed would.
    private func advance(minutes: Int) {
        clock = clock.advanced(by: .seconds(minutes * 60))
    }

    // MARK: - Turning on

    func testTurningOnWithoutPermissionOpensSetupAndChangesNothing() {
        let model = makeModel()
        model.requestOn()
        XCTAssertTrue(model.isSetupPresented)
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(runner.sleepChanges().isEmpty)
    }

    func testTurningOnWithPermissionSetsSleepOffAndStartsTheHeartbeat() {
        runner.permission = true
        let model = makeModel()
        model.requestOn()
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(runner.sleepDisabled, true)
        XCTAssertNotNil(system().heartbeatDate())
    }

    // MARK: - Turning off, and safety rules

    func testTurningOffRestoresSleep() {
        runner.permission = true
        let model = makeModel()
        model.requestOn()
        model.turnOff()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(runner.sleepDisabled, false)
        XCTAssertNil(system().heartbeatDate())
    }

    func testLowBatteryTurnsSleepBackOnWithAReason() {
        runner.permission = true
        let model = makeModel()
        model.requestOn()
        power = PowerState(source: .battery, batteryPercent: 12)
        model.checkOnce()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(runner.sleepDisabled, false)
        XCTAssertTrue(model.message?.contains("12%") ?? false)
        XCTAssertEqual(restores, [.lowBattery(percent: 12)])
    }

    func testBatteryAboveTheLimitKeepsItOn() {
        runner.permission = true
        let model = makeModel()
        model.requestOn()
        power = PowerState(source: .battery, batteryPercent: 60)
        model.checkOnce()
        XCTAssertTrue(model.isActive)
    }

    func testHeatTurnsSleepBackOn() {
        runner.permission = true
        let model = makeModel()
        model.requestOn()
        thermal = .serious
        model.checkOnce()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(runner.sleepDisabled, false)
        XCTAssertTrue(model.message?.contains("hot") ?? false)
    }

    func testQuittingRestoresSleepSynchronously() {
        runner.permission = true
        let model = makeModel()
        model.requestOn()
        model.terminate()
        XCTAssertEqual(runner.sleepDisabled, false, "sleep is restored before quit returns")
    }

    func testQuittingWhenOffTouchesNothing() {
        runner.permission = true
        let model = makeModel()
        model.terminate()
        XCTAssertTrue(runner.sleepChanges().isEmpty)
    }

    func testAStaleDisabledSleepIsRestoredAtLaunch() {
        runner.permission = true
        runner.sleepDisabled = true
        let model = makeModel()
        XCTAssertEqual(runner.sleepDisabled, false)
        XCTAssertFalse(model.isActive)
    }

    func testAStaleDisabledSleepWithoutPermissionIsExplainedNotHidden() {
        runner.sleepDisabled = true
        let model = makeModel()
        XCTAssertEqual(runner.sleepDisabled, true, "nothing can be changed without permission")
        XCTAssertTrue(model.message?.contains("pmset -a disablesleep 0") ?? false)
    }

    // MARK: - Setup and removal (admin prompt)

    func testSetupInstallsThePermissionAndWatchdogThenTurnsOn() async {
        let model = makeModel()
        model.requestOn()
        await model.performSetup()
        XCTAssertTrue(model.permissionInstalled)
        XCTAssertTrue(model.isActive)
        XCTAssertTrue(runner.lastAdminScript?.contains("visudo -cf") ?? false)
        XCTAssertFalse(runner.commands(containing: "launchctl bootstrap").isEmpty)
    }

    func testCancellingTheAdminPromptChangesNothing() async {
        runner.adminCancelled = true
        let model = makeModel()
        model.requestOn()
        await model.performSetup()
        XCTAssertFalse(model.permissionInstalled)
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.message?.contains("cancelled") ?? false)
        XCTAssertTrue(runner.sleepChanges().isEmpty)
    }

    func testRemovingThePermissionRestoresSleepAndDeletesTheRule() async {
        runner.permission = true
        runner.sleepDisabled = true
        let model = makeModel()
        await model.removePermission()
        XCTAssertFalse(model.permissionInstalled)
        XCTAssertEqual(runner.sleepDisabled, false)
        XCTAssertTrue(runner.lastAdminScript?.contains("pmset -a disablesleep 0") ?? false)
    }

    // MARK: - Preference

    func testTheBatteryLimitIsKeptInRange() {
        preferences.lidBatteryThreshold = 99
        XCTAssertEqual(preferences.lidBatteryThreshold, LidClosed.batteryThresholdRange.upperBound)
        preferences.lidBatteryThreshold = 0
        XCTAssertEqual(preferences.lidBatteryThreshold, LidClosed.batteryThresholdRange.lowerBound)
        preferences.lidBatteryThreshold = 15
        XCTAssertEqual(preferences.lidBatteryThreshold, 15)
    }

    // MARK: - Time limit and restore notices

    func testTheTimeLimitTurnsSleepBackOnAndSaysSo() {
        runner.permission = true
        preferences.lidTimeLimitMinutes = 60
        let model = makeModel()
        model.requestOn()
        advance(minutes: 59)
        model.checkOnce()
        XCTAssertTrue(model.isActive, "still inside the limit")
        advance(minutes: 2)
        model.checkOnce()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(runner.sleepDisabled, false)
        XCTAssertEqual(restores, [.timeLimit(minutes: 60)])
        XCTAssertTrue(model.message?.contains("1 hour") ?? false)
    }

    func testNoTimeLimitKeepsItOnForALongTime() {
        runner.permission = true
        preferences.lidTimeLimitMinutes = 0
        let model = makeModel()
        model.requestOn()
        advance(minutes: 60 * 20)
        model.checkOnce()
        XCTAssertTrue(model.isActive)
        XCTAssertTrue(restores.isEmpty)
    }

    func testTheDefaultTimeLimitIsEightHours() {
        XCTAssertEqual(preferences.lidTimeLimitMinutes, 480)
        preferences.lidTimeLimitMinutes = 17
        XCTAssertEqual(preferences.lidTimeLimitMinutes, 480, "a value that is not offered falls back to the default")
    }

    func testTurningOffByTheUserSaysSo() {
        runner.permission = true
        let model = makeModel()
        model.requestOn()
        model.turnOff()
        XCTAssertEqual(restores, [.turnedOff])
    }

    func testHeatIsReportedAsItsOwnReason() {
        runner.permission = true
        let model = makeModel()
        model.requestOn()
        thermal = .critical
        model.checkOnce()
        XCTAssertEqual(restores, [.heat])
    }

    func testQuitIsReportedAsQuit() {
        runner.permission = true
        let model = makeModel()
        model.requestOn()
        model.terminate()
        XCTAssertEqual(restores, [.quit])
    }

    func testAStaleValueAtLaunchIsReportedAsACrash() {
        runner.permission = true
        runner.sleepDisabled = true
        _ = makeModel()
        XCTAssertEqual(restores, [.crash])
    }

    func testAPendingCrashNoticeIsDeliveredOnceAtLaunch() {
        let model = makeModel()
        system().writePendingNotice(.crash)
        model.deliverPendingNotice()
        XCTAssertEqual(restores, [.crash])
        model.deliverPendingNotice()
        XCTAssertEqual(restores, [.crash], "a notice is not repeated")
    }

    func testRemovingThePermissionWhileOffDoesNotAnnounceARestore() async {
        runner.permission = true
        let model = makeModel()
        await model.removePermission()
        XCTAssertTrue(restores.isEmpty)
    }

    // MARK: - Protection status

    func testWithPermissionButOffTheStatusIsReadyNotActive() {
        runner.permission = true
        let model = makeModel()
        XCTAssertEqual(model.protection, .readyOff)
        XCTAssertFalse(model.protection.isProtecting)
    }

    func testWhenMacOSStopsReportingSleepDisabledTheStatusIsNeverActive() {
        runner.permission = true
        let model = makeModel()
        model.requestOn()
        XCTAssertEqual(model.protection, .active)
        runner.sleepDisabled = false
        model.refresh()
        XCTAssertEqual(model.protection, .unverified, "NOVA's switch alone is not protection")
        XCTAssertFalse(model.protection.isProtecting)
    }
}

