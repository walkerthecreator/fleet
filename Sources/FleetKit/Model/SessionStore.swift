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
    private let watchedDirectory: URL?
    private let safetyNetInterval: Duration

    private var watcher: DirectoryWatcher?
    private var timerTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var refreshQueued = false
    private var isStarted = false

    public init(
        collectors: [any SessionCollector],
        watching watchedDirectory: URL? = nil,
        safetyNetInterval: Duration = .seconds(15)
    ) {
        self.collectors = collectors
        self.watchedDirectory = watchedDirectory
        self.safetyNetInterval = safetyNetInterval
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

        if let watchedDirectory {
            watcher = DirectoryWatcher(url: watchedDirectory) { [weak self] in
                Task { @MainActor in self?.refresh() }
            }
        }
        // Background sessions may never touch the watched directory, and a
        // watcher can be lost if the directory is replaced — so poll slowly too.
        timerTask = Task { @MainActor [weak self, safetyNetInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: safetyNetInterval)
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
        refresh()
    }

    public func stop() {
        isStarted = false
        watcher = nil
        timerTask?.cancel()
        refreshTask?.cancel()
    }

    /// Coalesced: a burst of filesystem events produces one CLI invocation, and
    /// any event arriving mid-refresh queues exactly one follow-up.
    public func refresh() {
        guard refreshTask == nil else {
            refreshQueued = true
            return
        }
        refreshTask = Task { [weak self] in
            await self?.refreshNow()
            guard let self else { return }
            refreshTask = nil
            if refreshQueued {
                refreshQueued = false
                refresh()
            }
        }
    }

    /// Runs one refresh and waits for it. `refresh()` is the coalesced,
    /// fire-and-forget wrapper around this.
    public func refreshNow() async {
        // No collectors means no provider CLI was found. Say so: an empty list
        // would read as "nothing is running", which is a different claim.
        guard !collectors.isEmpty else {
            lastError = "No agent CLI found (looked for `claude`)"
            return
        }

        var collected: [AgentSession] = []
        var failures: [String] = []

        for collector in collectors {
            do {
                collected += try await collector.collect()
            } catch {
                failures.append("\(collector.provider.rawValue): \(describe(error))")
            }
        }

        // Only overwrite the list when at least one collector succeeded.
        // Otherwise keep showing the last good answer rather than an empty menu.
        if failures.count < collectors.count {
            sessions = collected.sortedForDisplay()
            lastUpdated = Date()
        }
        lastError = failures.isEmpty ? nil : failures.joined(separator: "\n")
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
