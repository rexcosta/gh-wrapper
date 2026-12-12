import Foundation
import GHWrapper
import Testing

private struct Login: Decodable, Equatable {
    var login: String
}

/// An app's own stand-in for one area, as its tests would write it.
private struct FakePullRequests: Forge.PullRequestsClient {
    var pullRequest: Forge.PullRequest

    func list(in repository: Forge.RepositoryID, state: Forge.PullRequestState, limit: Int) async throws(Forge.Error) -> [Forge.PullRequest] {
        [pullRequest]
    }

    func get(_ number: Int, in repository: Forge.RepositoryID) async throws(Forge.Error) -> Forge.PullRequest {
        guard number == pullRequest.number else { throw .notFound }
        return pullRequest
    }

    func create(
        in repository: Forge.RepositoryID, title: String, body: String?, head: String, base: String, isDraft: Bool
    ) async throws(Forge.Error) -> Forge.PullRequest {
        pullRequest
    }

    func update(
        _ number: Int, in repository: Forge.RepositoryID, title: String?, body: String?, base: String?
    ) async throws(Forge.Error) -> Forge.PullRequest {
        pullRequest
    }

    func merge(_ number: Int, in repository: Forge.RepositoryID, method: Forge.MergeMethod) async throws(Forge.Error) {}

    func close(_ number: Int, in repository: Forge.RepositoryID) async throws(Forge.Error) {}

    func review(_ number: Int, in repository: Forge.RepositoryID, event: Forge.ReviewEvent, body: String?) async throws(Forge.Error) {}
}

/// Uses the package as another project would: through its public API, from the main actor.
@MainActor @Suite struct MainActorUseTests {
    @Test func aMainActorCallerReadsEveryPage() async throws {
        let gh = StubGH()
        gh.answer = {
            CommandResult(exitCode: 0, stdout: Data(#"""
                {"data": {"pageInfo": {"hasNextPage": false, "endCursor": null}, "nodes": [{"login": "octocat"}, null]}}
                """#.utf8))
        }
        let cli = gh.cli
        let logins = try await cli.allPages { cursor in
            let page: Page<Login> = try await cli.graphql("query($cursor: String) { … }", variables: ["cursor": cursor])
            return page
        }
        #expect(logins == [Login(login: "octocat")])
    }

    @Test func aMainActorCallerReadsRESTPages() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data(#"[{"login": "octocat"}, {"login": "hubot"}]"#.utf8)) }
        let cli = gh.cli
        let logins = try await cli.allRESTPages(limit: 10) { page, perPage in
            let members: [Login] = try await cli.rest(.get, "orgs/github/members", fields: [.number("per_page", perPage), .number("page", page)])
            return members
        }
        #expect(logins == [Login(login: "octocat"), Login(login: "hubot")])
    }

    @Test func anAppCanStandInForPullRequests() async throws {
        let pullRequest = Forge.PullRequest(
            repository: "octocat/hello", number: 7, title: "Fix the build", body: nil, state: .open, isDraft: false, author: "octocat",
            head: "fix", base: "main", url: URL(string: "https://github.com/octocat/hello/pull/7")!, createdAt: .now, updatedAt: .now
        )
        let client: any Forge.PullRequestsClient = FakePullRequests(pullRequest: pullRequest)
        #expect(try await client.list(in: "octocat/hello") == [pullRequest])
        await #expect(throws: Forge.Error.notFound) { try await client.get(8, in: "octocat/hello") }
    }

    /// An app's fakes make the models with their public initializers.
    @Test func anAppCanMakeEveryModel() {
        #expect(Forge.User(login: "octocat", name: nil, email: nil).login == "octocat")
        #expect(Forge.Repository(id: "octocat/hello", url: URL(string: "https://github.com/octocat/hello")!, description: nil, isPrivate: false, defaultBranch: "main").name == "hello")
        #expect(Forge.Issue(repository: "octocat/hello", number: 1, title: "Crash", body: nil, state: .open, author: nil, labels: [], assignees: [], url: URL(string: "https://github.com/octocat/hello/issues/1")!, createdAt: .now, updatedAt: .now).number == 1)
        #expect(Forge.Branch(name: "main", sha: "abc").name == "main")
        #expect(Forge.Workflow(id: 1, name: "CI", path: ".github/workflows/ci.yml").id == 1)
        #expect(Forge.WorkflowRun(id: 2, workflowID: 1, status: .queued, conclusion: nil, branch: "main", url: URL(string: "https://github.com/o/r/actions/runs/2")!, createdAt: .now).id == 2)
        #expect(Forge.Release(tag: "1.0", title: nil, url: URL(string: "https://github.com/o/r/releases/tag/1.0")!, isDraft: false, isPrerelease: false, publishedAt: nil).tag == "1.0")
        #expect(Forge.Notification(id: "1", title: "Hi", unread: true, repository: "o/r", kind: .issue, reason: "mention", updatedAt: .now).id == "1")
    }

    @Test func aMainActorCallerUsesTheFactory() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data("[]".utf8)) }
        #expect(try await GitHub(cli: gh.cli).pullRequests.list(in: "octocat/hello").isEmpty)
    }
}
