import NOVACore

/// The user's session choice before validation. Pure value type.
///
/// The UI edits this, and `validatedDuration()` is the only path to a `SessionDuration`, so every
/// duration sent to the controller has passed validation here.
struct SessionSetup: Equatable, Sendable {
    /// Matches the product maximum in `ProductDefaults.sessionLimits` (24 hours). A test enforces this.
    static let maximumMinutes = 24 * 60
    static let minimumMinutes = 1
    static let defaultMinutes = 60
    static let defaultDisplayMode: DisplayMode = .allowDisplaySleep

    static let `default` = SessionSetup(displayMode: defaultDisplayMode, minutes: defaultMinutes)

    enum ValidationError: Error, Equatable, Sendable {
        case belowMinimum
        case exceedsMaximum
    }

    var displayMode: DisplayMode
    var minutes: Int

    var hours: Int { minutes / 60 }
    var minuteComponent: Int { minutes % 60 }

    /// - Throws: `ValidationError` when the total is outside 1 minute to 24 hours.
    func validatedDuration() throws -> SessionDuration {
        guard minutes >= Self.minimumMinutes else { throw ValidationError.belowMinimum }
        guard minutes <= Self.maximumMinutes else { throw ValidationError.exceedsMaximum }
        return try SessionDuration.limited(seconds: Double(minutes * 60))
    }
}
