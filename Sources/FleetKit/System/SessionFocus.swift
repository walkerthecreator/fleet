import AppKit
import Foundation
import UniformTypeIdentifiers

/// Takes you to wherever a session actually is.
///
/// How close that gets depends on what the owning app lets another app drive:
///
/// - iTerm2 and Terminal.app have a scriptable session model, so the exact tab
///   is selected by matching its `tty` against the one the agent is attached to.
/// - Zed opens a path in whichever window already contains it, so asking it to
///   open the session's folder brings forward the right project window.
/// - Herdr's executable doubles as a command that drives its window, so it is
///   asked to show the terminal the agent runs in.
/// - Background sessions have no terminal of their own. If one is already
///   attached somewhere, that terminal is focused; otherwise a new one is opened
///   running `claude attach <id>`.
/// - Everything else (Warp, Ghostty, VS Code) exposes no way to pick a tab or
///   window from outside, so the app is brought forward.
///
/// Working out what to do (`plan`) is kept apart from doing it (`perform`), so
/// `fleet --where` can report the plan without stealing focus.
public enum SessionFocus {

    public enum Plan: Sendable, Equatable {
        /// Select the tab attached to this tty.
        case selectTab(app: URL, tty: String)
        /// Ask an editor to open the folder, via its bundled CLI.
        case openInEditor(app: URL, cli: URL, folder: URL)
        /// Have Herdr show the terminal at this address.
        case showInHerdr(app: URL, terminal: String)
        /// Open a new terminal attached to a background session.
        case attach(shortID: String, cwd: URL?, title: String)
        /// The app is known but offers no way to pick a tab or window.
        case activateApp(URL)
        /// Nowhere to go but the folder the agent is working in.
        case reveal(URL)
        case nothing

        /// What clicking the row would do, in words, for `fleet --where`.
        public var summary: String {
            switch self {
            case .selectTab(let app, let tty):
                "would select its tab in \(appName(app)) (\(tty))"
            case .openInEditor(let app, _, let folder):
                "would bring forward the \(appName(app)) window for \(folder.path)"
            case .showInHerdr(let app, let terminal):
                "would show its terminal in \(appName(app)) (\(terminal))"
            case .attach(let id, _, _):
                "would open a terminal running `claude attach \(id)`"
            case .activateApp(let app):
                "would bring \(appName(app)) forward (it offers no way to pick a tab)"
            case .reveal(let folder):
                "would reveal \(folder.path) in Finder"
            case .nothing:
                "nothing to go to"
            }
        }
    }

    public enum Outcome: Sendable, Equatable {
        /// Landed on the exact tab.
        case focusedTab(app: String)
        /// Landed on the right window, though not necessarily its terminal.
        case focusedWindow(app: String)
        /// Opened a new terminal attached to a background session.
        case attached
        /// Brought the app forward, but could not pick the tab.
        case activatedApp(String)
        case revealed
        /// Nothing to focus: no owning app and no folder.
        case noTarget
        case failed(String)
    }

    /// Decides where a click should land. Pure apart from the filesystem check
    /// for an editor's CLI, so every branch can be tested without a GUI.
    ///
    /// `location` is where the session's own process runs. For a background
    /// session, `attachedAt` is where a `claude attach` for it already runs, if
    /// anywhere (see `attachedPID(forShortID:)`).
    public static func plan(
        for session: AgentSession,
        location: SessionLocation?,
        attachedAt: SessionLocation? = nil
    ) -> Plan {
        let fallback: Plan = session.cwd.map(Plan.reveal) ?? .nothing

        if let terminal = session.herdrTerminal, let app = session.host {
            return .showInHerdr(app: app, terminal: terminal)
        }

        // Hosted by an app that keeps its processes to itself, like T3 Code.
        if !session.isBackground, session.pid == nil, let host = session.host {
            return .activateApp(host)
        }

        if session.isBackground || session.pid == nil {
            // Already open in a terminal: go there, rather than opening another
            // window every time the row is clicked.
            if let attachedAt, let existing = plan(toReach: attachedAt, folder: session.cwd) {
                return existing
            }
            // The short id is what `claude attach` takes. Without one there is
            // no way in, only the folder.
            guard let id = session.shortID, !id.isEmpty else { return fallback }
            return .attach(shortID: id, cwd: session.cwd, title: session.title)
        }

        guard let location, let existing = plan(toReach: location, folder: session.cwd) else {
            return fallback
        }
        return existing
    }

