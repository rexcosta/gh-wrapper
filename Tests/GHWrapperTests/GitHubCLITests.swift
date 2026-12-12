import Foundation
import Testing
@testable import GHWrapper

@Suite struct LocateTests {
    @Test func thePathWinsOverTheUsualFolders() {
        let installed: Set = ["/custom/bin/gh", "/opt/homebrew/bin/gh"]
        #expect(GitHubCLI.locateGH(path: "/usr/bin:/custom/bin", home: "/Users/x", isExecutable: installed.contains) == "/custom/bin/gh")
    }

    @Test(arguments: ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/opt/local/bin/gh", "/Users/x/.local/bin/gh"])
    func anAppWithoutTheShellPathStillFindsGH(installed: String) {
        #expect(GitHubCLI.locateGH(path: "/usr/bin:/bin", home: "/Users/x", isExecutable: { $0 == installed }) == installed)
    }

    @Test func noGHIsNil() {
        #expect(GitHubCLI.locateGH(path: "/usr/bin", home: "/Users/x", isExecutable: { _ in false }) == nil)
    }
}

@Suite struct RunTests {
    @Test func theCommandGoesToGHAsGiven() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data("done".utf8)) }
        let arguments = ["pr", "comment", "7", "--repo", "your-org/app-ios", "--body", "It's \"done\"\nThanks"]
        let output = try await gh.cli.run(arguments)
        #expect(String(decoding: output, as: UTF8.self) == "done")
        #expect(gh.calls == [StubGH.Call(executable: "/bin/gh", arguments: arguments, timeout: 30)])
    }

    @Test(arguments: [
        (CommandResult(exitCode: 4, stderr: "To get started with GitHub CLI, please run:  gh auth login\n"), GitHubError.loggedOut),
        (CommandResult(exitCode: 1, stderr: "gh: Bad credentials (HTTP 401)\n"), .loggedOut),
        (CommandResult(exitCode: 1, stderr: "gh: Not Found (HTTP 404)\n"), .notFound),
        (CommandResult(exitCode: 1, stderr: "gh: Something went wrong (HTTP 502)\n"), .failed("Something went wrong (HTTP 502)")),
        (CommandResult(exitCode: 1, stderr: "\nerror connecting to api.github.com\ncheck your internet connection or https://githubstatus.com\n"),
         .failed("error connecting to api.github.com")),
        (CommandResult(exitCode: 2), .failed("gh exited with code 2")),
    ])
    func eachFailureSaysWhatWentWrong(result: CommandResult, expected: GitHubError) async {
        let gh = StubGH()
        gh.answer = { result }
        await #expect(throws: expected) { try await gh.cli.run(["api", "user"]) }
    }

    @Test func aCommandThatTakesTooLongTimesOut() async {
        let gh = StubGH()
        gh.answer = { throw CommandError.timedOut }
        await #expect(throws: GitHubError.timedOut) { try await gh.cli.run(["api", "user"]) }
    }

    @Test func aCancelledCommandStaysCancelled() async {
        let gh = StubGH()
        gh.answer = { throw CancellationError() }
        await #expect(throws: CancellationError.self) { try await gh.cli.run(["api", "user"]) }
    }

    @Test func aMacWithoutGHRunsNothing() async {
        let gh = StubGH()
        let cli = GitHubCLI(runner: gh, locateGH: { nil })
        #expect(!cli.isInstalled)
        await #expect(throws: GitHubError.ghMissing) { try await cli.run(["api", "user"]) }
        #expect(gh.calls.isEmpty)
    }

    @Test func eachErrorKeepsItsText() {
        #expect(GitHubError.ghMissing.message == "The GitHub CLI (gh) is not installed")
        #expect(GitHubError.loggedOut.message == "gh is not logged in")
        #expect(GitHubError.timedOut.message == "GitHub took too long to answer")
        #expect(GitHubError.notFound.message == "GitHub has no such item, or this account can't see it")
        #expect(GitHubError.needsTerminal.message == "gh needed a terminal to ask a question")
        #expect(GitHubError.failed("Something went wrong").message == "Something went wrong")
        #expect([GitHubError.ghMissing, .loggedOut, .timedOut, .notFound, .needsTerminal, .failed("x")].map(\.isSetupProblem) == [true, true, false, false, false, false])
    }

    @Test func theLiveCLITurnsOffPromptsUpdateNoticesAndColors() {
        #expect(GitHubCLI.environment(usesTerminal: false) == ["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1", "GIT_TERMINAL_PROMPT": "0"])
    }

    @Test func withTheTerminalTheGitGHStartsMayAsk() {
        #expect(GitHubCLI.environment(usesTerminal: true) == ["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1"])
    }

    @Test func theLiveCLIDoesNotUseTheTerminalUnlessAsked() throws {
        #expect(try #require(GitHub().cli.runner as? ProcessRunner).usesTerminal == false)
        #expect(try #require(GitHubCLI().runner as? ProcessRunner).usesTerminal == false)
    }

    @Test(arguments: [false, true])
    func theLiveCLIGivesItsChoiceToEachCommand(usesTerminal: Bool) async throws {
        let runner = try #require(GitHub(settings: GitHub.Settings(usesTerminal: usesTerminal)).cli.runner as? ProcessRunner)
        #expect(runner.usesTerminal == usesTerminal)
        // What the commands get: git's questions are off without the terminal, and left as the app has them with it.
        let printed = try await runner.run("/usr/bin/env", [], timeout: 10)
        let prompts = String(decoding: printed.stdout, as: UTF8.self).split(separator: "\n").first { $0.hasPrefix("GIT_TERMINAL_PROMPT=") }
        let apps = ProcessInfo.processInfo.environment["GIT_TERMINAL_PROMPT"].map { "GIT_TERMINAL_PROMPT=\($0)" }
        #expect(prompts.map(String.init) == (usesTerminal ? apps : "GIT_TERMINAL_PROMPT=0"))
    }

    @Test(arguments: [
        "Cloning into '/tmp/x'...\n/Users/x/.githooks/post-checkout: line 2: /dev/tty: Device not configured\n",
        "Cloning into '/tmp/x'...\nfatal: could not read Username for 'https://github.com': Device not configured\n",
    ])
    func aCommandThatNeededATerminalSaysSo(stderr: String) async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 1, stderr: stderr) }
        await #expect(throws: GitHubError.needsTerminal) { try await gh.cli.run(["repo", "clone", "o/r"]) }
    }
}

