import Foundation

/// Reads Claude Code sessions via `claude agents --json`.
///
/// This is an official scripting interface — "Print active sessions (interactive
/// and background) as a JSON array and exit" — so we do not touch the private
/// files under `~/.claude/sessions/`. The CLI already filters out dead sessions
/// and merges interactive and background ones into a single list.
public struct ClaudeCollector: SessionCollector {

    public static let sourceName = "claude"
    public var source: String { Self.sourceName }
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    public func collect() async throws -> [AgentSession] {
        let output = try await CommandRunner.run(
            executable: executable,
            arguments: ["agents", "--json"]
        )
        guard output.exitCode == 0 else {
            throw CommandFailure.nonZeroExit(code: output.exitCode, stderr: output.stderr)
        }
        return try Self.decode(output.stdout).map { Self.datingLastActivity($0.locatingHost()) }
    }

    // MARK: - Last activity

    /// The CLI says when a session started, not when it last did something. For
    /// the few that have been around long enough for that to matter, ask the
    /// transcript: only its modification date is read, never its contents.
    ///
    /// No transcript means no answer. Claude Code deletes old ones, so that is
    /// what a session left alone for a month looks like.
    static func datingLastActivity(
        _ session: AgentSession, projects: URL = defaultProjects, now: Date = Date()
    ) -> AgentSession {
        guard session.activity == .waiting, let startedAt = session.startedAt,
              now.timeIntervalSince(startedAt) > AgentSession.forgottenAfter else { return session }
        let file = session.id.replacingOccurrences(of: "claude:", with: "") + ".jsonl"
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: projects, includingPropertiesForKeys: nil
        )) ?? []
        var session = session
        session.lastActiveAt = folders.compactMap {
            try? FileManager.default.attributesOfItem(atPath: $0.appending(path: file).path)[.modificationDate] as? Date
        }.max()
        return session
    }

    private static var defaultProjects: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/projects")
    }

    // MARK: - Decoding

    /// Mirrors the CLI's JSON. Every field is optional on purpose: this is a
    /// stable interface but not a contractual one, and a single unexpected
    /// omission should never blank the whole menu.
    private struct RawAgent: Decodable {
        var id: String?
        var pid: Int32?
        var cwd: String?
        var kind: String?
        var startedAt: Double?   // milliseconds since epoch
        var sessionId: String?
        var name: String?
        var status: String?      // interactive sessions
        var state: String?       // background sessions use this key instead
        var waitingFor: String?
    }

    public static func decode(_ data: Data) throws -> [AgentSession] {
        try JSONDecoder()
            .decode([RawAgent].self, from: data)
            .compactMap(session(from:))
    }

    private static func session(from raw: RawAgent) -> AgentSession? {
        // Identity is the one thing we genuinely require. Without it we cannot
        // track a row across refreshes, so drop it rather than invent one.
        guard let id = raw.sessionId ?? raw.id ?? raw.pid.map(String.init) else {
            return nil
        }

        let isBackground = raw.kind == "background"
        let cwd = raw.cwd.map { URL(fileURLWithPath: $0) }
        // Background sessions report `state`; interactive ones report `status`.
        let native = raw.status ?? raw.state

        return AgentSession(
            id: "claude:\(id)",
            provider: .claude,
            pid: raw.pid,
            shortID: raw.id,
            title: raw.name ?? cwd?.lastPathComponent ?? raw.id ?? "session",
            cwd: cwd,
            activity: activity(from: native),
            detail: raw.waitingFor,
            startedAt: raw.startedAt.map { Date(timeIntervalSince1970: $0 / 1000) },
            nativeStatus: native,
            isBackground: isBackground
        )
    }

    /// Unrecognised words degrade to `.unknown` and still render. A session we
    /// cannot classify is far better than a session we do not show.
    static func activity(from native: String?) -> AgentSession.Activity {
        switch native?.lowercased() {
        case "busy", "working", "running", "active":
            .working
        case "waiting", "blocked":
            .waiting
        case "idle", "ready":
            .idle
        default:
            .unknown
        }
    }

    // MARK: - Locating the binary

    /// GUI apps inherit a minimal `PATH`, so an unqualified lookup usually
    /// fails. Check the known install locations first, then fall back to asking
    /// a login shell, which does see the user's real `PATH`.
    public static func resolveExecutable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appending(path: ".local/bin/claude"),
            URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
            URL(fileURLWithPath: "/usr/local/bin/claude"),
        ]
        if let found = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }) {
            return found
        }

        guard let output = try? CommandRunner.runSync(
            executable: URL(fileURLWithPath: "/bin/zsh"),
            arguments: ["-lc", "command -v claude"],
            timeout: 5
        ), output.exitCode == 0 else { return nil }

        let path = String(data: output.stdout, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }
}
