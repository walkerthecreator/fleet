import Foundation

public extension AgentSession.Activity {
    /// Heading for this activity's section of the dropdown.
    var sectionTitle: String {
        switch self {
        case .waiting: "Needs you"
        case .working: "Working"
        case .idle: "Idle"
        case .unknown: "Other"
        case .forgotten: "Waiting over a week"
        }
    }
}

public extension AgentSession {

    /// Compact age for a cramped row: "now", "14m", "3h", "2d".
    var ageLabel: String {
        guard let startedAt else { return "" }
        let seconds = Int(Date().timeIntervalSince(startedAt))
        switch seconds {
        case ..<60: return "now"
        case ..<3_600: return "\(seconds / 60)m"
        case ..<86_400: return "\(seconds / 3_600)h"
        default: return "\(seconds / 86_400)d"
        }
    }

    /// Home-relative path, so rows stay readable at menu width.
    var displayPath: String {
        guard let cwd else { return "" }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return cwd.path.hasPrefix(home)
            ? "~" + cwd.path.dropFirst(home.count)
            : cwd.path
    }

    /// What the row adds to its section heading. "Working" under a heading that
    /// says Working is noise; why something needs you is the point of the row.
    var statusText: String? {
        let text = switch activity {
        case .waiting, .unknown, .forgotten: detail ?? nativeStatus
        case .working, .idle: detail
        }
        guard let text, !text.isEmpty else { return nil }
        return text
    }

    /// The app it runs in, by the name people know it by.
    var hostName: String? {
        guard let name = host?.deletingPathExtension().lastPathComponent else { return nil }
        switch name {
        // "Claude Code in Claude" would read like a mistake.
        case "Claude": return "Claude app"
        case "Visual Studio Code": return "VS Code"
        default:
            // "T3 Code (Beta)" and the like: the channel is noise here.
            guard name.hasSuffix(")"), let bracket = name.range(of: " (", options: .backwards) else { return name }
            return String(name[..<bracket.lowerBound])
        }
    }

    /// Which agent: "Claude Code".
    var agentTitle: String { agentName ?? provider.displayName }

    /// Which agent, and where: "Claude Code in Herdr".
    var agentLabel: String {
        let agent = agentTitle
        if isBackground { return "\(agent) in background" }
        return hostName.map { "\(agent) in \($0)" } ?? agent
    }

    /// Flat one-line form, used by `--print`.
    var subtitle: String {
        [agentLabel, displayPath, detail ?? nativeStatus]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}
