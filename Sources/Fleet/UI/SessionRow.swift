import AppKit
import FleetKit
import SwiftUI

struct SessionRow: View {
    let session: AgentSession
    /// Whether another row follows on the same card.
    var hasDivider = false
    @State private var isHovering = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let palette = Palette(scheme)
        Button(action: { Task { await activate() } }) {
            HStack(spacing: 10) {
                icon

                HStack(spacing: 9) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.title)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.label)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        detail
                            .font(.system(size: 12))
                            .foregroundStyle(palette.secondary)
                    }
                    Spacer(minLength: 0)
                    accessory
                }
                .padding(.trailing, Metrics.inset)
                .frame(maxHeight: .infinity)
                // Starts at the text, not the icon, as system lists do.
                .overlay(alignment: .bottom) {
                    if hasDivider { palette.separator.frame(height: 1) }
                }
            }
            .padding(.leading, 11)
            .frame(height: Metrics.rowHeight)
            .background(isHovering ? palette.hover : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(helpText)
        .contextMenu {
            Button("Reveal in Finder", action: reveal)
            if let path = session.cwd?.path {
                Button("Copy Path") { copy(path) }
            }
            // For pasting into a terminal fleet cannot open a tab in itself.
            if session.isBackground, let id = session.shortID {
                Button("Copy Attach Command") { copy("claude attach \(id)") }
            }
        }
    }

    /// The app it runs in, which is how people know where to look.
    @ViewBuilder
    private var icon: some View {
        if let host = session.host {
            Image(nsImage: NSWorkspace.shared.icon(forFile: host.path))
                .resizable()
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
        } else {
            // No window of its own, so no app to show.
            GlyphView(glyph: .terminal, size: 16)
                .foregroundStyle(Palette(scheme).secondary)
                .frame(width: 30, height: 30)
                .background(Palette(scheme).hover, in: .rect(cornerRadius: 7, style: .continuous))
                .frame(width: 36, height: 36)
        }
    }

    /// Why it needs you, then which agent it is. The folder is context, so it
    /// goes last, where a tight fit cuts it off first.
    private var detail: some View {
        var text = Text("")
        // Under "Waiting over a week", saying it is blocked adds nothing.
        if session.activity != .forgotten, let status = session.statusText {
            let sentence = Text(status.prefix(1).uppercased() + status.dropFirst())
            text = isWaiting
                ? sentence.fontWeight(.medium).foregroundColor(Palette(scheme).attention)
                : sentence
            text = text + Text(" · ")
        }
        // Beside a button there is no room to name the app as well, and the
        // icon already says it.
        text = text + Text(isWaiting ? session.agentTitle : session.agentLabel)
        if !isWaiting, let folder = session.cwd?.lastPathComponent {
            text = text + Text(" · \(folder)")
        }
        return text.lineLimit(1).truncationMode(.tail)
    }

    @ViewBuilder
    private var accessory: some View {
        let palette = Palette(scheme)
        switch session.activity {
        case .waiting:
            // The whole row is the button; this says so where it matters.
            Text("Open")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 15)
                .frame(height: 28)
                .background(palette.action, in: .capsule)
        case .working:
            Spinner().foregroundStyle(palette.secondary)
        case .idle, .unknown, .forgotten:
            HStack(spacing: 7) {
                Text(session.ageLabel)
                    .font(.system(size: 13))
                    .monospacedDigit()
                GlyphView(glyph: .chevronRight, size: 15, strokeWidth: 2.6)
            }
            .foregroundStyle(palette.secondary)
        }
    }

    private var isWaiting: Bool { session.activity == .waiting }
    private var isBackground: Bool { session.isBackground || (session.pid == nil && session.host == nil) }

    private var helpText: String {
        let action = isBackground
            ? "Background agent: it has no window of its own. Click to open it in a terminal."
            : session.hostName.map { "Go to this session in \($0)" } ?? "Go to this session"
        return session.displayPath.isEmpty ? action : "\(session.displayPath)\n\(action)"
    }

    /// Jump to wherever the agent actually lives: its tab, its editor window,
    /// or for a background session, a new terminal attached to it.
    @MainActor
    private func activate() async {
        let session = session
        // Walking the process tree shells out a few times; keep it off the
        // main thread so the click never stutters.
        let (location, attachedAt) = await Task.detached {
            (
                session.pid.map { ProcessTree.location(forPID: $0) },
                // A background agent may already be open in a terminal.
                session.shortID
                    .flatMap { SessionFocus.attachedPID(forShortID: $0) }
                    .map { ProcessTree.location(forPID: $0) }
            )
        }.value
        let plan = SessionFocus.plan(for: session, location: location, attachedAt: attachedAt)
        // The menu closes by itself only when another app comes forward. If the
        // agent's app is already in front, it would stay open and keep the keyboard.
        dismiss()
        if await SessionFocus.perform(plan) == .noTarget {
            reveal()
        }
    }

    private func reveal() {
        guard let cwd = session.cwd else { return }
        NSWorkspace.shared.activateFileViewerSelecting([cwd])
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