    /// The closest we can get to a process running at `location`.
    private static func plan(toReach location: SessionLocation, folder: URL?) -> Plan? {
        guard let app = location.appBundle, let name = location.appName else { return nil }
        if let tty = location.tty, script(appName: name, tty: tty) != nil {
            return .selectTab(app: app, tty: tty)
        }
        if let folder, let cli = editorCLI(appName: name, bundle: app) {
            return .openInEditor(app: app, cli: cli, folder: folder)
        }
        return .activateApp(app)
    }

    @MainActor
    @discardableResult
    public static func perform(_ plan: Plan) async -> Outcome {
        switch plan {
        case .selectTab(let app, let tty):
            let name = appName(app)
            guard let source = script(appName: name, tty: tty) else {
                activate(app)
                return .activatedApp(name)
            }
            switch runAppleScript(source) {
            case .matched:
                return .focusedTab(app: name)
            case .notFound:
                activate(app)
                return .activatedApp(name)
            case .failed(let error):
                // Automation may be denied, or the tab may have closed. Falling
                // back to activation still gets the user most of the way there.
                activate(app)
                return .failed(error)
            }

        case .openInEditor(let app, let cli, let folder):
            let opened = (try? await CommandRunner.run(
                executable: cli, arguments: [folder.path], timeout: 5
            ))?.exitCode == 0
            // Activating afterwards brings forward whichever window the editor
            // just made key, which is the one it opened the folder in.
            activate(app)
            return opened ? .focusedWindow(app: appName(app)) : .activatedApp(appName(app))

        case .showInHerdr(let app, let terminal):
            let shown = (try? await CommandRunner.run(
                executable: app.appending(path: "Contents/MacOS/Herdr"),
                arguments: ["do", "agent.focus", "--terminal", terminal], timeout: 5
            ))?.exitCode == 0
            // Herdr changes tabs without coming forward. If it could not, say
            // because its window is closed, this still opens it.
            activate(app)
            return shown ? .focusedTab(app: appName(app)) : .activatedApp(appName(app))

        case .attach(let id, let cwd, let title):
            // Resolving the binary can fall back to a login shell; keep that off
            // the main thread.
            guard let claude = await Task.detached(operation: { ClaudeCollector.resolveExecutable() }).value else {
                return cwd.map { reveal($0) } ?? .noTarget
            }
            // Prefer typing a plain `claude attach` into the terminal the user
            // runs scripts in, so the window shows the agent rather than a
            // temporary file.
            let command = attachCommand(claude: claude, shortID: id, cwd: cwd)
            if let terminal = scriptTerminal(),
               let source = launchScript(appName: appName(terminal), command: command, title: title),
               case .matched = runAppleScript(source) {
                return .attached
            }
            do {
                try openInTerminal(attachScript(claude: claude, shortID: id, cwd: cwd))
                return .attached
            } catch {
                return .failed("Could not open a terminal: \(error.localizedDescription)")
            }

        case .activateApp(let app):
            activate(app)
            return .activatedApp(appName(app))

        case .reveal(let folder):
            return reveal(folder)

        case .nothing:
            return .noTarget
        }
    }

    /// Whether this location can be driven down to the exact tab, as opposed
    /// to only bringing its application forward.
    public static func canFocusTab(_ location: SessionLocation) -> Bool {
        guard let tty = location.tty, let appName = location.appName else { return false }
        return script(appName: appName, tty: tty) != nil
    }

