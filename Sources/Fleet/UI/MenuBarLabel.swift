import FleetKit
import SwiftUI

/// The menu bar item itself: a glyph and at most one number.
///
/// Blocked deliberately outranks working — if two sessions are busy and one is
/// waiting, this shows the waiting count. The number worth surfacing is the one
/// that needs a human.
struct MenuBarLabel: View {
    let sessions: [AgentSession]
    let hasError: Bool

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: symbol)
            if let count { Text("\(count)").font(.system(size: 11, weight: .semibold)) }
        }
        .foregroundStyle(tint)
    }

    private var waiting: Int { sessions.waitingCount }
    private var working: Int { sessions.workingCount }

    private var symbol: String {
        if hasError && sessions.isEmpty { return "exclamationmark.triangle.fill" }
        if waiting > 0 { return "exclamationmark.circle.fill" }
        if working > 0 { return "circle.lefthalf.filled" }
        return "circle.dotted"
    }

    private var count: Int? {
        if waiting > 0 { return waiting }
        if working > 0 { return working }
        return nil
    }

    private var tint: Color {
        if hasError && sessions.isEmpty { return .red }
        if waiting > 0 { return .orange }
        return .primary
    }
}
