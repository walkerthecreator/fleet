import AppKit
import FleetKit
import SwiftUI

struct SessionListView: View {
    let store: SessionStore
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginItemError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            if store.sessions.isEmpty {
                emptyState
            } else if store.sessions.count > scrollThreshold {
                ScrollView { rows }.frame(maxHeight: 380)
            } else {
                // Short lists get no scroll chrome. This also keeps the view
                // renderable by ImageRenderer, which `fleet --preview` needs.
                rows
            }

            // Shown alongside the last good list rather than replacing it: a
            // transient CLI failure should not look like "nothing is running".
            // A collector failure outranks a login-item complaint.
            if let error = store.lastError ?? loginItemError {
                Divider().padding(.vertical, 4)
                HStack(alignment: .top, spacing: 5) {
                    GlyphView(glyph: .triangleAlert, size: 11)
                    Text(error)
                }
                .font(.system(size: 10))
                .foregroundStyle(.orange)
                .lineLimit(2)
                .padding(.horizontal, 12)
            }

            Divider().padding(.vertical, 4)
            footer
        }
        .padding(.vertical, 8)
        .frame(width: 344)
    }

    /// Above this many rows the list scrolls instead of growing.
    private let scrollThreshold = 8

    private var rows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(store.sessions) { SessionRow(session: $0) }
        }
        .padding(.horizontal, 6)
    }

    private var header: some View {
        HStack {
            Text("fleet").font(.system(size: 12, weight: .semibold))
            Spacer()
            Text(summary)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var summary: String {
        if store.sessions.isEmpty {
            if store.lastError != nil { return "Unavailable" }
            if store.lastUpdated == nil { return "Loading…" }
        }
        let waiting = store.sessions.waitingCount
        let working = store.sessions.workingCount
        var parts: [String] = []
        if waiting > 0 { parts.append("\(waiting) waiting") }
        if working > 0 { parts.append("\(working) working") }
        if parts.isEmpty { parts.append("\(store.sessions.count) idle") }
        return parts.joined(separator: " · ")
    }

    private var emptyState: some View {
        Text(emptyStateText)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 18)
    }

    private var emptyStateText: String {
        if store.lastError != nil { return "Unable to load sessions" }
        if store.lastUpdated == nil { return "Loading sessions…" }
        return "No agents running"
    }

    /// One compact row. Launch-at-login is set-once configuration, so it lives
    /// behind the gear rather than taking a full row beside the actions you
    /// actually reach for.
    private var footer: some View {
        HStack(spacing: 10) {
            Button(action: { store.refresh() }) {
                HStack(spacing: 5) {
                    GlyphView(glyph: .refreshCw, size: 11)
                    Text("Refresh")
                }
                .contentShape(.rect)
            }

            Spacer()

            Menu {
                // Inside a menu this draws as a native checked item, which
                // sidesteps the AppKit checkbox that looked out of place in the
                // panel itself.
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
            } label: {
                GlyphView(glyph: .settings, size: 13)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Settings")

            Button("Quit") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.plain)
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
            launchAtLogin = enabled
            loginItemError = nil
        } catch {
            // Leave it unchanged, so the menu never claims something untrue.
            loginItemError = "Move fleet to /Applications to launch at login"
        }
    }
}
