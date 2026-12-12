import Foundation
import Testing
@testable import GHWrapper

@Suite struct SearchTests {
    @Test func repositoriesAreFoundWithTheQueryAsText() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("search-repositories") }
        let found = try await gh.github.search.repositories(matching: "swift subprocess in:name")
        #expect(found.map(\.id) == ["swiftlang/swift-subprocess", "mona/swift-subprocess-distributedactors"])
        #expect(gh.calls == [.rest("GET", "search/repositories", ["-f", "q=swift subprocess in:name", "-F", "per_page=30", "-F", "page=1"])])
    }

    @Test func anIssueSearchAsksForIssuesOnlyAndDropsPullRequests() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("search-issues") }   // issue 392, pull request 406, issue 385
        let found = try await gh.github.search.issues(matching: "repo:swiftlang/swift-subprocess crash")
        #expect(found.map(\.number) == [392, 385])
        #expect(gh.calls == [.rest("GET", "search/issues", ["-f", "q=repo:swiftlang/swift-subprocess crash is:issue", "-F", "per_page=30", "-F", "page=1"])])
    }

    @Test func aSearchReadsNoMoreThanTheThousandResultsGitHubServes() async throws {
        let answer = try #require(try JSONSerialization.jsonObject(with: fixture("search-repositories")) as? [String: Any])
        let items = try #require(answer["items"] as? [Any])
        let page = try JSONSerialization.data(withJSONObject: ["total_count": 5000, "incomplete_results": false, "items": Array(repeating: items[0], count: 100)])
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 0, stdout: page) }
        let found = try await gh.github.search.repositories(matching: "swift", limit: .max)
        #expect(found.count == 1000)
        #expect(gh.calls.count == 10)
    }
}
