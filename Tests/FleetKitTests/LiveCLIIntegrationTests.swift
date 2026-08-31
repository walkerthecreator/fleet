import Foundation
import Testing
@testable import FleetKit

/// Exercises the real `claude agents --json` contract — the assumption the whole
/// app rests on. Skipped when the CLI is not installed, so CI on another machine
/// does not fail for the wrong reason.
@Suite("Live CLI contract")
struct LiveCLIIntegrationTests {

    @Test("The installed claude CLI still returns a decodable session list")
    func liveCLIStillMatchesOurDecoder() async throws {
        let executable = try #require(
            ClaudeCollector.resolveExecutable(),
            "claude CLI not found — skipping live contract check"
        )

        let sessions = try await ClaudeCollector(executable: executable).collect()

        // This test is running inside a Claude Code session, so at minimum that
        // session must show up. An empty list here means the contract broke.
        #expect(!sessions.isEmpty)
        for session in sessions {
            #expect(!session.title.isEmpty)
            #expect(session.pid != nil || session.shortID != nil)
        }
    }
}
