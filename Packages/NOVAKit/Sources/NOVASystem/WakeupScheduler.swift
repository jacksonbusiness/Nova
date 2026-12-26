import Foundation

/// A pending wakeup that can be cancelled. Cancelling is best-effort: a cancelled wakeup may still
/// fire, so the owner must ignore stale firings (the controller does this with a generation number).
public protocol ScheduledWakeup {
    func cancel()
}

/// Schedules work at a monotonic deadline. Injected so tests can fire wakeups on demand.
@MainActor
public protocol WakeupScheduler {
    func schedule(
        at deadline: ContinuousClock.Instant,
        perform: @escaping @MainActor () -> Void
    ) -> ScheduledWakeup
}

/// Production scheduler backed by a main-actor `Task` that sleeps on `ContinuousClock`.
/// `ContinuousClock` keeps counting during system sleep, so a deadline is real elapsed time.
@MainActor
public struct TaskWakeupScheduler: WakeupScheduler {
    public init() {}

    public func schedule(
        at deadline: ContinuousClock.Instant,
        perform: @escaping @MainActor () -> Void
    ) -> ScheduledWakeup {
        let task = Task { @MainActor in
            do {
                try await ContinuousClock().sleep(until: deadline)
            } catch {
                return // Cancelled.
            }
            guard !Task.isCancelled else { return }
            perform()
        }
        return TaskWakeup(task: task)
    }
}

/// `Task.cancel()` is thread-safe, so this wrapper needs no actor isolation.
private struct TaskWakeup: ScheduledWakeup, Sendable {
    let task: Task<Void, Never>

    func cancel() {
        task.cancel()
    }
}
