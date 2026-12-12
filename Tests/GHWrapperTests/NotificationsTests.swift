import Foundation
import Testing
@testable import GHWrapper

@Suite struct NotificationsTests {
    @Test func notificationsAreReadFromGitHubsAnswer() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("notifications") }
        #expect(try await gh.github.notifications.list() == [
            Forge.Notification(
                id: "1", title: "Greetings", unread: true, repository: "octocat/Hello-World", kind: .issue, reason: "subscribed",
                updatedAt: try Date("2026-11-07T22:01:45Z", strategy: .iso8601)
            ),
            Forge.Notification(
                id: "2", title: "CI failed on main", unread: false, repository: "octocat/Spoon-Knife", kind: .other("CheckSuite"), reason: "ci_activity",
                updatedAt: try Date("2026-11-06T10:00:00Z", strategy: .iso8601)
            ),
        ])
        #expect(gh.calls == [.rest("GET", "notifications", ["-F", "all=false", "-F", "per_page=30", "-F", "page=1"])])
    }

    @Test func readNotificationsComeTooWhenAskedFor() async throws {
        let gh = StubGH()
        gh.answer = { .json("[]") }
        _ = try await gh.github.notifications.list(includingRead: true, limit: 5)
        #expect(gh.calls == [.rest("GET", "notifications", ["-F", "all=true", "-F", "per_page=5", "-F", "page=1"])])
    }

    @Test(arguments: [
        ("PullRequest", Forge.Notification.Kind.pullRequest), ("Issue", .issue), ("Release", .release), ("Commit", .commit),
        ("Discussion", .discussion), ("RepositoryVulnerabilityAlert", .other("RepositoryVulnerabilityAlert")),
    ])
    func eachKindIsRead(type: String, kind: Forge.Notification.Kind) async throws {
        let gh = StubGH()
        gh.answer = {
            .json(#"""
                [{"id": "9", "repository": {"name": "r", "owner": {"login": "o"}}, "subject": {"title": "t", "type": "\#(type)"},
                  "reason": "mention", "unread": true, "updated_at": "2026-11-07T22:01:45Z"}]
                """#)
        }
        #expect(try await gh.github.notifications.list().first?.kind == kind)
    }

    @Test func markingAsReadPatchesTheThread() async throws {
        let gh = StubGH()
        try await gh.github.notifications.markAsRead("1")
        #expect(gh.calls == [.rest("PATCH", "notifications/threads/1")])
    }

    @Test func aThreadIDStaysInsideItsPartOfThePath() async throws {
        let gh = StubGH()
        try await gh.github.notifications.markAsRead("1/../2")
        await #expect(throws: Forge.Error.notFound) { try await gh.github.notifications.markAsRead("..") }
        #expect(gh.calls == [.rest("PATCH", "notifications/threads/1%2F..%2F2")])
    }

    @Test func aLargeLimitReadsPagesOfFifty() async throws {
        // GitHub serves at most 50 notifications a page: a page of 50 is full, not the last one.
        let notifications = try #require(try JSONSerialization.jsonObject(with: fixture("notifications")) as? [Any])
        let page = { (count: Int) in
            CommandResult(exitCode: 0, stdout: try! JSONSerialization.data(withJSONObject: Array(repeating: notifications[0], count: count)))
        }
        let gh = StubGH()
        gh.answers = [page(50), page(50), page(20)]
        let all = try await gh.github.notifications.list(includingRead: true, limit: .max)
        #expect(all.count == 120)
        #expect(gh.calls == (1...3).map { StubGH.Call.rest("GET", "notifications", ["-F", "all=true", "-F", "per_page=50", "-F", "page=\($0)"]) })
    }
}
