import Foundation

/// Where fleet keeps its hook files, and where each agent keeps its config.
///
/// Everything hangs off one value so tests, and a throwaway `HOME`, can point
/// the whole system somewhere harmless.
public struct HookPaths: Sendable {
    public let home: URL
    /// `~/.fleet`. No spaces in the path on purpose: it ends up inside shell
    /// commands in other tools' config files.
    public let root: URL
    private let environment: [String: String]

    public init(home: URL, environment: [String: String] = [:]) {
        self.home = home
        self.environment = environment
        root = Self.directory(environment["FLEET_HOME"]) ?? home.appending(path: ".fleet")
    }

    public static var current: HookPaths {
        let environment = ProcessInfo.processInfo.environment
        return HookPaths(
            home: directory(environment["HOME"]) ?? FileManager.default.homeDirectoryForCurrentUser,
            environment: environment
        )
    }

    public var sessions: URL { root.appending(path: "sessions") }
    var lock: URL { root.appending(path: "lock") }
    /// The one command every agent is told to run.
    var shim: URL { root.appending(path: "bin/fleet-hook") }

    // Each agent's own override is honoured where it documents one.
    var codex: URL { Self.directory(environment["CODEX_HOME"]) ?? home.appending(path: ".codex") }
    var gemini: URL { home.appending(path: ".gemini") }
    var openCode: URL {
        (Self.directory(environment["XDG_CONFIG_HOME"]) ?? home.appending(path: ".config"))
            .appending(path: "opencode")
    }
    var pi: URL { Self.directory(environment["PI_CODING_AGENT_DIR"]) ?? home.appending(path: ".pi/agent") }

    private static func directory(_ path: String?) -> URL? {
        guard let path, path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path)
    }
}
