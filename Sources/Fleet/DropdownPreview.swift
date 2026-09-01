import AppKit
import FleetKit
import SwiftUI

/// `fleet --preview out.png` renders the dropdown to an image with fixed sample
/// data, without opening a window.
///
/// Layout work otherwise needs a human to open the menu and describe what they
/// see. This closes that loop.
enum DropdownPreview {
    static func render(to path: String) {
        MainActor.assumeIsolated {
            // SwiftUI's renderer still wants an app instance behind it.
            _ = NSApplication.shared
            let store = SessionStore.preview(sampleSessions)
            let renderer = ImageRenderer(content: SessionListView(store: store))
            renderer.scale = 2
            // Without an explicit proposal the inner ScrollView collapses to
            // nothing and the rows never lay out.
            renderer.proposedSize = ProposedViewSize(width: 344, height: 560)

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

    /// One session per state, so every visual treatment appears at once.
    private static var sampleSessions: [AgentSession] {
        let now = Date()
        return [
            AgentSession(
                id: "1", provider: .claude, pid: 9859,
                title: "checkout-total-error",
                cwd: URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path + "/projects/api"),
                activity: .waiting, detail: "permission prompt",
                startedAt: now.addingTimeInterval(-43_200), nativeStatus: "waiting"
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
                id: "3", provider: .claude, pid: 33000,
                title: "docs-search-update",
                cwd: URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path + "/projects/me"),
                activity: .working,
                startedAt: now.addingTimeInterval(-1_500), nativeStatus: "busy"
            ),
            AgentSession(
                id: "4", provider: .claude, pid: 5440,
                title: "ui-61",
                cwd: URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path + "/projects/ui"),
                activity: .idle,
                startedAt: now.addingTimeInterval(-46_800), nativeStatus: "idle"
            ),
            AgentSession(
                id: "5", provider: .claude, pid: 32339,
                title: "api-f4",
                cwd: URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path + "/projects/api"),
                activity: .unknown,
                startedAt: now.addingTimeInterval(-2_580)
            ),
        ]
    }
}
