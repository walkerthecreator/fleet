import Foundation
import Testing
@testable import FleetKit

/// Exercises the real `claude agents --json` contract — the assumption the whole
/// app rests on. Opt in with FLEET_LIVE_CLI_TESTS=1; skipped when Claude is absent.
@Suite("Live CLI contract")
struct LiveCLIIntegrationTests {

    @Test("The installed claude CLI still returns a decodable session list",
          .enabled(if: ProcessInfo.processInfo.environment["FLEET_LIVE_CLI_TESTS"] == "1",
                   "Set FLEET_LIVE_CLI_TESTS=1 to run the live contract check"),
          .enabled("Requires the claude CLI") {
              guard ProcessInfo.processInfo.environment["FLEET_LIVE_CLI_TESTS"] == "1" else {
                  return false
              }
              return ClaudeCollector.resolveExecutable() != nil
          })
    func liveCLIStillMatchesOurDecoder() async throws {
        let executable = try #require(
            ClaudeCollector.resolveExecutable(),
            "claude CLI disappeared after the availability check"
        )

        let sessions = try await ClaudeCollector(executable: executable).collect()

        // An empty array is valid when no sessions are running.
        for session in sessions {
            #expect(!session.title.isEmpty)
            #expect(session.pid != nil || session.shortID != nil)
        }
    }
}
