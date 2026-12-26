import Foundation

/// Aggregates every collector into the single list the UI renders.
@MainActor
@Observable
public final class SessionStore {

    public private(set) var sessions: [AgentSession] = []
    /// Set when the last refresh failed. The previous session list is kept, so a
    /// transient failure never blanks the menu.
    public private(set) var lastError: String?
    public private(set) var lastUpdated: Date?

    private let collectors: [any SessionCollector]
    private let watchedDirectories: [URL]
    private let safetyNetInterval: Duration
    private let cheapInterval: Duration
    /// Whether anything could show up at all. False means an empty list says
    /// nothing about what is running.
    private let hasSource: @MainActor () -> Bool
    /// Each source's last good answer, so one failing does not drop its rows
    /// while the others keep updating.
    private var lastGood: [String: [AgentSession]] = [:]
    private var failures: [String: String] = [:]

    /// What each session was doing at the last refresh, and when the waiting
    /// ones were seen to stop. An old session that gets stuck while fleet is
    /// running is news, whatever its dates say.
    private var lastActivity: [AgentSession.ID: AgentSession.Activity] = [:]
    private var stoppedAt: [AgentSession.ID: Date] = [:]

    private var watchers: [DirectoryWatcher] = []
    private var timerTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private enum Scope { case cheap, everything }
    private var queued: Scope?
    private var isStarted = false

    public init(
        collectors: [any SessionCollector],
        watching watchedDirectories: [URL] = [],
        safetyNetInterval: Duration = .seconds(15),
        cheapInterval: Duration = .seconds(5),
        hasSource: @escaping @MainActor () -> Bool = { true }
    ) {
        self.collectors = collectors
        self.watchedDirectories = watchedDirectories
        self.hasSource = hasSource
        self.safetyNetInterval = safetyNetInterval
        self.cheapInterval = cheapInterval
    }

    /// A store with fixed contents, for previews and snapshot rendering.
    public static func preview(_ sessions: [AgentSession], error: String? = nil) -> SessionStore {
        let store = SessionStore(collectors: [])
        store.sessions = sessions.sortedForDisplay()
        store.lastError = error
        store.lastUpdated = Date()
        return store
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true

        watchers = watchedDirectories.compactMap { directory in
            DirectoryWatcher(url: directory) { [weak self] in
                Task { @MainActor in self?.refresh() }
            }
        }
        // Background sessions may never touch the watched directory, and a
        // watcher can be lost if the directory is replaced — so poll slowly too.
        // Host apps announce nothing at all, so those are asked more often.
        timerTask = Task { @MainActor [weak self, safetyNetInterval, cheapInterval] in
            var sinceFull: Duration = .zero
            while !Task.isCancelled {
                try? await Task.sleep(for: cheapInterval)
                guard !Task.isCancelled else { return }
                sinceFull += cheapInterval
                let isDue = sinceFull >= safetyNetInterval
                if isDue { sinceFull = .zero }
                self?.refresh(isDue ? .everything : .cheap)
            }
        }
        refresh()
    }

    public func stop() {
        isStarted = false
        watchers = []
        timerTask?.cancel()
        refreshTask?.cancel()
    }

    /// Coalesced: a burst of filesystem events produces one CLI invocation, and
    /// any event arriving mid-refresh queues exactly one follow-up.
    public func refresh() { refresh(.everything) }

    private func refresh(_ scope: Scope) {
        guard refreshTask == nil else {
            if queued != .everything { queued = scope }
            return
        }
        refreshTask = Task { [weak self] in
            await self?.refreshNow(scope)
            guard let self else { return }
            refreshTask = nil
            if let next = queued {
                queued = nil
                refresh(next)
            }
        }
    }

    /// Runs one refresh and waits for it. `refresh()` is the coalesced,
    /// fire-and-forget wrapper around this.
    public func refreshNow() async { await refreshNow(.everything) }

    private func refreshNow(_ scope: Scope) async {
        // No collectors means no provider CLI was found. Say so: an empty list
        // would read as "nothing is running", which is a different claim.
        guard !collectors.isEmpty, hasSource() else {
            lastError = "No agent CLI found (looked for `claude`). Connect others from the gear menu."
            return
        }

        for collector in collectors where scope == .everything || collector.isCheap {
            do {
                lastGood[collector.source] = try await collector.collect()
                failures[collector.source] = nil
            } catch {
                failures[collector.source] = describe(error)
            }
        }

        // A source that failed keeps its last good rows: a transient failure
        // must not look like its agents stopped.
        if failures.count < collectors.count {
            sessions = notingStops(SessionMerger.merge(lastGood))
                .settingAsideForgotten()
                .sortedForDisplay()
            lastUpdated = Date()
        }
        let messages = collectors.compactMap { collector in
            failures[collector.source].map { "\(collector.source): \($0)" }
        }
        lastError = messages.isEmpty ? nil : messages.joined(separator: "\n")
    }

    private func notingStops(_ current: [AgentSession]) -> [AgentSession] {
        let ids = Set(current.map(\.id))
        lastActivity = lastActivity.filter { ids.contains($0.key) }
        stoppedAt = stoppedAt.filter { ids.contains($0.key) }
        return current.map { session in
            let previous = lastActivity.updateValue(session.activity, forKey: session.id)
            guard session.activity == .waiting else {
                stoppedAt[session.id] = nil
                return session
            }
            if let previous, previous != .waiting { stoppedAt[session.id] = Date() }
            guard let stopped = stoppedAt[session.id] else { return session }
            var session = session
            session.lastActiveAt = max(stopped, session.lastActiveAt ?? stopped)
            return session
        }
    }

    private func describe(_ error: any Error) -> String {
        switch error {
        case CommandFailure.executableNotFound(let path): "CLI not found at \(path)"
        case CommandFailure.timedOut(let seconds): "timed out after \(Int(seconds))s"
        case CommandFailure.nonZeroExit(let code, _): "exited \(code)"
        case is DecodingError: "unexpected output format"
        default: error.localizedDescription
        }
    }
}
