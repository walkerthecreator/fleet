import Foundation
import Testing
@testable import FleetKit

@Suite("Owning app resolution")
struct ProcessTreeTests {

    /// VS Code's terminal work happens inside a helper bundle nested in the main
    /// one. Taking the first `.app` found walking *down* the path yields the
    /// outer bundle, which is the app a user would recognise and activate.
    @Test("A nested helper bundle resolves to the outer app")
    func nestedHelperResolvesToOuterBundle() {
        let path = "/Applications/Visual Studio Code.app/Contents/Frameworks/"
            + "Code Helper (Plugin).app/Contents/MacOS/Code Helper (Plugin)"
        let bundle = ProcessTree.appBundle(containing: path)

        #expect(bundle?.path == "/Applications/Visual Studio Code.app")
    }

    @Test("A plain app executable resolves to its bundle")
    func plainBundle() {
        let bundle = ProcessTree.appBundle(containing: "/Applications/iTerm.app/Contents/MacOS/iTerm2")
        #expect(bundle?.path == "/Applications/iTerm.app")
        #expect(SessionLocation(tty: nil, appBundle: bundle).appName == "iTerm")
    }

    @Test("A non-bundled executable has no owning app")
    func nonBundledExecutable() {
        #expect(ProcessTree.appBundle(containing: "/bin/zsh") == nil)
        #expect(ProcessTree.appBundle(containing: "/Users/x/.local/bin/claude") == nil)
    }
}

@Suite("Focus scripts")
struct SessionFocusTests {

    @Test("iTerm and Terminal can be driven to an exact tab",
          arguments: ["iTerm", "iTerm2", "Terminal"])
    func scriptableTerminals(appName: String) {
        let script = SessionFocus.script(appName: appName, tty: "/dev/ttys003")

        let source = try! #require(script)
        // The tty is what identifies the tab; without it the script would focus
        // an arbitrary one.
        #expect(source.contains("/dev/ttys003"))
        #expect(source.contains("activate"))
    }

    @Test("Terminals we cannot script fall back to app activation")
    func unscriptableTerminals() {
        #expect(SessionFocus.script(appName: "Visual Studio Code", tty: "/dev/ttys003") == nil)
        #expect(SessionFocus.script(appName: "Ghostty", tty: "/dev/ttys003") == nil)
    }

    @Test("A session with no tty cannot be focused to a tab")
    func noTTYMeansNoTabFocus() {
        let vscode = SessionLocation(
            tty: nil,
            appBundle: URL(fileURLWithPath: "/Applications/Visual Studio Code.app")
        )
        #expect(!SessionFocus.canFocusTab(vscode))

        let iterm = SessionLocation(
            tty: "/dev/ttys000",
            appBundle: URL(fileURLWithPath: "/Applications/iTerm.app")
        )
        #expect(SessionFocus.canFocusTab(iterm))
    }
}

@Suite("Focus planning")
struct FocusPlanTests {

    private func session(
        pid: pid_t? = 4242, shortID: String? = nil, background: Bool = false
    ) -> AgentSession {
        AgentSession(
            id: "s", provider: .claude, pid: pid, shortID: shortID, title: "s",
            cwd: URL(fileURLWithPath: "/Users/x/projects/api"),
            activity: .waiting, isBackground: background
        )
    }

    private func at(_ app: String, tty: String? = "/dev/ttys004") -> SessionLocation {
        SessionLocation(tty: tty, appBundle: URL(fileURLWithPath: "/Applications/\(app).app"))
    }

    /// The case the click used to get wrong: a background session has no
    /// terminal, and revealing its folder is not the same as opening it.
    @Test("A background session is attached to, not revealed")
    func backgroundAttaches() {
        let plan = SessionFocus.plan(for: session(pid: nil, shortID: "1f2e3d4c", background: true), location: nil)
        #expect(plan == .attach(shortID: "1f2e3d4c", cwd: URL(fileURLWithPath: "/Users/x/projects/api"), title: "s"))
    }

