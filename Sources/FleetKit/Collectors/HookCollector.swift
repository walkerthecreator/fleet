import Foundation

/// Reads the sessions one agent has reported through its hooks.
public struct HookCollector: SessionCollector {
    public let provider: AgentSession.Provider
    public var source: String { provider.rawValue }
    private let store: HookStore

    public init(provider: AgentSession.Provider, paths: HookPaths = .current) {
        self.provider = provider
        store = HookStore(paths: paths)
    }

    public func collect() async throws -> [AgentSession] {
        try store.liveRecords(of: provider).map { record in
            let cwd = record.cwd.map { URL(fileURLWithPath: $0) }
            let activity: AgentSession.Activity = switch record.status {
            case .working: .working
            case .waiting: .waiting
            case .idle: .idle
            }
            return AgentSession(
                id: "\(record.provider):\(record.sessionID)",
                provider: provider,
                pid: record.pid,
                title: record.title ?? cwd?.lastPathComponent ?? provider.displayName,
                cwd: cwd,
                activity: activity,
                detail: record.detail,
                startedAt: record.startedAt,
                nativeStatus: record.status.rawValue,
                lastActiveAt: record.updatedAt
            ).locatingHost()
        }
    }
}
