import AppKit
import Foundation

/// Agents running in Herdr's terminals, from `herdr-core ls --json`.
///
/// Most of them reach fleet some other way too. Herdr adds the ones that do
/// not, such as an agent fleet has no hook for.
public struct HerdrCollector: SessionCollector {
    public static let sourceName = "Herdr"
    public var source: String { Self.sourceName }
    public var isCheap: Bool { true }

    private let details = DetailCache()

    public init() {}

    static var executable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appending(path: ".local/bin/herdr-core"),
            URL(fileURLWithPath: "/opt/homebrew/bin/herdr-core"),
            URL(fileURLWithPath: "/usr/local/bin/herdr-core"),
        ].first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    public func collect() async throws -> [AgentSession] {
        // Asking could start its server. If Herdr is not running, neither are
        // its agents, and fleet has no business launching it.
        guard let executable = Self.executable, LiveProcess.isRunning(named: "herdr-core") else { return [] }
        let terminals = try Self.agents(in: await Self.run(executable, ["ls", "--json"]))
        await details.keep(only: terminals)

        var sessions: [AgentSession] = []
        for terminal in terminals {
            // The list leaves out the process and the title. Only ask again
            // once something about the terminal has changed.
            var detail = await details[terminal]
            if detail == nil {
                // A terminal can close between the two calls. Skip it.
                guard let data = try? await Self.run(executable, ["get", terminal.address, "--json"]),
                      let fresh = try? JSONDecoder().decode(Detail.self, from: data) else { continue }
                detail = fresh
                await details.store(fresh, for: terminal)
            }
            if let detail { sessions.append(Self.session(terminal, detail, host: Self.app)) }
        }
        return sessions
    }

    private static func run(_ executable: URL, _ arguments: [String]) async throws -> Data {
        let output = try await CommandRunner.run(executable: executable, arguments: arguments, timeout: 5)
        guard output.exitCode == 0 else {
            throw CommandFailure.nonZeroExit(code: output.exitCode, stderr: output.stderr)
        }
        return output.stdout
    }

    private static var app: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.herdr.app")
    }

    // MARK: - Decoding

    struct Terminal: Decodable, Equatable {
        var address: String
        var agent: String?
        var cwd: String?
        var status: String?
        var turn: Int?
    }

    struct Detail: Decodable {
        struct Status: Decodable { var kind: String? }
        struct Foreground: Decodable { var pid: pid_t? }
        var title: String?
        var foreground: Foreground?
        var status: Status?
        var status_ms: Double?
        /// The program announces its own state, rather than Herdr reading it
        /// off the screen.
        var reported: Bool?
    }

    static func agents(in data: Data) throws -> [Terminal] {
        struct List: Decodable { var terminals: [Terminal] }
        // Plain shells are listed too. What sets an agent apart is that it has
        // a status, or a name that can be nothing else.
        return try JSONDecoder().decode(List.self, from: data).terminals.filter {
            guard let agent = $0.agent else { return false }
            return $0.status != nil || AgentNames.isAgent(program: agent)
        }
    }

    static func session(_ terminal: Terminal, _ detail: Detail, host: URL?) -> AgentSession {
        let (provider, name) = AgentNames.identify(terminal.agent ?? "agent")
        let cwd = terminal.cwd.map { URL(fileURLWithPath: $0) }
        // `machine/t7` runs on another computer, where its pid means nothing.
        let pid = terminal.address.contains("/") ? nil : detail.foreground?.pid
        let activity: AgentSession.Activity = switch terminal.status {
        case "working": .working
        case "blocked", "error": .waiting
        case "idle", "done": .idle
        default: .unknown
        }
        let reason: String? = switch (terminal.status, detail.status?.kind) {
        case ("error", _): "stopped with an error"
        case ("blocked", "question"): "question"
        case ("blocked", "auth"): "sign-in"
        case ("blocked", _): "permission prompt"
        default: nil
        }
        // Until an agent names its session, the title is just the program.
        let title = detail.title.flatMap(HookStore.label)
            .flatMap { $0 == name || $0 == provider.displayName ? nil : $0 }
        return AgentSession(
            id: "herdr:\(terminal.address)",
            provider: provider,
            agentName: name,
            pid: pid,
            title: title ?? cwd?.lastPathComponent ?? "session",
            cwd: cwd,
            activity: activity,
            detail: reason,
            startedAt: pid.flatMap { LiveProcess(pid: $0) }.map { Date(timeIntervalSince1970: $0.startedAt) },
            nativeStatus: terminal.status,
            host: host,
            herdrTerminal: terminal.address,
            lastActiveAt: detail.status_ms.map { Date(timeIntervalSince1970: $0 / 1_000) },
            isSelfReported: detail.reported == true && activity != .unknown
        )
    }

    private actor DetailCache {
        private var entries: [String: (terminal: Terminal, detail: Detail)] = [:]

        subscript(terminal: Terminal) -> Detail? {
            guard let entry = entries[terminal.address], entry.terminal == terminal else { return nil }
            return entry.detail
        }
        func store(_ detail: Detail, for terminal: Terminal) { entries[terminal.address] = (terminal, detail) }
        func keep(only terminals: [Terminal]) {
            let open = Set(terminals.map(\.address))
            entries = entries.filter { open.contains($0.key) }
        }
    }
}
