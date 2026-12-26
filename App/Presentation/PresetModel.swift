import Foundation
import NOVACore
import Observation

/// Validation errors for a preset the user is editing.
enum PresetError: Error, Equatable {
    case nameRequired
    case durationOutOfRange
    case builtInIsReadOnly
}

/// Built-in presets (fixed) plus the user's custom presets (stored as settings).
@MainActor
@Observable
final class PresetModel {
    private(set) var custom: [PowerPreset]
    private let preferences: AppPreferences

    init(preferences: AppPreferences) {
        self.preferences = preferences
        self.custom = preferences.customPresets
    }

    var all: [PowerPreset] { PowerPreset.builtIns + custom }

    /// Adds a custom preset, or replaces the custom preset with the same identifier.
    /// - Throws: `PresetError`. Built-in presets cannot be changed.
    func save(_ preset: PowerPreset) throws {
        guard !preset.isBuiltIn else { throw PresetError.builtInIsReadOnly }
        guard !preset.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw PresetError.nameRequired }
        if let minutes = preset.durationMinutes, !(SessionSetup.minimumMinutes...SessionSetup.maximumMinutes).contains(minutes) {
            throw PresetError.durationOutOfRange
        }
        if let index = custom.firstIndex(where: { $0.id == preset.id }) {
            custom[index] = preset
        } else {
            custom.append(preset)
        }
        preferences.customPresets = custom
    }

    func delete(id: UUID) {
        custom.removeAll { $0.id == id }
        preferences.customPresets = custom
    }
}

/// What a preset means in the app: the same mode and duration a manual session uses.
extension PowerPreset {
    /// Length used when starting. "Until stopped" uses the 24-hour product maximum, and is shown that way.
    var effectiveMinutes: Int { durationMinutes ?? SessionSetup.maximumMinutes }

    var durationDescription: String {
        durationMinutes.map { Copy.durationLabel(minutes: $0) } ?? "Until stopped (up to 24 hours)"
    }
}
