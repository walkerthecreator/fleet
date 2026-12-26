import Foundation
import Testing
@testable import FleetKit

private func temporaryPaths() throws -> HookPaths {
    let home = FileManager.default.temporaryDirectory.appending(path: "fleet-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    return HookPaths(home: home)
}

private func parse(_ json: String, _ provider: AgentSession.Provider) -> HookEvent? {
    HookEvent.parse(Data(json.utf8), from: provider)
}

private let me = LiveProcess(pid: getpid())!

@Suite("Hook payloads")
struct HookEventTests {
    @Test("Codex events map to what the menu shows", arguments: [
        ("UserPromptSubmit", HookEvent.Change.working),
        ("PermissionRequest", .waiting("permission prompt")),
        ("PostToolUse", .working),
        ("Stop", .idle),
        ("Interrupt", .idle),
        ("SessionEnd", .ended),
    ])
    func codex(name: String, change: HookEvent.Change) {
        #expect(parse(#"{"session_id":"s","hook_event_name":"\#(name)","cwd":"/x"}"#, .codex)?.change == change)
    }

    @Test("Codex compacting mid-turn is not a fresh, idle session")
    func codexCompaction() {
        #expect(parse(#"{"session_id":"s","hook_event_name":"SessionStart","source":"compact"}"#, .codex) == nil)
        #expect(parse(#"{"session_id":"s","hook_event_name":"SessionStart","source":"startup"}"#, .codex)?.change == .started)
    }

    @Test("An Antigravity question waits on you; other tools do not")
    func antigravityQuestion() {
        let ask = #"{"conversationId":"c","rootConversationId":"c","hookEventName":"PreToolUse","toolCall":{"name":"ask_question"}}"#
        let run = #"{"conversationId":"c","rootConversationId":"c","hookEventName":"PreToolUse","toolCall":{"name":"run_command"}}"#
        #expect(parse(ask, .antigravity)?.change == .waiting("question"))
        #expect(parse(run, .antigravity)?.change == .working)
    }

    @Test("An Antigravity subagent reports as its parent and cannot end the turn")
    func antigravitySubagent() {
        let working = #"{"conversationId":"child","rootConversationId":"root","hookEventName":"PreInvocation","lastUserInput":"sub task"}"#
        let stop = #"{"conversationId":"child","rootConversationId":"root","hookEventName":"Stop"}"#
        #expect(parse(working, .antigravity)?.sessionID == "root")
        #expect(parse(working, .antigravity)?.prompt == nil)
        #expect(parse(stop, .antigravity) == nil)
    }

    @Test("Garbage, unknown events and missing ids are ignored", arguments: [
        "", "nope", "[]", "{}", #"{"session_id":"s","hook_event_name":"Brand new"}"#, #"{"hook_event_name":"Stop"}"#,
    ])
    func ignored(json: String) {
        #expect(parse(json, .codex) == nil)
        #expect(parse(json, .pi) == nil)
    }
}

@Suite("Hook store")
struct HookStoreTests {
    private func event(
        _ change: HookEvent.Change, id: String = "s", title: String? = nil, prompt: String? = nil
    ) -> HookEvent {
        HookEvent(sessionID: id, change: change, cwd: "/tmp/project", title: title, prompt: prompt)
    }

    @Test("A session goes through its life and leaves nothing behind")
    func lifecycle() async throws {
        let paths = try temporaryPaths()
        let store = HookStore(paths: paths)
        let collector = HookCollector(provider: .codex, paths: paths)

        try store.apply(event(.started), provider: .codex, process: me)
        #expect(try await collector.collect().map(\.activity) == [.idle])
        #expect(try await collector.collect().first?.title == "project")

        try store.apply(event(.working, prompt: "\n  Fix the login bug\nmore detail"), provider: .codex, process: me)
        try store.apply(event(.waiting("permission prompt"), prompt: "a later prompt"), provider: .codex, process: me)
        let waiting = try #require(try await collector.collect().first)
        #expect(waiting.activity == .waiting)
        #expect(waiting.detail == "permission prompt")
        #expect(waiting.title == "Fix the login bug")
        #expect(waiting.pid == getpid())

        try store.apply(event(.renamed, title: "Login bug"), provider: .codex, process: me)
        #expect(try await collector.collect().first?.title == "Login bug")
        #expect(try await collector.collect().first?.activity == .waiting)

        try store.apply(event(.ended), provider: .codex, process: me)
        #expect(try await collector.collect().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.sessions.path).isEmpty)
    }

    @Test("Providers do not see each other's sessions")
    func separateProviders() async throws {
        let paths = try temporaryPaths()
        try HookStore(paths: paths).apply(event(.working), provider: .pi, process: me)
        #expect(try await HookCollector(provider: .codex, paths: paths).collect().isEmpty)
        #expect(try await HookCollector(provider: .pi, paths: paths).collect().count == 1)
    }

    @Test("Repeating the same state does not touch the file")
    func unchangedIsNotWritten() throws {
        let store = HookStore(paths: try temporaryPaths())
        try store.apply(event(.working), provider: .codex, process: me, now: Date(timeIntervalSince1970: 1))
        try store.apply(event(.working), provider: .codex, process: me, now: Date(timeIntervalSince1970: 2))
        #expect(try store.liveRecords(of: .codex).first?.updatedAt == Date(timeIntervalSince1970: 1))
    }

    @Test("A dead agent, or another process reusing its pid, is dropped")
    func deadProcesses() throws {
        let store = HookStore(paths: try temporaryPaths())
        try store.apply(event(.waiting("x")), provider: .codex, process: me)
        #expect(try store.liveRecords(of: .codex).count == 1)
        // launchd is alive, but did not start when this agent did.
        #expect(try store.liveRecords(of: .codex, process: { _ in LiveProcess(pid: getppid()) }).isEmpty)
        #expect(try store.liveRecords(of: .codex).isEmpty, "the stale file should be gone")
    }

    @Test("Session ids cannot escape the sessions folder")
    func hostileIDs() throws {
        let paths = try temporaryPaths()
        let file = HookStore(paths: paths).file(provider: .pi, sessionID: "../../etc/passwd")
        #expect(file.deletingLastPathComponent().path == paths.sessions.path)
    }

    @Test("Simultaneous hooks for different sessions all land")
    func concurrency() async throws {
        let store = HookStore(paths: try temporaryPaths())
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<40 {
                group.addTask {
                    try HookStore(paths: store.paths).apply(
                        HookEvent(sessionID: "s\(index)", change: .working), provider: .codex, process: me
                    )
                }
            }
            try await group.waitForAll()
        }
        #expect(try store.liveRecords(of: .codex).count == 40)
    }
}

