import AppKit
import FleetKit
import SwiftUI

/// `fleet --preview out.png` renders the dropdown to an image with fixed sample
/// data, without opening a window.
///
/// Layout work otherwise needs a human to open the menu and describe what they
/// see. This closes that loop. Every state the panel can be in is drawn, in
/// both appearances, because the ones nobody opens the menu to see — the
/// failure and empty states — are the ones that quietly rot.
enum DropdownPreview {
    static func render(to path: String) {
        MainActor.assumeIsolated {
            // SwiftUI's renderer still wants an app instance behind it.
            NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
            let renderer = ImageRenderer(content: sheet)
            renderer.scale = 2

            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let data = bitmap.representation(using: .png, properties: [:]) else {
                print("could not render preview")
                return
            }
            try? data.write(to: URL(fileURLWithPath: path))
            print("wrote \(path)")
        }
    }

    /// `fleet --snapshot out.png` draws the panel as it really is right now, in
    /// a real window: scrolled to the top on the left, part-way on the right.
    /// Scrolling is the one thing `--preview` cannot show.
    @MainActor
    static func snapshot(_ sessions: [AgentSession], to path: String) {
        NSApplication.shared.setActivationPolicy(.accessory)
        let shots = [CGFloat(0), 150].compactMap { offset -> NSBitmapImageRep? in
            let host = NSHostingView(rootView: PanelChrome(store: .preview(sessions)).padding(16))
            let window = NSWindow(
                contentRect: NSRect(x: -5_000, y: 0, width: 412, height: 900),
                styleMask: .borderless, backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.close() }
            settle()
            if offset > 0, let scroll = scrollView(in: host) {
                let end = (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
                scroll.contentView.scroll(to: NSPoint(x: 0, y: min(offset, max(0, end / 2))))
                scroll.reflectScrolledClipView(scroll.contentView)
                settle()
            }
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return bitmap
        }
        let size = NSSize(width: shots.map(\.size.width).reduce(0, +), height: shots.map(\.size.height).max() ?? 0)
        let sheet = NSImage(size: size, flipped: false) { rect in
            NSColor(white: 0.84, alpha: 1).setFill()
            rect.fill()
            var x: CGFloat = 0
            for shot in shots {
                shot.draw(in: NSRect(origin: NSPoint(x: x, y: 0), size: shot.size))
                x += shot.size.width
            }
            return true
        }
        guard let tiff = sheet.tiffRepresentation,
              let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("could not render snapshot")
            return
        }
        try? data.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }

    private static func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    }

    @MainActor
    private static func scrollView(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }

    /// Light above dark. Left to right: the everyday list, a failed refresh
    /// over a stale list, then empty, unavailable and still loading.
    @MainActor
    private static var sheet: some View {
        VStack(spacing: 0) {
            ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
                HStack(alignment: .top, spacing: 28) {
                    VStack(spacing: 28) {
                        PanelChrome(store: .preview(sampleSessions))
                        // Its colours follow the real menu bar, not SwiftUI,
                        // so one appearance is all that can be drawn here.
                        if scheme == .dark { menuBarStates }
                    }
                    PanelChrome(store: .preview(
                        Array(sampleSessions.suffix(2)),
                        error: "claude: timed out after 10s"
                    ), showsForgotten: true)
                    VStack(spacing: 28) {
                        PanelChrome(store: .preview([]))
                        PanelChrome(store: .preview([], error: "No agent CLI found (looked for `claude`)"))
                        PanelChrome(store: SessionStore(collectors: []))
                    }
                }
                .padding(28)
                .background(scheme == .dark ? Color(white: 0.1) : Color(white: 0.84))
                .environment(\.colorScheme, scheme)
                .environment(\.laysOutInFull, true)
            }
        }
    }

    /// The menu bar item: needing you, busy, idle, and with nothing to show.
    @MainActor
    private static var menuBarStates: some View {
        HStack(spacing: 24) {
            ForEach([sampleSessions, Array(sampleSessions[2...4]), Array(sampleSessions[3...3]), []], id: \.count) {
                MenuBarLabel(summary: FleetSummary(sessions: $0, hasLoaded: true, hasError: false))
            }
            MenuBarLabel(summary: FleetSummary(sessions: [], hasLoaded: true, hasError: true))
        }
    }

    /// Stands in for the menu bar window's own background and corners, which
    /// the renderer does not draw.
    private struct PanelChrome: View {
        let store: SessionStore
        var showsForgotten = false

        var body: some View {
            SessionListView(store: store, showsForgotten: showsForgotten)
                .clipShape(.rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12)))
                // One shadow for the panel, not one for every card on it.
                .compositingGroup()
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        }
    }

    /// One session per state, so every visual treatment appears at once.
    private static var sampleSessions: [AgentSession] {
        let now = Date()
        return [
            AgentSession(
                id: "1", provider: .claude, pid: 9859,
                title: "checkout-total-error",
                cwd: URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path + "/projects/api"),
                activity: .waiting, detail: "permission prompt",
                startedAt: now.addingTimeInterval(-43_200), nativeStatus: "waiting",
                host: URL(fileURLWithPath: "/Applications/Herdr.app")
            ),
            AgentSession(
                id: "2", provider: .claude, shortID: "1f2e3d4c",
                title: "Move old settings page to a new layout",
                cwd: URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path + "/projects/me/web-app"),
                activity: .waiting,
                startedAt: now.addingTimeInterval(-432_000), nativeStatus: "blocked",
                isBackground: true
            ),
            AgentSession(
                id: "3", provider: .codex, pid: 33000,
                title: "docs-search-update",
                cwd: URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path + "/projects/me"),
                activity: .working,
                startedAt: now.addingTimeInterval(-1_500), nativeStatus: "working",
                host: URL(fileURLWithPath: "/Applications/T3 Code (Beta).app")
            ),
            AgentSession(
                id: "4", provider: .antigravity, pid: 5440,
                title: "ui-61",
                cwd: URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path + "/projects/ui"),
                activity: .idle,
                startedAt: now.addingTimeInterval(-46_800), nativeStatus: "idle",
                host: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
            ),
            AgentSession(
                id: "5", provider: .claude, pid: 32339,
                title: "api-f4",
                cwd: URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path + "/projects/api"),
                activity: .unknown,
                startedAt: now.addingTimeInterval(-2_580)
            ),
            AgentSession(
                id: "6", provider: .claude, shortID: "5a6b7c8d",
                title: "Nightly import job keeps failing",
                cwd: URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path + "/projects/ui"),
                activity: .forgotten,
                startedAt: now.addingTimeInterval(-8_467_200), nativeStatus: "blocked",
                isBackground: true
            ),
        ]
    }
}
