import Foundation

/// A named combination of assertion type and duration. Applying a preset starts an ordinary manual session,
/// so it always goes through the same battery safeguards and duration limits as any other session.
public struct PowerPreset: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var summary: String
    public var displayMode: DisplayMode
    /// Length in minutes. `nil` means "until stopped", which is capped at the 24-hour product maximum.
    public var durationMinutes: Int?
    public let isBuiltIn: Bool

    public init(id: UUID = UUID(), name: String, summary: String, displayMode: DisplayMode,
                durationMinutes: Int?, isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.summary = summary
        self.displayMode = displayMode
        self.durationMinutes = durationMinutes
        self.isBuiltIn = isBuiltIn
    }

    /// Stable identifiers so built-in presets keep their identity across launches.
    private static func builtIn(_ name: String, _ summary: String, _ mode: DisplayMode, _ minutes: Int?, _ id: String) -> PowerPreset {
        PowerPreset(id: UUID(uuidString: id)!, name: name, summary: summary, displayMode: mode,
                    durationMinutes: minutes, isBuiltIn: true)
    }

    public static let builtIns: [PowerPreset] = [
        builtIn("Work", "Keep the Mac awake through a work session. The display may sleep.",
                .allowDisplaySleep, 240, "6B1E0C50-0000-4000-8000-000000000001"),
        builtIn("Downloading", "Keep the Mac awake for a long download or upload. The display may sleep.",
                .allowDisplaySleep, 480, "6B1E0C50-0000-4000-8000-000000000002"),
        builtIn("Presenting", "Keep the Mac and its display on, so a presentation is not interrupted.",
                .keepDisplayOn, 120, "6B1E0C50-0000-4000-8000-000000000003"),
        builtIn("Development", "Keep the Mac awake while building or testing. The display may sleep.",
                .allowDisplaySleep, 120, "6B1E0C50-0000-4000-8000-000000000004"),
    ]
}
