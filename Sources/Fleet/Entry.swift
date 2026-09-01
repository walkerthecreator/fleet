import FleetKit
import Foundation

/// `fleet --print` dumps what the collectors currently see and exits.
///
/// This exists so the exact production code path — collector, decoding, display
/// formatting — can be verified from a terminal, without needing someone to look
/// at the menu bar and report back.
@main
enum Main {
    static func main() {
        if let index = CommandLine.arguments.firstIndex(of: "--icons") {
            let output = CommandLine.arguments.indices.contains(index + 1)
                ? CommandLine.arguments[index + 1] : "icons.png"
            IconSheet.render(to: output)
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--preview") {
            let output = CommandLine.arguments.indices.contains(index + 1)
                ? CommandLine.arguments[index + 1] : "preview.png"
            DropdownPreview.render(to: output)
            return
        }
        guard CommandLine.arguments.contains("--print") else {
            FleetApp.main()
            return
        }
        printSessions()
    }

    private static func printSessions() {
        let done = DispatchSemaphore(value: 0)
        // Detached, so it runs off the main thread we are about to block.
        Task.detached {
            defer { done.signal() }
            guard let executable = ClaudeCollector.resolveExecutable() else {
                print("claude CLI not found")
                return
            }
            do {
                let sessions = try await ClaudeCollector(executable: executable)
                    .collect()
                    .sortedForDisplay()
                print("\(sessions.waitingCount) waiting · \(sessions.workingCount) working · \(sessions.count) total")
                for session in sessions {
                    let dot = switch session.activity {
                    case .waiting: "▲"
                    case .working: "◐"
                    case .idle: "○"
                    case .unknown: "·"
                    }
                    print("  \(dot) \(session.title)  [\(session.ageLabel)]")
                    print("      \(session.subtitle)")
                }
            } catch {
                print("collect failed: \(error)")
            }
        }
        done.wait()
    }
}
