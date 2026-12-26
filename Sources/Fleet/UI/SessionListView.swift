import AppKit
import FleetKit
import SwiftUI

struct SessionListView: View {
    let store: SessionStore
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginItemError: String?
    @State private var connectionNotice: Notice?
    /// Forgotten sessions stay folded away until asked for.
    @State private var showsForgotten: Bool
    @State private var isOnScreen = false
    @Environment(\.laysOutInFull) private var laysOutInFull
    @Environment(\.colorScheme) private var scheme

    init(store: SessionStore, showsForgotten: Bool = false) {
        self.store = store
        _showsForgotten = State(initialValue: showsForgotten)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            if let notice {
                banner(notice)
            }

            if !store.sessions.isEmpty {
                FadingScrollView(maxHeight: Metrics.maxListHeight) { sections }
            }
        }
        .frame(width: Metrics.panelWidth)
        .foregroundStyle(palette.label)
        .background(palette.background)
        .background { shortcuts }
        .background {
            // `ImageRenderer` cannot draw an AppKit view, and has no window.
            if !laysOutInFull { WindowVisibility(isVisible: $isOnScreen) }
        }
        .environment(\.isOnScreen, isOnScreen)
        // Read once: gone the next time the menu opens.
        .onDisappear { connectionNotice = nil }
    }

    private var summary: FleetSummary { FleetSummary(store: store) }
    private var palette: Palette { Palette(scheme) }

    // MARK: - Header

    /// How many are running, then whether any of them needs you.
    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.title)
                    .font(.system(size: summary.total > 0 ? 28 : 20, weight: .bold))
                    .kerning(summary.total > 0 ? -0.4 : 0)
                if let detail = headerDetail {
                    Text(inlineMarkdown: detail)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            SettingsButton(action: showSettings)
        }
        .padding(.leading, 26)
        .padding(.trailing, 16)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private var headerDetail: String? {
        // With no list to show, the error is the whole story, so it goes in
        // the header rather than a banner.
        summary.status == .unavailable ? store.lastError : summary.detail
    }

    // MARK: - Banner

    /// Something went wrong, but there is still a list worth showing. Shown
    /// alongside the last good list rather than replacing it: a transient CLI
    /// failure should not look like "nothing is running".
    private var notice: Notice? {
        // Answers something the user just did, so it comes first.
        if let connectionNotice { return connectionNotice }
        // A collector failure outranks a login-item complaint.
        if summary.status != .unavailable, let error = store.lastError {
            return Notice(title: "Couldn't refresh", detail: "\(error) — the list below may be out of date")
        }
        if let loginItemError {
            return Notice(title: "Couldn't turn on launch at login", detail: loginItemError)
        }
        return nil
    }

    private struct Notice {
        let title: String
        let detail: String
        var isProblem = true
    }

    private func banner(_ notice: Notice) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            GlyphView(glyph: notice.isProblem ? .triangleAlert : .circleCheck, size: 12)
                .foregroundStyle(notice.isProblem ? palette.attention : palette.success)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1.5 }
            VStack(alignment: .leading, spacing: 1) {
                Text(notice.title)
                    .fontWeight(.semibold)
                Text(inlineMarkdown: notice.detail)
                    .foregroundStyle(palette.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 12))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(palette.card, in: .rect(cornerRadius: Metrics.cardRadius, style: .continuous))
        .padding(.horizontal, Metrics.inset)
        .padding(.bottom, 14)
    }

    // MARK: - Sessions

    private var sections: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(store.sessions.groupedForDisplay()) { group in
                if group.activity == .forgotten {
                    forgotten(group)
                } else {
                    VStack(alignment: .leading, spacing: 7) {
                        sectionHeader(group)
                        Card { rows(group.sessions) }
                    }
                }
            }
        }
        .padding(.horizontal, Metrics.inset)
        .padding(.bottom, Metrics.inset)
    }

    private func rows(_ sessions: [AgentSession]) -> some View {
        ForEach(sessions) { session in
            SessionRow(session: session, hasDivider: session.id != sessions.last?.id)
        }
    }

    private func sectionHeader(_ group: SessionGroup) -> some View {
        HStack {
            Text(group.activity.sectionTitle)
            Spacer()
            Text("\(group.sessions.count)").monospacedDigit()
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(palette.secondary)
        .padding(.horizontal, Metrics.inset)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// One line until opened. These are out of the count, so they should not
    /// take up a screen of rows either.
    private func forgotten(_ group: SessionGroup) -> some View {
        Card {
            Button { showsForgotten.toggle() } label: {
                HStack(spacing: 7) {
                    Text(group.activity.sectionTitle)
                        .font(.system(size: 14))
                    Spacer()
                    Text("\(group.sessions.count)")
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(palette.secondary)
                    GlyphView(glyph: .chevronRight, size: 15, strokeWidth: 2.6)
                        .foregroundStyle(palette.secondary)
                        .rotationEffect(.degrees(showsForgotten ? 90 : 0))
                }
                .padding(.leading, 16)
                .padding(.trailing, Metrics.inset)
                .frame(height: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(showsForgotten ? "expanded" : "collapsed")

            if showsForgotten {
                palette.separator.frame(height: 1).padding(.leading, 16)
                rows(group.sessions)
            }
        }
    }

    // MARK: - Settings

    /// Everything that is not a session lives behind this one button.
    private struct SettingsButton: View {
        let action: () -> Void
        @State private var isHovering = false
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let palette = Palette(scheme)
            Button(action: action) {
                GlyphView(glyph: .settings, size: 16)
                    .frame(width: 34, height: 34)
                    .background(isHovering ? palette.hover : .clear, in: .circle)
                    .background(palette.card, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")
        }
    }

    private func showSettings() {
        SettingsMenu.show(
            launchAtLogin: launchAtLogin,
            refresh: refresh,
            setLaunchAtLogin: setLaunchAtLogin,
            toggleConnection: toggleConnection
        )
    }

    private func refresh() {
        connectionNotice = nil
        store.refresh()
    }

    /// The settings menu lists these keys, but they have to work without it
    /// being open.
    private var shortcuts: some View {
        ZStack {
            Button("Refresh", action: refresh).keyboardShortcut("r")
            Button("Settings", action: showSettings).keyboardShortcut(",")
            Button("Quit") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func toggleConnection(_ connector: HookConnector) {
        let name = connector.provider.displayName
        do {
            if connector.isConnected {
                try connector.disconnect()
                connectionNotice = nil
            } else if let binary = Bundle.main.executableURL {
                try connector.connect(binary: binary)
                connectionNotice = Notice(
                    title: "\(name) connected", detail: connector.nextStep, isProblem: false
                )
            }
        } catch {
            connectionNotice = Notice(title: "Couldn't change \(name)", detail: error.localizedDescription)
        }
        store.refresh()
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
            launchAtLogin = enabled
            loginItemError = nil
        } catch {
            // Leave it unchanged, so the menu never claims something untrue.
            loginItemError = "Move fleet to /Applications first"
        }
    }
}