@Suite("Hook connectors")
struct HookConnectorTests {
    private let binary = URL(fileURLWithPath: "/Applications/It's fleet.app/Contents/MacOS/fleet")

    @Test("Connecting and disconnecting leaves no trace", arguments: HookConnector.all().map(\.provider))
    func roundTrip(provider: AgentSession.Provider) throws {
        let connector = HookConnector(provider: provider, paths: try temporaryPaths())
        #expect(!connector.isConnected)
        try connector.connect(binary: binary)
        try connector.connect(binary: binary)
        #expect(connector.isConnected)
        try connector.disconnect()
        #expect(!connector.isConnected)
        #expect(!FileManager.default.fileExists(atPath: connector.file.path))
    }

    @Test("The user's own hooks survive, and connecting twice adds one hook")
    func preservesOthers() throws {
        let connector = HookConnector(provider: .codex, paths: try temporaryPaths())
        let original = #"{"description":"mine","hooks":{"Stop":[{"hooks":[{"command":"say done","type":"command"}]}]}}"#
        try FileManager.default.createDirectory(
            at: connector.file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try original.write(to: connector.file, atomically: true, encoding: .utf8)

        try connector.connect(binary: binary)
        try connector.connect(binary: binary)
        let connected = try String(contentsOf: connector.file, encoding: .utf8)
        #expect(connected.contains("say done"))
        #expect(connected.components(separatedBy: "fleet-hook codex").count - 1 == 7)

        try connector.disconnect()
        let restored = try JSONSerialization.jsonObject(with: Data(contentsOf: connector.file)) as? NSDictionary
        #expect(restored == (try JSONSerialization.jsonObject(with: Data(original.utf8)) as? NSDictionary))
    }

    @Test("A config that is not valid JSON is left exactly as it was")
    func refusesBrokenJSON() throws {
        let connector = HookConnector(provider: .antigravity, paths: try temporaryPaths())
        try FileManager.default.createDirectory(
            at: connector.file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try "{ // a comment".write(to: connector.file, atomically: true, encoding: .utf8)
        #expect(throws: HookConnectorError.self) { try connector.connect(binary: binary) }
        #expect(try String(contentsOf: connector.file, encoding: .utf8) == "{ // a comment")
    }

    @Test("Someone else's plugin of the same name is neither replaced nor deleted")
    func refusesForeignPlugin() throws {
        let connector = HookConnector(provider: .pi, paths: try temporaryPaths())
        try FileManager.default.createDirectory(
            at: connector.file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try "// mine".write(to: connector.file, atomically: true, encoding: .utf8)
        #expect(throws: HookConnectorError.self) { try connector.connect(binary: binary) }
        #expect(throws: HookConnectorError.self) { try connector.disconnect() }
        #expect(try String(contentsOf: connector.file, encoding: .utf8) == "// mine")
    }

    @Test("The shim succeeds quietly when fleet has been deleted")
    func shimFailsOpen() throws {
        let paths = try temporaryPaths()
        try HookConnector.writeShim(paths: paths, binary: URL(fileURLWithPath: "/nowhere/it's gone"))
        let codex = try CommandRunner.runSync(executable: paths.shim, arguments: ["codex"], timeout: 5)
        let antigravity = try CommandRunner.runSync(executable: paths.shim, arguments: ["antigravity"], timeout: 5)
        #expect(codex.exitCode == 0 && codex.stdout.isEmpty && codex.stderr.isEmpty)
        #expect(antigravity.exitCode == 0 && antigravity.stdout == Data("{}\n".utf8))
    }
}

@Suite("Agent labels")
struct AgentLabelTests {
    private func label(
        _ provider: AgentSession.Provider, in app: String?, background: Bool = false
    ) -> String {
        AgentSession(
            id: "s", provider: provider, title: "s", activity: .idle, isBackground: background,
            host: app.map { URL(fileURLWithPath: "/Applications/\($0).app") }
        ).agentLabel
    }

    @Test("A row names the agent and the app it runs in")
    func labels() {
        #expect(label(.claude, in: "Herdr") == "Claude Code in Herdr")
        #expect(label(.claude, in: "Claude") == "Claude Code in Claude app")
        #expect(label(.codex, in: "T3 Code (Beta)") == "Codex in T3 Code")
        #expect(label(.pi, in: nil) == "Pi")
        #expect(label(.claude, in: nil, background: true) == "Claude Code in background")
    }

    @Test("Only a session that needs you repeats its state in the row")
    func status() {
        func status(_ activity: AgentSession.Activity, _ native: String) -> String? {
            AgentSession(id: "s", provider: .claude, title: "s", activity: activity, nativeStatus: native).statusText
        }
        #expect(status(.waiting, "blocked") == "blocked")
        #expect(status(.working, "busy") == nil)
        #expect(status(.idle, "idle") == nil)
        #expect(status(.unknown, "pondering") == "pondering")
    }
}
