import Foundation

/// The whole fleet reduced to one state: what the menu bar item shows, and what
/// the dropdown's header says.
///
/// Both surfaces derive from this one value so they can never disagree — the
/// menu bar claiming something needs you while the header says all clear.
public struct FleetSummary: Equatable, Sendable {

    public enum Status: Sendable, Equatable {
        /// No refresh has finished yet.
        case loading
        /// Refreshing fails and there is no earlier list to fall back on.
        case unavailable
        /// Looked, and nothing is running.
        case empty
        /// At least one session is waiting on a human.
        case needsYou
        /// Something is working and nothing is waiting.
        case working
        /// Sessions exist, but none is working or waiting.
        case settled
    }

    public let status: Status
    public let waiting: Int
    public let working: Int
    public let idle: Int
    public let unknown: Int
    public let forgotten: Int

    /// Everything still in play. Forgotten sessions are listed, but counting
    /// them would inflate the total for good.
    public var total: Int { waiting + working + idle + unknown }

    public init(sessions: [AgentSession], hasLoaded: Bool, hasError: Bool) {
        waiting = sessions.count { $0.activity == .waiting }
        working = sessions.count { $0.activity == .working }
        idle = sessions.count { $0.activity == .idle }
        unknown = sessions.count { $0.activity == .unknown }
        forgotten = sessions.count { $0.activity == .forgotten }

        status = if sessions.isEmpty {
            // An error only outranks the list when there is no list: a stale
            // answer is still worth showing.
            hasError ? .unavailable : hasLoaded ? .empty : .loading
        } else if waiting > 0 {
            .needsYou
        } else if working > 0 {
            .working
        } else {
            .settled
        }
    }

    @MainActor
    public init(store: SessionStore) {
        self.init(
            sessions: store.sessions,
            hasLoaded: store.lastUpdated != nil,
            hasError: store.lastError != nil
        )
    }

    /// The number in the menu bar: how many agents are running. Whether one of
    /// them needs you is shown as a dot, so neither has to give way.
    public var badgeCount: Int? { total > 0 ? total : nil }

    /// The dropdown's title.
    public var title: String {
        switch status {
        case .loading: "Looking for agents…"
        case .unavailable: "Can't load sessions"
        case .empty: "No agents running"
        case .needsYou, .working, .settled:
            // With only forgotten sessions left, nothing is in play.
            total == 0 ? "No agents running" : total == 1 ? "1 Agent" : "\(total) Agents"
        }
    }

    /// Whether anything needs you, e.g. "1 needs you, 2 working". How many are
    /// idle is not news, and has its own heading further down.
    public var detail: String? {
        switch status {
        case .loading, .unavailable: return nil
        case .empty: return "Sessions appear here as they start"
        case .needsYou, .working, .settled:
            guard total > 0 else { return nil }
            var parts: [String] = []
            if waiting > 0 { parts.append(waiting == 1 ? "1 needs you" : "\(waiting) need you") }
            if working > 0 { parts.append("\(working) working") }
            return parts.isEmpty ? "Nothing needs you" : parts.joined(separator: ", ")
        }
    }

    /// The menu bar item in words. It is an image, so it cannot be read out.
    public var accessibilityLabel: String {
        [title, detail].compactMap(\.self).joined(separator: ", ")
    }
}
