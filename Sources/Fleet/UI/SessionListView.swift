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
            if let error = store.lastError {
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

    private func toggleLaunchAtLogin() {
        let enabled = !launchAtLogin
        do {
            try LoginItem.setEnabled(enabled)
            launchAtLogin = enabled
            loginItemError = nil
        } catch {
            // Leave the box unchecked, so it never claims something untrue.
            loginItemError = "Move fleet to /Applications first"
        }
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
        let waiting = store.sessions.waitingCount
        let working = store.sessions.workingCount
        var parts: [String] = []
        if waiting > 0 { parts.append("\(waiting) waiting") }
        if working > 0 { parts.append("\(working) working") }
        if parts.isEmpty { parts.append("\(store.sessions.count) idle") }
        return parts.joined(separator: " · ")
    }

    private var emptyState: some View {
        Text("No agents running")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 18)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 7) {
            // `.buttonStyle(.plain)` must not reach this Toggle — applied to a
            // checkbox it renders as a "prohibited" badge instead of a box.
            // Drawn as a glyph rather than an AppKit checkbox: it matches
            // the rest of the UI, and AppKit-backed controls render as a
            // placeholder badge under ImageRenderer, which would make
            // `fleet --preview` lie about the footer.
            Button(action: toggleLaunchAtLogin) {
                HStack(spacing: 6) {
                    GlyphView(glyph: launchAtLogin ? .squareCheck : .square, size: 13)
                        .foregroundStyle(launchAtLogin ? Color.accentColor : .secondary)
                    Text("Launch at login")
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            if let loginItemError {
                Text(loginItemError)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }

            HStack(spacing: 12) {
                Button("Refresh") { store.refresh() }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
    }
}
