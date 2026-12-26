import Foundation
import NOVACore
import Observation

/// Loads, stores, and enforces the user's schedules.
///
/// Reconciliation is the single operation that changes assertions for schedules. It runs at launch, on every
/// schedule edit, on wake, on clock and time-zone changes, and when its one pending wake-up fires. The wake-up
/// is set for the next start or end. Nothing repeats on a timer, and nothing is decided from a timer's count.
///
/// Every schedule is one `AssertionCoordinator` source, so overlapping schedules and a manual session can
/// coexist without duplicate or conflicting assertions.
@MainActor
@Observable
public final class ScheduleManager {
    public private(set) var snapshot: ScheduleSnapshot
    /// Schedules whose assertion this manager currently holds.
    public private(set) var activeScheduleIDs: Set<UUID> = []
    public private(set) var nextTransition: ScheduleTransition?

    private let coordinator: AssertionCoordinator
    private let clock: any SessionClock
    private let scheduler: any WakeupScheduler
    private let calendar: () -> Calendar
    private let persist: @MainActor (ScheduleSnapshot) -> Void
    private let record: @MainActor (PowerActivityEntry.Kind, String) -> Void
    private var wakeup: ScheduledWakeup?

    public init(
        snapshot: ScheduleSnapshot,
        coordinator: AssertionCoordinator,
        clock: any SessionClock,
        scheduler: any WakeupScheduler,
        calendar: @escaping () -> Calendar = { .autoupdatingCurrent },
        persist: @escaping @MainActor (ScheduleSnapshot) -> Void,
        record: @escaping @MainActor (PowerActivityEntry.Kind, String) -> Void
    ) {
        self.snapshot = snapshot
        self.coordinator = coordinator
        self.clock = clock
        self.scheduler = scheduler
        self.calendar = calendar
        self.persist = persist
        self.record = record
    }

    public var schedules: [PowerSchedule] { snapshot.schedules }
    public var isMasterEnabled: Bool { snapshot.isMasterEnabled }

    private var evaluator: ScheduleEvaluator { ScheduleEvaluator(calendar: calendar()) }

    /// Begins enforcing the stored schedules. Call once at launch.
    public func start() {
        reconcile()
    }

    // MARK: - Edits (each persists, then reconciles)

    public func setMasterEnabled(_ enabled: Bool) {
        snapshot.isMasterEnabled = enabled
        commit()
    }

    /// Adds a schedule, or replaces the one with the same identifier.
    public func upsert(_ schedule: PowerSchedule) {
        if let index = snapshot.schedules.firstIndex(where: { $0.id == schedule.id }) {
            snapshot.schedules[index] = schedule
        } else {
            snapshot.schedules.append(schedule)
        }
        commit()
    }

    public func remove(id: UUID) {
        snapshot.schedules.removeAll { $0.id == id }
        commit()
    }

    public func setEnabled(id: UUID, _ enabled: Bool) {
        guard let index = snapshot.schedules.firstIndex(where: { $0.id == id }) else { return }
        snapshot.schedules[index].isEnabled = enabled
        commit()
    }

    private func commit() {
        persist(snapshot)
        reconcile()
    }

    // MARK: - Events that can change which schedules are active

    /// Call after the Mac wakes. A transition may have passed while it slept.
    public func handleSystemDidWake() {
        reconcile()
    }

    /// Call when the system clock or time zone changes.
    public func handleClockOrTimeZoneChange() {
        reconcile()
    }

    // MARK: - Reconciliation

    /// Brings the coordinator's schedule sources into line with what should be active right now.
    public func reconcile() {
        let now = clock.reading.wall
        let evaluator = self.evaluator
        let effective = snapshot.isMasterEnabled ? snapshot.schedules : []
        let shouldBeActive = evaluator.activeScheduleIDs(at: now, among: effective)

        for id in activeScheduleIDs.subtracting(shouldBeActive) {
            coordinator.release(.schedule(id))
            record(.scheduleReleased, "Released \(name(of: id)).")
        }

        var held: Set<UUID> = []
        for schedule in effective where shouldBeActive.contains(schedule.id) {
            do {
                // Idempotent for a schedule that is already held. It also updates a changed display mode.
                let wasHeld = activeScheduleIDs.contains(schedule.id)
                try coordinator.acquire(.schedule(schedule.id), mode: schedule.displayMode)
                held.insert(schedule.id)
                if !wasHeld {
                    record(.scheduleActivated, "Activated \(schedule.name) (\(modeDescription(schedule.displayMode))).")
                }
            } catch {
                record(.assertionFailed, "Could not keep the Mac awake for \(schedule.name). macOS did not allow the assertion.")
            }
        }
        activeScheduleIDs = held

        nextTransition = evaluator.nextTransition(after: now, among: effective)
        armWakeup(for: nextTransition, now: now)
    }

    private func armWakeup(for transition: ScheduleTransition?, now: Date) {
        wakeup?.cancel()
        wakeup = nil
        guard let transition else { return }
        let delay = max(transition.date.timeIntervalSince(now), 0)
        let deadline = clock.reading.monotonic.advanced(by: .seconds(delay))
        wakeup = scheduler.schedule(at: deadline) { [weak self] in
            self?.reconcile()
        }
    }

    private func name(of id: UUID) -> String {
        snapshot.schedules.first { $0.id == id }?.name ?? "a schedule"
    }

    private func modeDescription(_ mode: DisplayMode) -> String {
        mode == .keepDisplayOn ? "display on" : "display may sleep"
    }
}
