import AppKit
import Foundation

/// Where a session physically lives: which terminal device it is attached to,
/// and which application owns it.
public struct SessionLocation: Sendable, Equatable {
    /// e.g. `/dev/ttys000`. Absent for sessions with no controlling terminal,
    /// such as the VS Code extension host or background agents.
    public let tty: String?
    /// e.g. `/Applications/iTerm.app`
    public let appBundle: URL?

    public var appName: String? {
        appBundle?.deletingPathExtension().lastPathComponent
    }

    public init(tty: String?, appBundle: URL?) {
        self.tty = tty
        self.appBundle = appBundle
    }
}

public enum ProcessTree {

    /// Resolves a session's terminal device and owning application by walking up
    /// the process tree.
    ///
    /// A Claude session's ancestry looks like
    /// `claude → zsh → login → iTermServer → iTerm2`, so the owning app is found
    /// by climbing until an ancestor's executable lives inside an `.app` bundle.
    /// No hardcoded list of terminals is needed to *identify* the app — only to
    /// focus a specific tab within one.
    public static func location(forPID pid: pid_t, maxDepth: Int = 12) -> SessionLocation {
        SessionLocation(tty: tty(forPID: pid), appBundle: owningApp(forPID: pid, maxDepth: maxDepth))
    }

    /// `/dev/ttysNNN`, or nil when the process has no controlling terminal.
    public static func tty(forPID pid: pid_t) -> String? {
        guard let raw = run("/bin/ps", ["-o", "tty=", "-p", "\(pid)"])?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty, raw != "??" else { return nil }
        return raw.hasPrefix("/dev/") ? raw : "/dev/\(raw)"
    }

    /// Starts from the parent. An agent can ship as an app bundle of its own —
    /// the Claude app runs a `claude.app` kept in Application Support — and that
    /// says what the agent is, not where the user would find it.
    public static func owningApp(forPID pid: pid_t, maxDepth: Int = 12) -> URL? {
        guard let agent = LiveProcess(pid: pid) else { return nil }
        var current = LiveProcess(pid: agent.parent)
        for _ in 0..<maxDepth {
            guard let process = current, process.pid > 1 else { break }
            if let bundle = appBundle(containing: process.path) { return visibleApp(for: bundle) }
            current = LiveProcess(pid: process.parent)
        }
        return appBundle(containing: agent.path)
    }

    /// Some apps run their terminals in a background helper that is a bundle in
    /// its own right. Bringing that forward would show nothing.
    private static func visibleApp(for bundle: URL) -> URL {
        let owners = ["Herdr Core.app": "dev.herdr.app"]
        return owners[bundle.lastPathComponent]
            .flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } ?? bundle
    }

    /// The **outermost** `.app` in a path. VS Code's helper lives at
    /// `…/Visual Studio Code.app/Contents/Frameworks/Code Helper (Plugin).app/…`,
    /// and the answer we want is the outer bundle, not the helper.
    static func appBundle(containing executablePath: String) -> URL? {
        var components: [String] = []
        for component in URL(fileURLWithPath: executablePath).pathComponents {
            components.append(component)
            if component.hasSuffix(".app") {
                return URL(fileURLWithPath: NSString.path(withComponents: components))
            }
        }
        return nil
    }

    private static func run(_ executable: String, _ arguments: [String]) -> String? {
        guard let output = try? CommandRunner.runSync(
            executable: URL(fileURLWithPath: executable),
            arguments: arguments,
            timeout: 3
        ), output.exitCode == 0 else { return nil }
        return String(data: output.stdout, encoding: .utf8)
    }
}
