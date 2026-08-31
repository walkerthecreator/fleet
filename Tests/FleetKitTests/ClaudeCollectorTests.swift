import Foundation
import Testing
@testable import FleetKit

private func fixture(_ name: String) throws -> Data {
    let url = try #require(
        Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
        "missing fixture \(name).json"
    )
    return try Data(contentsOf: url)
}

@Suite("ClaudeCollector decoding")
struct ClaudeCollectorDecodingTests {

    @Test("A waiting interactive session keeps the reason it is waiting")
    func waitingSessionPreservesDetail() throws {
        let sessions = try ClaudeCollector.decode(fixture("live-sessions"))
        let waiting = try #require(sessions.first { $0.activity == .waiting && !$0.isBackground })

        #expect(waiting.detail == "permission prompt")
        #expect(waiting.nativeStatus == "waiting")
        #expect(waiting.pid != nil)
        #expect(waiting.cwd != nil)
    }

    /// Background sessions report `state`, interactive ones report `status`.
    /// Two keys for one concept is the likeliest source of a silent bug here.
    @Test("A background session's `state` is read, not just `status`")
    func backgroundStateIsRead() throws {
        let sessions = try ClaudeCollector.decode(fixture("edge-cases"))
        let background = try #require(sessions.first { $0.isBackground })

        #expect(background.activity == .waiting)
        #expect(background.nativeStatus == "blocked")
        #expect(background.shortID == "cccc3333")
    }

    @Test("A session with no status still appears, as unknown")
    func missingStatusStillRenders() throws {
        let sessions = try ClaudeCollector.decode(fixture("edge-cases"))
        let session = try #require(sessions.first { $0.title == "no-status-session" })

        #expect(session.activity == .unknown)
        #expect(session.nativeStatus == nil)
    }

    @Test("An unrecognised status degrades without failing the whole array")
    func novelStatusDegrades() throws {
        let sessions = try ClaudeCollector.decode(fixture("edge-cases"))
        let session = try #require(sessions.first { $0.title == "novel-status" })

        #expect(session.activity == .unknown)
        // The vendor's own word survives even when we cannot classify it.
        #expect(session.nativeStatus == "hyperventilating")
        // Crucially, the other entries decoded too.
        #expect(sessions.count == 3)
    }

    @Test("An entry with no usable identity is dropped, not invented")
    func entryWithoutIdentityIsDropped() throws {
        let sessions = try ClaudeCollector.decode(fixture("edge-cases"))
        #expect(!sessions.contains { $0.title == "no identity at all" })
    }

    @Test("Truncated output throws rather than returning a half-list")
    func truncatedOutputThrows() throws {
        #expect(throws: (any Error).self) {
            try ClaudeCollector.decode(fixture("truncated"))
        }
    }

    @Test("An empty list is a valid answer, not an error")
    func emptyListDecodes() throws {
        #expect(try ClaudeCollector.decode(fixture("empty")).isEmpty)
    }

    @Test("Every live session decodes and carries an id and title")
    func liveFixtureDecodesFully() throws {
        let sessions = try ClaudeCollector.decode(fixture("live-sessions"))
        #expect(!sessions.isEmpty)
        for session in sessions {
            #expect(session.id.hasPrefix("claude:"))
            #expect(!session.title.isEmpty)
        }
    }

    @Test("Status vocabulary maps as expected", arguments: [
        ("busy", AgentSession.Activity.working),
        ("running", .working),
        ("waiting", .waiting),
        ("blocked", .waiting),
        ("idle", .idle),
        ("BUSY", .working),
        ("something-new", .unknown),
    ])
    func statusMapping(native: String, expected: AgentSession.Activity) {
        #expect(ClaudeCollector.activity(from: native) == expected)
    }
}

@Suite("Display ordering")
struct DisplayOrderingTests {

    /// The product promise: whatever needs a human sorts to the top.
    @Test("Waiting sessions sort above working and idle ones")
    func waitingSortsFirst() {
        let base = Date()
        let sessions: [AgentSession] = [
            .init(id: "a", provider: .claude, title: "idle", activity: .idle, startedAt: base),
            .init(id: "b", provider: .claude, title: "working", activity: .working, startedAt: base),
            .init(id: "c", provider: .claude, title: "waiting", activity: .waiting, startedAt: base),
        ]

        #expect(sessions.sortedForDisplay().map(\.title) == ["waiting", "working", "idle"])
        #expect(sessions.waitingCount == 1)
        #expect(sessions.workingCount == 1)
    }

    @Test("Within a status, the most recently started comes first")
    func newestFirstWithinStatus() {
        let now = Date()
        let sessions: [AgentSession] = [
            .init(id: "old", provider: .claude, title: "old", activity: .working,
                  startedAt: now.addingTimeInterval(-3600)),
            .init(id: "new", provider: .claude, title: "new", activity: .working, startedAt: now),
        ]
        #expect(sessions.sortedForDisplay().map(\.title) == ["new", "old"])
    }
}

@Suite("CommandRunner")
struct CommandRunnerTests {

    @Test("A missing binary surfaces a typed error rather than crashing")
    func missingBinary() async {
        let collector = ClaudeCollector(executable: URL(fileURLWithPath: "/nope/claude"))
        await #expect(throws: CommandFailure.executableNotFound("/nope/claude")) {
            try await collector.collect()
        }
    }

    @Test("A non-zero exit is reported with its stderr")
    func nonZeroExit() async throws {
        let output = try await CommandRunner.run(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "echo boom >&2; exit 3"]
        )
        #expect(output.exitCode == 3)
        #expect(output.stderr.contains("boom"))
    }

    @Test("A hung command is killed at the timeout")
    func timeout() async {
        await #expect(throws: CommandFailure.timedOut(after: 0.5)) {
            try await CommandRunner.run(
                executable: URL(fileURLWithPath: "/bin/sh"),
                arguments: ["-c", "sleep 30"],
                timeout: 0.5
            )
        }
    }
}
