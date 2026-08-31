import SwiftUI

@main
struct FleetApp: App {
    var body: some Scene {
        MenuBarExtra {
            SkeletonView()
        } label: {
            Image(systemName: "circle.dotted")
        }
        .menuBarExtraStyle(.window)
    }
}

/// Phase 0 placeholder. Exists only to prove that a SwiftPM-built SwiftUI app
/// behaves as a bundled LSUIElement agent app; replaced in phase 2.
struct SkeletonView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("fleet").font(.headline)
            Text("Walking skeleton — no collectors yet.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            Button("Quit fleet") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 260, alignment: .leading)
    }
}
