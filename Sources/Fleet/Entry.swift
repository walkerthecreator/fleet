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
        // First, and with nothing before it: agents wait for this to return.
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "hook" {
            HookReceiver.receive(agent: CommandLine.arguments[2])
            return
        }
        if CommandLine.arguments.count >= 2, CommandLine.arguments[1] == "hooks" {
            exit(manageHooks(Array(CommandLine.arguments.dropFirst(2))))
        }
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
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot") {
            let output = CommandLine.arguments.indices.contains(index + 1)
                ? CommandLine.arguments[index + 1] : "snapshot.png"
            let done = DispatchSemaphore(value: 0)
            let result = Collected()
            Task.detached {
                result.sessions = await collectAll()
                done.signal()
            }
            done.wait()
            MainActor.assumeIsolated { DropdownPreview.snapshot(result.sessions, to: output) }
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

    /// `fleet hooks` lists what is connected; `fleet hooks connect codex` and
    /// `fleet hooks disconnect codex` do what the gear menu does.
    private static func manageHooks(_ arguments: [String]) -> Int32 {
        let connectors = HookConnector.all()
        if arguments.isEmpty {
            for connector in connectors {
                let state = connector.isConnected ? "connected"
                    : connector.isAvailable ? "not connected" : "not installed"
                print("\(connector.provider.rawValue): \(state)  (\(connector.file.path))")
            }
            return 0
        }
        guard arguments.count == 2,
              let connector = connectors.first(where: { $0.provider.rawValue == arguments[1] }),
              let binary = Bundle.main.executableURL else {
            print("usage: fleet hooks [connect|disconnect <\(connectors.map(\.provider.rawValue).joined(separator: "|"))>]")
            return 64
        }
        do {
            switch arguments[0] {
            case "connect":
                try connector.connect(binary: binary)
                print("\(connector.provider.displayName) connected. \(connector.nextStep)")
            case "disconnect":
                try connector.disconnect()
                print("\(connector.provider.displayName) disconnected.")
            default:
                print("unknown command: \(arguments[0])")
                return 64
            }
            return 0
        } catch {
            print("failed: \(error.localizedDescription)")
            return 1
        }
    }

    /// Written once, before the semaphore that lets the main thread read it.
    private final class Collected: @unchecked Sendable {
        var sessions: [AgentSession] = []
    }

    /// One read of every source, reporting any that failed.
    private static func collectAll() async -> [AgentSession] {
        var sessions: [String: [AgentSession]] = [:]
        for collector in FleetSources.collectors() {
            do {
                sessions[collector.source] = try await collector.collect()
            } catch {
                print("\(collector.source): collect failed: \(error)")
            }
        }
        return FleetSources.merge(sessions).settingAsideForgotten().sortedForDisplay()
    }

    /// `fleet --where` reports, for every live session, which terminal it is
    /// attached to and what clicking it would do — without actually stealing
    /// focus.
    private static func describeLocations() {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            defer { done.signal() }
            for session in await collectAll() {
                print(session.title)
                let location = session.pid.map { ProcessTree.location(forPID: $0) }
                let attachedPID = session.shortID.flatMap { SessionFocus.attachedPID(forShortID: $0) }
                let attachedAt = attachedPID.map { ProcessTree.location(forPID: $0) }
                if !session.isBackground, let pid = session.pid, let location {
                    print("    pid \(pid) · tty \(location.tty ?? "none") · \(location.appName ?? "unknown")")
                } else if let attachedPID, let attachedAt {
                    print("    background · id \(session.shortID ?? "none") · attached in \(attachedAt.appName ?? "unknown") (pid \(attachedPID))")
                } else {
                    print("    background · id \(session.shortID ?? "none") · not attached anywhere")
                }
                let plan = SessionFocus.plan(for: session, location: location, attachedAt: attachedAt)
                print("    \(plan.summary)")
            }
        }
        done.wait()
    }

    private static func printSessions() {
        let done = DispatchSemaphore(value: 0)
        // Detached, so it runs off the main thread we are about to block.
        Task.detached {
            defer { done.signal() }
            let sessions = await collectAll()
            print("\(sessions.waitingCount) waiting · \(sessions.workingCount) working · \(sessions.count { $0.activity != .forgotten }) total")
            for session in sessions {
                let dot = switch session.activity {
                case .waiting: "▲"
                case .working: "◐"
                case .idle: "○"
                case .unknown: "·"
                case .forgotten: "◷"
                }
                print("  \(dot) \(session.title)  [\(session.ageLabel)]")
                print("      \(session.subtitle)")
            }
        }
        done.wait()
    }
}
