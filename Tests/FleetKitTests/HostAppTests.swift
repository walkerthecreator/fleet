import Foundation
import SQLite3
import Testing
@testable import FleetKit

private func agent(
    _ id: String, _ provider: AgentSession.Provider, _ activity: AgentSession.Activity = .idle,
    pid: pid_t? = nil, detail: String? = nil, active: TimeInterval = 0,
    nativeID: String? = nil, selfReported: Bool = false, herdrTerminal: String? = nil
) -> AgentSession {
    AgentSession(
        id: id, provider: provider, pid: pid, title: id,
        cwd: URL(fileURLWithPath: "/code"), activity: activity, detail: detail,
        herdrTerminal: herdrTerminal, lastActiveAt: Date(timeIntervalSince1970: active),
        nativeID: nativeID, isSelfReported: selfReported
    )
}

@Suite("Counting each agent once")
struct SessionMergerTests {
    private let herdr = HerdrCollector.sourceName
    private let t3 = T3Collector.sourceName

    /// `children` maps a process to the one that started it.
    private func merge(
        _ sources: [String: [AgentSession]], children: [pid_t: pid_t] = [:]
    ) -> [AgentSession] {
        SessionMerger.merge(sources) { children[$0] == $1 }
    }

    @Test("An agent Herdr also lists is one row, and keeps its own title and state")
    func sameProcess() {
        let merged = merge([
            "claude": [agent("claude:a", .claude, .working, pid: 10)],
            herdr: [agent("herdr:t1", .claude, .idle, pid: 10, selfReported: true)],
        ])
        #expect(merged.map(\.id) == ["claude:a"])
        #expect(merged.first?.activity == .working)
    }

    @Test("Each agent keeps the address of its own Herdr terminal")
    func herdrTerminal() {
        let merged = merge([
            "claude": [
                agent("claude:a", .claude, pid: 10), agent("claude:b", .claude, pid: 20),
                agent("claude:elsewhere", .claude, pid: 30),
            ],
            herdr: [
                agent("herdr:t2", .claude, pid: 20, herdrTerminal: "t2"),
                agent("herdr:t1", .claude, pid: 10, herdrTerminal: "t1"),
            ],
        ])
        #expect(merged.map(\.herdrTerminal) == ["t1", "t2", nil])
    }

    @Test("A launcher between the terminal and the agent does not make two")
    func launcher() {
        let merged = merge([
            "codex": [agent("codex:a", .codex, pid: 11)],
            herdr: [agent("herdr:t1", .codex, pid: 10)],
        ], children: [11: 10])
        #expect(merged.map(\.id) == ["codex:a"])
    }

    @Test("An agent started by another agent is its own row")
    func nestedAgent() {
        let merged = merge([
            "codex": [agent("codex:a", .codex, pid: 11)],
            herdr: [agent("herdr:t1", .claude, pid: 10)],
        ], children: [11: 10])
        #expect(Set(merged.map(\.id)) == ["codex:a", "herdr:t1"])
    }

    @Test("Two agents in one folder stay two")
    func sameFolder() {
        let merged = merge([
            "claude": [agent("claude:a", .claude, pid: 10)],
            herdr: [agent("herdr:t1", .claude, pid: 20), agent("herdr:t2", .claude, pid: 10)],
        ])
        #expect(Set(merged.map(\.id)) == ["claude:a", "herdr:t1"])
    }

    @Test("What an agent tells its terminal fills in what its hooks miss")
    func selfReported() {
        let hook = agent("antigravity:a", .antigravity, .working, pid: 10)
        let asking = agent("herdr:t1", .antigravity, .waiting, pid: 10, detail: "question", selfReported: true)
        let guess = agent("herdr:t1", .antigravity, .waiting, pid: 10, detail: "question")

        let told = merge(["antigravity": [hook], herdr: [asking]])
        #expect(told.map(\.activity) == [.waiting])
        #expect(told.first?.detail == "question")
        #expect(merge(["antigravity": [hook], herdr: [guess]]).map(\.activity) == [.working])
    }

    @Test("Of several conversations in one process, the terminal is the latest")
    func severalConversations() {
        let merged = merge([
            "opencode": [
                agent("opencode:old", .opencode, pid: 10, active: 1),
                agent("opencode:new", .opencode, pid: 10, active: 2),
            ],
            herdr: [agent("herdr:t1", .opencode, .waiting, pid: 10, selfReported: true)],
        ])
        #expect(merged.count == 2)
        #expect(merged.first { $0.activity == .waiting }?.id == "opencode:new")
    }

