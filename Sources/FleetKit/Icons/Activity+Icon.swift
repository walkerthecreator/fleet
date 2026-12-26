import Foundation

public extension AgentSession.Activity {
    /// Each state gets a distinct shape as well as a distinct colour, so rows
    /// stay readable in monochrome and for colour-blind users.
    var glyph: Glyph {
        switch self {
        case .waiting: .circleAlert
        case .working: .loader3
        case .idle: .circleCheck
        case .unknown: .circleDashed
        case .forgotten: .clock
        }
    }
}

public extension FleetSummary.Status {
    /// The menu bar item's icon. Needing you is not a different icon but a dot
    /// on this one, the way an app icon gets a badge.
    var glyph: Glyph {
        switch self {
        case .unavailable: .triangleAlert
        case .loading, .empty, .needsYou, .working, .settled: .stack
        }
    }
}
