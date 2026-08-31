import Foundation
import Testing
@testable import FleetKit

private struct MockFailure: Error {}

private final class MockCollector: SessionCollector, @unchecked Sendable {
    let provider: AgentSession.Provider
    private let lock = NSLock()
    private var _result: Result<[AgentSession], any Error>

    init(provider: AgentSession.Provider = .claude,
         result: Result<[AgentSession], any Error>) {
        self.provider = provider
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

    @Test("A missing CLI reports the error rather than showing a false empty list")
    func noCollectorsSurfacesNothing() async {
        let store = SessionStore(collectors: [])
        await store.refreshNow()
        #expect(store.sessions.isEmpty)
        // "No agents running" would be a different, wrong claim.
        #expect(store.lastError?.contains("No agent CLI found") == true)
    }
}
