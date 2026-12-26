import Foundation

/// One place's view of what is running: an agent's own listing, its hooks, or
/// an app that hosts agents.
///
/// This is the seam that keeps each vendor's quirks — undocumented formats,
/// differing status vocabularies — contained to a single type, so adding a
/// source or absorbing an upstream change stays a local edit.
public protocol SessionCollector: Sendable {
    /// Names the source in error messages, and tells it apart from the others.
    var source: String { get }
    /// Whether asking costs next to nothing. Cheap sources that cannot announce
    /// a change are asked more often.
    var isCheap: Bool { get }
    func collect() async throws -> [AgentSession]
}

public extension SessionCollector {
    var isCheap: Bool { false }
}
