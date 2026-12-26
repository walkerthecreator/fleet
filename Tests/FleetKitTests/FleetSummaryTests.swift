import Foundation
import Testing
@testable import FleetKit

private func session(_ id: String, _ activity: AgentSession.Activity) -> AgentSession {
    AgentSession(id: id, provider: .claude, title: id, activity: activity, startedAt: Date())
}

@Suite("FleetSummary")
struct FleetSummaryTests {

    /// The menu bar and header must say the same thing, and what they say
    /// first is whether a human is needed.
    @Test("Waiting outranks working, and the badge counts everything running")
    func waitingOutranksWorking() {
        let summary = FleetSummary(
            sessions: [session("a", .working), session("b", .working), session("c", .waiting)],
            hasLoaded: true, hasError: false
        )
        #expect(summary.status == .needsYou)
        #expect(summary.badgeCount == 3)
        #expect(summary.title == "3 Agents")
        #expect(summary.detail == "1 needs you, 2 working")
        #expect(summary.accessibilityLabel == "3 Agents, 1 needs you, 2 working")
    }

    @Test("Working with nothing waiting says only what is working")
    func workingIsAllClear() {
        let summary = FleetSummary(
            sessions: [session("a", .working), session("b", .idle), session("c", .unknown)],
            hasLoaded: true, hasError: false
        )
        #expect(summary.status == .working)
        #expect(summary.badgeCount == 3)
        #expect(summary.detail == "1 working")
    }

    @Test("Idle sessions still count as running")
    func idleCounts() {
        let summary = FleetSummary(sessions: [session("a", .idle)], hasLoaded: true, hasError: false)
        #expect(summary.status == .settled)
        #expect(summary.badgeCount == 1)
        #expect(summary.title == "1 Agent")
        #expect(summary.detail == "Nothing needs you")
    }

    @Test("Title and detail pluralise")
    func pluralises() {
        let summary = FleetSummary(
            sessions: [session("a", .waiting), session("b", .waiting)],
            hasLoaded: true, hasError: false
        )
        #expect(summary.title == "2 Agents")
        #expect(summary.detail == "2 need you")
    }

    /// Three different claims that all look like an empty list. Conflating
    /// them is the bug this app most needs to avoid.
    @Test("Empty, still loading and unavailable are told apart")
    func emptyStatesAreDistinct() {
        #expect(FleetSummary(sessions: [], hasLoaded: false, hasError: false).status == .loading)
        #expect(FleetSummary(sessions: [], hasLoaded: true, hasError: false).status == .empty)
        #expect(FleetSummary(sessions: [], hasLoaded: true, hasError: true).status == .unavailable)
        #expect(FleetSummary(sessions: [], hasLoaded: false, hasError: true).status == .unavailable)
    }

    @Test("A stale list outranks the error that made it stale")
    func staleListStillSummarised() {
        let summary = FleetSummary(sessions: [session("a", .waiting)], hasLoaded: true, hasError: true)
        #expect(summary.status == .needsYou)
    }

    @Test("A failure never looks like an ordinary menu bar icon")
    func statusGlyphs() {
        #expect(FleetSummary.Status.unavailable.glyph == .triangleAlert)
        for status in [FleetSummary.Status.loading, .empty, .needsYou, .working, .settled] {
            #expect(status.glyph == .stack)
        }
    }
}

@Suite("Grouping")
struct GroupingTests {

    @Test("Groups follow display order and skip empty activities")
    func groupsInDisplayOrder() {
        let groups = [
            session("i1", .idle), session("w1", .waiting),
            session("i2", .idle), session("w2", .waiting),
        ].groupedForDisplay()

        #expect(groups.map(\.activity) == [.waiting, .idle])
        #expect(groups.map(\.sessions.count) == [2, 2])
    }

    @Test("No sessions, no groups")
    func emptyHasNoGroups() {
        #expect([AgentSession]().groupedForDisplay().isEmpty)
    }
}
