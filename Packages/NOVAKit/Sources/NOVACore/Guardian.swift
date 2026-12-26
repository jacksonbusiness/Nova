import Foundation

/// Risk categories for agent permission requests. Providers declare which of these they can recognize.
public enum PermissionCategory: String, Codable, CaseIterable, Sendable {
    case readOnly
    case fileModification
    case projectCodeExecution
    case networkAccess
    case externalSystemChange
    case credentialAccess
    case destructive
    case administrative

    /// Categories that are never approved automatically, in any mode. This is the hard safety floor.
    public var isHardRestricted: Bool {
        switch self {
        case .credentialAccess, .destructive, .administrative: true
        default: false
        }
    }

    /// Categories that Balanced mode always sends to a person, even when a user has configured them.
    public var requiresManualInBalanced: Bool {
        switch self {
        case .readOnly, .fileModification, .projectCodeExecution: false
        case .networkAccess, .externalSystemChange, .credentialAccess, .destructive, .administrative: true
        }
    }
}

/// The three permission policies. AI Guardian is off by default, and no policy is used while it is off.
public enum GuardianPolicyMode: String, Codable, CaseIterable, Sendable {
    /// Approve eligible requests automatically, only inside the user's configured scope.
    case fullPermission
    /// Approve explicitly configured low-risk requests; send everything sensitive or unclear to a person.
    case balanced
    /// Never decide. The agent's own permission workflow is left completely alone.
    case nothing
}

/// The user's configured boundaries for automatic approval.
public struct GuardianScope: Codable, Equatable, Sendable {
    /// Categories that Full Permission may approve automatically. Hard-restricted categories are ignored.
    public var fullPermissionCategories: Set<PermissionCategory>
    /// Categories that Balanced mode may approve automatically. Categories that require manual approval are ignored.
    public var balancedCategories: Set<PermissionCategory>

    public init(fullPermissionCategories: Set<PermissionCategory>, balancedCategories: Set<PermissionCategory>) {
        self.fullPermissionCategories = fullPermissionCategories
        self.balancedCategories = balancedCategories
    }

    /// Conservative defaults: read-only requests only, in either mode.
    public static let conservative = GuardianScope(fullPermissionCategories: [.readOnly],
                                                   balancedCategories: [.readOnly])
}

/// A permission request, reduced to what NOVA needs to decide. The request's content is never stored.
public struct PermissionRequest: Equatable, Sendable {
    public let agentIdentifier: String
    /// `nil` when the request could not be confidently classified.
    public let category: PermissionCategory?

    public init(agentIdentifier: String, category: PermissionCategory?) {
        self.agentIdentifier = agentIdentifier
        self.category = category
    }
}

/// What a provider can actually do. Providers differ, so every capability is declared, never assumed.
public protocol AgentProvider: Sendable {
    /// Stable identifier, for example "claude-code". Used in history.
    var identifier: String { get }
    var displayName: String { get }
    /// Categories this provider can recognize in its requests.
    var recognizedCategories: Set<PermissionCategory> { get }
    /// Whether the provider offers a supported way for NOVA to approve a request. A provider without this
    /// cannot be automated, so NOVA never claims to have approved anything on its behalf.
    var supportsAutomaticApproval: Bool { get }
    /// Whether a request can be handed to a person through the provider's own approval workflow.
    var supportsManualApprovalForwarding: Bool { get }
    /// Whether the integration is currently reachable.
    func isAvailable() -> Bool
}

/// The outcome for one request. Denial is not a case: no supported provider can deny automatically yet.
public enum GuardianDecision: Equatable, Sendable {
    /// Guardian is off. Nothing was evaluated.
    case inactive
    /// The request was approved automatically, within scope. The reason states the rule that allowed it.
    case autoApproved(reason: String)
    /// The request needs a person. The reason states why automation stopped.
    case forwardedForManualApproval(reason: String)
    /// The provider's native workflow handles the request. NOVA did not intervene.
    case deferredToNativeWorkflow
    /// The provider cannot handle this request, or does not expose the needed mechanism.
    case unsupported(reason: String)
    /// No usable integration is connected for the requesting agent.
    case integrationUnavailable
}

/// AI Guardian defaults. It is off until the user turns it on, and Balanced is the safer policy once it is on.
public enum AIGuardianDefaults {
    public static let isEnabled = false
    public static let mode: GuardianPolicyMode = .balanced
    public static let scope = GuardianScope.conservative
}

/// Pure decision logic. Given the same inputs it always returns the same decision.
public enum GuardianDecisionEngine {
    public static func decide(
        request: PermissionRequest,
        provider: AgentProvider?,
        isEnabled: Bool,
        mode: GuardianPolicyMode,
        scope: GuardianScope
    ) -> GuardianDecision {
        guard isEnabled else { return .inactive }
        guard let provider, provider.isAvailable() else { return .integrationUnavailable }

        if mode == .nothing {
            return .deferredToNativeWorkflow
        }

        // An unclassified request is never approved automatically. It goes to a person if possible.
        guard let category = request.category else {
            return forward(provider, reason: "The request could not be confidently classified, so a person must decide.")
        }

        guard provider.recognizedCategories.contains(category) else {
            return .unsupported(reason: "\(provider.displayName) does not expose \(category.label) requests to NOVA.")
        }

        switch mode {
        case .fullPermission:
            if category.isHardRestricted {
                return forward(provider, reason: "\(category.label) requests always need a person, in every mode.")
            }
            if scope.fullPermissionCategories.contains(category) {
                return .autoApproved(reason: "Full Permission: \(category.label) is within your configured scope.")
            }
            return forward(provider, reason: "\(category.label) is outside your configured scope.")

        case .balanced:
            if category.requiresManualInBalanced {
                return forward(provider, reason: "Balanced mode requires a person for \(category.label) requests.")
            }
            if scope.balancedCategories.contains(category) {
                return .autoApproved(reason: "Balanced: \(category.label) is explicitly allowed.")
            }
            return forward(provider, reason: "Balanced mode only approves categories you have allowed; \(category.label) is not one.")

        case .nothing:
            return .deferredToNativeWorkflow
        }
    }

    private static func forward(_ provider: AgentProvider, reason: String) -> GuardianDecision {
        provider.supportsManualApprovalForwarding
            ? .forwardedForManualApproval(reason: reason)
            : .unsupported(reason: "\(reason) \(provider.displayName) has no way to forward this to you, so NOVA did not decide it.")
    }
}

extension PermissionCategory {
    public var label: String {
        switch self {
        case .readOnly: "read-only"
        case .fileModification: "file modification"
        case .projectCodeExecution: "project code execution"
        case .networkAccess: "network access"
        case .externalSystemChange: "external system change"
        case .credentialAccess: "credential access"
        case .destructive: "destructive"
        case .administrative: "administrative"
        }
    }
}
