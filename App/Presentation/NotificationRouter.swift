import Foundation
import NOVACore
import NOVASystem

/// Turns app events into notifications. It owns no session or assertion state: it reacts to events the session
/// controller and schedule manager already report, and it checks battery state on a timer.
@MainActor
final class NotificationRouter {
    /// How long before a manual session ends the "ending soon" notification is shown.
    static let endingSoonLead: Duration = .seconds(5 * 60)
    /// How often battery state is checked. Power-source change notifications do not fire for every percentage drop.
    static let batteryCheckInterval: Duration = .seconds(60)

    let manager: NotificationManager
    private var batteryPolicy: BatteryWarningPolicy
    private var endingSoonTask: Task<Void, Never>?
    private var batteryTask: Task<Void, Never>?
    private let readPowerState: @MainActor () -> PowerState
    private let persistBattery: (BatteryWarningSettings) -> Void

    init(
        manager: NotificationManager,
        batterySettings: BatteryWarningSettings,
        readPowerState: @escaping @MainActor () -> PowerState,
        persistBattery: @escaping (BatteryWarningSettings) -> Void
    ) {
        self.manager = manager
        self.batteryPolicy = BatteryWarningPolicy(settings: batterySettings)
        self.readPowerState = readPowerState
        self.persistBattery = persistBattery
    }

    var batterySettings: BatteryWarningSettings { batteryPolicy.settings }

    func updateBatterySettings(_ settings: BatteryWarningSettings) {
        batteryPolicy.updateSettings(settings)
        persistBattery(settings)
        // Check straight away so a lowered threshold can warn without waiting for the next tick.
        evaluateBattery()
    }

    // MARK: - Session events

    func sessionStarted(_ session: KeepAwakeSession) {
        endingSoonTask?.cancel()
        endingSoonTask = nil
        guard let end = session.scheduledEnd else { return }
        let lead = Self.endingSoonLead
        endingSoonTask = Task { [weak self] in
            let wait = ContinuousClock.Instant.now.duration(to: end) - lead
            if wait > .zero {
                try? await Task.sleep(for: wait)
            }
            guard !Task.isCancelled, let self else { return }
            let remaining = ContinuousClock.Instant.now.duration(to: end)
            guard remaining > .zero else { return }
            await self.deliver(.sessionEndingSoon, id: "session.endingSoon",
                            title: "Keep Awake ends soon",
                            body: "Your session ends in about \(DurationFormat.spoken(remaining)).")
        }
    }

    func sessionEnded(_ completed: CompletedSession) {
        endingSoonTask?.cancel()
        endingSoonTask = nil
        switch completed.endReason {
        case .userStopped, .expired:
            let body = completed.endReason == .expired ? "The session reached its end time." : "Stopped by you."
            post(.sessionEnded, id: "session.ended", title: "Keep Awake ended", body: body)
        case .batteryProtection:
            post(.batteryProtectionActivated, id: "battery.protection",
                 title: "Battery protection stopped the session",
                 body: "The battery reached the protection threshold, so NOVA stopped the session.")
        case .quit:
            break
        }
    }

    // MARK: - Schedule and assertion events (from the shared power log)

    func powerActivity(_ kind: PowerActivityEntry.Kind, message: String) {
        switch kind {
        case .scheduleActivated:
            post(.scheduleStarted, id: "schedule.started", title: "Scheduled session started", body: message)
        case .scheduleReleased:
            post(.scheduleEnded, id: "schedule.ended", title: "Scheduled session ended", body: message)
        case .assertionFailed:
            post(.assertionFailed, id: "assertion.failed", title: "NOVA could not keep the Mac awake", body: message)
        case .sessionStarted, .sessionEnded, .batteryProtectionEnded:
            break
        }
    }

    // MARK: - Lid-closed mode

    /// Tells the user why lid-closed mode turned off. The reason and the wording come from NOVACore.
    func lidClosedRestored(_ reason: LidClosed.RestoreReason) {
        let text = LidClosed.noticeText(for: reason)
        post(.lidClosedRestored, id: "lid.restored", title: text.title, body: text.body)
    }

    // MARK: - Battery

    /// Starts the periodic battery check. Call once at launch.
    func start() {
        batteryTask?.cancel()
        batteryTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.evaluateBattery()
                try? await Task.sleep(for: Self.batteryCheckInterval)
            }
        }
        Task { await manager.refreshAuthorization() }
    }

    func stop() {
        batteryTask?.cancel()
        batteryTask = nil
        endingSoonTask?.cancel()
        endingSoonTask = nil
    }

    func evaluateBattery() {
        let state = readPowerState()
        guard batteryPolicy.shouldWarn(for: state, at: Date()), let percent = state.batteryPercent else { return }
        Task { [manager] in
            await manager.post(NotificationContent(
                category: .lowBattery,
                title: "Battery is low",
                body: "The battery is at \(percent)%. Connect power or save your work.",
                identifier: "battery.low"))
        }
    }

    // MARK: - Helpers

    private func post(_ category: NotificationCategory, id: String, title: String, body: String) {
        Task { [manager] in
            await manager.post(NotificationContent(category: category, title: title, body: body, identifier: id))
        }
    }

    private func deliver(_ category: NotificationCategory, id: String, title: String, body: String) async {
        await manager.post(NotificationContent(category: category, title: title, body: body, identifier: id))
    }
}
