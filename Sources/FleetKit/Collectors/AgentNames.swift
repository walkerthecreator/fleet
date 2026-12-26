import Foundation

/// Turns the word another app uses for an agent into the agent.
///
/// Herdr and T3 Code run far more agents than fleet knows by heart. One it has
/// never heard of is still an agent, so it is shown under the name given.
enum AgentNames {
    static func identify(_ word: String) -> (provider: AgentSession.Provider, name: String?) {
        switch word.lowercased() {
        case "claude", "claude-code", "claudeagent": (.claude, nil)
        case "codex": (.codex, nil)
        case "antigravity", "agy": (.antigravity, nil)
        case "opencode": (.opencode, nil)
        case "pi": (.pi, nil)
        default: (.other, others[word.lowercased()] ?? word.prefix(1).uppercased() + word.dropFirst())
        }
    }

    /// Whether a bare program name is certainly an agent. `fx` is not: a JSON
    /// viewer goes by the same name.
    static func isAgent(program: String) -> Bool {
        identify(program).provider != .other || (others[program.lowercased()] != nil && program != "fx")
    }

    private static let others = [
        // T3's word for any agent added from the public ACP list.
        "acpregistry": "ACP agent", "aider": "Aider", "amp": "Amp", "cline": "Cline", "copilot": "Copilot CLI",
        "cursor": "Cursor", "cursor-agent": "Cursor", "droid": "Droid", "fx": "fx",
        "gemini": "Gemini CLI", "goose": "Goose", "grok": "Grok Build", "hermes": "Hermes",
        "kilo": "Kilo Code", "kimi": "Kimi", "kiro": "Kiro", "kiro-cli": "Kiro",
        "muse": "Muse Code", "openhands": "OpenHands", "qwen": "Qwen Code",
    ]
}
