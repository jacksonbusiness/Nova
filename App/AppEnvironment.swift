import Foundation
import NOVACore
import NOVASystem

/// Composition root and dependency container.
///
/// The only place that chooses concrete implementations. It creates the single `AssertionCoordinator` that owns
/// every power assertion, and the single `SessionController` and `ScheduleManager` that use it. Every interface
/// (dashboard, menu bar, schedules, presets, history, AI Guardian, settings) shares these objects.
@MainActor
final class AppEnvironment {
    /// Set to "1" by UI tests. Selects deterministic power, a separate preferences domain, and in-memory launch-at-login,
    /// so tests never change the developer's settings or login items.
    static let uiTestingVariable = "NOVA_UI_TESTING"
    /// Set to "1" together with `uiTestingVariable` to start a default session at launch. Test-only.
    static let autostartVariable = "NOVA_UI_AUTOSTART"
    /// Keeps the history bounded.
    static let historyCapacity = 500

    let coordinator: AssertionCoordinator
    let sessionController: SessionController
    let scheduleManager: ScheduleManager
    let preferences: AppPreferences
    let dashboard: DashboardModel
    let settings: SettingsModel
    let presets: PresetModel
    let guardian: AIGuardianModel
    let powerLog: ActivityLog<PowerActivityEntry>
    let notifications: NotificationRouter
    let lidClosed: LidClosedModel

    let activityProvider: any ActivityProviding
    let readPowerState: @MainActor () -> PowerState
    private let lifecycleObserver: SystemLifecycleObserver
    private let powerSourceObserver: PowerSourceObserver

    init(
        activityProvider: any ActivityProviding,
        clock: any SessionClock,
        scheduler: any WakeupScheduler,
        readPowerState: @escaping @MainActor () -> PowerState,
        preferences: AppPreferences,
        loginItem: LoginItemControlling,
        notificationCenter: NotificationCenterClient = InMemoryNotificationCenter(),
        lidSystem: LidClosedSystem = LidClosedSystem(runner: InertCommandRunner()),
        guardsLidProtection: Bool = false
    ) {
        let coordinator = AssertionCoordinator(activity: activityProvider)
        let notificationManager = NotificationManager(
            center: notificationCenter,
            preferences: preferences.notificationPreferences,
            persist: { preferences.notificationPreferences = $0 })
        let notifications = NotificationRouter(
            manager: notificationManager,
            batterySettings: preferences.batteryWarning,
            readPowerState: readPowerState,
            persistBattery: { preferences.batteryWarning = $0 })
        let powerLog = ActivityLog<PowerActivityEntry>(
            initial: preferences.powerLogEntries, capacity: Self.historyCapacity,
            persist: { preferences.powerLogEntries = $0 })
        let guardianLog = ActivityLog<GuardianActivityEntry>(
            initial: preferences.guardianLogEntries, capacity: Self.historyCapacity,
            persist: { preferences.guardianLogEntries = $0 })

        let controller = SessionController(
            batteryProtection: preferences.batteryProtection,
            activity: ManualSessionActivity(coordinator: coordinator),
            clock: clock,
            scheduler: scheduler,
            readPowerState: readPowerState
        )
        controller.eventSink = { event in
            switch event {
            case .started(let session):
                notifications.sessionStarted(session)
                powerLog.append(PowerActivityEntry(date: clock.reading.wall, kind: .sessionStarted,
                                                   message: "Started a \(DurationFormat.spoken(session.duration.length ?? .zero)) session. \(session.displayMode == .keepDisplayOn ? "The display stays on." : "The display may sleep.")"))
            case .ended(let completed):
                powerLog.append(PowerActivityEntry(date: clock.reading.wall, kind: .sessionEnded,
                                                   message: Self.endMessage(completed.endReason)))
                if completed.endReason == .batteryProtection {
                    powerLog.append(PowerActivityEntry(date: clock.reading.wall, kind: .batteryProtectionEnded,
                                                       message: "Battery protection ended the session at the configured threshold."))
                }
                notifications.sessionEnded(completed)
            }
        }

        let scheduleManager = ScheduleManager(
            snapshot: preferences.scheduleSnapshot,
            coordinator: coordinator,
            clock: clock,
            scheduler: scheduler,
            persist: { preferences.scheduleSnapshot = $0 },
            record: { kind, message in
                powerLog.append(PowerActivityEntry(date: clock.reading.wall, kind: kind, message: message))
                notifications.powerActivity(kind, message: message)
            }
        )

        self.coordinator = coordinator
        self.sessionController = controller
        self.scheduleManager = scheduleManager
        self.preferences = preferences
        self.powerLog = powerLog
        self.notifications = notifications
        let lidClosed = LidClosedModel(system: lidSystem, preferences: preferences,
                                       onRestore: { reason in notifications.lidClosedRestored(reason) })
        self.lidClosed = lidClosed
        self.activityProvider = activityProvider
        self.readPowerState = readPowerState
        let dashboard = DashboardModel(controller: controller, readPowerState: readPowerState, preferences: preferences)
        if guardsLidProtection {
            dashboard.lidProtectionNotSetUp = { lidClosed.protection == .notSetUp }
        }
        self.dashboard = dashboard
        dashboard.onAssertionFailure = { message in
            powerLog.append(PowerActivityEntry(date: clock.reading.wall, kind: .assertionFailed, message: message))
            notifications.powerActivity(.assertionFailed, message: message)
        }
        self.settings = SettingsModel(controller: controller, preferences: preferences, loginItem: loginItem,
                                      notifications: notifications)
        self.presets = PresetModel(preferences: preferences)
        self.guardian = AIGuardianModel(preferences: preferences, log: guardianLog)

        // Observers hold these objects weakly, so they cannot keep them alive.
        self.lifecycleObserver = SystemLifecycleObserver(
            onWake: { [weak controller, weak dashboard, weak scheduleManager] in
                controller?.handleSystemDidWake()
                scheduleManager?.handleSystemDidWake()
                dashboard?.notePowerChanged()
            },
            onWillTerminate: { [weak controller, weak lidClosed] in
                controller?.handleApplicationWillTerminate()
                lidClosed?.terminate()
            },
            onClockOrTimeZoneChange: { [weak scheduleManager] in scheduleManager?.handleClockOrTimeZoneChange() }
        )
        self.powerSourceObserver = PowerSourceObserver(
            onChange: { [weak controller, weak dashboard, weak notifications] in
                controller?.handlePowerSourceChanged()
                dashboard?.notePowerChanged()
                notifications?.evaluateBattery()
            }
        )
    }

