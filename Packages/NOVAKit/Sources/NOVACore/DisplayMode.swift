/// User-facing choice for how the display behaves during a keep-awake session.
public enum DisplayMode: String, CaseIterable, Codable, Sendable {
    /// The Mac and its display stay awake.
    case keepDisplayOn
    /// The Mac stays awake, but the display sleeps on the user's normal Energy settings.
    case allowDisplaySleep

    /// Whether the session must also prevent display sleep.
    public var preventsDisplaySleep: Bool {
        switch self {
        case .keepDisplayOn: true
        case .allowDisplaySleep: false
        }
    }
}
