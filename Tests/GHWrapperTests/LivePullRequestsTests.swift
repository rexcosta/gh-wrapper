import Foundation
import GHWrapper
import Testing

/// The scratch repository that GH_WRAPPER_LIVE_REPO names ("owner/name"). Outside the suite: its own `@Suite`
/// attribute can't refer to the suite's members.
private let liveScratch = ProcessInfo.processInfo.environment["GH_WRAPPER_LIVE_REPO"].flatMap { Forge.RepositoryID($0) }

/// Runs against the real GitHub with this Mac's `gh` login, and only when GH_WRAPPER_LIVE_REPO names a scratch
/// repository that the account may change: these tests open, merge and close pull requests there, and the merges
/// add commits to its default branch. The reads use a public repository.
@Suite(.enabled(if: liveScratch != nil, "Set GH_WRAPPER_LIVE_REPO to an owner/name scratch repository to run these"), .serialized)
struct LivePullRequestsTests {
    private let github = GitHub()

    @Test func readingAPublicRepository() async throws {
        let repository: Forge.RepositoryID = "swiftlang/swift-subprocess"
        let merged = try await github.pullRequests.list(in: repository, state: .merged, limit: 5)
        #expect(merged.count == 5)
        #expect(merged.allSatisfy { $0.state == .merged && $0.repository == repository })
        let closed = try await github.pullRequests.list(in: repository, state: .closed, limit: 2)
        #expect(closed.allSatisfy { $0.state == .closed })
        let first = try await github.pullRequests.get(1, in: repository)
        #expect(first.number == 1)
        #expect(first.state == .merged)
        #expect(first.base == "main")
        await #expect(throws: Forge.Error.notFound) { try await github.pullRequests.get(999_999, in: repository) }
    }

    @Test func aPullRequestFromOpeningToMerging() async throws {
        let scratch = try #require(liveScratch)
        try await withBranch(in: scratch) { branch, base in
            let created = try await github.pullRequests.create(
                in: scratch, title: "gh-wrapper live test", body: "Made by the gh-wrapper live tests", head: branch, base: base, isDraft: false
            )
            #expect(created.state == .open)
            #expect(created.head == branch)
            #expect(created.base == base)
            #expect(created.repository == scratch)

            let read = try await github.pullRequests.get(created.number, in: scratch)
            #expect(read.number == created.number)
            #expect(read.title == created.title)

            let updated = try await github.pullRequests.update(
                created.number, in: scratch, title: "gh-wrapper live test, updated", body: nil, base: nil
            )
            #expect(updated.title == "gh-wrapper live test, updated")
            #expect(updated.body == created.body)

            try await github.pullRequests.review(created.number, in: scratch, event: .comment, body: "Looks fine")
            // GitHub doesn't let an account approve its own pull request: its reason must come through.
            let refusal = await #expect(throws: Forge.Error.self) {
                try await github.pullRequests.review(created.number, in: scratch, event: .approve, body: nil)
            }
            guard case .failed(let reason, _)? = refusal else { Issue.record("not failed: \(String(describing: refusal))"); return }
            #expect(reason.contains("own pull request"))

            try await github.pullRequests.merge(created.number, in: scratch, method: .squash)
            #expect(try await github.pullRequests.get(created.number, in: scratch).state == .merged)
        }
    }

    @Test func aDraftFromOpeningToClosing() async throws {
        let scratch = try #require(liveScratch)
        try await withBranch(in: scratch) { branch, base in
            let created = try await github.pullRequests.create(
                in: scratch, title: "gh-wrapper live draft", body: nil, head: branch, base: base, isDraft: true
            )
            #expect(created.isDraft)

            try await github.pullRequests.close(created.number, in: scratch)
            #expect(try await github.pullRequests.get(created.number, in: scratch).state == .closed)
        }
    }

    private struct Repository: Decodable {
        var defaultBranch: String
    }

    private struct Reference: Decodable {
        struct Object: Decodable { var sha: String }
        var object: Object
    }

    /// Makes a branch from the default branch, with one new file, runs `body` with the branch and the default branch,
    /// and deletes the branch, even when `body` throws.
    private func withBranch(
        in scratch: Forge.RepositoryID, _ body: (_ branch: String, _ base: String) async throws -> Void
    ) async throws {
        let repository: Repository = try await github.cli.rest(.get, "repos/\(scratch)")
        let reference: Reference = try await github.cli.rest(.get, "repos/\(scratch)/git/ref/heads/\(repository.defaultBranch)")
        let branch = "gh-wrapper-live-\(UUID().uuidString.lowercased().prefix(8))"
        try await github.cli.rest(.post, "repos/\(scratch)/git/refs", fields: [
            .text("ref", "refs/heads/\(branch)"), .text("sha", reference.object.sha),
        ])

        do {
            try await github.cli.rest(.put, "repos/\(scratch)/contents/\(branch).txt", fields: [
                .text("message", "gh-wrapper live test"),
                .text("content", Data("Made by the gh-wrapper live tests\n".utf8).base64EncodedString()),
                .text("branch", branch),
            ])
            try await body(branch, repository.defaultBranch)
        } catch {
            _ = try? await github.cli.rest(.delete, "repos/\(scratch)/git/refs/heads/\(branch)")
            throw error
        }
        try await github.cli.rest(.delete, "repos/\(scratch)/git/refs/heads/\(branch)")
    }
}
