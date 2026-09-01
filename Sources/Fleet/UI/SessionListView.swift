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
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(store.sessions) { SessionRow(session: $0) }
                    }
                    .padding(.horizontal, 4)
                }
                .frame(maxHeight: 360)
            }

            // Shown alongside the last good list rather than replacing it: a
            // transient CLI failure should not look like "nothing is running".
            if let error = store.lastError {
                Divider().padding(.vertical, 4)
                HStack(alignment: .top, spacing: 5) {
                    LucideIconView(icon: .triangleAlert, size: 11)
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
        .frame(width: 320)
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
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Launch at login", isOn: $launchAtLogin)
                .toggleStyle(.checkbox)
                .onChange(of: launchAtLogin) { _, enabled in
                    do {
                        try LoginItem.setEnabled(enabled)
                        loginItemError = nil
                    } catch {
                        // Revert, so the checkbox never claims something untrue.
                        launchAtLogin = !enabled
                        loginItemError = "Needs to be in /Applications first"
                    }
                }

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
        }
        .buttonStyle(.plain)
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
    }
}
