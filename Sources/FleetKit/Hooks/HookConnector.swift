import Foundation

public enum HookConnectorError: LocalizedError, Equatable {
    case unreadable(String)
    case notOurs(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let path): "`\(path)` is not valid JSON, so fleet left it alone"
        case .notOurs(let path): "`\(path)` was not written by fleet, so it was left alone"
        }
    }
}

/// Adds fleet's hook to an agent's own config, and takes it out again.
///
/// These files belong to the user. Anything fleet did not write stays, a file
/// it cannot parse is never touched, and nothing happens until they ask.
public struct HookConnector: Sendable {
    public let provider: AgentSession.Provider
    let paths: HookPaths

    public init(provider: AgentSession.Provider, paths: HookPaths = .current) {
        self.provider = provider
        self.paths = paths
    }

    /// Every agent that reports through a hook.
    public static func all(paths: HookPaths = .current) -> [HookConnector] {
        [.codex, .antigravity, .opencode, .pi].map { HookConnector(provider: $0, paths: paths) }
    }

    /// Whether the agent looks installed: it has a config folder.
    public var isAvailable: Bool {
        let folder = switch provider {
        case .claude, .codex, .other: paths.codex
        case .antigravity: paths.gemini.appending(path: "antigravity-cli")
        case .opencode: paths.openCode
        case .pi: paths.pi
        }
        // The desktop app and the IDE share the CLI's hooks file.
        let alternatives = provider == .antigravity
            ? ["antigravity", "antigravity-ide"].map { paths.gemini.appending(path: $0) } : []
        return ([folder] + alternatives).contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    public var isConnected: Bool {
        switch provider {
        case .claude, .other: false
        case .codex, .antigravity: (try? readJSON()).map(containsOurHook) ?? false
        case .opencode, .pi: isOurs(file)
        }
    }

    /// What the user still has to do in the agent itself.
    public var nextStep: String {
        switch provider {
        case .codex: "In Codex, run `/hooks` and trust the fleet hooks. They stay off until you do."
        default: "Sessions show up once you restart \(provider.displayName)."
        }
    }

    /// The file this connector edits or owns.
    public var file: URL {
        switch provider {
        case .claude, .codex, .other: paths.codex.appending(path: "hooks.json")
        case .antigravity: paths.gemini.appending(path: "config/hooks.json")
        case .opencode: paths.openCode.appending(path: "plugins/fleet.js")
        case .pi: paths.pi.appending(path: "extensions/fleet.ts")
        }
    }

    // MARK: - Connecting

    /// `binary` is the fleet executable the hook should reach.
    public func connect(binary: URL) throws {
        try HookStore(paths: paths).prepare()
        try Self.writeShim(paths: paths, binary: binary)
        switch provider {
        case .claude, .other: return
        case .codex: try writeJSON(addingCodexHooks(to: removingCodexHooks(from: readJSON())))
        case .antigravity:
            var json = try readJSON()
            json[Self.antigravityKey] = antigravityHooks
            try writeJSON(json)
        case .opencode: try writePlugin(AgentPlugins.openCode(shim: paths.shim.path))
        case .pi: try writePlugin(AgentPlugins.pi(shim: paths.shim.path))
        }
    }

    public func disconnect() throws {
        switch provider {
        case .claude, .other: return
        case .codex: try writeJSON(removingCodexHooks(from: readJSON()))
        case .antigravity:
            var json = try readJSON()
            json[Self.antigravityKey] = nil
            try writeJSON(json)
        case .opencode, .pi:
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            guard isOurs(file) else { throw HookConnectorError.notOurs(file.path) }
            try FileManager.default.removeItem(at: file)
        }
        // Their sessions can no longer be updated, so stop showing them.
        let sessions = try? FileManager.default.contentsOfDirectory(
            at: paths.sessions, includingPropertiesForKeys: nil
        )
        for session in sessions ?? [] where session.lastPathComponent.hasPrefix(provider.rawValue + "-") {
            try? FileManager.default.removeItem(at: session)
        }
    }

    // MARK: - The shim

    /// Points an already installed hook at this copy of fleet, so moving the
    /// app does not break it. Does nothing if no agent was ever connected.
    public static func refreshShim(paths: HookPaths = .current, binary: URL) {
        guard FileManager.default.fileExists(atPath: paths.shim.path) else { return }
        try? writeShim(paths: paths, binary: binary)
    }

    /// Agents call this rather than fleet itself. The path never changes, which
    /// matters for Codex: it asks the user to trust a hook again whenever its
    /// command does. And it always succeeds, even once fleet has been deleted.
    static func writeShim(paths: HookPaths, binary: URL) throws {
        let script = """
        #!/bin/sh
        # Installed by fleet. Tells the menu bar app what this agent is doing.
        app=\(SessionFocus.shellQuoted(binary.path))
        if [ -x "$app" ]; then "$app" hook "$1" >/dev/null 2>&1; else cat >/dev/null; fi
        # Antigravity expects an answer. This one means "carry on".
        [ "$1" = antigravity ] && echo '{}'
        exit 0

        """
        if (try? String(contentsOf: paths.shim, encoding: .utf8)) == script { return }
        try FileManager.default.createDirectory(
            at: paths.shim.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try script.write(to: paths.shim, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: paths.shim.path)
    }

    private var command: String {
        let path = paths.shim.path
        let isPlain = path.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "/._-".contains($0)) }
        return "\(isPlain ? path : SessionFocus.shellQuoted(path)) \(provider.rawValue)"
    }