    private static func endMessage(_ reason: SessionEndReason) -> String {
        switch reason {
        case .userStopped: "Stopped by you."
        case .expired: "The session reached its end time."
        case .batteryProtection: "Stopped by battery protection."
        case .quit: "Ended when NOVA quit."
        }
    }

    /// Begins listening for wake, termination, clock, and power changes, and starts enforcing schedules.
    func startObserving() {
        lifecycleObserver.start()
        powerSourceObserver.start()
        scheduleManager.start()
        notifications.start()
        lidClosed.deliverPendingNotice()
    }

    /// Stops listening. Call before the environment is discarded.
    func stopObserving() {
        lifecycleObserver.stop()
        powerSourceObserver.stop()
        notifications.stop()
    }

    static func live() -> AppEnvironment {
        let environment = ProcessInfo.processInfo.environment
        if environment[uiTestingVariable] == "1" {
            return uiTesting()
        }
        return AppEnvironment(
            activityProvider: ProcessInfoActivityProvider(),
            clock: SystemSessionClock(),
            scheduler: TaskWakeupScheduler(),
            readPowerState: { PowerSourceReader.currentState() },
            preferences: AppPreferences(defaults: .standard),
            loginItem: MainAppLoginItem(),
            notificationCenter: SystemNotificationCenter(),
            lidSystem: LidClosedSystem(),
            guardsLidProtection: true
        )
    }

    private static func uiTesting() -> AppEnvironment {
        let suite = "com.jacksonbusiness.nova.uitests"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let environment = AppEnvironment(
            activityProvider: ProcessInfoActivityProvider(),
            clock: SystemSessionClock(),
            scheduler: TaskWakeupScheduler(),
            readPowerState: { PowerState(source: .ac, batteryPercent: 100) },
            preferences: AppPreferences(defaults: defaults),
            loginItem: InMemoryLoginItem()
        )
        if ProcessInfo.processInfo.environment[autostartVariable] == "1" {
            environment.dashboard.start()
        }
        return environment
    }
}

/// Notification stand-in for UI tests, previews, and unit tests. Reports denied and never prompts, so tests never
/// show a permission dialog and never post to the real Notification Center.
@MainActor
final class InMemoryNotificationCenter: NotificationCenterClient {
    var status: NotificationAuthorization = .denied
    private(set) var delivered: [String] = []

    func authorization() async -> NotificationAuthorization { status }
    func requestAuthorization() async throws -> Bool { false }
    func deliver(identifier: String, title: String, body: String) async throws {
        delivered.append(identifier)
    }
}

/// Launch-at-login stand-in for UI tests and previews. Never touches the system.
@MainActor
final class InMemoryLoginItem: LoginItemControlling {
    private(set) var isEnabled = false
    var needsApproval: Bool { false }

    func setEnabled(_ enabled: Bool) throws {
        isEnabled = enabled
    }
}
