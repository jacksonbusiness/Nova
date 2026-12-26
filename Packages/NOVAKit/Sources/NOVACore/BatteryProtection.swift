/// Optional rule that ends a keep-awake session when the Mac is running low on battery.
///
/// Rule: end the session only when the Mac is on battery power AND the charge is at or below
/// the threshold. It never ends a session while on AC power, and never when the source is unknown.
///
/// The default threshold range is a proposal pending approval (see docs/ARCHITECTURE.md).
public struct BatteryProtection: Equatable, Sendable {
    public static let allowedThresholds: ClosedRange<Int> = 5...50

    public var isEnabled: Bool
    /// Always within `allowedThresholds`.
    public let thresholdPercent: Int

    public init(isEnabled: Bool, thresholdPercent: Int) {
        self.isEnabled = isEnabled
        self.thresholdPercent = min(max(thresholdPercent, Self.allowedThresholds.lowerBound),
                                    Self.allowedThresholds.upperBound)
    }

    public func shouldEndSession(for state: PowerState) -> Bool {
        guard isEnabled, state.source == .battery, let percent = state.batteryPercent else {
            return false
        }
        return percent <= thresholdPercent
    }
}
