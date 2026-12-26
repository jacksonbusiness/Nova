import NOVACore
import NOVASystem

/// Wording for notification categories and permission states, shared by Settings and tests.
extension NotificationCategory {
    var settingsTitle: String {
        switch self {
        case .scheduleStarted: "A scheduled session starts"
        case .scheduleEnded: "A scheduled session ends"
        case .sessionEndingSoon: "A manual session is about to end"
        case .sessionEnded: "A manual session ends"
        case .lowBattery: "The battery is low"
        case .batteryProtectionActivated: "Battery protection stops a session"
        case .assertionFailed: "NOVA cannot keep the Mac awake"
        case .guardianApprovalRequired: "AI Guardian needs your approval"
        case .guardianIntegrationUnavailable: "An AI integration is unavailable"
        case .lidClosedRestored: "Lid-closed mode turns off"
        }
    }
}

extension NotificationAuthorization {
    /// Plain-language state for Settings. Never implies permission that the system has not granted.
    var settingsMessage: String? {
        switch self {
        case .notDetermined:
            "NOVA will ask macOS for permission the first time you turn a notification on."
        case .denied:
            "Notifications for NOVA are turned off in macOS. NOVA cannot show these alerts until you allow them in System Settings › Notifications."
        case .authorized, .provisional:
            nil
        }
    }
}