    /// Clicking twice must not open two windows: the second click goes to the
    /// terminal the first one opened.
    @Test("A background session already attached somewhere is focused there")
    func attachedBackgroundIsReused() {
        let plan = SessionFocus.plan(
            for: session(pid: nil, shortID: "1f2e3d4c", background: true),
            location: nil,
            attachedAt: at("Terminal", tty: "/dev/ttys005")
        )
        #expect(plan == .selectTab(app: URL(fileURLWithPath: "/Applications/Terminal.app"), tty: "/dev/ttys005"))
    }

    @Test("An attach whose terminal is unknown still opens a new one")
    func attachedSomewhereUnknownOpensNew() {
        let plan = SessionFocus.plan(
            for: session(pid: nil, shortID: "1f2e3d4c", background: true),
            location: nil,
            attachedAt: SessionLocation(tty: nil, appBundle: nil)
        )
        #expect(plan == .attach(shortID: "1f2e3d4c", cwd: URL(fileURLWithPath: "/Users/x/projects/api"), title: "s"))
    }

    @Test("A background session with no id falls back to its folder")
    func backgroundWithoutIDReveals() {
        let plan = SessionFocus.plan(for: session(pid: nil, background: true), location: nil)
        #expect(plan == .reveal(URL(fileURLWithPath: "/Users/x/projects/api")))
    }

    @Test("Scriptable terminals get the exact tab")
    func scriptableTerminalSelectsTab() {
        let plan = SessionFocus.plan(for: session(), location: at("iTerm"))
        #expect(plan == .selectTab(app: URL(fileURLWithPath: "/Applications/iTerm.app"), tty: "/dev/ttys004"))
    }

    @Test("Terminals with no API are brought forward", arguments: ["Warp", "Ghostty", "Visual Studio Code"])
    func unscriptableActivates(app: String) {
        let plan = SessionFocus.plan(for: session(), location: at(app))
        #expect(plan == .activateApp(URL(fileURLWithPath: "/Applications/\(app).app")))
    }

    /// Bringing Herdr forward is not enough: it shows whichever tab it was on.
    @Test("An agent in Herdr gets its own terminal, with or without a pid", arguments: [4242, nil] as [pid_t?])
    func herdrShowsTerminal(pid: pid_t?) {
        let app = URL(fileURLWithPath: "/Applications/Herdr.app")
        var session = session(pid: pid)
        session.host = app
        session.herdrTerminal = "t7"
        let plan = SessionFocus.plan(for: session, location: pid == nil ? nil : at("Herdr"))
        #expect(plan == .showInHerdr(app: app, terminal: "t7"))
    }

    @Test("An interactive session with no owning app reveals its folder")
    func unknownAppReveals() {
        let plan = SessionFocus.plan(for: session(), location: SessionLocation(tty: nil, appBundle: nil))
        #expect(plan == .reveal(URL(fileURLWithPath: "/Users/x/projects/api")))
    }

    @Test("Only Zed is treated as an editor, and only with its CLI present")
    func editorCLIDetection() throws {
        let bundle = FileManager.default.temporaryDirectory.appending(path: "fleet-\(UUID()).app")
        let cli = bundle.appending(path: "Contents/MacOS/cli")
        try FileManager.default.createDirectory(at: cli.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: bundle) }

        #expect(SessionFocus.editorCLI(appName: "Zed", bundle: bundle) == nil, "no CLI yet")
        FileManager.default.createFile(atPath: cli.path, contents: Data("#!/bin/sh\n".utf8),
                                       attributes: [.posixPermissions: 0o755])
        #expect(SessionFocus.editorCLI(appName: "Zed", bundle: bundle) == cli)
        #expect(SessionFocus.editorCLI(appName: "Zed Preview", bundle: bundle) == cli)
        #expect(SessionFocus.editorCLI(appName: "Warp", bundle: bundle) == nil)
    }
}

@Suite("Attach script")
struct AttachScriptTests {

