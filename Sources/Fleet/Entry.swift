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
        if CommandLine.arguments.contains("--where") {
            describeLocations()
            return
        }
        guard CommandLine.arguments.contains("--print") else {
            FleetApp.main()
            return
        }
        printSessions()
    }

    /// `fleet --where` reports, for every live session, which terminal it is
    /// attached to and what clicking it would do — without actually stealing
    /// focus.
    private static func describeLocations() {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            defer { done.signal() }
            guard let executable = ClaudeCollector.resolveExecutable(),
                  let sessions = try? await ClaudeCollector(executable: executable).collect() else {
                print("claude CLI not found")
                return
            }
            for session in sessions.sortedForDisplay() {
                print(session.title)
                guard let pid = session.pid else {
                    print("    background — no terminal; would reveal \(session.displayPath)")
                    continue
                }
                let location = ProcessTree.location(forPID: pid)
                let app = location.appName ?? "unknown"
                let tty = location.tty ?? "none"
                let action = SessionFocus.canFocusTab(location)
                    ? "would focus the exact tab in \(app)"
                    : "would activate \(app)"
                print("    pid \(pid) · tty \(tty) · \(app)")
                print("    \(action)")
            }
        }
        done.wait()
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
