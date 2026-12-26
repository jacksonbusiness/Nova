/// Product defaults confirmed in docs/ARCHITECTURE.md. Change them only by a documented decision.
public enum ProductDefaults {
    /// Maximum session duration: 24 hours.
    public static let sessionLimits = SessionLimits(maximum: .twentyFourHours)

    /// Battery protection is enabled by default, with a 20% threshold, and applies only on battery power.
    public static let batteryProtection = BatteryProtection(isEnabled: true, thresholdPercent: 20)

    /// Launch at login is optional and off by default. It is not implemented yet.
    public static let launchAtLoginEnabled = false
}
