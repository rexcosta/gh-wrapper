import Foundation
import Testing
@testable import GHWrapper

@Suite struct RESTTests {
    private struct Profile: Decodable, Equatable {
        var htmlUrl: URL
        var createdAt: Date
    }

    @Test func aCallSaysItsMethodAndAPIVersionAndSendsEachField() async throws {
        let gh = StubGH()
        try await gh.cli.rest(.post, "repos/octocat/hello/issues", fields: [
            .text("title", "123"), .text("body", "@notes.txt"), .text("labels[]", "bug"), .number("milestone", 2), .bool("locked", true),
        ])
        #expect(gh.calls == [.rest("POST", "repos/octocat/hello/issues", [
            "-f", "title=123", "-f", "body=@notes.txt", "-f", "labels[]=bug", "-F", "milestone=2", "-F", "locked=true",
        ])])
    }

    @Test func anAnswerIsDecodedFromSnakeCaseKeysAndISO8601Dates() async throws {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data(#"{"html_url": "https://github.com/octocat", "created_at": "2026-10-20T11:00:00Z"}"#.utf8)) }
        let profile: Profile = try await gh.cli.rest(.get, "users/octocat")
        #expect(profile == Profile(htmlUrl: URL(string: "https://github.com/octocat")!, createdAt: try Date("2026-10-20T11:00:00Z", strategy: .iso8601)))
        #expect(gh.calls == [.rest("GET", "users/octocat")])
    }

    @Test func anAnswerThatCannotBeReadSaysSo() async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: Data("<html>".utf8)) }
        await #expect(throws: GitHubError.failed("GitHub sent an answer this app cannot read")) {
            let _: Profile = try await gh.cli.rest(.get, "users/octocat")
        }
    }

    @Test func aCallWhoseAnswerIsNotNeededTakesAnEmptyOne() async throws {
        let gh = StubGH()   // exits 0 and prints nothing, as gh does after HTTP 204
        try await gh.cli.rest(.delete, "repos/octocat/hello/git/refs/heads/old")
        #expect(gh.calls == [.rest("DELETE", "repos/octocat/hello/git/refs/heads/old")])
    }

    @Test func aMissingItemIsNotFound() async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 1, stdout: Data(#"{"message": "Not Found", "status": "404"}"#.utf8), stderr: "gh: Not Found (HTTP 404)\n") }
        await #expect(throws: GitHubError.notFound) { try await gh.cli.rest(.get, "repos/octocat/nothing") }
    }

    @Test(arguments: [
        (#"{"message": "Validation Failed", "errors": [{"resource": "PullRequest", "code": "custom", "message": "A pull request already exists for octocat:fix."}]}"#,
         "A pull request already exists for octocat:fix."),
        (#"{"message": "Unprocessable Entity", "errors": ["Can not approve your own pull request"]}"#,
         "Can not approve your own pull request"),
        (#"{"message": "Validation Failed", "errors": [{"code": "missing_field", "field": "title"}, {"code": "custom", "message": "First"}, "Second"]}"#,
         "title is missing; First; Second"),
        // GitHub names the field and its code, without a message, for a head branch that isn't on GitHub.
        (#"{"message": "Validation Failed", "errors": [{"resource": "PullRequest", "field": "head", "code": "invalid"}]}"#,
         "head is invalid"),
        (#"{"message": "Validation Failed", "errors": [{"resource": "Label", "field": "name", "code": "already_exists"}]}"#,
         "name already exists"),
        (#"{"message": "Validation Failed", "errors": [{"resource": "Issue", "code": "missing"}]}"#,
         "Issue does not exist"),
        (#"{"message": "Validation Failed", "errors": [{"resource": "Issue", "field": "body", "code": "unprocessable"}]}"#,
         "body can't be used"),
        (#"{"message": "Validation Failed", "errors": [{"resource": "Issue", "field": "state", "code": "unexpected"}]}"#,
         "state: unexpected"),
        (#"{"message": "Validation Failed", "errors": [{"resource": "Issue", "code": "custom"}]}"#,
         "Validation Failed (HTTP 422)"),
        ("Bad gateway", "Validation Failed (HTTP 422)"),
    ])
    func aRefusedCallGivesGitHubsReason(answer: String, reason: String) async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 1, stdout: Data(answer.utf8), stderr: "gh: Validation Failed (HTTP 422)\n") }
        await #expect(throws: GitHubError.failed(reason)) { try await gh.cli.rest(.post, "repos/octocat/hello/pulls") }
    }
}

@Suite struct RESTPagingTests {
    @Test func pagesAreReadInTurnUntilOneComesBackShort() async throws {
        let asked = Received<[Int]>()
        let items = try await StubGH().cli.allRESTPages(limit: .max) { page, perPage in
            asked.add([page, perPage])
            return page < 3 ? Array(repeating: page, count: perPage) : [3]
        }
        #expect(asked.values == [[1, 100], [2, 100], [3, 100]])
        #expect(items == Array(repeating: 1, count: 100) + Array(repeating: 2, count: 100) + [3])
    }

    @Test func aPageAsksForNoMoreThanTheLimitAndTheListStopsThere() async throws {
        let asked = Received<[Int]>()
        let items = try await StubGH().cli.allRESTPages(limit: 30) { page, perPage in
            asked.add([page, perPage])
            return Array(1...perPage)
        }
        #expect(asked.values == [[1, 30]])
        #expect(items == Array(1...30))
    }

    @Test func droppedItemsDoNotCountTowardTheLimit() async throws {
        let asked = Received<Int>()
        let items = try await StubGH().cli.allRESTPages(limit: 3, keeping: { $0.isMultiple(of: 2) }) { page, perPage in
            asked.add(page)
            return Array((page - 1) * perPage + 1 ... page * perPage)   // 1...3, then 4...6
        }
        #expect(items == [2, 4, 6])
        #expect(asked.values == [1, 2])
    }

    @Test func aListThatDropsItemsCanAskForFullPages() async throws {
        let asked = Received<Int>()
        let items = try await StubGH().cli.allRESTPages(limit: 3, perPage: 100, keeping: { $0.isMultiple(of: 2) }) { page, perPage in
            asked.add(perPage)
            return Array((page - 1) * perPage + 1 ... page * perPage)
        }
        #expect(asked.values == [100])
        #expect(items == [2, 4, 6])
    }

    @Test(arguments: [(0, 1), (-5, 1), (500, 100)])
    func aPageSizeStaysFrom1To100(asked: Int, sent: Int) async throws {
        let sizes = Received<Int>()
        let items: [Int] = try await StubGH().cli.allRESTPages(limit: 10, perPage: asked) { _, perPage in
            sizes.add(perPage)
            return []
        }
        #expect(items.isEmpty)
        #expect(sizes.values == [sent])
    }

    @Test func noMoreThanTheLimitComesBack() async throws {
        let items = try await StubGH().cli.allRESTPages(limit: 2) { _, _ in [1, 2, 3] }
        #expect(items == [1, 2])
    }

    @Test(arguments: [0, -1])
    func aLimitBelowOneReadsNothing(limit: Int) async throws {
        let asked = Received<Int>()
        let items: [Int] = try await StubGH().cli.allRESTPages(limit: limit) { page, _ in
            asked.add(page)
            return [1]
        }
        #expect(items.isEmpty)
        #expect(asked.values.isEmpty)
    }
}
