import XCTest
@testable import NOVACore

final class LidClosedTests: XCTestCase {
    // MARK: - Commands

    func testSudoArgumentsAreExactAndNonInteractive() {
        XCTAssertEqual(LidClosed.sudoArguments(disableSleep: true),
                       ["-n", "/usr/bin/pmset", "-a", "disablesleep", "1"])
        XCTAssertEqual(LidClosed.sudoArguments(disableSleep: false),
                       ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"])
    }

    func testPermissionCheckUsesSudoListWithoutRunningPmset() {
        XCTAssertEqual(LidClosed.permissionCheckArguments(),
                       ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "1"])
    }

    // MARK: - Reading pmset

    func testParsesSleepDisabledFromRealisticOutput() {
        let on = "Battery Power:\n sleep 1\n SleepDisabled\t\t1\n"
        let off = "AC Power:\n sleep 0\n SleepDisabled\t\t0\n"
        XCTAssertEqual(LidClosed.parseSleepDisabled(on), true)
        XCTAssertEqual(LidClosed.parseSleepDisabled(off), false)
    }

    func testMissingOrMalformedSleepDisabledIsUnknown() {
        XCTAssertNil(LidClosed.parseSleepDisabled("AC Power:\n sleep 0\n"))
        XCTAssertNil(LidClosed.parseSleepDisabled("SleepDisabled\t\tmaybe\n"))
        XCTAssertNil(LidClosed.parseSleepDisabled(""))
    }

    // MARK: - Sudoers rule

    func testSudoersAllowsOnlyTheTwoExactCommands() throws {
        let text = try LidClosed.sudoersContent(user: "jackson")
        let rules = text.split(separator: "\n").filter { !$0.hasPrefix("#") && !$0.isEmpty }
        XCTAssertEqual(rules.count, 1)
        XCTAssertEqual(String(rules[0]),
                       "jackson ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0")
        XCTAssertFalse(text.contains("*"), "no wildcards")
        XCTAssertFalse(text.contains("ALL)"), "no unrestricted command rule")
    }

    func testInvalidUserNamesAreRefusedBeforeAnyTextIsBuilt() {
        for bad in ["", "root ALL", "jack;rm", "a b", "Jackson", "x$(id)", "../etc", String(repeating: "a", count: 40)] {
            XCTAssertThrowsError(try LidClosed.sudoersContent(user: bad), "\(bad) must be refused")
        }
    }

    func testValidUserNames() {
        XCTAssertTrue(LidClosed.isValidUserName("jackson"))
        XCTAssertTrue(LidClosed.isValidUserName("_svc"))
        XCTAssertTrue(LidClosed.isValidUserName("dev-user_2"))
    }

    // MARK: - Stop rules

    func testStaysOnOnAC() {
        XCTAssertNil(LidClosed.stopReason(power: PowerState(source: .ac, batteryPercent: 3), thermal: .nominal, batteryThreshold: 20))
    }

    func testStaysOnOnBatteryAboveThreshold() {
        XCTAssertNil(LidClosed.stopReason(power: PowerState(source: .battery, batteryPercent: 21), thermal: .nominal, batteryThreshold: 20))
    }

    func testStopsAtOrBelowTheBatteryThreshold() {
        XCTAssertEqual(LidClosed.stopReason(power: PowerState(source: .battery, batteryPercent: 20), thermal: .nominal, batteryThreshold: 20),
                       .lowBattery(percent: 20))
        XCTAssertEqual(LidClosed.stopReason(power: PowerState(source: .battery, batteryPercent: 4), thermal: .nominal, batteryThreshold: 20),
                       .lowBattery(percent: 4))
    }

    func testOnBatteryWithUnknownChargeStopsConservatively() {
        XCTAssertEqual(LidClosed.stopReason(power: PowerState(source: .battery, batteryPercent: nil), thermal: .nominal, batteryThreshold: 20),
                       .lowBattery(percent: nil))
    }

    func testSeriousOrCriticalHeatStopsIt() {
        let power = PowerState(source: .ac, batteryPercent: 100)
        XCTAssertEqual(LidClosed.stopReason(power: power, thermal: .serious, batteryThreshold: 20), .heat)
        XCTAssertEqual(LidClosed.stopReason(power: power, thermal: .critical, batteryThreshold: 20), .heat)
        XCTAssertNil(LidClosed.stopReason(power: power, thermal: .fair, batteryThreshold: 20))
    }

    // MARK: - Watchdog

    func testWatchdogResetsOnlyWhenSleepIsDisabledAndHeartbeatIsStale() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(LidClosed.watchdogShouldReset(sleepDisabled: true, heartbeat: nil, now: now))
        XCTAssertTrue(LidClosed.watchdogShouldReset(sleepDisabled: true, heartbeat: now.addingTimeInterval(-91), now: now))
        XCTAssertFalse(LidClosed.watchdogShouldReset(sleepDisabled: true, heartbeat: now.addingTimeInterval(-30), now: now),
                       "a live NOVA is left alone")
        XCTAssertFalse(LidClosed.watchdogShouldReset(sleepDisabled: false, heartbeat: nil, now: now),
                       "nothing to reset when sleep is already enabled")
    }

    func testLaunchAgentRunsTheBinaryInWatchdogModeAtTheInterval() throws {
        let data = try LidClosed.launchAgentPlist(executable: "/Applications/NOVA.app/Contents/MacOS/NOVA")
        let plist = try XCTUnwrap(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["Label"] as? String, LidClosed.watchdogLabel)
        XCTAssertEqual(plist["ProgramArguments"] as? [String], ["/Applications/NOVA.app/Contents/MacOS/NOVA", "--lid-watchdog"])
        XCTAssertEqual(plist["StartInterval"] as? Int, LidClosed.watchdogIntervalSeconds)
    }
}
