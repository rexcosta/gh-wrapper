import Foundation
import Testing
@testable import GHWrapper

/// The spec: each client has a test that a cancelled task makes a call throw `cancelled`. The calls that catch an error
/// themselves (isAuthenticated, logOut, latest) are where a cancellation could get lost.
@Suite struct CancellingTests {
    @Test(arguments: [
        "account.isAuthenticated", "account.logOut", "repositories.list", "repositories.clone", "issues.list", "branches.create",
        "workflows.runs", "releases.latest", "search.issues", "notifications.markAsRead",
    ])
    func aCancelledTaskThrowsCancelled(call: String) async {
        let gh = StubGH()
        gh.answer = { throw CancellationError() }
        let github = gh.github
        let repository: Forge.RepositoryID = "octocat/hello"
        await #expect(throws: Forge.Error.cancelled) {
            switch call {
            case "account.isAuthenticated": _ = try await github.account.isAuthenticated()
            case "account.logOut": try await github.account.logOut()
            case "repositories.list": _ = try await github.repositories.list()
            case "repositories.clone": try await github.repositories.clone(repository, to: URL(filePath: "/tmp/x"))
            case "issues.list": _ = try await github.issues.list(in: repository)
            case "branches.create": try await github.branches.create("x", in: repository, from: "main")
            case "workflows.runs": _ = try await github.workflows.runs(in: repository)
            case "releases.latest": _ = try await github.releases.latest(in: repository)
            case "search.issues": _ = try await github.search.issues(matching: "crash")
            case "notifications.markAsRead": try await github.notifications.markAsRead("1")
            default: Issue.record("no such call: \(call)")
            }
        }
    }
}
