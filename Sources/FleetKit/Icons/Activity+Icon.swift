import Foundation

public extension AgentSession.Activity {
    /// Each state gets a distinct shape, not just a distinct colour — the row
    /// stays readable in monochrome and for colour-blind users.
    var icon: LucideIcon {
        switch self {
        case .waiting: .circleAlert
        case .working: .loaderCircle
        case .idle: .circle
        case .unknown: .circleDashed
        }
    }
}
