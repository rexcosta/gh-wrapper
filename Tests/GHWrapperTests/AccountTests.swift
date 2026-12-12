import Foundation
import Testing
@testable import GHWrapper

@Suite struct AccountTests {
    @Test func theCurrentUserIsReadFromGitHubsAnswer() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("user") }
        #expect(try await gh.github.account.currentUser() == Forge.User(login: "octocat", name: "The Octocat", email: nil))
        #expect(gh.calls == [.rest("GET", "user")])
    }

    @Test(arguments: [(CommandResult.fixture("user"), true), (CommandResult(exitCode: 4), false)])
    func anAccountIsAuthenticatedUntilGHHasNoLogin(result: CommandResult, authenticated: Bool) async throws {
        let gh = StubGH()
        gh.answer = { result }
        #expect(try await gh.github.account.isAuthenticated() == authenticated)
    }

    @Test func anotherFailureIsNotALogout() async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 1, stderr: "gh: Server Error (HTTP 500)\n") }
        await #expect(throws: Forge.Error.failed("Server Error (HTTP 500)")) { try await gh.github.account.isAuthenticated() }
    }

    @Test func isInstalledLooksForGH() {
        #expect(StubGH().github.account.isInstalled)
        #expect(!GitHub(cli: GitHubCLI(runner: StubGH(), locateGH: { nil })).account.isInstalled)
    }

    @Test func loggingInGoesThroughGHsBrowserLogin() async throws {
        let gh = StubGH()
        gh.errorLines = ["! First copy your one-time code: AB12-CD34", "Open this URL to continue in your web browser: https://github.com/login/device"]
        let codes = Received<Forge.LoginCode>()
        try await gh.github.account.logIn { codes.add($0) }
        #expect(codes.values == [Forge.LoginCode(code: "AB12-CD34", url: URL(string: "https://github.com/login/device")!)])
        #expect(gh.calls == [StubGH.Call(executable: "/bin/gh", arguments: ["auth", "login", "--web"], timeout: 960)])
    }

    @Test func loggingOutLogsOutTheAccountInUse() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("user") }
        try await gh.github.account.logOut()
        #expect(gh.calls == [
            .rest("GET", "user"),
            StubGH.Call(executable: "/bin/gh", arguments: ["auth", "logout", "--hostname", "github.com", "--user", "octocat"], timeout: 30),
        ])
    }

    @Test func loggingOutWithoutALoginDoesNothing() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 4) }
        try await gh.github.account.logOut()
        #expect(gh.calls == [.rest("GET", "user")])
    }

    @Test func settingUpGitMakesGHGitsHelperForGitHub() async throws {
        let gh = StubGH()
        try await gh.github.account.setUpGit()
        #expect(gh.calls == [StubGH.Call(executable: "/bin/gh", arguments: ["auth", "setup-git", "--hostname", "github.com"], timeout: 30)])
    }

    @Test func settingUpGitWhileLoggedOutIsLoggedOut() async {
        let gh = StubGH()
        gh.answer = {
            CommandResult(exitCode: 1, stderr: "You are not logged into the GitHub host \"github.com\". Run gh auth login -h github.com to authenticate or provide `--force`\n")
        }
        await #expect(throws: Forge.Error.loggedOut) { try await gh.github.account.setUpGit() }
    }
}