    // MARK: - Codex

    /// Only the events that change what fleet shows. `PreToolUse` is left out:
    /// it would add a process to every tool call and say nothing new.
    private static let codexEvents = [
        "SessionStart", "UserPromptSubmit", "PermissionRequest", "PostToolUse",
        "Stop", "Interrupt", "SessionEnd",
    ]

    private func addingCodexHooks(to json: [String: Any]) -> [String: Any] {
        var json = json
        var hooks = json["hooks"] as? [String: Any] ?? [:]
        for event in Self.codexEvents {
            var groups = hooks[event] as? [Any] ?? []
            // Three seconds is the most Codex allows for the last two events.
            groups.append(["hooks": [["type": "command", "command": command, "timeout": 3]]])
            hooks[event] = groups
        }
        json["hooks"] = hooks
        return json
    }

    private func removingCodexHooks(from json: [String: Any]) -> [String: Any] {
        guard var hooks = json["hooks"] as? [String: Any] else { return json }
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let kept: [[String: Any]] = groups.compactMap { group in
                guard let handlers = group["hooks"] as? [[String: Any]] else { return group }
                let others = handlers.filter { !isOurs(handler: $0) }
                if others.count == handlers.count { return group }
                if others.isEmpty { return nil }
                var group = group
                group["hooks"] = others
                return group
            }
            hooks[event] = kept.isEmpty && !groups.isEmpty ? nil : kept
        }
        var json = json
        json["hooks"] = hooks.isEmpty ? nil : hooks
        return json
    }

    private func isOurs(handler: [String: Any]) -> Bool {
        (handler["command"] as? String)?.contains(paths.shim.path) == true
    }

    // MARK: - Antigravity

    private static let antigravityKey = "fleet"

    /// Antigravity has no event for its own approval prompts, so only questions
    /// can be told apart from work.
    private var antigravityHooks: [String: Any] {
        let handler: [String: Any] = ["type": "command", "command": command, "timeout": 3]
        let question: [String: Any] = ["matcher": "ask_question", "hooks": [handler]]
        return [
            "SessionStart": [handler],
            "PreInvocation": [handler],
            "PreToolUse": [question],
            "PostToolUse": [question],
            "Stop": [handler],
        ]
    }

    private func containsOurHook(_ json: [String: Any]) -> Bool {
        if provider == .antigravity { return json[Self.antigravityKey] != nil }
        let hooks = json["hooks"] as? [String: Any] ?? [:]
        return hooks.values.contains { groups in
            (groups as? [[String: Any]] ?? []).contains { group in
                (group["hooks"] as? [[String: Any]] ?? []).contains(where: isOurs(handler:))
            }
        }
    }

    // MARK: - Files

    private func readJSON() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        let data = try Data(contentsOf: file)
        if data.allSatisfy({ [0x20, 0x09, 0x0A, 0x0D].contains($0) }) { return [:] }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HookConnectorError.unreadable(file.path)
        }
        return json
    }

    private func writeJSON(_ json: [String: Any]) throws {
        // Follow a symlink rather than replace it: people keep these in dotfiles.
        let target = file.resolvingSymlinksInPath()
        let exists = FileManager.default.fileExists(atPath: target.path)
        let isLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil
        if json.isEmpty, !isLink {
            if exists { try FileManager.default.removeItem(at: target) }
            return
        }
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let backup = target.appendingPathExtension("before-fleet")
        if exists, !FileManager.default.fileExists(atPath: backup.path) {
            try FileManager.default.copyItem(at: target, to: backup)
        }
        try JSONSerialization
            .data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: target, options: .atomic)
    }

    private func writePlugin(_ source: String) throws {
        if FileManager.default.fileExists(atPath: file.path), !isOurs(file) {
            throw HookConnectorError.notOurs(file.path)
        }
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try source.write(to: file, atomically: true, encoding: .utf8)
    }

    private func isOurs(_ file: URL) -> Bool {
        (try? String(contentsOf: file, encoding: .utf8))?.contains(AgentPlugins.marker) == true
    }
}
