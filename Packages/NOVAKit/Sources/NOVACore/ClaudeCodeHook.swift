import Foundation

/// Adapter for Claude Code's `PreToolUse` hook.
///
/// Documented contract (Claude Code hooks reference): a command hook receives a JSON object on stdin with
/// `tool_name` and `tool_input`. To make a decision it prints JSON with `hookSpecificOutput.hookEventName` set to
/// `PreToolUse` and `hookSpecificOutput.permissionDecision` set to `allow`, `deny`, `ask`, or `defer`. Printing nothing
/// and exiting 0 leaves the normal permission flow unchanged.
///
/// NOVA never sends `deny`: AI Guardian does not deny requests. `allow` is used only for requests the decision engine
/// approves within scope; anything else is either handed to `ask` or left to Claude Code.
public enum ClaudeCodeHook {
    public enum ParseError: Error, Equatable {
        case notAnObject
        case missingToolName
    }

    /// A tool request as Claude Code reports it. Only the fields NOVA classifies on are kept.
    public struct Request: Equatable, Sendable {
        public let toolName: String
        /// The shell command, for `Bash` requests only.
        public let command: String?
        /// The file path, for file tools only.
        public let filePath: String?
    }

    /// Parses the JSON Claude Code writes to the hook's stdin. Unknown fields are ignored, so newer Claude Code
    /// versions that add fields keep working.
    public static func parse(_ data: Data) throws -> Request {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ParseError.notAnObject
        }
        guard let toolName = object["tool_name"] as? String, !toolName.isEmpty else {
            throw ParseError.missingToolName
        }
        let input = object["tool_input"] as? [String: Any] ?? [:]
        return Request(
            toolName: toolName,
            command: input["command"] as? String,
            filePath: input["file_path"] as? String
        )
    }

    /// Classifies a request into a NOVA category. Returns `nil` when the tool is not recognized, so the request
    /// is treated as unclassified: it is never approved automatically.
    public static func classify(_ request: Request) -> PermissionCategory? {
        if request.toolName.hasPrefix("mcp__") { return nil }
        switch request.toolName {
        case "Read", "Glob", "Grep", "LS", "TodoWrite":
            return classifyPath(request.filePath, fallback: .readOnly)
        case "Edit", "Write", "MultiEdit", "NotebookEdit":
            return classifyPath(request.filePath, fallback: .fileModification)
        case "WebFetch", "WebSearch":
            return .networkAccess
        case "Bash":
            return classifyCommand(request.command)
        default:
            return nil
        }
    }

    /// Paths that hold secrets are credential access, whatever the tool does with them.
    static func classifyPath(_ path: String?, fallback: PermissionCategory) -> PermissionCategory? {
        guard let path else { return fallback }
        let lower = path.lowercased()
        let credentialMarkers = ["/.ssh/", "/.aws/", "/.gnupg/", "/.env", "id_rsa", "id_ed25519", "keychain", "credentials"]
        if credentialMarkers.contains(where: { lower.contains($0) }) { return .credentialAccess }
        return fallback
    }

    /// Shell commands. The most serious match wins: destructive, then credential, then network, then code execution.
    /// A command that cannot be read is unclassified.
    static func classifyCommand(_ command: String?) -> PermissionCategory? {
        guard let command, !command.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let text = command.lowercased()
        let destructive = ["rm -rf", "rm -fr", "git push --force", "git push -f", "git reset --hard",
                           "git clean -fd", "mkfs", "dd if=", "shred ", "diskutil erase"]
        if destructive.contains(where: text.contains) { return .destructive }
        let credential = ["~/.ssh", "/.ssh/", "~/.aws", "keychain", "security find-", ".env", "id_rsa"]
        if credential.contains(where: text.contains) { return .credentialAccess }
        let network = ["curl ", "wget ", "ssh ", "scp ", "rsync ", "nc ", "ftp ", "http://", "https://"]
        if network.contains(where: { text.contains($0) }) { return .networkAccess }
        return .projectCodeExecution
    }

    /// The JSON to print for a decision, or `nil` when NOVA should print nothing and let Claude Code decide.
    public static func output(for decision: GuardianDecision) -> Data? {
        let permission: String
        let reason: String
        switch decision {
        case .autoApproved(let text):
            permission = "allow"
            reason = text
        case .forwardedForManualApproval(let text):
            permission = "ask"
            reason = text
        case .inactive, .deferredToNativeWorkflow, .unsupported, .integrationUnavailable:
            return nil
        }
        let payload: [String: Any] = [
            "hookSpecificOutput": [
                "hookEventName": "PreToolUse",
                "permissionDecision": permission,
                "permissionDecisionReason": "AI Guardian: " + reason,
            ],
        ]
        return try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    }
}

/// The Claude Code provider. It declares what NOVA can recognize, and reports itself unavailable until a
/// transport delivers hook requests to NOVA. Until then, every request resolves to `integrationUnavailable`.
public struct ClaudeCodeProvider: AgentProvider {
    public let identifier = "claude-code"
    public let displayName = "Claude Code"
    public let recognizedCategories: Set<PermissionCategory> = [
        .readOnly, .fileModification, .projectCodeExecution, .networkAccess, .credentialAccess, .destructive,
    ]
    public let supportsAutomaticApproval = true
    public let supportsManualApprovalForwarding = true
    private let connected: Bool

    /// `connected` is false in the shipped app. Tests pass true to exercise the decision path.
    public init(connected: Bool = false) {
        self.connected = connected
    }

    public func isAvailable() -> Bool { connected }
}
