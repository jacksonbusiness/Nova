/// The power source currently supplying the Mac.
public enum PowerSource: Equatable, Sendable {
    case ac
    case battery
    /// The source could not be determined. Never treated as battery power.
    case unknown
}

/// A point-in-time reading of power state. Plain data, so logic can be tested without hardware.
public struct PowerState: Equatable, Sendable {
    public let source: PowerSource
    /// Internal battery charge from 0 to 100, or `nil` when no internal battery is reported.
    public let batteryPercent: Int?

    public init(source: PowerSource, batteryPercent: Int?) {
        self.source = source
        self.batteryPercent = batteryPercent.map { min(max($0, 0), 100) }
    }
}
