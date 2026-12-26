import Foundation
import NOVACore
import Observation
import NOVASystem

/// AI Guardian's user-facing state. Off by default. It holds no providers yet: no supported integration is
/// implemented in this version, so every request reaching the engine is reported as having no integration.
@MainActor
@Observable
final class AIGuardianModel {
    private(set) var isEnabled: Bool
    private(set) var mode: GuardianPolicyMode
    let scope = AIGuardianDefaults.scope
    let log: ActivityLog<GuardianActivityEntry>
    private let preferences: AppPreferences

    init(preferences: AppPreferences, log: ActivityLog<GuardianActivityEntry>) {
        self.preferences = preferences
        self.log = log
        self.isEnabled = preferences.guardianEnabled
        self.mode = preferences.guardianMode
    }

    /// Turns AI Guardian on or off. Only an explicit user action calls this.
    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        preferences.guardianEnabled = enabled
    }

    func setMode(_ mode: GuardianPolicyMode) {
        self.mode = mode
        preferences.guardianMode = mode
    }

    /// What the user sees about monitoring right now.
    var monitoringState: String {
        isEnabled ? "On. No agent integration is connected." : "Off. NOVA is not monitoring any AI agent."
    }

    /// Integrations that are documented but not implemented. Listed honestly, never shown as supported.
    static let plannedIntegrations: [(name: String, status: String)] = [
        ("Claude Code", "Not implemented. NOVA has no integration with it yet."),
        ("OpenAI Codex", "Not implemented. Its permission mechanism has not been verified for NOVA."),
        ("Cursor", "Not implemented. Its permission mechanism has not been verified for NOVA."),
    ]
}
