import Darwin
import Foundation

/// The last known state of every hooked session, one small file each.
///
/// Files rather than a socket: hooks still land while fleet is closed, nothing
/// listens on a port, and the app can watch the folder the way it already
/// watches Claude's.
struct HookStore {

    struct Record: Codable, Equatable {
        enum Status: String, Codable { case working, waiting, idle }

        var provider: String
        var sessionID: String
        var pid: pid_t
        var processStartedAt: Double
        var cwd: String?
        var title: String?
        var titleIsPrompt: Bool
        var status: Status
        var detail: String?
        var startedAt: Date
        var updatedAt: Date
    }

    let paths: HookPaths

    /// Applies one event. Writes only when something visible changed, so a busy
    /// agent running tool after tool does not make the app refresh each time.
    func apply(
        _ event: HookEvent, provider: AgentSession.Provider, process: LiveProcess, now: Date = Date()
    ) throws {
        try prepare()
        // Agents run hooks concurrently; without this, two could read the same
        // old record and the later write would undo the earlier one.
        let lock = open(paths.lock.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }

        let file = file(provider: provider, sessionID: event.sessionID)
        let old = read(file)
        if event.change == .ended {
            if old != nil { try FileManager.default.removeItem(at: file) }
            return
        }
        if event.change == .renamed, old == nil { return }

        var new = old ?? Record(
            provider: provider.rawValue, sessionID: event.sessionID,
            pid: process.pid, processStartedAt: process.startedAt,
            titleIsPrompt: true, status: .idle, startedAt: now, updatedAt: now
        )
        new.pid = process.pid
        new.processStartedAt = process.startedAt
        new.cwd = event.cwd ?? new.cwd
        if let title = event.title.flatMap(Self.label) {
            new.title = title
            new.titleIsPrompt = false
        } else if new.title == nil {
            new.title = event.prompt.flatMap(Self.label)
        }
        switch event.change {
        case .started, .idle: (new.status, new.detail) = (.idle, nil)
        case .working: (new.status, new.detail) = (.working, nil)
        case .waiting(let why): (new.status, new.detail) = (.waiting, Self.label(why))
        case .renamed, .ended: break
        }

        guard new != old else { return }
        new.updatedAt = now
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        // Atomic, so the app never reads half a record.
        try encoder.encode(new).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Every session of one provider whose process is still running. Agents that
    /// crash or are killed never say goodbye, so their records are cleared here.
    func liveRecords(
        of provider: AgentSession.Provider, now: Date = Date(),
        process: (pid_t) -> LiveProcess? = { LiveProcess(pid: $0) }
    ) throws -> [Record] {
        guard FileManager.default.fileExists(atPath: paths.sessions.path) else { return [] }
        return try FileManager.default
            .contentsOfDirectory(at: paths.sessions, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(provider.rawValue + "-") && $0.pathExtension == "json" }
            .compactMap { file in
                guard let record = read(file), record.provider == provider.rawValue else { return nil }
                guard let running = process(record.pid),
                      abs(running.startedAt - record.processStartedAt) < 0.001 else {
                    try? FileManager.default.removeItem(at: file)
                    return nil
                }
                // A shared server outlives the conversations it hosts and may
                // never report them closed. A terminal closes with its agent.
                if !running.hasTerminal, record.status == .idle,
                   now.timeIntervalSince(record.updatedAt) > Self.serverIdleLimit { return nil }
                return record
            }
    }

    static let serverIdleLimit: TimeInterval = 3_600

    /// Creates the folders, private to this user: titles can quote a prompt.
    func prepare() throws {
        for folder in [paths.root, paths.sessions] {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        }
    }

    private func read(_ file: URL) -> Record? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(Record.self, from: data)
    }

    /// Session ids come from another program, so they never reach the
    /// filesystem unfiltered.
    func file(provider: AgentSession.Provider, sessionID: String) -> URL {
        let safe = String(sessionID.prefix(120).map {
            $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? $0 : "_"
        })
        return paths.sessions.appending(path: "\(provider.rawValue)-\(safe).json")
    }

    /// The first line with anything on it, short enough for a row.
    static func label(_ text: String) -> String? {
        guard let line = text.split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { !$0.isEmpty }) else { return nil }
        return line.count > 60 ? line.prefix(59).trimmingCharacters(in: .whitespaces) + "…" : line
    }
}