    @Test("A T3 thread replaces the same conversation reported by its agent, and only that one")
    func threads() {
        let merged = merge([
            "claude": [agent("claude:x", .claude), agent("claude:y", .claude)],
            "codex": [agent("codex:x", .codex)],
            t3: [agent("t3:1", .claude, .waiting, nativeID: "claude:x"), agent("t3:2", .codex)],
        ])
        #expect(Set(merged.map(\.id)) == ["claude:y", "codex:x", "t3:1", "t3:2"])
    }
}

@Suite("Herdr")
struct HerdrTests {
    @Test("Agents are told apart from plain shells")
    func filtersShells() throws {
        let terminals = try HerdrCollector.agents(in: Data("""
            {"terminals":[
              {"address":"t1","agent":"claude-code","cwd":"/code","status":"done","turn":3},
              {"address":"t2","agent":"zsh","cwd":"/code"},
              {"address":"t3","agent":"vim"},
              {"address":"t4","agent":"fx"},
              {"address":"t5","agent":"fx","status":"idle"},
              {"address":"t6","agent":"codex"},
              {"address":"t7","agent":"newcomer","status":"blocked"},
              {"address":"t8"}
            ]}
            """.utf8))
        #expect(terminals.map(\.address) == ["t1", "t5", "t6", "t7"])
    }

    @Test("Not JSON is a failure, never an empty list")
    func badOutput() {
        #expect(throws: DecodingError.self) { try HerdrCollector.agents(in: Data("oops".utf8)) }
    }

    @Test("Herdr's states", arguments: [
        ("working", AgentSession.Activity.working), ("blocked", .waiting), ("error", .waiting),
        ("idle", .idle), ("done", .idle), ("something-new", .unknown),
    ])
    func states(word: String, expected: AgentSession.Activity) {
        let terminal = HerdrCollector.Terminal(address: "t1", agent: "newcomer", status: word)
        let session = HerdrCollector.session(terminal, .init(reported: true), host: nil)
        #expect(session.activity == expected)
        #expect(session.agentLabel == "Newcomer")
    }

    @Test("A process on another computer is not mistaken for one here")
    func remote() {
        let detail = HerdrCollector.Detail(foreground: .init(pid: getpid()))
        let remote = HerdrCollector.Terminal(address: "box/t1", agent: "codex", status: "idle")
        let local = HerdrCollector.Terminal(address: "t1", agent: "codex", status: "idle")
        #expect(HerdrCollector.session(remote, detail, host: nil).pid == nil)
        #expect(HerdrCollector.session(remote, detail, host: nil).herdrTerminal == "box/t1")
        #expect(HerdrCollector.session(local, detail, host: nil).pid == getpid())
    }
}

@Suite("T3 Code")
struct T3Tests {
    private let now = Date()

    private func thread(_ status: String?, done: TimeInterval? = nil) -> T3Collector.Thread {
        .init(id: "1", title: "Fix it", driver: "claudeAgent", folder: "/code", runStatus: status,
              runCompletedAt: done.map { now.addingTimeInterval(-$0) }, nativeID: "abc")
    }

    @Test("Only threads with something running, waiting or just finished are agents")
    func liveness() {
        #expect(thread("running").session(host: nil, now: now)?.activity == .working)
        #expect(thread("completed", done: 60).session(host: nil, now: now)?.activity == .idle)
        #expect(thread("completed", done: 7_200).session(host: nil, now: now) == nil, "history")
        #expect(thread(nil).session(host: nil, now: now) == nil, "never ran")

        var asking = thread("running")
        asking.requestKind = "user_input"
        #expect(asking.session(host: nil, now: now)?.activity == .waiting)
        #expect(asking.session(host: nil, now: now)?.detail == "question")

        var helper = thread("completed", done: 60)
        helper.isSubagent = true
        #expect(helper.session(host: nil, now: now) == nil, "finished helper")
        helper.runStatus = "running"
        #expect(helper.session(host: nil, now: now)?.activity == .working)

        var settled = thread("completed", done: 60)
        settled.isSettled = true
        #expect(settled.session(host: nil, now: now) == nil)
    }