    @Test("Only `claude attach <id>` processes count as attached")
    func findsAttachedProcess() {
        let ps = """
          4134 -zsh
          4136 /Users/x/.local/bin/claude attach 5a6b7c8d
          4200 claude attach 1f2e3d4c
          4300 /Users/x/.local/bin/claude agents --json
          4400 vim notes-about-claude attach 5a6b7c8d
          4500 /bin/zsh /tmp/fleet-attach-1A2B.command
        """
        #expect(SessionFocus.attachedPIDs(forShortID: "5a6b7c8d", in: ps) == [4136])
        #expect(SessionFocus.attachedPIDs(forShortID: "1f2e3d4c", in: ps) == [4200])
        #expect(SessionFocus.attachedPIDs(forShortID: "ffffffff", in: ps).isEmpty)
    }

    @Test("The typed command reads like one a person would type")
    func readableCommand() {
        let home = NSHomeDirectory()
        let command = SessionFocus.attachCommand(
            claude: URL(fileURLWithPath: home + "/.local/bin/claude"),
            shortID: "5a6b7c8d",
            cwd: URL(fileURLWithPath: home + "/projects/ui")
        )
        #expect(command == "cd ~/projects/ui && ~/.local/bin/claude attach 5a6b7c8d")

        #expect(SessionFocus.shellWord("/Users/x/my dir", home: "/Users/x") == "~/'my dir'")
        #expect(SessionFocus.shellWord("/opt/o'neil", home: "/Users/x") == "'/opt/o'\\''neil'")
    }

    @Test("Terminal and iTerm get a titled window; others get nothing to run")
    func launchScripts() throws {
        let terminal = try #require(SessionFocus.launchScript(
            appName: "Terminal", command: "cd ~/a && claude attach 1", title: "Say \"hi\""
        ))
        #expect(terminal.contains("do script \"cd ~/a && claude attach 1\""))
        #expect(terminal.contains("set custom title of newTab to \"Say \\\"hi\\\"\""))

        let iterm = try #require(SessionFocus.launchScript(appName: "iTerm", command: "x", title: "t"))
        #expect(iterm.contains("write text \"x\""))

        #expect(SessionFocus.launchScript(appName: "Warp", command: "x", title: "t") == nil)
    }

    @Test("AppleScript strings escape quotes and backslashes")
    func appleScriptEscaping() {
        #expect(SessionFocus.appleScriptString(#"a "b" \c"#) == #""a \"b\" \\c""#)
    }

    @Test("Quoting survives spaces and embedded quotes")
    func quoting() {
        #expect(SessionFocus.shellQuoted("plain") == "'plain'")
        #expect(SessionFocus.shellQuoted("o'neil dir") == "'o'\\''neil dir'")
        #expect(SessionFocus.shellQuoted("$(rm -rf ~)") == "'$(rm -rf ~)'")
    }

    /// Runs the generated script for real, with a stand-in for `claude`, in a
    /// directory whose name needs quoting. Proves it changes directory, calls
    /// attach with the id, and deletes itself.
    @Test("The script attaches from the session's folder and removes itself")
    func scriptRuns() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "fleet test's \(UUID())")
        let cwd = root.appending(path: "work dir")
        try FileManager.default.createDirectory(at: cwd, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let fakeClaude = root.appending(path: "claude")
        FileManager.default.createFile(atPath: fakeClaude.path,
                                       contents: Data("#!/bin/sh\necho \"$PWD|$*\"\n".utf8),
                                       attributes: [.posixPermissions: 0o755])

        let script = root.appending(path: "attach.command")
        try SessionFocus.attachScript(claude: fakeClaude, shortID: "1f2e3d4c", cwd: cwd)
            .write(to: script, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [script.path]
        // Stand in for the interactive shell it hands over to afterwards.
        process.environment = ["SHELL": "/usr/bin/true", "PATH": "/usr/bin:/bin"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()

        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(process.terminationStatus == 0)
        #expect(output.trimmingCharacters(in: .whitespacesAndNewlines)
                == "\(cwd.resolvingSymlinksInPath().path)|attach 1f2e3d4c")
        #expect(!FileManager.default.fileExists(atPath: script.path), "the script should delete itself")
    }
}
