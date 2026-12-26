import AppKit
import FleetKit

/// The gear's menu, popped up as a real `NSMenu`.
///
/// SwiftUI's `Menu` is backed by an AppKit control, which `ImageRenderer`
/// cannot draw — `fleet --preview` showed a placeholder where the gear should
/// be. Opening an `NSMenu` from a plain button keeps the panel fully
/// renderable and the menu itself fully native.
@MainActor
enum SettingsMenu {
    static func show(
        launchAtLogin: Bool,
        refresh: @escaping () -> Void,
        setLaunchAtLogin: @escaping (Bool) -> Void,
        toggleConnection: @escaping (HookConnector) -> Void
    ) {
        let menu = NSMenu()
        // Otherwise AppKit re-enables every item that has an action.
        menu.autoenablesItems = false

        let version = NSMenuItem(title: "fleet \(FleetKit.version)", action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
        menu.addItem(.separator())

        menu.addItem(item("Refresh", key: "r", action: refresh))
        let login = item("Launch at Login") { setLaunchAtLogin(!launchAtLogin) }
        login.state = launchAtLogin ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Connected Agents"))
        for connector in HookConnector.all() {
            let connected = connector.isConnected
            let entry = item(connector.provider.displayName) { toggleConnection(connector) }
            entry.state = connected ? .on : .off
            entry.toolTip = connected
                ? "Remove fleet's hook from \(connector.file.path)"
                : "Add fleet's hook to \(connector.file.path)"
            // Still listed when missing, so people can see what is supported.
            if !connected, !connector.isAvailable {
                entry.title += " (not installed)"
                entry.isEnabled = false
            }
            menu.addItem(entry)
        }

        menu.addItem(.separator())
        menu.addItem(item("Quit fleet", key: "q") { NSApplication.shared.terminate(nil) })

        // Blocks until the menu closes, so the handlers below stay alive for
        // exactly as long as they can be chosen.
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private static func item(
        _ title: String, key: String = "", action: @escaping () -> Void
    ) -> NSMenuItem {
        let handler = Handler(action)
        let item = NSMenuItem(title: title, action: #selector(Handler.fire), keyEquivalent: key)
        item.target = handler
        // `target` is weak; this is what keeps the handler alive.
        item.representedObject = handler
        return item
    }

    private final class Handler: NSObject {
        let action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func fire() { action() }
    }
}