    @Test("Each integration goes by its own name", arguments: [
        ("claudeAgent", "Claude Code"), ("codex", "Codex"), ("cursor", "Cursor"),
        ("grok", "Grok Build"), ("acpRegistry", "ACP agent"), ("muse", "Muse Code"),
    ])
    func names(driver: String, expected: String) {
        var subject = thread("running")
        subject.driver = driver
        #expect(subject.session(host: nil, now: now)?.agentLabel == expected)
    }

    @Test("Threads are read with their latest run, open request and conversation id")
    func query() throws {
        let file = try database("""
            CREATE TABLE projection_projects (project_id, workspace_root);
            CREATE TABLE orchestration_v2_projection_threads (thread_id, project_id, title, default_provider,
                active_provider_thread_id, created_at, deleted_at, archived_at, payload_json);
            CREATE TABLE orchestration_v2_projection_provider_threads (provider_thread_id, payload_json);
            CREATE TABLE orchestration_v2_projection_runs (run_id, thread_id, provider, status, ordinal,
                requested_at, completed_at);
            CREATE TABLE orchestration_v2_projection_runtime_requests (runtime_request_id, thread_id, kind,
                status, created_at);
            INSERT INTO projection_projects VALUES ('p', '/code');
            INSERT INTO orchestration_v2_projection_threads VALUES
                ('a', 'p', 'A', 'codex', 'n', '2026-12-26T10:00:00.000Z', NULL, NULL, '{}'),
                ('gone', 'p', 'G', 'codex', NULL, '2026-12-26T10:00:00.000Z', '2026-12-26T10:00:00.000Z', NULL, '{}'),
                ('b', 'p', 'B', 'codex', NULL, '2026-12-26T10:00:00.000Z', NULL, NULL,
                 '{"worktreePath":"/tree","settledAt":"x","lineage":{"relationshipToParent":"subagent"}}');
            INSERT INTO orchestration_v2_projection_provider_threads VALUES
                ('n', '{"nativeThreadRef":{"nativeId":"native-a"}}');
            INSERT INTO orchestration_v2_projection_runs VALUES
                ('r1', 'a', 'codex', 'completed', 1, NULL, '2026-12-26T10:01:00.000Z'),
                ('r2', 'a', 'claudeAgent', 'running', 2, '2026-12-26T10:02:00.000Z', NULL),
                ('r3', 'a', 'codex', 'queued', 3, NULL, NULL);
            INSERT INTO orchestration_v2_projection_runtime_requests VALUES
                ('q0', 'a', 'auth_refresh', 'pending', '2026-12-26T10:02:00.000Z'),
                ('q1', 'a', 'command', 'resolved', '2026-12-26T10:02:10.000Z'),
                ('q2', 'a', 'user_input', 'pending', '2026-12-26T10:03:00.000Z');
            """)
        let threads = try T3Collector.threads(in: file).sorted { $0.id < $1.id }
        #expect(threads.map(\.id) == ["a", "b"])
        let first = try #require(threads.first), second = try #require(threads.last)
        #expect(first.driver == "claudeAgent" && first.runStatus == "running")
        #expect(first.requestKind == "user_input" && first.requestedAt != nil)
        #expect(first.nativeID == "native-a" && first.folder == "/code")
        #expect(!first.isSubagent && !first.isSettled)
        #expect(second.isSubagent && second.isSettled && second.folder == "/tree")
    }

    @Test("A changed layout is a failure, never an empty list")
    func changedLayout() throws {
        let file = try database("CREATE TABLE something_else (id);")
        #expect(throws: T3Collector.Failure.self) { try T3Collector.threads(in: file) }
    }

    @Test("With T3 closed, its saved threads are not running agents")
    func closed() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "fleet-t3-\(UUID().uuidString)")
        let data = home.appending(path: ".t3/userdata")
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        try Data().write(to: data.appending(path: "statev2.sqlite"))
        try Data(#"{"pid":99999999}"#.utf8).write(to: data.appending(path: "server-runtime.json"))
        #expect(try await T3Collector(home: home).collect().isEmpty)
    }

    private func database(_ sql: String) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appending(path: "fleet-\(UUID().uuidString).sqlite")
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        try #require(sqlite3_open(file.path, &handle) == SQLITE_OK)
        try #require(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK)
        return file
    }
}
