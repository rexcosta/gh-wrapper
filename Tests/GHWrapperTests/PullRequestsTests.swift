import Foundation
import Testing
@testable import GHWrapper

@Suite struct ReadingPullRequestsTests {
    private let repository: Forge.RepositoryID = "swiftlang/swift-subprocess"

    @Test func aPullRequestIsReadFromGitHubsAnswer() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: fixture("pull-request")) }
        let pullRequest = try await gh.github.pullRequests.get(398, in: repository)
        #expect(pullRequest == Forge.PullRequest(
            repository: "swiftlang/swift-subprocess", number: 398, title: "Add typed commands",
            body: "Draft: typed commands for Subprocess.", state: .open, isDraft: true, author: "octocat",
            head: "typed-commands-pr", base: "main", url: URL(string: "https://github.com/swiftlang/swift-subprocess/pull/398")!,
            createdAt: try Date("2026-12-01T16:55:45Z", strategy: .iso8601), updatedAt: try Date("2026-12-01T19:28:39Z", strategy: .iso8601)
        ))
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/pulls/398")])
    }

    @Test func aDeletedAuthorAnEmptyBodyAndADeletedForkStillRead() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: fixture("pull-requests")) }
        let pullRequests = try await gh.github.pullRequests.list(in: repository, state: .all)
        #expect(pullRequests.map(\.number) == [398, 388, 1])
        #expect(pullRequests.map(\.state) == [.open, .closed, .merged])
        #expect(pullRequests.map(\.author) == ["octocat", nil, "octocat"])
        #expect(pullRequests.map(\.body) == ["Draft: typed commands for Subprocess.", nil, nil])
        #expect(pullRequests.map(\.head) == ["typed-commands-pr", "dependabot/github_actions/swiftlang-actions-65c5929fe3", "charles/introduce-subprocess"])
        #expect(pullRequests.allSatisfy { $0.repository == repository })   // the base's repository, not the fork's
    }

    // Closed and merged pull requests are both "closed" for GitHub: those lists drop some, so they ask for full pages.
    @Test(arguments: [
        (Forge.PullRequestState.open, "open", 30, [398]),
        (.closed, "closed", 100, [388]),
        (.merged, "closed", 100, [1]),
        (.all, "all", 30, [398, 388, 1]),
    ])
    func eachStateAsksForItsListAndKeepsOnlyThatState(state: Forge.PullRequestState, asked: String, perPage: Int, numbers: [Int]) async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: fixture("pull-requests")) }
        let pullRequests = try await gh.github.pullRequests.list(in: repository, state: state)
        #expect(pullRequests.map(\.number) == numbers)
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/pulls", ["-f", "state=\(asked)", "-F", "per_page=\(perPage)", "-F", "page=1"])])
    }

    @Test func theDefaultsAreOpenPullRequestsAndALimitOf30() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data("[]".utf8)) }
        _ = try await gh.github.pullRequests.list(in: repository)
        _ = try await gh.github.pullRequests.list(in: repository, limit: 5)
        #expect(gh.calls == [
            .rest("GET", "repos/swiftlang/swift-subprocess/pulls", ["-f", "state=open", "-F", "per_page=30", "-F", "page=1"]),
            .rest("GET", "repos/swiftlang/swift-subprocess/pulls", ["-f", "state=open", "-F", "per_page=5", "-F", "page=1"]),
        ])
    }

    @Test func droppedPullRequestsDoNotCountTowardTheLimit() async throws {
        // Every page is full: the fixture's 3 pull requests over and over, to 100. A third of them, 33, are merged.
        let pullRequests = try #require(try JSONSerialization.jsonObject(with: fixture("pull-requests")) as? [Any])
        let page = try JSONSerialization.data(withJSONObject: (0..<100).map { pullRequests[$0 % 3] })
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: page) }
        let merged = try await gh.github.pullRequests.list(in: repository, state: .merged, limit: 40)
        #expect(merged.count == 40)
        #expect(merged.allSatisfy { $0.number == 1 })
        #expect(gh.calls == (1...2).map {
            StubGH.Call.rest("GET", "repos/swiftlang/swift-subprocess/pulls", ["-f", "state=closed", "-F", "per_page=100", "-F", "page=\($0)"])
        })
    }

    @Test func namesTypedByPeopleStayInsideTheirPartOfThePath() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: fixture("pull-request")) }
        _ = try await gh.github.pullRequests.get(1, in: Forge.RepositoryID(owner: "a b", name: "c/d?e#f{g}%é"))
        #expect(gh.calls == [.rest("GET", "repos/a%20b/c%2Fd%3Fe%23f%7Bg%7D%25%C3%A9/pulls/1")])
    }

    @Test(arguments: [Forge.RepositoryID(owner: "..", name: "hello"), Forge.RepositoryID(owner: "octocat", name: "."), Forge.RepositoryID(owner: "", name: "hello")])
    func aNameThatCannotExistIsNotFoundWithoutAskingGitHub(repository: Forge.RepositoryID) async {
        let gh = StubGH()
        await #expect(throws: Forge.Error.notFound) { try await gh.github.pullRequests.get(1, in: repository) }
        #expect(gh.calls.isEmpty)
    }

    @Test(arguments: [
        (CommandResult(exitCode: 4), Forge.Error.loggedOut),
        (CommandResult(exitCode: 1, stderr: "gh: Not Found (HTTP 404)\n"), .notFound),
        (CommandResult(exitCode: 1, stderr: "gh: Server Error (HTTP 500)\n"), .failed("Server Error (HTTP 500)")),
    ])
    func eachFailureBecomesItsForgeError(result: CommandResult, expected: Forge.Error) async {
        let gh = StubGH()
        gh.answer = { result }
        await #expect(throws: expected) { try await gh.github.pullRequests.get(1, in: repository) }
    }

    @Test(arguments: [(CommandError.timedOut as any Error, Forge.Error.timedOut), (CancellationError(), .cancelled)])
    func aTimeoutOrACancelledTaskBecomesItsForgeError(thrown: any Error, expected: Forge.Error) async {
        let gh = StubGH()
        gh.answer = { throw thrown }
        await #expect(throws: expected) { try await gh.github.pullRequests.list(in: repository) }
    }

    @Test func aMacWithoutGHIsNotInstalled() async {
        let cli = GitHubCLI(runner: StubGH(), locateGH: { nil })
        await #expect(throws: Forge.Error.notInstalled) { try await GitHub(cli: cli).pullRequests.list(in: repository) }
    }

    @Test func aFailureKeepsGitHubsErrorUnderneath() async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 1, stderr: "gh: Server Error (HTTP 500)\n") }
        let error = await #expect(throws: Forge.Error.self) { try await gh.github.pullRequests.get(1, in: repository) }
        guard case .failed(_, let underlying?)? = error else { Issue.record("no error underneath"); return }
        #expect(underlying as? GitHubError == .failed("Server Error (HTTP 500)"))
    }

    @Test func anAnswerThatCannotBeReadKeepsTheDecodingErrorUnderneath() async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data(#"{"number": "seven"}"#.utf8)) }
        let error = await #expect(throws: Forge.Error.failed("GitHub sent an answer this app cannot read")) {
            try await gh.github.pullRequests.get(1, in: repository)
        }
        guard case .failed(_, let underlying?)? = error else { Issue.record("no error underneath"); return }
        #expect(underlying is DecodingError)
    }
}

