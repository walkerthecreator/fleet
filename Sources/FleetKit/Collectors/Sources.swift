import Foundation

/// Every place fleet looks for sessions, shared by the app and `--print` so
/// the terminal output is always what the menu would show.
public enum FleetSources {
    /// A missing `claude` contributes no collector. The hooked agents are
    /// always read: one that is not connected simply has nothing to report.
    public static func collectors(paths: HookPaths = .current) -> [any SessionCollector] {
        let claude: [any SessionCollector] = ClaudeCollector.resolveExecutable()
            .map { [ClaudeCollector(executable: $0)] } ?? []
        return claude + HookConnector.all(paths: paths).map {
            HookCollector(provider: $0.provider, paths: paths)
        } + [HerdrCollector(), T3Collector()]
    }

    /// One row per agent, however many of the sources saw it.
    public static func merge(_ sources: [String: [AgentSession]]) -> [AgentSession] {
        SessionMerger.merge(sources)
    }

    /// Whether an app that hosts agents is installed. With one, an empty list
    /// means something even when `claude` is missing and nothing is connected.
    public static var hasHostApp: Bool {
        HerdrCollector.executable != nil || T3Collector().isInstalled
    }

    /// Creates fleet's own folder if needed: a watcher cannot be set on one
    /// that does not exist yet, and an agent may be connected later.
    public static func watchedDirectories(paths: HookPaths = .current) -> [URL] {
        try? HookStore(paths: paths).prepare()
        return [
            FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/sessions"),
            paths.sessions,
        ]
    }
}
