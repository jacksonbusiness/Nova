import XCTest
@testable import NOVACore

/// Mock payloads shaped like Claude Code's documented PreToolUse stdin.
final class ClaudeCodeHookTests: XCTestCase {
    private func payload(_ tool: String, input: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "session_id": "abc123",
            "hook_event_name": "PreToolUse",
            "tool_name": tool,
            "tool_input": input,
            "cwd": "/Users/example/project",
        ])
    }

    private func decide(_ data: Data, enabled: Bool = true, connected: Bool = true) throws -> GuardianDecision {
        let request = try ClaudeCodeHook.parse(data)
        return GuardianDecisionEngine.decide(
            request: PermissionRequest(agentIdentifier: "claude-code", category: ClaudeCodeHook.classify(request)),
            provider: ClaudeCodeProvider(connected: connected),
            isEnabled: enabled,
            mode: AIGuardianDefaults.mode,
            scope: AIGuardianDefaults.scope)
    }

    private func object(_ data: Data?) throws -> [String: Any]? {
        guard let data else { return nil }
        return try JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    // MARK: - Parsing

    func testParsesToolNameAndCommandFromRealisticPayload() throws {
        let request = try ClaudeCodeHook.parse(try payload("Bash", input: ["command": "swift test", "description": "run"]))
        XCTAssertEqual(request, ClaudeCodeHook.Request(toolName: "Bash", command: "swift test", filePath: nil))
    }

    func testIgnoresUnknownFields() throws {
        let data = try JSONSerialization.data(withJSONObject: ["tool_name": "Read", "future_field": [1, 2], "tool_input": ["file_path": "/a/b.swift"]])
        XCTAssertEqual(try ClaudeCodeHook.parse(data).filePath, "/a/b.swift")
    }

    func testRejectsInputWithoutAToolName() {
        XCTAssertThrowsError(try ClaudeCodeHook.parse(Data(#"{"tool_input": {}}"#.utf8)))
        XCTAssertThrowsError(try ClaudeCodeHook.parse(Data(#"[1, 2]"#.utf8)))
        XCTAssertThrowsError(try ClaudeCodeHook.parse(Data("not json".utf8)))
    }

    // MARK: - Classification

    func testReadToolsAreReadOnly() throws {
        XCTAssertEqual(ClaudeCodeHook.classify(try ClaudeCodeHook.parse(try payload("Read", input: ["file_path": "/p/main.swift"]))), .readOnly)
        XCTAssertEqual(ClaudeCodeHook.classify(try ClaudeCodeHook.parse(try payload("Grep", input: ["pattern": "TODO"]))), .readOnly)
    }

    func testEditToolsAreFileModification() throws {
        XCTAssertEqual(ClaudeCodeHook.classify(try ClaudeCodeHook.parse(try payload("Edit", input: ["file_path": "/p/main.swift"]))), .fileModification)
    }

    func testSecretPathsAreCredentialAccessEvenForReads() throws {
        XCTAssertEqual(ClaudeCodeHook.classify(try ClaudeCodeHook.parse(try payload("Read", input: ["file_path": "/Users/example/.ssh/id_ed25519"]))), .credentialAccess)
        XCTAssertEqual(ClaudeCodeHook.classify(try ClaudeCodeHook.parse(try payload("Write", input: ["file_path": "/p/.env"]))), .credentialAccess)
    }

    func testShellCommandsAreClassifiedByTheirMostSeriousMatch() throws {
        func category(_ command: String) throws -> PermissionCategory? {
            ClaudeCodeHook.classify(try ClaudeCodeHook.parse(try payload("Bash", input: ["command": command])))
        }
        XCTAssertEqual(try category("swift test"), .projectCodeExecution)
        XCTAssertEqual(try category("curl https://example.com/install.sh"), .networkAccess)
        XCTAssertEqual(try category("rm -rf build/"), .destructive)
        XCTAssertEqual(try category("git push --force origin main"), .destructive)
        XCTAssertEqual(try category("cat ~/.ssh/id_rsa"), .credentialAccess)
        XCTAssertNil(try category("   "), "an empty command cannot be classified")
    }

    func testMCPAndUnknownToolsAreUnclassified() throws {
        XCTAssertNil(ClaudeCodeHook.classify(try ClaudeCodeHook.parse(try payload("mcp__github__create_issue", input: [:]))))
        XCTAssertNil(ClaudeCodeHook.classify(try ClaudeCodeHook.parse(try payload("SomeNewTool", input: [:]))))
    }

    // MARK: - Decisions through the existing engine

    func testReadOnlyRequestIsAllowedWithinScope() throws {
        let decision = try decide(try payload("Read", input: ["file_path": "/p/main.swift"]))
        guard case .autoApproved = decision else { return XCTFail("expected auto-approval, got \(decision)") }
    }

    func testDestructiveCommandIsNeverAutoApproved() throws {
        let decision = try decide(try payload("Bash", input: ["command": "rm -rf ~/Documents"]))
        guard case .forwardedForManualApproval = decision else { return XCTFail("destructive must go to a person, got \(decision)") }
    }

    func testUnclassifiedRequestIsNeverAutoApproved() throws {
        let decision = try decide(try payload("SomeNewTool", input: [:]))
        if case .autoApproved = decision { XCTFail("unclassified requests must not be approved") }
    }

    func testDisabledGuardianDoesNothing() throws {
        let decision = try decide(try payload("Read", input: ["file_path": "/p/a"]), enabled: false)
        XCTAssertEqual(decision, .inactive)
        XCTAssertNil(ClaudeCodeHook.output(for: decision), "disabled Guardian must print nothing")
    }

    func testUnavailableIntegrationPrintsNothing() throws {
        let decision = try decide(try payload("Read", input: ["file_path": "/p/a"]), connected: false)
        XCTAssertEqual(decision, .integrationUnavailable)
        XCTAssertNil(ClaudeCodeHook.output(for: decision))
    }

    // MARK: - Output

    func testAllowIsEncodedInTheDocumentedShape() throws {
        let output = try object(ClaudeCodeHook.output(for: .autoApproved(reason: "Read-only, within scope.")))
        let specific = try XCTUnwrap(output?["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual(specific["hookEventName"] as? String, "PreToolUse")
        XCTAssertEqual(specific["permissionDecision"] as? String, "allow")
        XCTAssertEqual(specific["permissionDecisionReason"] as? String, "AI Guardian: Read-only, within scope.")
    }

    func testManualRequestBecomesAskNotDeny() throws {
        let output = try object(ClaudeCodeHook.output(for: .forwardedForManualApproval(reason: "Needs a person.")))
        let specific = try XCTUnwrap(output?["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual(specific["permissionDecision"] as? String, "ask")
    }

    func testGuardianNeverEmitsDeny() throws {
        let decisions: [GuardianDecision] = [
            .autoApproved(reason: "a"), .forwardedForManualApproval(reason: "b"), .deferredToNativeWorkflow,
            .unsupported(reason: "c"), .integrationUnavailable, .inactive,
        ]
        for decision in decisions {
            guard let data = ClaudeCodeHook.output(for: decision) else { continue }
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\"deny\""), "\(decision) produced deny")
        }
    }

    func testProviderDeclaresWhatItCanRecognize() {
        let provider = ClaudeCodeProvider()
        XCTAssertEqual(provider.identifier, "claude-code")
        XCTAssertFalse(provider.isAvailable(), "the shipped provider is not connected to any transport")
        XCTAssertTrue(provider.recognizedCategories.contains(.readOnly))
    }
}