    // MARK: - Editors

    /// The CLI inside an editor's bundle that opens a folder in the window
    /// already showing it, or nil when the app has none we can rely on.
    ///
    /// VS Code and its forks are deliberately absent: they match windows on the
    /// exact folder, so a session started in a subfolder of an open workspace
    /// would get a new window rather than the one it is running in.
    static func editorCLI(appName: String, bundle: URL) -> URL? {
        guard appName == "Zed" || appName.hasPrefix("Zed ") else { return nil }
        let cli = bundle.appending(path: "Contents/MacOS/cli")
        return FileManager.default.isExecutableFile(atPath: cli.path) ? cli : nil
    }

    // MARK: - Attaching

    /// The pid of a `claude attach <id>` already running for this session, if
    /// any, so a click can go to that terminal instead of opening another.
    public static func attachedPID(forShortID id: String) -> pid_t? {
        guard let output = try? CommandRunner.runSync(
            executable: URL(fileURLWithPath: "/bin/ps"),
            arguments: ["-Ao", "pid=,command="],
            timeout: 3
        ), output.exitCode == 0 else { return nil }
        return attachedPIDs(forShortID: id, in: String(decoding: output.stdout, as: UTF8.self)).first
    }

    /// Pure half of `attachedPID`: finds `claude attach <id>` in `ps` output.
    static func attachedPIDs(forShortID id: String, in psOutput: String) -> [pid_t] {
        psOutput.split(separator: "\n").compactMap { line in
            let words = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard words.count >= 4, let pid = pid_t(words[0]),
                  URL(fileURLWithPath: words[1]).lastPathComponent == "claude",
                  words[2] == "attach", words[3] == id else { return nil }
            return pid
        }
    }

    /// What gets typed into the terminal, kept readable:
    /// `cd ~/projects/ui && ~/.local/bin/claude attach 5a6b7c8d`.
    static func attachCommand(claude: URL, shortID: String, cwd: URL?) -> String {
        let attach = "\(shellWord(claude.path)) attach \(shellWord(shortID))"
        guard let cwd else { return attach }
        return "cd \(shellWord(cwd.path)) && \(attach)"
    }

    /// A path as a shell word: bare when it needs no quoting, home-relative when
    /// it is under the home folder, single-quoted otherwise.
    static func shellWord(_ value: String, home: String = NSHomeDirectory()) -> String {
        if value.hasPrefix(home + "/") {
            let rest = String(value.dropFirst(home.count + 1))
            return "~/" + (isPlainShellWord(rest) ? rest : shellQuoted(rest))
        }
        return isPlainShellWord(value) ? value : shellQuoted(value)
    }

