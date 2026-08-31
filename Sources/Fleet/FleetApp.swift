import FleetKit
import SwiftUI

struct FleetApp: App {
    @State private var store: SessionStore

    init() {
        // A missing CLI yields no collectors; the store surfaces that as an
        // explicit error row rather than an indefinitely empty menu.
        let collectors: [any SessionCollector] = ClaudeCollector.resolveExecutable()
            .map { [ClaudeCollector(executable: $0)] } ?? []
        let store = SessionStore(
            collectors: collectors,
            watching: FileManager.default.homeDirectoryForCurrentUser
                .appending(path: ".claude/sessions")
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
            MenuBarLabel(sessions: store.sessions, hasError: store.lastError != nil)
        }
        .menuBarExtraStyle(.window)
    }
}
