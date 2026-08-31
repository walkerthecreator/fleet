import Foundation

/// One provider's view of what is running.
///
/// This is the seam that keeps each vendor's quirks — undocumented formats,
/// differing status vocabularies — contained to a single type, so adding a
/// provider or absorbing an upstream change stays a local edit.
public protocol SessionCollector: Sendable {
    var provider: AgentSession.Provider { get }
    func collect() async throws -> [AgentSession]
}
