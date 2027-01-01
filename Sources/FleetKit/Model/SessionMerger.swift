import Foundation

/// Folds every source into one list in which each agent appears once.
///
/// The same agent is often visible from several sides: Claude Code lists a
/// session, and Herdr lists the terminal it runs in. Matching is on identity
/// only — a shared session id, or a shared process — never on folder or title,
/// because two agents in one folder is an ordinary thing to do.
enum SessionMerger {

    static func merge(
        _ sources: [String: [AgentSession]],
        isDescendant: (pid_t, pid_t) -> Bool = { LiveProcess.isDescendant($0, of: $1) }
    ) -> [AgentSession] {
        // Claude's own list and the hooks. These never overlap: one agent each.
        var merged = sources
            .filter { $0.key != T3Collector.sourceName && $0.key != HerdrCollector.sourceName }
            .sorted { $0.key < $1.key }
            .flatMap(\.value)

        // T3 answers its agents' prompts itself, so it knows best what they are
        // doing, and its titles are the ones the user sees there.
        for thread in sources[T3Collector.sourceName] ?? [] {
            merged.removeAll { $0.id == thread.nativeID }
            merged.append(thread)
        }

        for terminal in sources[HerdrCollector.sourceName] ?? [] {
            guard let match = index(of: terminal, in: merged, isDescendant: isDescendant) else {
                merged.append(terminal)
                continue
            }
            merged[match].host = terminal.host ?? merged[match].host
            merged[match].herdrTerminal = terminal.herdrTerminal
            // Hooks miss some things: Codex does not say when you approve, and
            // Antigravity never says it is asking. An agent that announces its
            // state to the terminal does. Claude's own list needs no help.
            if merged[match].provider != .claude, terminal.isSelfReported {
                let sameState = merged[match].activity == terminal.activity
                merged[match].detail = sameState ? merged[match].detail ?? terminal.detail : terminal.detail
                merged[match].activity = terminal.activity
                merged[match].lastActiveAt = terminal.lastActiveAt ?? merged[match].lastActiveAt
            }
        }
        return merged
    }

    /// The session running in a terminal. A launcher script can sit between the
    /// two, so a child process counts, but only of the same agent: one agent
    /// may well have started another.
    private static func index(
        of terminal: AgentSession, in sessions: [AgentSession], isDescendant: (pid_t, pid_t) -> Bool
    ) -> Int? {
        guard let front = terminal.pid else { return nil }
        return sessions.indices
            .filter { index in
                let session = sessions[index]
                guard let pid = session.pid, session.provider == terminal.provider else { return false }
                return pid == front || isDescendant(pid, front)
            }
            // One process can hold several conversations. Its terminal shows
            // the one last used.
            .max { (sessions[$0].lastActiveAt ?? .distantPast) < (sessions[$1].lastActiveAt ?? .distantPast) }
    }
}
