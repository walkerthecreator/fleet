import Foundation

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

    /// The line under the title: where it is, and what it is doing in the
    /// provider's own words.
    var subtitle: String {
        [displayPath, detail ?? nativeStatus, isBackground ? "bg" : nil]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}
