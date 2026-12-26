import Foundation

/// One moment, read from both clocks together.
///
/// - `monotonic` decides every duration, deadline, and expiry. It does not change when the user
///   changes the wall clock, and it keeps advancing during system sleep (see docs/ARCHITECTURE.md, 2.3).
/// - `wall` is for history and display only. It never decides whether a session is still active.
public struct TimeReading: Equatable, Sendable {
    public let monotonic: ContinuousClock.Instant
    public let wall: Date

    public init(monotonic: ContinuousClock.Instant, wall: Date) {
        self.monotonic = monotonic
        self.wall = wall
    }
}

/// Requested duration of a keep-awake session.
public struct SessionDuration: Equatable, Sendable {
    /// Length, or `nil` for an indefinite session.
    public let length: Duration?

    private init(length: Duration?) {
        self.length = length
    }

    public static let indefinite = SessionDuration(length: nil)

    /// The product maximum (24 hours). Used as the default `SessionLimits` maximum.
    public static let twentyFourHours = SessionDuration(length: .seconds(86_400))

    /// - Throws: `SessionError.invalidDuration` unless `seconds` is finite and represents a positive,
    ///   non-zero duration at the precision `Duration` stores.
    public static func limited(seconds: Double) throws -> SessionDuration {
        guard seconds.isFinite, seconds > 0 else { throw SessionError.invalidDuration }
        let length = Duration.seconds(seconds)
        guard length > .zero else { throw SessionError.invalidDuration }
        return SessionDuration(length: length)
    }

    public var isIndefinite: Bool { length == nil }
}

/// Why a session ended. Every completed session carries exactly one of these.
public enum SessionEndReason: Equatable, Sendable, CaseIterable {
    /// The user asked to stop.
    case userStopped
    /// The scheduled end was reached.
    case expired
    /// The battery protection rule ended the session.
    case batteryProtection
    /// The application is quitting.
    case quit
}

/// A reason the caller may pass to `SessionMachine.stop`.
///
/// Expiry is excluded on purpose. The machine detects it from the scheduled end, so a caller cannot
/// record expiry by mistake.
public enum StopReason: Equatable, Sendable {
    case userStopped
    case batteryProtection
    case quit

    var endReason: SessionEndReason {
        switch self {
        case .userStopped: .userStopped
        case .batteryProtection: .batteryProtection
        case .quit: .quit
        }
    }
}

/// An active keep-awake session.
public struct KeepAwakeSession: Equatable, Sendable {
    public let start: TimeReading
    public let displayMode: DisplayMode
    public let duration: SessionDuration

    public init(start: TimeReading, displayMode: DisplayMode, duration: SessionDuration) {
        self.start = start
        self.displayMode = displayMode
        self.duration = duration
    }

    /// Monotonic deadline, or `nil` for an indefinite session. Stored as an instant, never a
    /// countdown, so the deadline does not depend on the wall clock.
    public var scheduledEnd: ContinuousClock.Instant? {
        duration.length.map { start.monotonic.advanced(by: $0) }
    }

    /// Wall-clock time corresponding to `scheduledEnd`. For history display only. Never used for decisions.
    public var scheduledWallEnd: Date? {
        duration.length.map { start.wall.addingTimeInterval(Self.seconds(of: $0)) }
    }

    /// Time since the session started, measured on the monotonic clock.
    public func elapsed(at now: ContinuousClock.Instant) -> Duration {
        start.monotonic.duration(to: now)
    }

    /// Time until the scheduled end, clamped at zero. `nil` for indefinite sessions.
    public func remaining(at now: ContinuousClock.Instant) -> Duration? {
        guard let end = scheduledEnd else { return nil }
        let left = now.duration(to: end)
        return left > .zero ? left : .zero
    }

    /// Whether `now` is at or past the scheduled end. Always `false` for indefinite sessions.
    public func hasReachedScheduledEnd(at now: ContinuousClock.Instant) -> Bool {
        guard let end = scheduledEnd else { return false }
        return now >= end
    }

    static func seconds(of duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

/// A session that has ended, with the moment and reason recorded.
public struct CompletedSession: Equatable, Sendable {
    public let session: KeepAwakeSession
    /// For expiry this is the scheduled end, not the moment the expiry was detected.
    public let endedAt: TimeReading
    public let endReason: SessionEndReason

    public init(session: KeepAwakeSession, endedAt: TimeReading, endReason: SessionEndReason) {
        self.session = session
        self.endedAt = endedAt
        self.endReason = endReason
    }
}

/// The states a session machine can be in. There are no separate starting or stopping states
/// (see docs/ARCHITECTURE.md, 2.3).
public enum SessionState: Equatable, Sendable {
    case inactive
    case active(KeepAwakeSession)
    case completed(CompletedSession)
}
