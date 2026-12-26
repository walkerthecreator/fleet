import Foundation

/// One thing an agent told us, reduced to what fleet shows.
///
/// Hook payloads also carry prompts, commands and tool output. None of that is
/// kept, except the first line of the first prompt when a session has no name.
struct HookEvent: Equatable {
    enum Change: Equatable {
        case started
        case working
        case waiting(String)
        case idle
        case ended
        /// Only the title changed.
        case renamed
    }

    var sessionID: String
    var change: Change
    var cwd: String?
    /// The session's real name, when the agent has one.
    var title: String?
    /// Stands in for a title until there is one.
    var prompt: String?
    /// Sent by plugins that run inside the agent. Shell hooks leave it out, and
    /// the receiver works it out from its own ancestry.
    var pid: pid_t?

    /// Nil when the payload is not something fleet needs to act on.
    static func parse(_ data: Data, from provider: AgentSession.Provider) -> HookEvent? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return switch provider {
        case .codex: codex(json)
        case .antigravity: antigravity(json)
        case .opencode, .pi: plugin(json)
        case .claude, .other: nil
        }
    }

    // MARK: - Codex

    private static func codex(_ json: [String: Any]) -> HookEvent? {
        guard let id = text(json["session_id"]) else { return nil }
        let change: Change
        switch text(json["hook_event_name"]) {
        case "SessionStart":
            // Compaction restarts the session in the middle of a turn. Treating
            // that as a fresh start would show a busy agent as idle.
            guard text(json["source"]) != "compact" else { return nil }
            change = .started
        case "UserPromptSubmit", "PostToolUse": change = .working
        case "PermissionRequest": change = .waiting("permission prompt")
        case "Stop", "Interrupt": change = .idle
        case "SessionEnd": change = .ended
        default: return nil
        }
        return HookEvent(
            sessionID: id, change: change,
            cwd: text(json["cwd"]), prompt: text(json["prompt"])
        )
    }

    // MARK: - Antigravity

    private static func antigravity(_ json: [String: Any]) -> HookEvent? {
        guard let conversation = text(json["conversationId"]) else { return nil }
        // A subagent has its own conversation. Fold it into the one the user
        // sees: it can make that busy or waiting, but cannot start or stop it.
        let root = text(json["rootConversationId"]) ?? conversation
        let isSubagent = root != conversation
        let isQuestion = text((json["toolCall"] as? [String: Any])?["name"]) == "ask_question"

        let change: Change
        switch text(json["hookEventName"]) {
        case "SessionStart" where !isSubagent: change = .started
        case "PreInvocation": change = .working
        case "PreToolUse": change = isQuestion ? .waiting("question") : .working
        case "PostToolUse": change = .working
        case "Stop" where !isSubagent: change = .idle
        default: return nil
        }
        return HookEvent(
            sessionID: root, change: change,
            cwd: text(json["cwd"]) ?? (json["workspacePaths"] as? [String])?.first,
            prompt: isSubagent ? nil : text(json["lastUserInput"])
        )
    }

    // MARK: - fleet's own plugins

    /// What the plugins fleet installs send. They already speak fleet's
    /// vocabulary, so a new agent with a plugin API needs no parser here.
    private static func plugin(_ json: [String: Any]) -> HookEvent? {
        guard let id = text(json["session"]) else { return nil }
        let change: Change
        switch text(json["event"]) {
        case "started": change = .started
        case "working": change = .working
        case "waiting": change = .waiting(text(json["detail"]) ?? "waiting")
        case "idle": change = .idle
        case "ended": change = .ended
        case "renamed": change = .renamed
        default: return nil
        }
        return HookEvent(
            sessionID: id, change: change,
            cwd: text(json["cwd"]), title: text(json["title"]), prompt: text(json["prompt"]),
            pid: (json["pid"] as? Int).flatMap { pid_t(exactly: $0) }
        )
    }

    private static func text(_ value: Any?) -> String? {
        guard let value = value as? String, !value.isEmpty else { return nil }
        return value
    }
}