    private static func isPlainShellWord(_ value: String) -> Bool {
        !value.isEmpty && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "_@%+=:,./-".contains($0)) }
    }

    /// AppleScript that opens a new window in a scriptable terminal, titles it
    /// after the agent and types the command. Nil for terminals that cannot be
    /// told to run something.
    static func launchScript(appName: String, command: String, title: String) -> String? {
        let command = appleScriptString(command)
        let title = appleScriptString(title)
        switch appName {
        case "Terminal":
            return """
            tell application "Terminal"
              activate
              set newTab to do script \(command)
              set custom title of newTab to \(title)
            end tell
            return "ok"
            """
        case "iTerm", "iTerm2":
            return """
            tell application "\(appName)"
              activate
              set newWindow to (create window with default profile)
              tell current session of newWindow
                set name to \(title)
                write text \(command)
              end tell
            end tell
            return "ok"
            """
        default:
            return nil
        }
    }

    /// A double-quoted AppleScript string literal.
    static func appleScriptString(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// The app this Mac opens shell scripts with: the user's own choice of
    /// terminal, Terminal unless they have changed it.
    @MainActor
    private static func scriptTerminal() -> URL? {
        UTType("com.apple.terminal.shell-script").flatMap {
            NSWorkspace.shared.urlForApplication(toOpen: $0)
        }
    }

    /// A throwaway script that attaches to a background session, then leaves a
    /// shell open where the session works rather than a dead window. It deletes
    /// itself first, so nothing is left behind in the temporary directory.
    ///
    /// Pure, so the quoting can be tested without opening a terminal.
    static func attachScript(claude: URL, shortID: String, cwd: URL?) -> String {
        var lines = [
            "#!/bin/zsh",
            "# Written by fleet to attach to a background Claude Code session.",
            "rm -f -- \"$0\"",
        ]
        if let cwd {
            lines.append("cd -- \(shellQuoted(cwd.path)) 2>/dev/null")
        }
        lines.append("\(shellQuoted(claude.path)) attach \(shellQuoted(shortID))")
        lines.append("exec \"${SHELL:-/bin/zsh}\" -l")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Single-quoted for the shell: nothing inside is expanded, and an embedded
    /// quote is closed, escaped and reopened.
    static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Fallback for terminals that cannot be scripted, or when Automation is
    /// denied: opens a `.command` file with whatever the user has set to run
    /// them. Needs no permission, but the window shows the script's path.
    @MainActor
    private static func openInTerminal(_ source: String) throws {
        let file = FileManager.default.temporaryDirectory
            .appending(path: "fleet-attach-\(UUID().uuidString.prefix(8)).command")
        try source.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        guard NSWorkspace.shared.open(file) else {
            try? FileManager.default.removeItem(at: file)
            throw CocoaError(.fileReadNoPermission)
        }
    }

    // MARK: - Scripts

    /// Returns nil for apps whose tabs we cannot address.
    ///
    /// Kept as a pure function so the generated source can be asserted on
    /// without driving a real terminal.
    static func script(appName: String, tty: String) -> String? {
        switch appName {
        case "iTerm", "iTerm2":
            """
            tell application "\(appName)"
              activate
              repeat with w in windows
                repeat with t in tabs of w
                  repeat with s in sessions of t
                    if tty of s is "\(tty)" then
                      select w
                      select t
                      select s
                      return "ok"
                    end if
                  end repeat
                end repeat
              end repeat
            end tell
            return "not found"
            """
        case "Terminal":
            """
            tell application "Terminal"
              activate
              repeat with w in windows
                repeat with t in tabs of w
                  if tty of t is "\(tty)" then
                    set selected tab of w to t
                    set index of w to 1
                    return "ok"
                  end if
                end repeat
              end repeat
            end tell
            return "not found"
            """
        default:
            nil
        }
    }

    // MARK: - Execution

    private enum ScriptResult {
        case matched
        case notFound
        case failed(String)
    }

    @MainActor
    private static func runAppleScript(_ source: String) -> ScriptResult {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source), script.compileAndReturnError(&error) else {
            return .failed(error?[NSAppleScript.errorMessage] as? String ?? "Could not compile AppleScript")
        }
        let result = script.executeAndReturnError(&error)
        if let error {
            return .failed(error[NSAppleScript.errorMessage] as? String ?? "AppleScript failed")
        }
        switch result.stringValue {
        case "ok": return .matched
        case "not found": return .notFound
        default: return .failed("Unexpected response while focusing terminal tab")
        }
    }

    private static func appName(_ bundle: URL) -> String {
        bundle.deletingPathExtension().lastPathComponent
    }

    @MainActor
    private static func reveal(_ folder: URL) -> Outcome {
        NSWorkspace.shared.activateFileViewerSelecting([folder])
        return .revealed
    }

    @MainActor
    private static func activate(_ bundle: URL) {
        if let running = NSWorkspace.shared.runningApplications
            .first(where: { $0.bundleURL == bundle }) {
            running.activate()
        } else {
            NSWorkspace.shared.open(bundle)
        }
    }
}
