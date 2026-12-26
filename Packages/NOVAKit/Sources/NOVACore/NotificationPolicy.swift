import Foundation

/// The notification categories NOVA can post. Each one is independently enabled or disabled by the user.
public enum NotificationCategory: String, CaseIterable, Codable, Sendable {
    case scheduleStarted
    case scheduleEnded
    case sessionEndingSoon
    case sessionEnded
    case lowBattery
    case batteryProtectionActivated
    case assertionFailed
    case guardianApprovalRequired
    case guardianIntegrationUnavailable
    case lidClosedRestored

    /// Whether the category is on when the user has never changed it.
    public var enabledByDefault: Bool {
        switch self {
        case .scheduleStarted, .scheduleEnded, .sessionEndingSoon, .sessionEnded: false
        case .lowBattery, .batteryProtectionActivated, .assertionFailed: true
        case .guardianApprovalRequired, .guardianIntegrationUnavailable: true
        case .lidClosedRestored: true
        }
    }

    /// Minimum time before the same category may post again. Stops repeated events from spamming the user.
    public var minimumInterval: TimeInterval {
        switch self {
        case .lowBattery: 15 * 60
        case .sessionEndingSoon: 60 * 60
        case .assertionFailed, .guardianIntegrationUnavailable: 5 * 60
        default: 0
        }
    }
}

/// The user's choices about notifications. Persisted by the app; defaults come from `enabledByDefault`.
public struct NotificationPreferences: Equatable, Codable, Sendable {
    public var enabled: Set<NotificationCategory>

    public init(enabled: Set<NotificationCategory>? = nil) {
        self.enabled = enabled ?? Set(NotificationCategory.allCases.filter(\.enabledByDefault))
    }

    public func isEnabled(_ category: NotificationCategory) -> Bool {
        enabled.contains(category)
    }

    public mutating func setEnabled(_ category: NotificationCategory, _ on: Bool) {
        if on { enabled.insert(category) } else { enabled.remove(category) }
    }
}

/// Decides whether a notification should be delivered. Pure: the caller supplies the time and the state.
public struct NotificationGate: Sendable {
    private var lastPosted: [NotificationCategory: Date] = [:]

    public init() {}

    /// Returns true when the category is enabled, the platform authorized notifications, and the category's
    /// minimum interval has passed. Records the post time when it returns true.
    ///
    /// Authorization comes from the system and is never bypassed: a denied permission always yields false.
    public mutating func shouldPost(
        _ category: NotificationCategory,
        at date: Date,
        preferences: NotificationPreferences,
        authorized: Bool
    ) -> Bool {
        guard authorized, preferences.isEnabled(category) else { return false }
        if let last = lastPosted[category], date.timeIntervalSince(last) < category.minimumInterval {
            return false
        }
        lastPosted[category] = date
        return true
    }
}

/// The text of one notification, built from a category and a few values. Contains no request content.
public struct NotificationContent: Equatable, Sendable {
    public let category: NotificationCategory
    public let title: String
    public let body: String
    /// Identifier used to replace an earlier notification of the same kind rather than stacking up.
    public let identifier: String

    public init(category: NotificationCategory, title: String, body: String, identifier: String) {
        self.category = category
        self.title = title
        self.body = body
        self.identifier = identifier
    }
}
