import FleetKit
import SwiftUI

struct FleetApp: App {
    @State private var store: SessionStore

    init() {
        // Keep installed hooks pointing at this copy of the app. Only a real
        // bundle counts, so a stray debug build cannot take them over.
        if Bundle.main.bundleURL.pathExtension == "app", let binary = Bundle.main.executableURL {
            HookConnector.refreshShim(binary: binary)
        }

        let collectors = FleetSources.collectors()
        let hasClaude = collectors.contains { $0.source == ClaudeCollector.sourceName }
        let store = SessionStore(
            collectors: collectors,
            watching: FleetSources.watchedDirectories(),
            // With no `claude` and nothing connected, an empty list would claim
            // that nothing is running when fleet simply cannot see it.
            hasSource: { hasClaude || FleetSources.hasHostApp || HookConnector.all().contains(where: \.isConnected) }
        )
        _store = State(initialValue: store)

        // Start at launch, not when the menu is first opened — otherwise the
        // menu bar label would stay blank until someone clicked it, which is
        // exactly backwards for an at-a-glance indicator.
        store.start()
    }

    var body: some Scene {
        MenuBarExtra {
            SessionListView(store: store)
        } label: {
            MenuBarLabel(summary: FleetSummary(store: store))
        }
        .menuBarExtraStyle(.window)
    }
}
