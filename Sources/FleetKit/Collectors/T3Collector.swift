import Foundation
import SQLite3

/// Threads in T3 Code, read from its own database.
///
/// The one place fleet reads a private format. T3's CLI lists threads one
/// project at a time, cannot list the projects, and starts Node for each. The
/// database is opened read-only, message tables are never touched, and if the
/// layout changes the query fails and the menu says so.
public struct T3Collector: SessionCollector {
    public static let sourceName = "T3 Code"
    public var source: String { Self.sourceName }
    public var isCheap: Bool { true }

    private let data: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        data = home.appending(path: ".t3/userdata")
    }

    var isInstalled: Bool { FileManager.default.fileExists(atPath: database.path) }
    private var database: URL { data.appending(path: "statev2.sqlite") }

    public func collect() async throws -> [AgentSession] {
        // Threads outlive the app. With its server gone, none of them is running.
        guard isInstalled, let server = runningServer() else { return [] }
        let host = ProcessTree.appBundle(containing: server.path)
        return try Self.threads(in: database).compactMap { $0.session(host: host) }
    }

    private func runningServer() -> LiveProcess? {
        struct Runtime: Decodable { var pid: pid_t }
        guard let json = try? Data(contentsOf: data.appending(path: "server-runtime.json")),
              let runtime = try? JSONDecoder().decode(Runtime.self, from: json) else { return nil }
        return LiveProcess(pid: runtime.pid)
    }

    // MARK: - Threads

    struct Thread: Equatable {
        var id: String
        var title: String
        var driver: String
        var folder: String?
        var createdAt: Date?
        var runStatus: String?
        var runRequestedAt: Date?
        var runCompletedAt: Date?
        var requestKind: String?
        var requestedAt: Date?
        /// The agent's own id for this conversation.
        var nativeID: String?
        var isSubagent = false
        var isSettled = false

        /// Nil for a thread that is only history. T3 shuts an agent down when
        /// it has been idle a while but keeps the thread, so an idle one only
        /// counts for as long as any other agent hosted by a server.
        func session(host: URL?, now: Date = Date()) -> AgentSession? {
            let isActive = ["queued", "preparing", "starting", "running", "waiting"].contains(runStatus)
            let activity: AgentSession.Activity = requestKind != nil ? .waiting : isActive ? .working : .idle
            if activity == .idle {
                guard !isSubagent, !isSettled, let runCompletedAt,
                      now.timeIntervalSince(runCompletedAt) < HookStore.serverIdleLimit else { return nil }
            }
            let (provider, name) = AgentNames.identify(driver)
            return AgentSession(
                id: "t3:\(id)",
                provider: provider,
                agentName: name,
                title: HookStore.label(title) ?? "thread",
                cwd: folder.map { URL(fileURLWithPath: $0) },
                activity: activity,
                detail: requestKind.map { $0 == "user_input" ? "question" : "permission prompt" },
                startedAt: createdAt,
                nativeStatus: runStatus,
                host: host,
                lastActiveAt: requestedAt ?? runCompletedAt ?? runRequestedAt,
                nativeID: nativeID.map { "\(provider.rawValue):\($0)" }
            )
        }
    }

    enum Failure: LocalizedError {
        case unreadable(String)
        var errorDescription: String? {
            switch self {
            case .unreadable(let why): "could not read its threads (\(why))"
            }
        }
    }

    /// `auth_refresh` requests are T3 talking to itself, not to you.
    private static let query = """
        SELECT t.thread_id, t.title, COALESCE(run.provider, t.default_provider),
               COALESCE(json_extract(t.payload_json, '$.worktreePath'), project.workspace_root),
               t.created_at, run.status, run.requested_at, run.completed_at,
               request.kind, request.created_at,
               json_extract(agent.payload_json, '$.nativeThreadRef.nativeId'),
               json_extract(t.payload_json, '$.lineage.relationshipToParent') = 'subagent',
               json_extract(t.payload_json, '$.settledAt') IS NOT NULL
        FROM orchestration_v2_projection_threads t
        LEFT JOIN projection_projects project ON project.project_id = t.project_id
        LEFT JOIN orchestration_v2_projection_provider_threads agent
               ON agent.provider_thread_id = t.active_provider_thread_id
        LEFT JOIN orchestration_v2_projection_runs run ON run.run_id = (
            SELECT run_id FROM orchestration_v2_projection_runs
            WHERE thread_id = t.thread_id AND status NOT IN ('rolled_back', 'cancelled')
            ORDER BY (status = 'queued'), ordinal DESC LIMIT 1)
        LEFT JOIN orchestration_v2_projection_runtime_requests request ON request.runtime_request_id = (
            SELECT runtime_request_id FROM orchestration_v2_projection_runtime_requests
            WHERE thread_id = t.thread_id AND status = 'pending' AND kind <> 'auth_refresh'
            ORDER BY created_at LIMIT 1)
        WHERE t.deleted_at IS NULL AND t.archived_at IS NULL
        """

    static func threads(in database: URL) throws -> [Thread] {
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open_v2(database.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw Failure.unreadable(String(cString: sqlite3_errmsg(handle)))
        }
        sqlite3_busy_timeout(handle, 500)

        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(handle, query, -1, &statement, nil) == SQLITE_OK else {
            throw Failure.unreadable(String(cString: sqlite3_errmsg(handle)))
        }
        func text(_ column: Int32) -> String? {
            sqlite3_column_text(statement, column).map { String(cString: $0) }
        }
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        func date(_ column: Int32) -> Date? { text(column).flatMap { try? format.parse($0) } }

        var threads: [Thread] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let id = text(0), let driver = text(2) else { continue }
                threads.append(Thread(
                    id: id, title: text(1) ?? "", driver: driver, folder: text(3), createdAt: date(4),
                    runStatus: text(5), runRequestedAt: date(6), runCompletedAt: date(7),
                    requestKind: text(8), requestedAt: date(9), nativeID: text(10),
                    isSubagent: sqlite3_column_int(statement, 11) != 0,
                    isSettled: sqlite3_column_int(statement, 12) != 0
                ))
            case SQLITE_DONE: return threads
            default: throw Failure.unreadable(String(cString: sqlite3_errmsg(handle)))
            }
        }
    }
}
