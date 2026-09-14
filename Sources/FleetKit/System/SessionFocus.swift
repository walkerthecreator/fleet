import AppKit
import Foundation

/// Brings a session's terminal to the front.
///
/// For terminals with a scriptable session model — iTerm2 and Terminal.app — the
/// exact tab is selected by matching its `tty` against the one the agent process
/// is attached to. Everything else falls back to activating the application,
/// which is still better than hunting for the right window.
public enum SessionFocus {

    public enum Outcome: Sendable, Equatable {
        /// Landed on the exact tab.
        case focusedTab(app: String)
        /// Brought the app forward, but could not pick the tab.
        case activatedApp(String)
        /// Nothing to focus — a background session, or no owning app found.
        case noTarget
        case failed(String)
    }

    @MainActor
    @discardableResult
    public static func focus(_ location: SessionLocation) -> Outcome {
        guard let bundle = location.appBundle, let appName = location.appName else {
            return .noTarget
        }

        if let tty = location.tty, let script = script(appName: appName, tty: tty) {
            switch runAppleScript(script) {
            case .matched:
                return .focusedTab(app: appName)
            case .notFound:
                activate(bundle)
                return .activatedApp(appName)
            case .failed(let error):
                // Automation may be denied, or the tab may have closed. Falling
                // back to activation still gets the user most of the way there.
                activate(bundle)
                return .failed(error)
            }
        }

        activate(bundle)
        return .activatedApp(appName)
    }

    /// Whether this location can be driven down to the exact tab, as opposed
    /// to only bringing its application forward.
    public static func canFocusTab(_ location: SessionLocation) -> Bool {
        guard let tty = location.tty, let appName = location.appName else { return false }
        return script(appName: appName, tty: tty) != nil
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
