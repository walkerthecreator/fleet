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

    public static func owningApp(forPID pid: pid_t, maxDepth: Int = 12) -> URL? {
        var current = pid
        for _ in 0..<maxDepth {
            guard let (parent, executable) = parentAndExecutable(of: current) else { return nil }
            if let bundle = appBundle(containing: executable) { return bundle }
            guard parent > 1 else { return nil }
            current = parent
        }
        return nil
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

    private static func parentAndExecutable(of pid: pid_t) -> (pid_t, String)? {
        guard let output = run("/bin/ps", ["-o", "ppid=,comm=", "-p", "\(pid)"])?
            .trimmingCharacters(in: .whitespacesAndNewlines), !output.isEmpty else { return nil }
        // `ppid` then the executable path, which may itself contain spaces.
        let parts = output.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2, let parent = pid_t(parts[0]) else { return nil }
        return (parent, String(parts[1]))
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