@Suite struct ChangingPullRequestsTests {
    private let repository: Forge.RepositoryID = "swiftlang/swift-subprocess"

    private func answering(_ stdout: Data) -> StubGH {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: stdout) }
        return gh
    }

    @Test func creatingSendsEachValueAsTextAndDraftAsABoolean() async throws {
        let gh = answering(fixture("pull-request"))
        let created = try await gh.github.pullRequests.create(
            in: repository, title: "123", body: "@notes.md", head: "octocat:typed-commands-pr", base: "main", isDraft: true
        )
        #expect(created.number == 398)
        #expect(gh.calls == [.rest("POST", "repos/swiftlang/swift-subprocess/pulls", [
            "-f", "title=123", "-f", "head=octocat:typed-commands-pr", "-f", "base=main", "-f", "body=@notes.md", "-F", "draft=true",
        ])])
    }

    @Test func aPullRequestWithoutABodySendsNone() async throws {
        let gh = answering(fixture("pull-request"))
        _ = try await gh.github.pullRequests.create(in: repository, title: "Fix", body: nil, head: "fix", base: "main", isDraft: false)
        #expect(gh.calls == [.rest("POST", "repos/swiftlang/swift-subprocess/pulls", ["-f", "title=Fix", "-f", "head=fix", "-f", "base=main", "-F", "draft=false"])])
    }

    @Test func updatingSendsOnlyWhatChanges() async throws {
        let gh = answering(fixture("pull-request"))
        let updated = try await gh.github.pullRequests.update(398, in: repository, title: "true", body: nil, base: "release")
        _ = try await gh.github.pullRequests.update(398, in: repository, title: nil, body: "", base: nil)
        #expect(updated.number == 398)
        #expect(gh.calls == [
            .rest("PATCH", "repos/swiftlang/swift-subprocess/pulls/398", ["-f", "title=true", "-f", "base=release"]),
            .rest("PATCH", "repos/swiftlang/swift-subprocess/pulls/398", ["-f", "body="]),
        ])
    }

    @Test(arguments: [(Forge.MergeMethod.merge, "merge"), (.squash, "squash"), (.rebase, "rebase")])
    func mergingNamesItsMethod(method: Forge.MergeMethod, name: String) async throws {
        let gh = answering(Data(#"{"sha": "6dcb09b", "merged": true, "message": "Pull Request successfully merged"}"#.utf8))
        try await gh.github.pullRequests.merge(398, in: repository, method: method)
        #expect(gh.calls == [.rest("PUT", "repos/swiftlang/swift-subprocess/pulls/398/merge", ["-f", "merge_method=\(name)"])])
    }

    @Test func closingSetsTheStateToClosed() async throws {
        let gh = answering(fixture("pull-request"))
        try await gh.github.pullRequests.close(398, in: repository)
        #expect(gh.calls == [.rest("PATCH", "repos/swiftlang/swift-subprocess/pulls/398", ["-f", "state=closed"])])
    }

    @Test(arguments: [
        (Forge.ReviewEvent.approve, nil as String?, ["-f", "event=APPROVE"]),
        (.requestChanges, "Please add a test", ["-f", "event=REQUEST_CHANGES", "-f", "body=Please add a test"]),
        (.comment, "@octocat 123", ["-f", "event=COMMENT", "-f", "body=@octocat 123"]),
    ])
    func aReviewSendsItsEventAndBody(event: Forge.ReviewEvent, body: String?, fields: [String]) async throws {
        let gh = answering(Data(#"{"id": 80, "state": "APPROVED"}"#.utf8))
        try await gh.github.pullRequests.review(398, in: repository, event: event, body: body)
        #expect(gh.calls == [.rest("POST", "repos/swiftlang/swift-subprocess/pulls/398/reviews", fields)])
    }

    @Test func aRefusedPullRequestGivesGitHubsReason() async {
        let gh = StubGH()
        gh.answer = {
            CommandResult(
                exitCode: 1,
                stdout: Data(#"{"message": "Validation Failed", "errors": [{"resource": "PullRequest", "code": "custom", "message": "No commits between main and fix"}]}"#.utf8),
                stderr: "gh: Validation Failed (HTTP 422)\n"
            )
        }
        await #expect(throws: Forge.Error.failed("No commits between main and fix")) {
            try await gh.github.pullRequests.create(in: repository, title: "Fix", body: nil, head: "fix", base: "main", isDraft: false)
        }
    }
}
