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
        }
    }
}
