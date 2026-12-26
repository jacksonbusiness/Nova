import Foundation
import NOVACore
@testable import NOVASystem

/// Records every begin and end. Can be told to fail the next begin.
@MainActor
final class FakeActivity: ActivityProviding {
    struct Begun {
        let token: NSObjectProtocol
        let preventDisplaySleep: Bool
    }

    private(set) var begun: [Begun] = []
    private(set) var endedTokenIDs: [ObjectIdentifier] = []
    var failNextBegin = false

    func beginActivity(preventDisplaySleep: Bool, reason: String) throws -> NSObjectProtocol {
        if failNextBegin || failuresRemaining > 0 {
            failNextBegin = false
            if failuresRemaining > 0 { failuresRemaining -= 1 }
            throw ActivityError.unavailable
        }
        let token = NSObject()
        begun.append(Begun(token: token, preventDisplaySleep: preventDisplaySleep))
        return token
    }

    func endActivity(_ token: NSObjectProtocol) {
        endedTokenIDs.append(ObjectIdentifier(token as AnyObject))
    }

    /// Makes the next `count` begins fail, so a test can exercise several consecutive failures.
    var failuresRemaining = 0

    /// Total begins and total ends, across all tokens.
    var beginCount: Int { begun.count }
    var totalEnds: Int { endedTokenIDs.count }

    func endCount(for token: NSObjectProtocol) -> Int {
        endedTokenIDs.filter { $0 == ObjectIdentifier(token as AnyObject) }.count
    }

    /// Activities begun and not yet ended, counting each token once.
    var liveCount: Int {
        begun.filter { endCount(for: $0.token) == 0 }.count
    }
}

/// A clock the test advances by hand. The monotonic and wall components can move independently,
/// which models sleep (monotonic advances) and manual clock changes (wall jumps).
final class FakeClock: SessionClock {
    private(set) var reading: TimeReading

    init() {
        reading = TimeReading(monotonic: ContinuousClock().now,
                              wall: Date(timeIntervalSinceReferenceDate: 50_000))
    }

    /// Advances both components, as real elapsed time does.
    func advance(seconds: Double) {
        reading = TimeReading(monotonic: reading.monotonic.advanced(by: .seconds(seconds)),
                              wall: reading.wall.addingTimeInterval(seconds))
    }

    /// Changes only the wall clock, as a manual clock adjustment does.
    func jumpWallClock(bySeconds seconds: Double) {
        reading = TimeReading(monotonic: reading.monotonic,
                              wall: reading.wall.addingTimeInterval(seconds))
    }
}

/// Holds scheduled wakeups. Tests fire them explicitly, so nothing depends on real time.
@MainActor
final class FakeScheduler: WakeupScheduler {
    final class Entry {
        let deadline: ContinuousClock.Instant
        let perform: @MainActor () -> Void
        var cancelled = false

        init(deadline: ContinuousClock.Instant, perform: @escaping @MainActor () -> Void) {
            self.deadline = deadline
            self.perform = perform
        }
    }

    private struct Handle: ScheduledWakeup {
        let entry: Entry
        func cancel() { entry.cancelled = true }
    }

    private(set) var entries: [Entry] = []

    func schedule(at deadline: ContinuousClock.Instant, perform: @escaping @MainActor () -> Void) -> ScheduledWakeup {
        let entry = Entry(deadline: deadline, perform: perform)
        entries.append(entry)
        return Handle(entry: entry)
    }

    /// Entries that have not been cancelled.
    var pending: [Entry] { entries.filter { !$0.cancelled } }

    /// Fires every pending entry whose deadline is at or before `now`, as a real scheduler would
    /// once time has passed. Each fires once.
    func fireDue(at now: ContinuousClock.Instant) {
        for entry in pending where entry.deadline <= now {
            entry.cancelled = true
            entry.perform()
        }
    }
}

/// Power state the test sets directly.
@MainActor
final class FakePower {
    var state: PowerState

    init(_ state: PowerState) {
        self.state = state
    }
}

/// A clock the test sets to any local wall time. The monotonic component advances with it.
final class FakeScheduleClock: SessionClock {
    private(set) var reading: TimeReading
    private let monotonicBase = ContinuousClock().now

    init(wall: Date) {
        reading = TimeReading(monotonic: monotonicBase, wall: wall)
    }

    /// Moves the wall clock to `date` and advances the monotonic clock by the same amount, as real time does.
    func set(wall date: Date) {
        let delta = date.timeIntervalSince(reading.wall)
        reading = TimeReading(monotonic: reading.monotonic.advanced(by: .seconds(delta)), wall: date)
    }

    /// Changes the wall clock only, as a manual clock change does. The monotonic clock is untouched.
    func jumpWallClock(to date: Date) {
        reading = TimeReading(monotonic: reading.monotonic, wall: date)
    }
}