@Suite struct GraphQLTests {
    private struct Viewer: Decodable, Equatable {
        var login: String
        var createdAt: Date
    }

    @Test func stringsGoWithLowerFAndNumbersWithCapitalF() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data(#"{"data": {"login": "octocat", "createdAt": "2026-10-20T11:00:00Z"}}"#.utf8)) }
        let query = "query($owner: String!, $number: Int!, $cursor: String) { viewer { login createdAt } }"
        let viewer: Viewer = try await gh.cli.graphql(query, variables: ["owner": "123", "cursor": nil], numbers: ["number": 7])
        #expect(viewer == Viewer(login: "octocat", createdAt: try Date("2026-10-20T11:00:00Z", strategy: .iso8601)))
        #expect(gh.calls == [StubGH.Call(
            executable: "/bin/gh", arguments: ["api", "graphql", "-f", "query=\(query)", "-f", "owner=123", "-F", "number=7"], timeout: 120
        )])
    }

    @Test func anAnswerThatCannotBeReadSaysSo() async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data("<html>".utf8)) }
        await #expect(throws: GitHubError.failed("GitHub sent an answer this app cannot read")) {
            let _: Viewer = try await gh.cli.graphql("query { viewer { login createdAt } }")
        }
    }
}

@Suite struct PagingTests {
    @Test func everyPageIsReadWithTheCursorOfThePageBefore() async throws {
        let pages = [
            Page(pageInfo: .init(hasNextPage: true, endCursor: "a"), nodes: [1, nil, 2]),
            Page(pageInfo: .init(hasNextPage: true, endCursor: "b"), nodes: [3]),
            Page(pageInfo: .init(hasNextPage: false, endCursor: nil), nodes: [4]),
        ]
        let cursors = Received<String?>()
        let nodes = try await StubGH().cli.allPages { cursor in
            cursors.add(cursor)
            return pages[cursors.values.count - 1]
        }
        #expect(nodes == [1, 2, 3, 4])
        #expect(cursors.values == [nil, "a", "b"])
    }

    @Test func readingStopsOnceItHasTheLimit() async throws {
        let cursors = Received<String?>()
        let nodes = try await StubGH().cli.allPages(limit: 100) { cursor in
            cursors.add(cursor)
            return Page(pageInfo: .init(hasNextPage: true, endCursor: "next"), nodes: Array(repeating: 1, count: 25))
        }
        #expect(nodes.count == 100)
        #expect(cursors.values.count == 4)
    }
}

@Suite struct LoginTests {
    private static let lines = [
        "", "! First copy your one-time code: AB12-CD34",
        "Open this URL to continue in your web browser: https://github.com/login/device",
    ]
    private let expected = LoginCode(code: "AB12-CD34", url: URL(string: "https://github.com/login/device")!)

    private func codes(_ gh: StubGH) async throws -> [LoginCode] {
        let received = Received<LoginCode>()
        try await gh.cli.logIn { received.add($0) }
        return received.values
    }

    @Test func theLoginGoesThroughTheBrowserAndShowsItsCodeOnce() async throws {
        let gh = StubGH()
        gh.errorLines = Self.lines
        #expect(try await codes(gh) == [expected])
        #expect(gh.calls == [StubGH.Call(executable: "/bin/gh", arguments: ["auth", "login", "--web"], timeout: 960)])
    }

    @Test func theCodeIsFoundWhenGHAlsoCopiesIt() async throws {
        let gh = StubGH()
        gh.errorLines = Self.lines
        gh.errorLines[1] = "! One-time code (AB12-CD34) copied to clipboard"
        #expect(try await codes(gh) == [expected])
    }

    @Test(arguments: ["http://github.com/login/device", "file:///Applications"])
    func anAddressThatIsNotSecureIsNotOffered(address: String) async throws {
        let gh = StubGH()
        gh.errorLines = Self.lines
        gh.errorLines[2] = "Open this URL to continue in your web browser: \(address)"
        #expect(try await codes(gh) == [])
    }

    @Test func aRefusedLoginGivesTheReasonAndNotTheNotices() async {
        let gh = StubGH()
        let stderr = Self.lines + ["failed to authenticate via web browser: This 'device_code' has expired.", ""]
        gh.errorLines = stderr
        gh.answer = { CommandResult(exitCode: 1, stderr: stderr.joined(separator: "\n")) }
        await #expect(throws: GitHubError.failed("This 'device_code' has expired.")) { try await codes(gh) }
    }
}
