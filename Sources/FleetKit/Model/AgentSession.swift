import Foundation

/// One agent session, normalised across providers.
///
/// `activity` is normalised so the UI can sort and colour uniformly, but
/// `nativeStatus` is always carried through: the providers do not share a state
/// machine, and the UI should show the vendor's own word for what is happening
/// rather than a lossy translation of it.
public struct AgentSession: Identifiable, Equatable, Sendable {

    public enum Provider: String, Sendable {
        case claude
        case codex
    }

    public enum Activity: Sendable, Equatable {
        /// The agent is doing something; you are not needed.
        case working
        /// The agent has stopped and needs you. This is the state the whole app exists for.
        case waiting
        /// Alive but doing nothing.
        case idle
        /// Running, but the provider told us a word we do not recognise.
        case unknown

        /// Sort order for the dropdown: things that need you come first.
        public var sortRank: Int {
            switch self {
            case .waiting: 0
            case .working: 1
            case .idle: 2
            case .unknown: 3
            }
        }
    }

    public let id: String
    public let provider: Provider
    /// Present for interactive sessions only.
    public let pid: pid_t?
    /// Short id for background sessions — what `claude attach|logs|stop` take.
    public let shortID: String?
    public let title: String
    public let cwd: URL?
    public let activity: Activity
    /// Why it is waiting, e.g. "permission prompt".
    public let detail: String?
    public let startedAt: Date?
    /// The provider's own status word, shown verbatim.
    public let nativeStatus: String?
    public let isBackground: Bool

    public init(
        id: String,
        provider: Provider,
        pid: pid_t? = nil,
        shortID: String? = nil,
        title: String,
        cwd: URL? = nil,
        activity: Activity,
        detail: String? = nil,
        startedAt: Date? = nil,
        nativeStatus: String? = nil,
        isBackground: Bool = false
    ) {
        self.id = id
        self.provider = provider
        self.pid = pid
        self.shortID = shortID
        self.title = title
        self.cwd = cwd
        self.activity = activity
        self.detail = detail
        self.startedAt = startedAt
        self.nativeStatus = nativeStatus
        self.isBackground = isBackground
    }
}

public extension Array where Element == AgentSession {
    /// Blocked first, then most recently started. The ordering is the product:
    /// whatever needs a human is always at the top of the list.
    func sortedForDisplay() -> [AgentSession] {
        sorted { lhs, rhs in
            if lhs.activity.sortRank != rhs.activity.sortRank {
                return lhs.activity.sortRank < rhs.activity.sortRank
            }
            return (lhs.startedAt ?? .distantPast) > (rhs.startedAt ?? .distantPast)
        }
    }

    var waitingCount: Int { count { $0.activity == .waiting } }
    var workingCount: Int { count { $0.activity == .working } }
}
