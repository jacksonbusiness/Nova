import Foundation
import NOVACore
import NOVASystem

/// User-facing text and formatting. Pure functions, so every string is testable.
enum Copy {
    static func sessionError(_ error: SessionControllerError) -> String {
        switch error {
        case .sessionAlreadyActive:
            "A session is already running."
        case .batteryProtectionBlocksStart(let percent):
            if let percent {
                "Battery is at \(percent)%, which is at or below the battery protection threshold. Connect power or lower the threshold to start."
            } else {
                "Battery protection would stop this session right away."
            }
        case .session(.durationExceedsLimit):
            "A session can last up to 24 hours."
        case .session(.indefiniteNotAllowed):
            "Choose a duration. Indefinite sessions are not available."
        case .session(.invalidDuration):
            "Choose a duration of at least one minute."
        case .session(.alreadyActive):
            "A session is already running."
        case .session(.timeBeforeStart):
            "NOVA could not read the clock. Try again."
        case .activityUnavailable:
            "macOS did not allow NOVA to keep the Mac awake. Nothing was started."
        }
    }

    static func setupError(_ error: SessionSetup.ValidationError) -> String {
        switch error {
        case .belowMinimum: "Choose a duration of at least one minute."
        case .exceedsMaximum: "A session can last up to 24 hours."
        }
    }

    static func endReason(_ reason: SessionEndReason, thresholdPercent: Int) -> String {
        switch reason {
        case .userStopped: "Stopped."
        case .expired: "The session finished."
        case .batteryProtection: "Stopped because the battery reached \(thresholdPercent)%."
        case .quit: "Stopped when NOVA quit."
        }
    }

    static func power(_ state: PowerState) -> String {
        let percent = state.batteryPercent.map { " · \($0)%" } ?? ""
        switch state.source {
        case .ac: return "Plugged in\(percent)"
        case .battery: return "On battery\(percent)"
        case .unknown: return "Power source unknown"
        }
    }

    static func batterySymbol(for state: PowerState) -> String {
        switch state.source {
        case .ac: return "powerplug.fill"
        case .unknown: return "questionmark.circle"
        case .battery:
            switch state.batteryPercent ?? 0 {
            case ..<13: return "battery.0"
            case 13..<38: return "battery.25"
            case 38..<63: return "battery.50"
            case 63..<88: return "battery.75"
            default: return "battery.100"
            }
        }
    }

    static func protection(_ rule: BatteryProtection) -> String {
        rule.isEnabled
            ? "Stops below \(rule.thresholdPercent)% on battery"
            : "Off"
    }
}

extension Copy {
    /// "15 minutes", "1 hour", "2 hours", "1 hour 30 minutes".
    static func durationLabel(minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours) \(hours == 1 ? "hour" : "hours")") }
        if rest > 0 || hours == 0 { parts.append("\(rest) \(rest == 1 ? "minute" : "minutes")") }
        return parts.joined(separator: " ")
    }
}

enum DurationFormat {
    /// Countdown style: `1:05:09` or `4:09` under an hour. Digits are fixed-width in the UI.
    static func clock(_ duration: Duration) -> String {
        let total = max(0, Int(seconds(of: duration).rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// Spoken form for VoiceOver, for example "1 hour, 5 minutes".
    static func spoken(_ duration: Duration) -> String {
        let total = max(0, Int(seconds(of: duration).rounded(.up)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours) \(hours == 1 ? "hour" : "hours")") }
        if minutes > 0 { parts.append("\(minutes) \(minutes == 1 ? "minute" : "minutes")") }
        if parts.isEmpty || (hours == 0 && minutes == 0) {
            parts.append("\(secs) \(secs == 1 ? "second" : "seconds")")
        }
        return parts.joined(separator: ", ")
    }

    static func seconds(of duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

// MARK: - Schedules

extension Copy {
    /// "Weekdays", "Weekends", "Every day", or the short day names in week order.
    static func dayList(_ days: Set<Weekday>) -> String {
        if days == .everyDay { return "Every day" }
        if days == .weekdays { return "Weekdays" }
        if days == .weekend { return "Weekends" }
        return Weekday.allCases.filter(days.contains).map(shortDayName).joined(separator: " ")
    }

    static func shortDayName(_ day: Weekday) -> String {
        Calendar.autoupdatingCurrent.shortWeekdaySymbols[day.rawValue - 1]
    }

    static func fullDayName(_ day: Weekday) -> String {
        Calendar.autoupdatingCurrent.weekdaySymbols[day.rawValue - 1]
    }

    /// "08:00 – 23:00", with an overnight marker when the window crosses midnight.
    static func timeRange(_ rule: ScheduleRule) -> String {
        let format = { (time: TimeOfDay) in String(format: "%02d:%02d", time.hour, time.minute) }
        return "\(format(rule.start)) – \(format(rule.end))\(rule.isOvernight ? " (overnight)" : "")"
    }
}
