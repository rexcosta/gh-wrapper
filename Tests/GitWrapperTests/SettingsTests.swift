import CommandRunning
import Foundation
import Testing
@testable import GitWrapper

@Suite struct GitSettingsTests {
    @Test func theDefaultsAreTodaysLimits() {
        let defaults = Git.Settings.defaults
        #expect(defaults == Git.Settings())
        #expect(!defaults.usesTerminal)
        #expect([defaults.timeout, defaults.longTimeout] == [30, 600])
    }

    @Test func quickCommandsGetTheTimeoutAndSlowOnesTheLongTimeout() async throws {
        let runner = StubRunner()
        runner.answer = { CommandResult(exitCode: 0, stdout: Data("main\n".utf8)) }
        let client = GitCommandLine(runner: runner, locateGit: { "/usr/bin/git" }, settings: Git.Settings(timeout: 1, longTimeout: 2))
        let folder = URL(filePath: "/tmp/r")
        _ = try await client.status(at: folder)                // 1
        _ = try await client.branches(at: folder)              // 1
        try await client.stage(["a.txt"], at: folder)          // top folder 1, add 1
        _ = try await client.currentBranch(at: folder)         // 1
        try await client.checkout(branch: "main", at: folder)  // check-ref-format 1, switch 2
        try await client.commit(message: "m", at: folder)      // 2
        try await client.fetch(at: folder)                     // SSH setting 1, fetch 2
        try await client.pull(at: folder)                      // SSH setting 1, pull 2
        try await client.push(at: folder)                      // branch 1, upstream 1, SSH setting 1, push 2
        #expect(runner.calls.map(\.timeout) == [1, 1, 1, 1, 1, 1, 2, 2, 1, 2, 1, 2, 1, 1, 1, 2])
    }

    @Test func theClientKeepsItsSettings() throws {
        let settings = Git.Settings(usesTerminal: true, longTimeout: 1200)
        #expect(try #require(Git.client(settings: settings) as? GitCommandLine).settings == settings)
        #expect(StubRunner().client.settings == .defaults)
    }

    @Test func aTimeUnderOneSecondInTheSettingsIsOneSecond() {
        var settings = Git.Settings(timeout: 0, longTimeout: .nan)
        #expect([settings.timeout, settings.longTimeout] == [1, 1])
        settings.timeout = 0.5
        settings.longTimeout = -1
        #expect([settings.timeout, settings.longTimeout] == [1, 1])
        settings.longTimeout = .infinity
        #expect(settings.longTimeout == .infinity)
    }
}
