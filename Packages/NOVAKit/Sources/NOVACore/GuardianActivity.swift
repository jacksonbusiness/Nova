import Foundation

/// One AI Guardian decision in the local history. It records the agent, the category, the policy, and the
/// outcome. It never records the request's content, prompts, file contents, or secrets.
public struct GuardianActivityEntry: Codable, Equatable, Identifiable, Sendable {
    public enum Outcome: String, Codable, Sendable {
        case autoApproved
        case forwardedForManualApproval
        case deferredToNativeWorkflow
        case unsupported
        case integrationUnavailable
    }

    public let id: UUID
    public let date: Date
    public let agentName: String
    /// `nil` when the request could not be classified.
    public let category: PermissionCategory?
    public let mode: GuardianPolicyMode
    public let outcome: Outcome
    public let explanation: String

    public init(id: UUID = UUID(), date: Date, agentName: String, category: PermissionCategory?,
                mode: GuardianPolicyMode, outcome: Outcome, explanation: String) {
        self.id = id
        self.date = date
        self.agentName = agentName
        self.category = category
        self.mode = mode
        self.outcome = outcome
        self.explanation = explanation
    }
}
