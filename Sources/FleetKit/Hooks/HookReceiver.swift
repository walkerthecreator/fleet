import Darwin
import Foundation

/// The other end of every hook: `fleet hook <agent>`, payload on stdin.
public enum HookReceiver {
    /// Never throws and never prints. An agent must not notice whether fleet
    /// managed to record something.
    public static func receive(agent: String, paths: HookPaths = .current) {
        guard let provider = AgentSession.Provider(rawValue: agent),
              let data = try? FileHandle.standardInput.readToEnd(),
              let event = HookEvent.parse(data, from: provider),
              let process = event.pid.flatMap({ LiveProcess(pid: $0) }) ?? LiveProcess.agent(above: getppid())
        else { return }
        try? HookStore(paths: paths).apply(event, provider: provider, process: process)
    }
}
