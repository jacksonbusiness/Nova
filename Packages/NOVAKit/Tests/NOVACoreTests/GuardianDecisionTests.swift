import XCTest
@testable import NOVACore

/// AI Guardian decision logic. Uses a fake provider, so no live agent is needed.
final class GuardianDecisionTests: XCTestCase {
    private struct FakeProvider: AgentProvider {
        var identifier = "fake"
        var displayName = "Fake Agent"
        var recognizedCategories: Set<PermissionCategory> = Set(PermissionCategory.allCases)
        var supportsAutomaticApproval = true
        var supportsManualApprovalForwarding = true
        var available = true
        func isAvailable() -> Bool { available }
    }

    private func decide(_ category: PermissionCategory?, provider: AgentProvider? = FakeProvider(),
                        enabled: Bool = true, mode: GuardianPolicyMode = .balanced,
                        scope: GuardianScope = .conservative) -> GuardianDecision {
        GuardianDecisionEngine.decide(request: PermissionRequest(agentIdentifier: "fake", category: category),
                                      provider: provider, isEnabled: enabled, mode: mode, scope: scope)
    }

    private func isForwarded(_ decision: GuardianDecision) -> Bool {
        if case .forwardedForManualApproval = decision { return true }
        return false
    }

    private func isAutoApproved(_ decision: GuardianDecision) -> Bool {
        if case .autoApproved = decision { return true }
        return false
    }

    // MARK: - Disabled by default

    func testDisabledGuardianDecidesNothing() {
        XCTAssertEqual(decide(.readOnly, enabled: false), .inactive)
        XCTAssertEqual(decide(.destructive, enabled: false, mode: .fullPermission), .inactive)
    }

    func testDefaultStateIsDisabled() {
        XCTAssertFalse(AIGuardianDefaults.isEnabled)
    }

    // MARK: - Availability

    func testNoProviderMeansIntegrationUnavailable() {
        XCTAssertEqual(decide(.readOnly, provider: nil), .integrationUnavailable)
    }

    func testUnavailableProviderMeansIntegrationUnavailable() {
        var provider = FakeProvider()
        provider.available = false
        XCTAssertEqual(decide(.readOnly, provider: provider), .integrationUnavailable)
    }

    // MARK: - Nothing mode

    func testNothingModeNeverDecidesAndNeverApproves() {
        for category in PermissionCategory.allCases {
            XCTAssertEqual(decide(category, mode: .nothing, scope: GuardianScope(fullPermissionCategories: Set(PermissionCategory.allCases), balancedCategories: Set(PermissionCategory.allCases))),
                           .deferredToNativeWorkflow, "\(category)")
        }
    }

    // MARK: - Full Permission

    func testFullPermissionApprovesOnlyInsideScope() {
        let scope = GuardianScope(fullPermissionCategories: [.fileModification], balancedCategories: [])
        XCTAssertTrue(isAutoApproved(decide(.fileModification, mode: .fullPermission, scope: scope)))
        XCTAssertTrue(isForwarded(decide(.networkAccess, mode: .fullPermission, scope: scope)),
                      "a category outside the configured scope goes to a person")
    }

    func testFullPermissionNeverAutoApprovesHardRestrictedCategories() {
        let everything = GuardianScope(fullPermissionCategories: Set(PermissionCategory.allCases), balancedCategories: [])
        for category in PermissionCategory.allCases where category.isHardRestricted {
            XCTAssertTrue(isForwarded(decide(category, mode: .fullPermission, scope: everything)),
                          "\(category) must never be approved automatically")
        }
    }

    // MARK: - Balanced

    func testBalancedApprovesOnlyExplicitlyAllowedLowRiskCategories() {
        let scope = GuardianScope(fullPermissionCategories: [], balancedCategories: [.readOnly, .fileModification])
        XCTAssertTrue(isAutoApproved(decide(.readOnly, mode: .balanced, scope: scope)))
        XCTAssertTrue(isAutoApproved(decide(.fileModification, mode: .balanced, scope: scope)))
        XCTAssertTrue(isForwarded(decide(.projectCodeExecution, mode: .balanced, scope: scope)),
                      "not allowed, so a person decides")
    }

    func testBalancedAlwaysForwardsSensitiveCategoriesEvenIfListed() {
        let everything = GuardianScope(fullPermissionCategories: [], balancedCategories: Set(PermissionCategory.allCases))
        for category in PermissionCategory.allCases where category.requiresManualInBalanced {
            XCTAssertTrue(isForwarded(decide(category, mode: .balanced, scope: everything)), "\(category)")
        }
    }

    func testBalancedExplanationNamesTheReason() {
        if case .forwardedForManualApproval(let reason) = decide(.credentialAccess, mode: .balanced) {
            XCTAssertTrue(reason.contains("credential access"))
        } else {
            XCTFail("expected manual approval")
        }
    }

    // MARK: - Unknown and unsupported requests

    func testUnclassifiedRequestIsNeverApprovedAutomatically() {
        let everything = GuardianScope(fullPermissionCategories: Set(PermissionCategory.allCases),
                                       balancedCategories: Set(PermissionCategory.allCases))
        XCTAssertTrue(isForwarded(decide(nil, mode: .fullPermission, scope: everything)))
        XCTAssertTrue(isForwarded(decide(nil, mode: .balanced, scope: everything)))
    }

    func testUnrecognizedCategoryIsUnsupportedNotApproved() {
        var provider = FakeProvider()
        provider.recognizedCategories = [.readOnly]
        let decision = decide(.networkAccess, provider: provider, mode: .fullPermission,
                              scope: GuardianScope(fullPermissionCategories: [.networkAccess], balancedCategories: []))
        if case .unsupported = decision {} else { XCTFail("expected unsupported, got \(decision)") }
    }

    func testUnclassifiedRequestWithoutForwardingIsUnsupportedNotSilent() {
        var provider = FakeProvider()
        provider.supportsManualApprovalForwarding = false
        let decision = decide(nil, provider: provider, mode: .balanced)
        if case .unsupported = decision {} else { XCTFail("expected unsupported, got \(decision)") }
    }

    // MARK: - Privacy of the request

    func testRequestCarriesOnlyAgentAndCategory() {
        let request = PermissionRequest(agentIdentifier: "fake", category: .readOnly)
        let mirror = Mirror(reflecting: request).children.map(\.label)
        XCTAssertEqual(Set(mirror.compactMap { $0 }), ["agentIdentifier", "category"],
                       "a request must not carry prompts, file contents, or secrets")
    }
}
