import Foundation

/// User settings for low-battery warnings. These only notify; they never end a session.
/// Automatic session stopping is `BatteryProtection`, which is separate and off unless the user enables it.
public struct BatteryWarningSettings: Equatable, Codable, Sendable {
    public static let allowedThresholds: ClosedRange<Int> = 5...50
    /// Default: warn at 20%, once. Chosen to leave time to save work before the battery runs out.
    public static let defaultThreshold = 20
    /// Repeat interval when repeating is on. Off by default, so the user is not nagged.
    public static let repeatInterval: TimeInterval = 15 * 60

    public var thresholdPercent: Int
    public var repeatsWhileLow: Bool

    public init(thresholdPercent: Int = defaultThreshold, repeatsWhileLow: Bool = false) {
        self.thresholdPercent = min(max(thresholdPercent, Self.allowedThresholds.lowerBound),
                                    Self.allowedThresholds.upperBound)
        self.repeatsWhileLow = repeatsWhileLow
    }
}

/// Decides when a low-battery warning should be shown. Pure: the caller supplies the reading and the time.
///
/// A warning fires when the Mac is on battery, the charge is at or below the threshold, and either no warning has
/// been shown during this low period or repeating is on and the interval has passed. Connecting power ends the low
/// period, so the next time the battery drops it warns again.
public struct BatteryWarningPolicy: Sendable {
    public private(set) var settings: BatteryWarningSettings
    private var lastWarned: Date?

    public init(settings: BatteryWarningSettings = BatteryWarningSettings()) {
        self.settings = settings
    }

    public mutating func updateSettings(_ settings: BatteryWarningSettings) {
        self.settings = settings
    }

    /// Returns true when a warning should be posted now, and records it.
    public mutating func shouldWarn(for state: PowerState, at date: Date) -> Bool {
        guard state.source == .battery, let percent = state.batteryPercent else {
            // On AC power, or unknown: the low period is over, so the next drop warns again.
            lastWarned = nil
            return false
        }
        guard percent <= settings.thresholdPercent else {
            lastWarned = nil
            return false
        }
        if let last = lastWarned {
            guard settings.repeatsWhileLow, date.timeIntervalSince(last) >= BatteryWarningSettings.repeatInterval else {
                return false
            }
        }
        lastWarned = date
        return true
    }
}
