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
        HStack(spacing: 3) {
            // Slightly heavier than Lucide's default: at menu bar size a 2-unit
            // stroke reads thinner than the system glyphs sitting beside it.
            LucideIconView(icon: icon, size: 15, strokeWidth: 2.25)
            if let count { Text("\(count)").font(.system(size: 11, weight: .semibold)) }
        }
        .foregroundStyle(tint)
    }

    private var waiting: Int { sessions.waitingCount }
    private var working: Int { sessions.workingCount }

    private var icon: LucideIcon {
        if hasError && sessions.isEmpty { return .triangleAlert }
        if waiting > 0 { return .circleAlert }
        if working > 0 { return .loaderCircle }
        return .circle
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
