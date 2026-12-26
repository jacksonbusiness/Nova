import Foundation
import NOVACore
import Observation
import UserNotifications

/// The authorization state the system reports. Mirrors `UNAuthorizationStatus` so tests can construct it.
public enum NotificationAuthorization: Sendable, Equatable {
    case notDetermined
    case denied
    case authorized
    case provisional
}

/// The small part of `UNUserNotificationCenter` that NOVA uses. A fake implements it in tests.
@MainActor
public protocol NotificationCenterClient: AnyObject {
    func authorization() async -> NotificationAuthorization
    func requestAuthorization() async throws -> Bool
    func deliver(identifier: String, title: String, body: String) async throws
}

/// Posts NOVA's notifications. It applies the user's category preferences, the system authorization, and the
/// duplicate and spam rules from `NotificationGate`. It never requests permission by itself: the Settings screen
/// calls `requestAuthorization()` when the user turns a category on.
@MainActor
@Observable
public final class NotificationManager {
    public private(set) var preferences: NotificationPreferences
    public private(set) var authorization: NotificationAuthorization = .notDetermined
    /// Set when the last delivery failed, so the UI can say so.
    public private(set) var lastDeliveryError: String?

    private var gate = NotificationGate()
    private let center: NotificationCenterClient
    private let clock: @MainActor () -> Date
    private let persist: (NotificationPreferences) -> Void

    public init(
        center: NotificationCenterClient,
        preferences: NotificationPreferences,
        clock: @escaping @MainActor () -> Date = { Date() },
        persist: @escaping (NotificationPreferences) -> Void
    ) {
        self.center = center
        self.preferences = preferences
        self.clock = clock
        self.persist = persist
    }

    /// Reads the current system authorization. Call on launch and when Settings appears.
    public func refreshAuthorization() async {
        authorization = await center.authorization()
    }

    /// Asks the system for permission. Only called from an explicit user action in Settings.
    @discardableResult
    public func requestAuthorization() async -> NotificationAuthorization {
        do {
            _ = try await center.requestAuthorization()
        } catch {
            lastDeliveryError = "Notification permission could not be requested."
        }
        await refreshAuthorization()
        return authorization
    }

    public var isAuthorized: Bool {
        authorization == .authorized || authorization == .provisional
    }

    /// Turns a category on or off. Turning one on while the system has not decided yet requests permission;
    /// a denied permission is left alone and reported through `authorization`.
    public func setEnabled(_ category: NotificationCategory, _ on: Bool) async {
        if on, authorization == .notDetermined {
            await requestAuthorization()
        }
        preferences.setEnabled(category, on)
        persist(preferences)
    }

    /// Posts a notification if the gate allows it. Returns whether it was delivered.
    @discardableResult
    public func post(_ content: NotificationContent) async -> Bool {
        guard gate.shouldPost(
            content.category,
            at: clock(),
            preferences: preferences,
            authorized: isAuthorized
        ) else { return false }
        do {
            try await center.deliver(identifier: content.identifier, title: content.title, body: content.body)
            lastDeliveryError = nil
            return true
        } catch {
            lastDeliveryError = "A notification could not be delivered."
            return false
        }
    }
}

/// The real implementation, backed by `UNUserNotificationCenter`.
@MainActor
public final class SystemNotificationCenter: NotificationCenterClient {
    private let center: UNUserNotificationCenter
    // Held strongly: UNUserNotificationCenter keeps only a weak reference to its delegate.
    private let presenter = ForegroundPresenter()

    public init(center: UNUserNotificationCenter = .current()) {
        self.center = center
        // macOS hides banners for a foreground app unless its delegate asks for them. NOVA's windows are often
        // open while a schedule or battery event fires, so the banner must still appear.
        center.delegate = presenter
    }

    public func authorization() async -> NotificationAuthorization {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized: return .authorized
        case .provisional, .ephemeral: return .provisional
        @unknown default: return .denied
        }
    }

    public func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    public func deliver(identifier: String, title: String, body: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        // Replacing by identifier keeps repeated kinds from stacking in Notification Center.
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        try await center.add(request)
    }
}

/// Lets banners appear while NOVA is in the foreground. Only presentation is changed; the user's
/// macOS notification settings still decide whether a banner, sound, or nothing is shown.
final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
