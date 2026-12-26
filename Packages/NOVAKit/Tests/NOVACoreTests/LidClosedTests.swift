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

    // MARK: - Time limit

    func testTimeLimitStopsAtTheLimitAndNotBefore() {
        let power = PowerState(source: .ac, batteryPercent: 100)
        XCTAssertNil(LidClosed.stopReason(power: power, thermal: .nominal, batteryThreshold: 20,
                                          elapsedSeconds: 7_199, limitMinutes: 120))
        XCTAssertEqual(LidClosed.stopReason(power: power, thermal: .nominal, batteryThreshold: 20,
                                            elapsedSeconds: 7_200, limitMinutes: 120),
                       .timeLimit(minutes: 120))
    }

    func testNoLimitWhenZeroOrNil() {
        let power = PowerState(source: .ac, batteryPercent: 100)
        XCTAssertNil(LidClosed.stopReason(power: power, thermal: .nominal, batteryThreshold: 20,
                                          elapsedSeconds: 1_000_000, limitMinutes: 0))
        XCTAssertNil(LidClosed.stopReason(power: power, thermal: .nominal, batteryThreshold: 20,
                                          elapsedSeconds: 1_000_000, limitMinutes: nil))
    }

    func testHeatAndBatteryTakePriorityOverTheTimeLimit() {
        XCTAssertEqual(LidClosed.stopReason(power: PowerState(source: .ac, batteryPercent: 100), thermal: .serious,
                                            batteryThreshold: 20, elapsedSeconds: 99_999, limitMinutes: 60), .heat)
        XCTAssertEqual(LidClosed.stopReason(power: PowerState(source: .battery, batteryPercent: 5), thermal: .nominal,
                                            batteryThreshold: 20, elapsedSeconds: 99_999, limitMinutes: 60),
                       .lowBattery(percent: 5))
    }

    func testDefaultTimeLimitIsEightHoursAndIsOffered() {
        XCTAssertEqual(LidClosed.defaultTimeLimitMinutes, 480)
        XCTAssertTrue(LidClosed.timeLimitChoicesMinutes.contains(LidClosed.defaultTimeLimitMinutes))
        XCTAssertTrue(LidClosed.timeLimitChoicesMinutes.contains(0), "No limit is an explicit choice")
    }

    // MARK: - Restore reasons and notices

    func testRestoreReasonCodesRoundTrip() {
        let reasons: [LidClosed.RestoreReason] = [
            .timeLimit(minutes: 480), .lowBattery(percent: 12), .lowBattery(percent: nil),
            .heat, .quit, .crash, .turnedOff,
        ]
        for reason in reasons {
            XCTAssertEqual(LidClosed.RestoreReason(code: reason.code), reason, reason.code)
        }
    }

    func testMalformedReasonCodesAreRejected() {
        for bad in ["", "unknown", "timeLimit:abc", "timeLimit:-5", "lowBattery", "heat:extra"] {
            XCTAssertNil(LidClosed.RestoreReason(code: bad), bad)
        }
    }

    func testRestoreReasonMatchesEachStopReason() {
        XCTAssertEqual(LidClosed.RestoreReason(stop: .timeLimit(minutes: 60)), .timeLimit(minutes: 60))
        XCTAssertEqual(LidClosed.RestoreReason(stop: .lowBattery(percent: 9)), .lowBattery(percent: 9))
        XCTAssertEqual(LidClosed.RestoreReason(stop: .heat), .heat)
    }

    func testEveryNoticeSaysWhyAndThatSleepIsNormal() {
        let reasons: [(LidClosed.RestoreReason, String)] = [
            (.timeLimit(minutes: 120), "2 hours"),
            (.lowBattery(percent: 12), "12%"),
            (.heat, "hot"),
            (.quit, "NOVA quit"),
            (.crash, "stopped unexpectedly"),
            (.turnedOff, "You turned"),
        ]
        for (reason, expected) in reasons {
            let text = LidClosed.noticeText(for: reason)
            XCTAssertEqual(text.title, "Lid-closed mode turned off")
            XCTAssertTrue(text.body.contains(expected), "\(reason): \(text.body)")
            XCTAssertTrue(text.body.hasSuffix("Sleep is back to normal."), text.body)
        }
    }

    func testDurationPhrases() {
        XCTAssertEqual(LidClosed.durationPhrase(60), "1 hour")
        XCTAssertEqual(LidClosed.durationPhrase(480), "8 hours")
        XCTAssertEqual(LidClosed.durationPhrase(90), "90 minutes")
        XCTAssertEqual(LidClosed.durationPhrase(1), "1 minute")
    }
}

final class LidProtectionStateTests: XCTestCase {
    func testWithoutPermissionAndOffTheStateIsNotSetUp() {
        XCTAssertEqual(LidClosed.protection(permissionInstalled: false, modeOn: false, systemReportsDisabled: false), .notSetUp)
    }

    func testWithPermissionButOffItIsReadyNotActive() {
        XCTAssertEqual(LidClosed.protection(permissionInstalled: true, modeOn: false, systemReportsDisabled: false), .readyOff)
    }

    func testActiveOnlyWhenMacOSReportsSleepDisabled() {
        XCTAssertEqual(LidClosed.protection(permissionInstalled: true, modeOn: true, systemReportsDisabled: true), .active)
        XCTAssertTrue(LidClosed.protection(permissionInstalled: true, modeOn: true, systemReportsDisabled: true).isProtecting)
    }

    func testSwitchOnButMacOSNotConfirmingIsUnverifiedNeverActive() {
        XCTAssertEqual(LidClosed.protection(permissionInstalled: true, modeOn: true, systemReportsDisabled: false), .unverified)
        XCTAssertEqual(LidClosed.protection(permissionInstalled: true, modeOn: true, systemReportsDisabled: nil), .unverified)
        XCTAssertFalse(LidClosed.protection(permissionInstalled: true, modeOn: true, systemReportsDisabled: nil).isProtecting)
    }

    func testEveryStateHasAPlainMessageThatDoesNotOverclaim() {
        for state in [LidClosed.Protection.notSetUp, .readyOff, .active, .unverified] {
            XCTAssertFalse(state.message.isEmpty)
        }
        XCTAssertTrue(LidClosed.Protection.notSetUp.message.contains("will let this Mac sleep"))
        XCTAssertFalse(LidClosed.Protection.unverified.message.contains("keeps this Mac awake"))
    }
}
