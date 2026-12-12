import Foundation
import Testing
@testable import GHWrapper

@Suite struct IssuesTests {
    private let repository: Forge.RepositoryID = "swiftlang/swift-subprocess"

    @Test func anIssueIsReadFromGitHubsAnswer() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("issue") }
        let issue = try await gh.github.issues.get(392, in: repository)
        #expect(issue == Forge.Issue(
            repository: "swiftlang/swift-subprocess", number: 392,
            title: #"run traps with "FileDescriptor was not closed" when pipe creation fails (e.g. EMFILE)"#,
            body: "Steps to reproduce the crash.", state: .open, author: "octocat", labels: ["bug", "help wanted"], assignees: ["octocat"],
            url: URL(string: "https://github.com/swiftlang/swift-subprocess/issues/392")!,
            createdAt: try Date("2026-11-16T15:21:57Z", strategy: .iso8601), updatedAt: try Date("2026-12-05T01:00:45Z", strategy: .iso8601)
        ))
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/issues/392")])
    }

    @Test func aPullRequestIsNotAnIssue() async {
        let gh = StubGH()
        gh.answer = {
            .json(#"""
                {"number": 406, "title": "Fix", "state": "open", "user": null, "labels": [], "assignees": [], "body": null,
                 "created_at": "2026-12-01T00:00:00Z", "updated_at": "2026-12-01T00:00:00Z",
                 "html_url": "https://github.com/swiftlang/swift-subprocess/pull/406",
                 "repository_url": "https://api.github.com/repos/swiftlang/swift-subprocess",
                 "pull_request": {"url": "https://api.github.com/repos/swiftlang/swift-subprocess/pulls/406"}}
                """#)
        }
        await #expect(throws: Forge.Error.notFound) { try await gh.github.issues.get(406, in: repository) }
    }

    @Test func listsLeaveOutPullRequestsAndReadTheRest() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("issues") }   // a pull request (406), then issues 392 and 385
        let issues = try await gh.github.issues.list(in: repository, state: .all)
        #expect(issues.map(\.number) == [392, 385])
        #expect(issues.map(\.state) == [.open, .closed])
        #expect(issues.map(\.author) == ["octocat", nil])   // 385's author is GitHub's "ghost": a deleted account
        #expect(issues.map(\.body) == ["Steps to reproduce the crash.", nil])
        #expect(issues.allSatisfy { $0.repository == repository })
    }

    // GitHub's issue list has pull requests too, which are dropped: lists ask for full pages.
    @Test(arguments: [(Forge.IssueState.open, "open"), (.closed, "closed"), (.all, "all")])
    func eachStateAsksForItsList(state: Forge.IssueState, asked: String) async throws {
        let gh = StubGH()
        gh.answer = { .json("[]") }
        _ = try await gh.github.issues.list(in: repository, state: state)
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/issues", ["-f", "state=\(asked)", "-F", "per_page=100", "-F", "page=1"])])
    }

    @Test func theDefaultsAreOpenIssuesAndALimitOf30() async throws {
        let issue = try JSONSerialization.jsonObject(with: fixture("issue"))
        let page = try JSONSerialization.data(withJSONObject: Array(repeating: issue, count: 100))
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: page) }
        #expect(try await gh.github.issues.list(in: repository).count == 30)
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/issues", ["-f", "state=open", "-F", "per_page=100", "-F", "page=1"])])
    }

    @Test func creatingSendsLabelsAndAssigneesOneByOne() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("issue") }
        let created = try await gh.github.issues.create(in: repository, title: "123", body: "@notes.md", labels: ["bug", "a=b"], assignees: ["octocat"])
        #expect(created.number == 392)
        #expect(gh.calls == [.rest("POST", "repos/swiftlang/swift-subprocess/issues", [
            "-f", "title=123", "-f", "body=@notes.md", "-f", "labels[]=bug", "-f", "labels[]=a=b", "-f", "assignees[]=octocat",
        ])])
    }

    @Test func anIssueWithOnlyATitleSendsOnlyItsTitle() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("issue") }
        _ = try await gh.github.issues.create(in: repository, title: "Crash", body: nil, labels: [], assignees: [])
        #expect(gh.calls == [.rest("POST", "repos/swiftlang/swift-subprocess/issues", ["-f", "title=Crash"])])
    }

    @Test func closingSetsTheStateToClosed() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("issue") }
        try await gh.github.issues.close(392, in: repository)
        #expect(gh.calls == [.rest("PATCH", "repos/swiftlang/swift-subprocess/issues/392", ["-f", "state=closed"])])
    }

    @Test func aCommentGoesToTheIssuesComments() async throws {
        let gh = StubGH()
        gh.answer = { .json(#"{"id": 1}"#) }
        try await gh.github.issues.addComment(to: 392, in: repository, body: "@octocat true")
        #expect(gh.calls == [.rest("POST", "repos/swiftlang/swift-subprocess/issues/392/comments", ["-f", "body=@octocat true"])])
    }
}
