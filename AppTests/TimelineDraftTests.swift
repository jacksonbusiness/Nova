import XCTest
import NOVACore
@testable import NOVA

final class TimelineDraftTests: XCTestCase {
    func testTappedHourCreatesAOneHourWindowOnThatDay() throws {
        var draft = ScheduleDraft(day: .wednesday, hour: 9)
        draft.name = "Focus"
        let schedule = try draft.build()
        XCTAssertEqual(schedule.rule.days, [.wednesday])
        XCTAssertEqual(schedule.rule.start, TimeOfDay(hour: 9, minute: 0))
        XCTAssertEqual(schedule.rule.end, TimeOfDay(hour: 10, minute: 0))
    }

    func testAnUnnamedTappedDraftIsNotSavedUntilNamed() {
        let draft = ScheduleDraft(day: .monday, hour: 9)
        XCTAssertThrowsError(try draft.build()) { error in
            XCTAssertEqual(error as? ScheduleDraft.ValidationError, .nameRequired)
        }
    }

    func testTapAtTheLastHourWrapsToMidnight() throws {
        var draft = ScheduleDraft(day: .friday, hour: 23)
        draft.name = "Late"
        let schedule = try draft.build()
        XCTAssertEqual(schedule.rule.start, TimeOfDay(hour: 23, minute: 0))
        XCTAssertEqual(schedule.rule.end, TimeOfDay(hour: 0, minute: 0))
    }
}
