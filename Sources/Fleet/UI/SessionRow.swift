import AppKit
import FleetKit
import SwiftUI

struct SessionRow: View {
    let session: AgentSession
    @State private var isHovering = false

    var body: some View {
        Button(action: { Task { await activate() } }) {
            HStack(spacing: 10) {
                GlyphView(
                    glyph: session.activity.glyph,
                    size: 15,
                    animated: session.activity == .working
                )
                .foregroundStyle(accent)

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title)
                        .font(.system(size: 12.5, weight: isWaiting ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    HStack(spacing: 4) {
                        Text(session.displayPath)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.head)
                        if let status = session.statusText {
                            Text("·").foregroundStyle(.quaternary)
                            // The status is the point of the row, so it carries
                            // the state colour while the path stays quiet.
                            Text(status).foregroundStyle(accent)
                        }
                    }
                    .font(.system(size: 10.5))
                }

                Spacer(minLength: 6)

                Text(session.ageLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()

                GlyphView(glyph: .chevronRight, size: 11)
                    .foregroundStyle(.tertiary)
                    .opacity(isHovering ? 1 : 0.25)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .contentShape(.rect)
            .background(background)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(helpText)
        .contextMenu {
            Button("Reveal in Finder", action: reveal)
            if let path = session.cwd?.path {
                Button("Copy Path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(path, forType: .string)
                }
            }
        }
    }

    private var isWaiting: Bool { session.activity == .waiting }

    private var accent: Color {
        switch session.activity {
        case .waiting: .orange
        case .working: .accentColor
        case .idle: .green
        case .unknown: .secondary
        }
    }

    @ViewBuilder
    private var background: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(isHovering ? Color.primary.opacity(0.07) : .clear)
            // Blocked rows stay tinted even when not hovered, so the thing that
            // needs you is visible without reading a word.
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isWaiting ? Color.orange.opacity(0.09) : .clear)
            )
    }

    private var helpText: String {
        session.pid == nil
            ? "Background session — reveal \(session.displayPath) in Finder"
            : "Go to this session's terminal"
    }

    /// Jump to wherever the agent actually lives. Interactive sessions have a
    /// controlling terminal to focus; background ones have nowhere to go, so
    /// they fall back to showing their working directory.
    @MainActor
    private func activate() async {
        guard let pid = session.pid else {
            reveal()
            return
        }
        // Walking the process tree shells out a few times; keep it off the
        // main thread so the click never stutters.
        let location = await Task.detached { ProcessTree.location(forPID: pid) }.value
        if SessionFocus.focus(location) == .noTarget {
            reveal()
        }
    }

    private func reveal() {
        guard let cwd = session.cwd else { return }
        NSWorkspace.shared.activateFileViewerSelecting([cwd])
    }
}
