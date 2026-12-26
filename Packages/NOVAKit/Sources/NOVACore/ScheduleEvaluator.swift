import Foundation

/// A moment at which a schedule starts or stops being active.
public struct ScheduleTransition: Equatable, Sendable {
    public let date: Date
    public let scheduleID: UUID
    /// `true` when the schedule starts, `false` when it ends.
    public let isActivating: Bool
}

/// Works out which schedules are active at a moment and when the next change happens.
///
/// Pure: it reads no clock and no system state. Every answer depends only on the `Date` and the
/// `Calendar` it is given, so tests can cross DST boundaries and time-zone changes exactly.
///
/// Wall-clock times are resolved with `matchingPolicy: .nextTime`. On a spring-forward day a time that does
/// not exist (for example 02:30) resolves to the next valid time. On a fall-back day an ambiguous time
/// resolves to the first occurrence. This is documented in ARCHITECTURE.md.
public struct ScheduleEvaluator: Sendable {
    public let calendar: Calendar

    public init(calendar: Calendar) {
        self.calendar = calendar
    }

    /// The window that starts on `day` (any time that day) for `rule`, or `nil` if the rule does not run that day.
    public func window(starting day: Date, for rule: ScheduleRule) -> DateInterval? {
        let startOfDay = calendar.startOfDay(for: day)
        let weekday = calendar.component(.weekday, from: startOfDay)
        guard let selected = Weekday(rawValue: weekday), rule.days.contains(selected) else { return nil }
        guard let start = calendar.date(bySettingHour: rule.start.hour, minute: rule.start.minute, second: 0,
                                        of: startOfDay, matchingPolicy: .nextTime) else { return nil }
        let endDay = rule.isOvernight
            ? calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay
            : startOfDay
        guard let end = calendar.date(bySettingHour: rule.end.hour, minute: rule.end.minute, second: 0,
                                      of: endDay, matchingPolicy: .nextTime), end > start else { return nil }
        return DateInterval(start: start, end: end)
    }

    /// IDs of enabled schedules whose window contains `date`. A window contains its start and excludes its end.
    public func activeScheduleIDs(at date: Date, among schedules: [PowerSchedule]) -> Set<UUID> {
        var active: Set<UUID> = []
        for schedule in schedules where schedule.isEnabled {
            // A window that contains `date` started today or, if overnight, the day before.
            for offset in [0, -1] {
                guard let day = calendar.date(byAdding: .day, value: offset, to: date),
                      let window = window(starting: day, for: schedule.rule) else { continue }
                if date >= window.start && date < window.end {
                    active.insert(schedule.id)
                    break
                }
            }
        }
        return active
    }

    /// The earliest start or end strictly after `date`, across enabled schedules, looking about nine days ahead.
    public func nextTransition(after date: Date, among schedules: [PowerSchedule]) -> ScheduleTransition? {
        var best: ScheduleTransition?
        for schedule in schedules where schedule.isEnabled {
            for offset in -1...8 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: date),
                      let window = window(starting: day, for: schedule.rule) else { continue }
                let candidates = [
                    ScheduleTransition(date: window.start, scheduleID: schedule.id, isActivating: true),
                    ScheduleTransition(date: window.end, scheduleID: schedule.id, isActivating: false),
                ]
                for candidate in candidates where candidate.date > date {
                    if best == nil || candidate.date < best!.date {
                        best = candidate
                    }
                }
            }
        }
        return best
    }
}
