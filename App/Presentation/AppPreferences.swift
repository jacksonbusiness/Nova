import Foundation
import NOVACore

/// User preferences, persisted in `UserDefaults`.
///
/// Stores only settings. Never stores an active session, an activity, or a "was active" flag, so
/// nothing is restored after relaunch. Values are clamped to valid ranges on read.
@MainActor
final class AppPreferences {
    private enum Key {
        static let displayMode = "session.displayMode"
        static let minutes = "session.minutes"
        static let batteryEnabled = "battery.enabled"
        static let batteryThreshold = "battery.thresholdPercent"
        static let schedules = "schedules.snapshot"
        static let customPresets = "presets.custom"
        static let powerLog = "log.power"
        static let guardianLog = "log.guardian"
        static let guardianEnabled = "guardian.enabled"
        static let guardianMode = "guardian.mode"
        static let notifications = "notifications.preferences"
        static let batteryWarning = "battery.warning"
        static let lidBatteryThreshold = "lid.batteryThreshold"
        static let lidTimeLimitMinutes = "lid.timeLimitMinutes"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var setup: SessionSetup {
        get {
            let mode = defaults.string(forKey: Key.displayMode).flatMap(DisplayMode.init(rawValue:))
                ?? SessionSetup.defaultDisplayMode
            let stored = defaults.object(forKey: Key.minutes) as? Int ?? SessionSetup.defaultMinutes
            let minutes = min(max(stored, SessionSetup.minimumMinutes), SessionSetup.maximumMinutes)
            return SessionSetup(displayMode: mode, minutes: minutes)
        }
        set {
            defaults.set(newValue.displayMode.rawValue, forKey: Key.displayMode)
            defaults.set(newValue.minutes, forKey: Key.minutes)
        }
    }

    var batteryProtection: BatteryProtection {
        get {
            let enabled = defaults.object(forKey: Key.batteryEnabled) as? Bool
                ?? ProductDefaults.batteryProtection.isEnabled
            let threshold = defaults.object(forKey: Key.batteryThreshold) as? Int
                ?? ProductDefaults.batteryProtection.thresholdPercent
            return BatteryProtection(isEnabled: enabled, thresholdPercent: threshold)
        }
        set {
            defaults.set(newValue.isEnabled, forKey: Key.batteryEnabled)
            defaults.set(newValue.thresholdPercent, forKey: Key.batteryThreshold)
        }
    }

    // MARK: - Schedules (stored as JSON, settings only)

    var scheduleSnapshot: ScheduleSnapshot {
        get { decode(ScheduleSnapshot.self, forKey: Key.schedules) ?? ScheduleSnapshot() }
        set { encode(newValue, forKey: Key.schedules) }
    }

    // MARK: - Custom presets (built-in presets are code, not stored)

    var customPresets: [PowerPreset] {
        get { decode([PowerPreset].self, forKey: Key.customPresets) ?? [] }
        set { encode(newValue, forKey: Key.customPresets) }
    }

    // MARK: - History (bounded, local, cleared by the user)

    var powerLogEntries: [PowerActivityEntry] {
        get { decode([PowerActivityEntry].self, forKey: Key.powerLog) ?? [] }
        set { encode(newValue, forKey: Key.powerLog) }
    }

    var guardianLogEntries: [GuardianActivityEntry] {
        get { decode([GuardianActivityEntry].self, forKey: Key.guardianLog) ?? [] }
        set { encode(newValue, forKey: Key.guardianLog) }
    }

    // MARK: - AI Guardian (off by default)

    var guardianEnabled: Bool {
        get { defaults.object(forKey: Key.guardianEnabled) as? Bool ?? AIGuardianDefaults.isEnabled }
        set { defaults.set(newValue, forKey: Key.guardianEnabled) }
    }

    var guardianMode: GuardianPolicyMode {
        get { defaults.string(forKey: Key.guardianMode).flatMap(GuardianPolicyMode.init(rawValue:)) ?? AIGuardianDefaults.mode }
        set { defaults.set(newValue.rawValue, forKey: Key.guardianMode) }
    }

    // MARK: - Notifications and low-battery warnings (settings only; the system holds the permission)

    var notificationPreferences: NotificationPreferences {
        get { decode(NotificationPreferences.self, forKey: Key.notifications) ?? NotificationPreferences() }
        set { encode(newValue, forKey: Key.notifications) }
    }

    /// Lid-closed mode turns off at or below this charge while on battery.
    var lidBatteryThreshold: Int {
        get {
            let stored = defaults.object(forKey: Key.lidBatteryThreshold) as? Int ?? LidClosed.defaultBatteryThreshold
            return min(max(stored, LidClosed.batteryThresholdRange.lowerBound), LidClosed.batteryThresholdRange.upperBound)
        }
        set { defaults.set(min(max(newValue, LidClosed.batteryThresholdRange.lowerBound), LidClosed.batteryThresholdRange.upperBound), forKey: Key.lidBatteryThreshold) }
    }

    /// Lid-closed mode turns off after this many minutes. `0` means no limit. Only the offered choices are kept.
    var lidTimeLimitMinutes: Int {
        get {
            let stored = defaults.object(forKey: Key.lidTimeLimitMinutes) as? Int ?? LidClosed.defaultTimeLimitMinutes
            return LidClosed.timeLimitChoicesMinutes.contains(stored) ? stored : LidClosed.defaultTimeLimitMinutes
        }
        set {
            let value = LidClosed.timeLimitChoicesMinutes.contains(newValue) ? newValue : LidClosed.defaultTimeLimitMinutes
            defaults.set(value, forKey: Key.lidTimeLimitMinutes)
        }
    }

    var batteryWarning: BatteryWarningSettings {
        get { decode(BatteryWarningSettings.self, forKey: Key.batteryWarning) ?? BatteryWarningSettings() }
        set { encode(newValue, forKey: Key.batteryWarning) }
    }

    private func decode<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func encode<T: Encodable>(_ value: T, forKey key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
