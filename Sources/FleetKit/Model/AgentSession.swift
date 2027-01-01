import Foundation

/// One agent session, normalised across providers.
///
/// `activity` is normalised so the UI can sort and colour uniformly, but
/// `nativeStatus` is always carried through: the providers do not share a state
/// machine, and the UI should show the vendor's own word for what is happening
/// rather than a lossy translation of it.
public struct AgentSession: Identifiable, Equatable, Sendable {

    public enum Provider: String, Sendable, CaseIterable {
        case claude
        case codex
        case antigravity
        case opencode
        case pi
        /// Something Herdr or T3 Code runs that fleet does not know itself. The
        /// session's `agentName` says what.
        case other

        public var displayName: String {
            switch self {
            case .claude: "Claude Code"
            case .codex: "Codex"
            case .antigravity: "Antigravity"
            case .opencode: "OpenCode"
            case .pi: "Pi"
            case .other: "Agent"
            }
        }
    }

    public enum Activity: Sendable, Equatable {
        /// The agent is doing something; you are not needed.
        case working
        /// The agent has stopped and needs you. This is the state the whole app exists for.
        case waiting
        /// Alive but doing nothing.
        case idle
        /// Asked for you so long ago that it is no longer news. Never reported
        /// by a provider; see `settingAsideForgotten`.
        case forgotten
        /// Running, but the provider told us a word we do not recognise.
        case unknown

        /// Sort order for the dropdown: things that need you come first.
        public var sortRank: Int {
            switch self {
            case .waiting: 0
            case .working: 1
            case .idle: 2
            case .unknown: 3
            case .forgotten: 4
            }
        }
    }

    public let id: String
    public let provider: Provider
    /// The agent's name, when `provider` cannot say.
    public let agentName: String?
    /// Present for interactive sessions only.
    public let pid: pid_t?
    /// Short id for background sessions — what `claude attach|logs|stop` take.
    public let shortID: String?
    public let title: String
    public let cwd: URL?
    public internal(set) var activity: Activity
    /// Why it is waiting, e.g. "permission prompt".
    public internal(set) var detail: String?
    public let startedAt: Date?
    /// The provider's own status word, shown verbatim.
    public let nativeStatus: String?
    public let isBackground: Bool
    /// The app it runs in, e.g. `/Applications/Herdr.app`.
    public var host: URL?
    /// Herdr's address for the terminal it runs in, e.g. `t7`, if it is in Herdr.
    public internal(set) var herdrTerminal: String?
    /// When it last did anything, if that is known. `startedAt` is no stand-in:
    /// a session can run for weeks and get stuck a minute ago.
    public internal(set) var lastActiveAt: Date?
    /// The `id` the same conversation has when its agent reports it directly.
    let nativeID: String?
    /// The agent announced this state itself; nobody inferred it.
    let isSelfReported: Bool

    public init(
        id: String,
        provider: Provider,
        agentName: String? = nil,
        pid: pid_t? = nil,
        shortID: String? = nil,
        title: String,
        cwd: URL? = nil,
        activity: Activity,
        detail: String? = nil,
        startedAt: Date? = nil,
        nativeStatus: String? = nil,
        isBackground: Bool = false,
        host: URL? = nil,
        herdrTerminal: String? = nil,
        lastActiveAt: Date? = nil,
        nativeID: String? = nil,
        isSelfReported: Bool = false
    ) {
        self.id = id
        self.provider = provider
        self.agentName = agentName
        self.pid = pid
        self.shortID = shortID
        self.title = title
        self.cwd = cwd
        self.activity = activity
        self.detail = detail
        self.startedAt = startedAt
        self.nativeStatus = nativeStatus
        self.isBackground = isBackground
        self.host = host
        self.herdrTerminal = herdrTerminal
        self.lastActiveAt = lastActiveAt
        self.nativeID = nativeID
        self.isSelfReported = isSelfReported
    }

    /// How long something can wait on you before it stops counting.
    public static let forgottenAfter: TimeInterval = 7 * 86_400

    /// Fills in the app this session runs in. Reads the process table only, so
    /// it is cheap enough to do for every row on every refresh.
    func locatingHost() -> AgentSession {
        guard let pid, !isBackground else { return self }
        var located = self
        located.host = ProcessTree.owningApp(forPID: pid)
        return located
    }
}

public extension Array where Element == AgentSession {
    /// Takes sessions that have waited over a week out of the ones that need
    /// you. A count that never goes down stops being looked at, and then the
    /// prompt from a minute ago is missed too. They stay listed, at the bottom.
    ///
    /// Errs towards "needs you": without any date to go on, it stays put.
    func settingAsideForgotten(now: Date = Date()) -> [AgentSession] {
        map { session in
            guard session.activity == .waiting,
                  let latest = [session.lastActiveAt, session.startedAt].compactMap(\.self).max(),
                  now.timeIntervalSince(latest) > AgentSession.forgottenAfter else { return session }
            var session = session
            session.activity = .forgotten
            return session
        }
    }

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

    /// Display order, split into one run per activity so the dropdown can put a
    /// heading over each. Empty activities are left out entirely.
    func groupedForDisplay() -> [SessionGroup] {
        var groups: [SessionGroup] = []
        for session in sortedForDisplay() {
            if groups.last?.activity == session.activity {
                groups[groups.count - 1].sessions.append(session)
            } else {
                groups.append(SessionGroup(activity: session.activity, sessions: [session]))
            }
        }
        return groups
    }

    var waitingCount: Int { count { $0.activity == .waiting } }
    var workingCount: Int { count { $0.activity == .working } }
}

/// Every session in one activity, in display order.
public struct SessionGroup: Identifiable, Equatable, Sendable {
    public let activity: AgentSession.Activity
    public internal(set) var sessions: [AgentSession]

    public var id: Int { activity.sortRank }
}
