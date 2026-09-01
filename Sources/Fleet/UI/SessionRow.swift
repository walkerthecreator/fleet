import AppKit
import FleetKit
import SwiftUI

struct SessionRow: View {
    let session: AgentSession
    @State private var isHovering = false

    var body: some View {
        Button(action: reveal) {
            HStack(alignment: .top, spacing: 8) {
                LucideIconView(icon: session.activity.icon, size: 13)
                    .foregroundStyle(iconColor)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 1) {
                    Text(session.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(session.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                Text(session.ageLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 1)
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 8)
            .contentShape(.rect)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isHovering ? Color.primary.opacity(0.08) : .clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(session.cwd.map { "Reveal \($0.path) in Finder" } ?? session.title)
    }

    private var iconColor: Color {
        switch session.activity {
        case .waiting: .orange
        case .working: .green
        case .idle: .secondary
        case .unknown: .secondary.opacity(0.5)
        }
    }

    private func reveal() {
        guard let cwd = session.cwd else { return }
        NSWorkspace.shared.activateFileViewerSelecting([cwd])
    }
}
