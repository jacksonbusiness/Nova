import Foundation
import NOVACore

/// Editable fields for a schedule, validated before they become a `PowerSchedule`.
struct ScheduleDraft: Equatable {
    var id: UUID?
    var name = ""
    var details = ""
    var days: Set<Weekday> = .weekdays
    var start = TimeOfDay(hour: 8, minute: 0)!
    var end = TimeOfDay(hour: 23, minute: 0)!
    var displayMode: DisplayMode = .allowDisplaySleep
    var isEnabled = true

    enum ValidationError: Error, Equatable {
        case nameRequired
        case noDays
        case emptyWindow
    }

    init() {}

    /// A new schedule that starts at `hour` on `day`, lasting one hour. Used when the timeline is tapped.
    /// The user still names it and can change everything before it is saved.
    init(day: Weekday, hour: Int) {
        days = [day]
        start = TimeOfDay(hour: min(max(hour, 0), 23), minute: 0)!
        end = TimeOfDay(hour: (min(max(hour, 0), 23) + 1) % 24, minute: 0)!
    }

    init(editing schedule: PowerSchedule) {
        id = schedule.id
        name = schedule.name
        details = schedule.details
        days = schedule.rule.days
        start = schedule.rule.start
        end = schedule.rule.end
        displayMode = schedule.displayMode
        isEnabled = schedule.isEnabled
    }

    /// - Throws: `ValidationError` naming the first problem, so the editor can say what to fix.
    func build() throws -> PowerSchedule {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ValidationError.nameRequired }
        guard !days.isEmpty else { throw ValidationError.noDays }
        guard start != end else { throw ValidationError.emptyWindow }
        let rule: ScheduleRule
        do {
            rule = try ScheduleRule(days: days, start: start, end: end)
        } catch ScheduleError.noDays {
            throw ValidationError.noDays
        } catch {
            throw ValidationError.emptyWindow
        }
        return PowerSchedule(id: id ?? UUID(), name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                             details: details, isEnabled: isEnabled, rule: rule, displayMode: displayMode)
    }

    static func message(for error: ValidationError) -> String {
        switch error {
        case .nameRequired: "Give the schedule a name."
        case .noDays: "Choose at least one day."
        case .emptyWindow: "The start and end times must be different."
        }
    }
}
