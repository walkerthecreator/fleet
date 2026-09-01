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
