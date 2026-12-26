import Foundation
import NOVACore
import NOVASystem
import Observation

/// Presentation model for the settings window. Changes are applied immediately to the shared
/// controller and persisted. Launch at login is read from the system, not stored here.
@MainActor
@Observable
final class SettingsModel {
    static let thresholdRange = BatteryProtection.allowedThresholds

    var batteryProtectionEnabled: Bool {
        didSet { applyBatteryProtection() }
    }

    var batteryThresholdPercent: Int {
        didSet { applyBatteryProtection() }
    }

    var batteryWarningThresholdPercent: Int {
        didSet { applyBatteryWarning() }
    }

    var batteryWarningRepeats: Bool {
        didSet { applyBatteryWarning() }
    }

    private(set) var launchAtLogin: Bool
    /// Set when the system refuses a launch-at-login change, or needs the user to approve it.
    private(set) var launchAtLoginMessage: String?

    private let controller: SessionController
    private let preferences: AppPreferences
    private let loginItem: LoginItemControlling
    let notifications: NotificationRouter

    init(
        controller: SessionController,
        preferences: AppPreferences,
        loginItem: LoginItemControlling,
        notifications: NotificationRouter
    ) {
        self.controller = controller
        self.preferences = preferences
        self.loginItem = loginItem
        self.notifications = notifications
        let rule = preferences.batteryProtection
        self.batteryProtectionEnabled = rule.isEnabled
        self.batteryThresholdPercent = rule.thresholdPercent
        let warning = notifications.batterySettings
        self.batteryWarningThresholdPercent = warning.thresholdPercent
        self.batteryWarningRepeats = warning.repeatsWhileLow
        self.launchAtLogin = loginItem.isEnabled
        self.launchAtLoginMessage = loginItem.needsApproval
            ? "Approve NOVA in System Settings › General › Login Items."
            : nil
    }

    private func applyBatteryWarning() {
        notifications.updateBatterySettings(BatteryWarningSettings(
            thresholdPercent: batteryWarningThresholdPercent,
            repeatsWhileLow: batteryWarningRepeats))
    }

    // MARK: - Notifications (the system decides permission; this model only reports and requests it)

    var notificationPreferences: NotificationPreferences { notifications.manager.preferences }
    var notificationAuthorization: NotificationAuthorization { notifications.manager.authorization }

    /// Turns one category on or off. Turning one on may ask the system for permission, once.
    func setNotification(_ category: NotificationCategory, _ on: Bool) {
        Task { await notifications.manager.setEnabled(category, on) }
    }

    func refreshNotificationAuthorization() {
        Task { await notifications.manager.refreshAuthorization() }
    }

    private func applyBatteryProtection() {
        let rule = BatteryProtection(isEnabled: batteryProtectionEnabled,
                                     thresholdPercent: batteryThresholdPercent)
        preferences.batteryProtection = rule
        controller.updateBatteryProtection(rule)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItem.setEnabled(enabled)
            launchAtLoginMessage = loginItem.needsApproval
                ? "Approve NOVA in System Settings › General › Login Items."
                : nil
        } catch {
            launchAtLoginMessage = "macOS could not change this setting. Try again, or check System Settings › General › Login Items."
        }
        // The system is the source of truth, so show what it actually reports.
        launchAtLogin = loginItem.isEnabled
    }
}
