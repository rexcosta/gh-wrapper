import Foundation
import Testing
@testable import GHWrapper

@Suite struct GitHubSettingsTests {
    @Test func theDefaultsAreTodaysLimits() {
        let defaults = GitHub.Settings.defaults
        #expect(defaults == GitHub.Settings())
        #expect(!defaults.usesTerminal)
        #expect([defaults.timeout, defaults.graphqlTimeout, defaults.cloneTimeout, defaults.loginTimeout] == [30, 120, 600, 960])
    }

    @Test func eachKindOfCallGetsItsLimitFromTheSettings() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data(#"{"data": {}}"#.utf8)) }
        let settings = GitHub.Settings(timeout: 1, graphqlTimeout: 2, cloneTimeout: 3, loginTimeout: 4)
        let github = GitHub(cli: GitHubCLI(runner: gh, locateGH: { "/bin/gh" }, settings: settings))
        _ = try await github.cli.run(["api", "user"])
        try await github.cli.rest(.get, "user")
        let _: [String: Int] = try await github.cli.graphql("query { viewer { login } }")
        try await github.account.setUpGit()
        try await github.repositories.clone("o/r", to: URL(filePath: "/tmp/r"))
        try await github.account.logIn { _ in }
        #expect(gh.calls.map(\.timeout) == [1, 1, 2, 1, 3, 4])
    }

    @Test func aLimitPassedToACallWinsOverTheSettings() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data(#"{"data": {}}"#.utf8)) }
        let cli = GitHubCLI(runner: gh, locateGH: { "/bin/gh" }, settings: GitHub.Settings(timeout: 1, graphqlTimeout: 2))
        _ = try await cli.run(["api", "user"], timeout: 7)
        try await cli.rest(.get, "user", timeout: 8)
        let _: [String: [String: Int]] = try await cli.rest(.get, "user", timeout: 9)  // the one that decodes
        let _: [String: Int] = try await cli.graphql("query { viewer { login } }", timeout: 10)
        #expect(gh.calls.map(\.timeout) == [7, 8, 9, 10])
    }

    @Test func theCLIKeepsItsSettingsAndARunnerOfYourOwn() throws {
        let settings = GitHub.Settings(usesTerminal: true, cloneTimeout: 1800)
        #expect(GitHub(settings: settings).cli.settings == settings)
        #expect(GitHubCLI(settings: settings).settings == settings)
        let gh = StubGH()
        let cli = GitHubCLI(runner: gh, locateGH: { "/bin/gh" }, settings: settings)
        #expect(cli.settings == settings)
        #expect(try #require(cli.runner as? StubGH) === gh)
        #expect(StubGH().cli.settings == .defaults)
    }

    @Test func aTimeUnderOneSecondInTheSettingsIsOneSecond() {
        var settings = GitHub.Settings(timeout: 0, graphqlTimeout: -5, cloneTimeout: .nan, loginTimeout: 0.5)
        #expect([settings.timeout, settings.graphqlTimeout, settings.cloneTimeout, settings.loginTimeout] == [1, 1, 1, 1])
        settings.timeout = -.infinity
        settings.graphqlTimeout = 0.2
        settings.cloneTimeout = .nan
        settings.loginTimeout = 0
        #expect([settings.timeout, settings.graphqlTimeout, settings.cloneTimeout, settings.loginTimeout] == [1, 1, 1, 1])
        settings.cloneTimeout = .infinity
        settings.loginTimeout = 1.5
        #expect([settings.cloneTimeout, settings.loginTimeout] == [.infinity, 1.5])
    }

    @Test func aTimeUnderOneSecondForOneCallIsOneSecond() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data(#"{"data": {}}"#.utf8)) }
        _ = try await gh.cli.run(["api", "user"], timeout: 0)
        try await gh.cli.rest(.get, "user", timeout: -1)
        let _: [String: Int] = try await gh.cli.graphql("query { viewer { login } }", timeout: .nan)
        #expect(gh.calls.map(\.timeout) == [1, 1, 1])
    }
}
