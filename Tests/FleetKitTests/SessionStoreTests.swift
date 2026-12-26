import Foundation
import Testing
@testable import FleetKit

private struct MockFailure: Error {}

private final class MockCollector: SessionCollector, @unchecked Sendable {
    let source: String
    private let lock = NSLock()
    private var _result: Result<[AgentSession], any Error>

    init(provider: AgentSession.Provider = .claude,
         result: Result<[AgentSession], any Error>) {
        self.source = provider.rawValue
        self._result = result
    }

    func set(_ result: Result<[AgentSession], any Error>) {
        lock.withLock { _result = result }
    }

    func collect() async throws -> [AgentSession] {
        try lock.withLock { _result }.get()
    }
}

private func session(_ id: String, _ activity: AgentSession.Activity) -> AgentSession {
    AgentSession(id: id, provider: .claude, title: id, activity: activity, startedAt: Date())
}

@Suite("SessionStore")
@MainActor
struct SessionStoreTests {

    @Test("A successful refresh publishes sessions in display order")
    func publishesSortedSessions() async {
        let collector = MockCollector(result: .success([
            session("idle", .idle), session("waiting", .waiting),
        ]))
        let store = SessionStore(collectors: [collector])

        await store.refreshNow()

        #expect(store.sessions.map(\.title) == ["waiting", "idle"])
        #expect(store.lastError == nil)
        #expect(store.lastUpdated != nil)
    }

    /// The behaviour that protects the product: a transient CLI failure must not
    /// make it look like nothing is running.
    @Test("A failed refresh keeps the last good list and reports the error")
    func failureKeepsPreviousSessions() async {
        let collector = MockCollector(result: .success([session("alive", .working)]))
        let store = SessionStore(collectors: [collector])
        await store.refreshNow()
        #expect(store.sessions.count == 1)

        collector.set(.failure(MockFailure()))
        await store.refreshNow()

        #expect(store.sessions.map(\.title) == ["alive"], "list was blanked on failure")
        #expect(store.lastError != nil)
    }

    @Test("Recovering from an error clears it")
    func errorClearsOnRecovery() async {
        let collector = MockCollector(result: .failure(MockFailure()))
        let store = SessionStore(collectors: [collector])
        await store.refreshNow()
        #expect(store.lastError != nil)

        collector.set(.success([session("back", .idle)]))
        await store.refreshNow()

        #expect(store.lastError == nil)
        #expect(store.sessions.count == 1)
    }

    @Test("One failing provider does not suppress a healthy one")
    func partialFailureStillUpdates() async {
        let healthy = MockCollector(provider: .claude, result: .success([session("ok", .working)]))
        let broken = MockCollector(provider: .codex, result: .failure(MockFailure()))
        let store = SessionStore(collectors: [healthy, broken])

        await store.refreshNow()

        #expect(store.sessions.map(\.title) == ["ok"])
        #expect(store.lastError?.contains("codex") == true)
    }

    @Test("A provider that fails keeps its rows while the others update")
    func partialFailureKeepsRows() async {
        let claude = MockCollector(provider: .claude, result: .success([session("claude", .waiting)]))
        let codex = MockCollector(provider: .codex, result: .success([]))
        let store = SessionStore(collectors: [claude, codex])
        await store.refreshNow()

        claude.set(.failure(MockFailure()))
        codex.set(.success([session("codex", .working)]))
        await store.refreshNow()

        #expect(store.sessions.map(\.title) == ["claude", "codex"])
        #expect(store.lastError?.contains("claude") == true)
    }

    @Test("With nothing to look at, an empty list is not passed off as all clear")
    func noSourceIsAnError() async {
        let store = SessionStore(collectors: [MockCollector(result: .success([]))], hasSource: { false })
        await store.refreshNow()
        #expect(store.lastError != nil)
        #expect(store.lastUpdated == nil)
    }

    @Test("A missing CLI reports the error rather than showing a false empty list")
    func noCollectorsSurfacesNothing() async {
        let store = SessionStore(collectors: [])
        await store.refreshNow()
        #expect(store.sessions.isEmpty)
        // "No agents running" would be a different, wrong claim.
        #expect(store.lastError?.contains("No agent CLI found") == true)
    }
}

@Suite("Forgotten sessions")
@MainActor
struct ForgottenSessionTests {
    private let day: TimeInterval = 86_400

    private func session(
        _ activity: AgentSession.Activity, started: TimeInterval?, active: TimeInterval? = nil
    ) -> AgentSession {
        AgentSession(
            id: "claude:s", provider: .claude, title: "s", activity: activity,
            startedAt: started.map { Date().addingTimeInterval(-$0) },
            lastActiveAt: active.map { Date().addingTimeInterval(-$0) }
        )
    }

    private func outcome(_ session: AgentSession) -> AgentSession.Activity? {
        [session].settingAsideForgotten().first?.activity
    }

    @Test("Only something left waiting over a week is set aside")
    func rule() {
        #expect(outcome(session(.waiting, started: 57 * day)) == .forgotten)
        #expect(outcome(session(.waiting, started: 57 * day, active: 20 * day)) == .forgotten)
        #expect(outcome(session(.waiting, started: 6 * day)) == .waiting)
        #expect(outcome(session(.waiting, started: 57 * day, active: 60)) == .waiting, "stuck a minute ago")
        #expect(outcome(session(.waiting, started: nil)) == .waiting, "no date to go on")
        #expect(outcome(session(.idle, started: 57 * day)) == .idle)
        #expect(outcome(session(.working, started: 57 * day)) == .working)
    }

    @Test("They leave the counts but not the list")
    func counts() {
        let sessions = [session(.waiting, started: 57 * day), session(.idle, started: 60)].settingAsideForgotten()
        let summary = FleetSummary(sessions: sessions, hasLoaded: true, hasError: false)
        #expect(summary.status == .settled)
        #expect(summary.badgeCount == 1)
        #expect(summary.total == 1)
        #expect(summary.detail == "Nothing needs you")
        let onlyForgotten = FleetSummary(
            sessions: sessions.filter { $0.activity == .forgotten }, hasLoaded: true, hasError: false
        )
        #expect(onlyForgotten.badgeCount == nil)
        #expect(onlyForgotten.title == "No agents running")
        #expect(sessions.groupedForDisplay().map(\.activity) == [.idle, .forgotten])
    }

    @Test("An old session that gets stuck while fleet is watching still needs you")
    func freshlyStuck() async {
        let collector = MockCollector(result: .success([session(.working, started: 57 * day)]))
        let store = SessionStore(collectors: [collector])
        await store.refreshNow()
        collector.set(.success([session(.waiting, started: 57 * day)]))
        await store.refreshNow()
        await store.refreshNow()
        #expect(store.sessions.map(\.activity) == [.waiting])
    }

    @Test("Claude's last activity comes from the transcript's date")
    func transcriptDate() throws {
        let projects = FileManager.default.temporaryDirectory.appending(path: "fleet-projects-\(UUID().uuidString)")
        let folder = projects.appending(path: "-Users-me-code")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = session(.waiting, started: 57 * day)
        #expect(ClaudeCollector.datingLastActivity(old, projects: projects).lastActiveAt == nil)

        try Data().write(to: folder.appending(path: "s.jsonl"))
        let dated = ClaudeCollector.datingLastActivity(old, projects: projects)
        #expect(outcome(dated) == .waiting)
    }
}
