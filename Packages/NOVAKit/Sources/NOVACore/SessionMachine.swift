/// Errors for requests the session machine refuses. Refused requests never change state.
public enum SessionError: Error, Equatable, Sendable {
    /// A start was requested while a session is already active.
    case alreadyActive
    /// The requested duration is not finite and positive.
    case invalidDuration
    /// The requested duration is longer than the configured maximum.
    case durationExceedsLimit(maximumSeconds: Double)
    /// An indefinite session was requested while a maximum is configured.
    case indefiniteNotAllowed
    /// The supplied monotonic reading is earlier than the active session's start.
    /// With a monotonic clock this indicates a caller bug, not a clock change.
    case timeBeforeStart
}

/// Maximum duration the machine will accept. `.indefinite` means no maximum.
public struct SessionLimits: Equatable, Sendable {
    public let maximum: SessionDuration

    public init(maximum: SessionDuration) {
        self.maximum = maximum
    }

    func validate(_ requested: SessionDuration) throws {
        guard let maximumLength = maximum.length else { return }
        guard let requestedLength = requested.length else {
            throw SessionError.indefiniteNotAllowed
        }
        guard requestedLength <= maximumLength else {
            throw SessionError.durationExceedsLimit(
                maximumSeconds: KeepAwakeSession.seconds(of: maximumLength))
        }
    }
}

/// The result of an accepted request. Refused requests throw `SessionError`.
public enum SessionOutcome: Equatable, Sendable {
    case started(KeepAwakeSession)
    case ended(CompletedSession)
    /// No effect: for example a stop with no active session, or an expiry check before the deadline.
    case unchanged
}

/// Deterministic session state machine.
///
/// Every operation takes a `TimeReading`. The machine reads no clock, so tests are exact and never
/// sleep. Decisions use only the monotonic component. The wall component is recorded for history.
///
/// It is a value type with no locks, timers, or callbacks. A single owner must apply all events,
/// and the app's owner is `SessionController`, confined to the main actor.
///
/// Transitions:
/// - `inactive` → `active` by `start`.
/// - `completed` → `active` by `start`. A new session carries nothing from the previous one.
/// - `active` → `completed` by `stop` (with a reason), or by expiry (`evaluateExpiry`, or a `stop`
///   after the scheduled end).
public struct SessionMachine: Equatable, Sendable {
    public let limits: SessionLimits
    public private(set) var state: SessionState = .inactive

    public init(limits: SessionLimits) {
        self.limits = limits
    }

    public var activeSession: KeepAwakeSession? {
        if case .active(let session) = state { return session }
        return nil
    }

    public var isActive: Bool { activeSession != nil }

    /// Starts a session. Throws without changing state if refused.
    /// - Throws: `SessionError.alreadyActive`, or a duration or limit error.
    @discardableResult
    public mutating func start(
        at reading: TimeReading,
        displayMode: DisplayMode,
        duration: SessionDuration
    ) throws -> SessionOutcome {
        if isActive { throw SessionError.alreadyActive }
        try limits.validate(duration)
        let session = KeepAwakeSession(start: reading, displayMode: displayMode, duration: duration)
        state = .active(session)
        return .started(session)
    }

    /// Stops the active session. Idempotent: with no active session this returns `.unchanged`.
    ///
    /// If the scheduled end has already passed, the session is recorded as `expired` at its
    /// scheduled end. The end happened first, so it is not recorded as a user stop.
    /// - Throws: `SessionError.timeBeforeStart` if `reading` precedes the session's start.
    @discardableResult
    public mutating func stop(at reading: TimeReading, because reason: StopReason) throws -> SessionOutcome {
        guard case .active(let session) = state else { return .unchanged }
        guard reading.monotonic >= session.start.monotonic else { throw SessionError.timeBeforeStart }
        if let expiry = expiryReading(for: session), reading.monotonic >= expiry.monotonic {
            return complete(session, endedAt: expiry, reason: .expired)
        }
        return complete(session, endedAt: reading, reason: reason.endReason)
    }

    /// Ends the active session if its scheduled end has been reached. Otherwise returns `.unchanged`.
    /// The completed session records the scheduled end, not `reading`, so a late check reports the
    /// correct end.
    @discardableResult
    public mutating func evaluateExpiry(at reading: TimeReading) -> SessionOutcome {
        guard case .active(let session) = state,
              session.hasReachedScheduledEnd(at: reading.monotonic),
              let expiry = expiryReading(for: session) else {
            return .unchanged
        }
        return complete(session, endedAt: expiry, reason: .expired)
    }

    private func expiryReading(for session: KeepAwakeSession) -> TimeReading? {
        guard let monotonic = session.scheduledEnd, let wall = session.scheduledWallEnd else { return nil }
        return TimeReading(monotonic: monotonic, wall: wall)
    }

    private mutating func complete(
        _ session: KeepAwakeSession,
        endedAt: TimeReading,
        reason: SessionEndReason
    ) -> SessionOutcome {
        let completed = CompletedSession(session: session, endedAt: endedAt, endReason: reason)
        state = .completed(completed)
        return .ended(completed)
    }
}
