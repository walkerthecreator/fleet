import FleetKit
import SwiftUI

/// The menu bar item itself: a glyph and at most one number.
///
/// Blocked deliberately outranks working — if two sessions are busy and one is
/// waiting, this shows the waiting count. The number worth surfacing is the one
/// that needs a human.
///
/// Nothing animates up here. The dropdown's spinner only runs while the menu is
/// open; a permanently resident menu bar item that redraws forever is a battery
/// cost with no reader.
struct MenuBarLabel: View {
    let sessions: [AgentSession]
    let hasError: Bool

    var body: some View {
        HStack(spacing: 3) {
            // Slightly heavier than Lucide's default: at menu bar size a 2-unit
            // stroke reads thinner than the system glyphs sitting beside it.
            GlyphView(glyph: glyph, size: 15, strokeWidth: 2.25)
            if let count {
                Text("\(count)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(tint)
    }

    private var waiting: Int { sessions.waitingCount }
    private var working: Int { sessions.workingCount }

    private var glyph: Glyph {
        if hasError && sessions.isEmpty { return .triangleAlert }
        if waiting > 0 { return .circleAlert }
        if working > 0 { return .loader3 }
        // Green tick means "all clear", which is only true if something is
        // actually running. With nothing running there is nothing to be clear.
        return sessions.isEmpty ? .circle : .circleCheck
    }

    private var count: Int? {
        if waiting > 0 { return waiting }
        if working > 0 { return working }
        return nil
    }

    private var tint: Color {
        if hasError && sessions.isEmpty { return .red }
        if waiting > 0 { return .orange }
        if working > 0 { return .primary }
        return sessions.isEmpty ? .secondary : .green
    }
}
