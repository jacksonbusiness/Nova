import XCTest
import NOVACore
import NOVASystem
@testable import NOVA

/// The app-level features: schedule editing and persistence, presets, AI Guardian state, and the history.
/// Activation timing across dates is covered with fixed dates in the package tests, not here.
@MainActor
final class FeatureModelTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = TestHarness()
    }

    override func tearDown() async throws {
        harness.tearDown()
    }

    private var environment: AppEnvironment { harness.environment }

    // MARK: - Schedule editing

    func testDraftRequiresAName() {
        var draft = ScheduleDraft()
        draft.name = "   "
        XCTAssertThrowsError(try draft.build()) { XCTAssertEqual($0 as? ScheduleDraft.ValidationError, .nameRequired) }
    }

    func testDraftRequiresADay() {
        var draft = ScheduleDraft()
        draft.name = "Work"
        draft.days = []
        XCTAssertThrowsError(try draft.build()) { XCTAssertEqual($0 as? ScheduleDraft.ValidationError, .noDays) }
    }

    func testDraftRejectsAnEmptyWindow() {
        var draft = ScheduleDraft()
        draft.name = "Work"
        draft.end = draft.start
        XCTAssertThrowsError(try draft.build()) { XCTAssertEqual($0 as? ScheduleDraft.ValidationError, .emptyWindow) }
    }

    func testValidDraftBuildsATrimmedSchedule() throws {
        var draft = ScheduleDraft()
        draft.name = "  Work  "
        let schedule = try draft.build()
        XCTAssertEqual(schedule.name, "Work")
        XCTAssertEqual(schedule.rule.days, .weekdays)
    }

    func testEditingKeepsTheIdentifier() throws {
        let original = PowerSchedule(name: "Work", rule: try ScheduleRule(days: .weekdays,
                                                                         start: TimeOfDay(hour: 8, minute: 0)!,
                                                                         end: TimeOfDay(hour: 23, minute: 0)!))
        var draft = ScheduleDraft(editing: original)
        draft.name = "Renamed"
        XCTAssertEqual(try draft.build().id, original.id)
    }

    func testSavingAScheduleIsPersistedAndSurvivesRelaunch() throws {
        var draft = ScheduleDraft()
        draft.name = "Work"
        environment.scheduleManager.upsert(try draft.build())
        let relaunched = harness.relaunched()
        XCTAssertEqual(relaunched.scheduleManager.schedules.map(\.name), ["Work"])
    }

    func testMasterSwitchIsPersisted() {
        environment.scheduleManager.setMasterEnabled(false)
        XCTAssertFalse(harness.relaunched().scheduleManager.isMasterEnabled)
    }

    // MARK: - Presets

    func testBuiltInPresetsAreVisibleAndReadOnly() {
        let presets = environment.presets
        XCTAssertEqual(presets.all.prefix(4).map(\.name), ["Work", "Downloading", "Presenting", "Development"])
        let builtIn = PowerPreset.builtIns[0]
        XCTAssertThrowsError(try presets.save(builtIn)) { XCTAssertEqual($0 as? PresetError, .builtInIsReadOnly) }
    }

    func testCustomPresetIsSavedAndPersisted() throws {
        let preset = PowerPreset(name: "Reading", summary: "Quiet", displayMode: .keepDisplayOn, durationMinutes: 90)
        try environment.presets.save(preset)
        XCTAssertEqual(harness.relaunched().presets.custom, [preset])
    }

    func testPresetValidation() {
        XCTAssertThrowsError(try environment.presets.save(
            PowerPreset(name: " ", summary: "", displayMode: .allowDisplaySleep, durationMinutes: 30))) {
            XCTAssertEqual($0 as? PresetError, .nameRequired)
        }
        XCTAssertThrowsError(try environment.presets.save(
            PowerPreset(name: "Long", summary: "", displayMode: .allowDisplaySleep, durationMinutes: 1_441))) {
            XCTAssertEqual($0 as? PresetError, .durationOutOfRange)
        }
    }

    func testUntilStoppedPresetUsesTheTwentyFourHourMaximum() {
        let preset = PowerPreset(name: "Long", summary: "", displayMode: .allowDisplaySleep, durationMinutes: nil)
        XCTAssertEqual(preset.effectiveMinutes, 1_440)
        XCTAssertEqual(preset.durationDescription, "Until stopped (up to 24 hours)")
    }

    func testStartingAPresetStartsASessionWithItsSettings() {
        XCTAssertTrue(environment.dashboard.applyPreset(PowerPreset.builtIns[2]))   // Presenting: display on, 2 hours
        XCTAssertTrue(environment.sessionController.holdsActivity)
        XCTAssertEqual(harness.activity.lastPreventDisplaySleep, true)
        XCTAssertEqual(environment.dashboard.setup.minutes, 120)
    }

    func testPresetRespectsBatteryProtection() {
        harness.power.state = PowerState(source: .battery, batteryPercent: 10)
        XCTAssertFalse(environment.dashboard.applyPreset(PowerPreset.builtIns[0]))
        XCTAssertFalse(environment.sessionController.holdsActivity, "a preset cannot bypass battery protection")
        XCTAssertNotNil(environment.dashboard.lastError)
    }

    // MARK: - AI Guardian

    func testAIGuardianIsOffByDefault() {
        XCTAssertFalse(environment.guardian.isEnabled)
        XCTAssertTrue(environment.guardian.monitoringState.hasPrefix("Off"))
    }

    func testEnablingAIGuardianIsPersistedOnlyByAnExplicitCall() {
        XCTAssertFalse(harness.relaunched().guardian.isEnabled, "a fresh launch does not enable it")
        environment.guardian.setEnabled(true)
        XCTAssertTrue(harness.relaunched().guardian.isEnabled)
    }

    func testGuardianModeIsPersisted() {
        environment.guardian.setMode(.nothing)
        XCTAssertEqual(harness.relaunched().guardian.mode, .nothing)
    }

    func testGuardianDoesNotChangePowerBehaviour() {
        environment.guardian.setEnabled(true)
        environment.guardian.setMode(.fullPermission)
        XCTAssertTrue(environment.dashboard.start(), "AI Guardian has no effect on starting a session")
    }

    // MARK: - History

    func testStartingAndStoppingASessionIsRecorded() {
        environment.dashboard.start()
        environment.dashboard.stop()
        let kinds = environment.powerLog.entries.map(\.kind)
        XCTAssertEqual(kinds, [.sessionEnded, .sessionStarted], "newest first")
    }

    func testHistoryIsPersistedAndCanBeCleared() {
        environment.dashboard.start()
        environment.dashboard.stop()
        XCTAssertEqual(harness.relaunched().powerLog.entries.count, 2)
        environment.powerLog.clear()
        XCTAssertTrue(harness.relaunched().powerLog.entries.isEmpty)
    }

    func testHistoryDoesNotHoldRequestContent() {
        environment.dashboard.start()
        for entry in environment.powerLog.entries {
            XCTAssertFalse(entry.message.lowercased().contains("prompt"))
        }
    }

    // MARK: - Display helpers

    func testDayListNamesCommonSets() {
        XCTAssertEqual(Copy.dayList(.weekdays), "Weekdays")
        XCTAssertEqual(Copy.dayList(.weekend), "Weekends")
        XCTAssertEqual(Copy.dayList(.everyDay), "Every day")
    }

    func testTimeRangeMarksOvernightWindows() throws {
        let overnight = try ScheduleRule(days: [.saturday], start: TimeOfDay(hour: 22, minute: 0)!,
                                         end: TimeOfDay(hour: 1, minute: 0)!)
        XCTAssertEqual(Copy.timeRange(overnight), "22:00 – 01:00 (overnight)")
    }
}
