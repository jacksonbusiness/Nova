import Foundation

/// A day of the week, numbered as `Calendar` numbers them (1 = Sunday).
public enum Weekday: Int, CaseIterable, Codable, Sendable, Comparable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    public static func < (lhs: Weekday, rhs: Weekday) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension Set where Element == Weekday {
    public static let weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    public static let weekend: Set<Weekday> = [.saturday, .sunday]
    public static let everyDay: Set<Weekday> = Set(Weekday.allCases)
}

/// A wall-clock time of day in the user's local time zone, to the minute.
public struct TimeOfDay: Codable, Equatable, Comparable, Hashable, Sendable {
    public let minutesFromMidnight: Int

    /// - Returns: `nil` when the hour or minute is out of range.
    public init?(hour: Int, minute: Int) {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        minutesFromMidnight = hour * 60 + minute
    }

    public var hour: Int { minutesFromMidnight / 60 }
    public var minute: Int { minutesFromMidnight % 60 }

    public static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool {
        lhs.minutesFromMidnight < rhs.minutesFromMidnight
    }
}

public enum ScheduleError: Error, Equatable, Sendable {
    /// A schedule must run on at least one day.
    case noDays
    /// Start and end must differ. A schedule that runs all day is "Every day, 00:00 to 00:00" only if modelled explicitly; this model rejects it to avoid ambiguity.
    case emptyWindow
}

/// When a schedule is active: which days it starts on, and the window that starts on each of those days.
///
/// If `end` is earlier than `start`, the window is overnight: it starts on a selected day and ends on the
/// following morning. Example: Saturday 10:00 to 01:00 runs from Saturday 10:00 until Sunday 01:00.
public struct ScheduleRule: Codable, Equatable, Sendable {
    public let days: Set<Weekday>
    public let start: TimeOfDay
    public let end: TimeOfDay

    public init(days: Set<Weekday>, start: TimeOfDay, end: TimeOfDay) throws {
        guard !days.isEmpty else { throw ScheduleError.noDays }
        guard start != end else { throw ScheduleError.emptyWindow }
        self.days = days
        self.start = start
        self.end = end
    }

    public var isOvernight: Bool { end < start }
}

/// A user-defined schedule. The assertion type is a `DisplayMode`, the same choice a manual session uses.
public struct PowerSchedule: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var details: String
    public var isEnabled: Bool
    public var rule: ScheduleRule
    public var displayMode: DisplayMode

    public init(id: UUID = UUID(), name: String, details: String = "", isEnabled: Bool = true,
                rule: ScheduleRule, displayMode: DisplayMode = .allowDisplaySleep) {
        self.id = id
        self.name = name
        self.details = details
        self.isEnabled = isEnabled
        self.rule = rule
        self.displayMode = displayMode
    }
}
