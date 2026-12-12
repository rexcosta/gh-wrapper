import Foundation
import Testing
@testable import GHWrapper

@Suite struct BranchesTests {
    private let repository: Forge.RepositoryID = "swiftlang/swift-subprocess"

    @Test func everyBranchIsReadWithItsCommit() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("branches") }
        #expect(try await gh.github.branches.list(in: repository) == [
            Forge.Branch(name: "main", sha: "ce9539d90fc02d02964a3b6b063757b12e8b7c32"),
            Forge.Branch(name: "release/0.1", sha: "44be5d56aa4b26dc2003a67c0288a6a68366a87d"),
            Forge.Branch(name: "release/0.2", sha: "44922dfe46380cd354ca4b0208e717a3e92b13dd"),
        ])
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/branches", ["-F", "per_page=100", "-F", "page=1"])])
    }

    @Test func aBranchStartsAtTheCommitOfItsReference() async throws {
        let gh = StubGH()
        gh.answers = [.json(#"[{"sha": "44be5d56aa4b26dc2003a67c0288a6a68366a87d"}]"#)]
        gh.answer = { .json(#"{"ref": "refs/heads/feature/fast", "object": {"sha": "44be5d56aa4b26dc2003a67c0288a6a68366a87d"}}"#) }
        try await gh.github.branches.create("feature/fast", in: repository, from: "release/0.1")
        #expect(gh.calls == [
            .rest("GET", "repos/swiftlang/swift-subprocess/commits", ["-f", "sha=release/0.1", "-F", "per_page=1"]),
            .rest("POST", "repos/swiftlang/swift-subprocess/git/refs", ["-f", "ref=refs/heads/feature/fast", "-f", "sha=44be5d56aa4b26dc2003a67c0288a6a68366a87d"]),
        ])
    }

    @Test func aReferenceWithoutCommitsIsNotFound() async {
        let gh = StubGH()
        gh.answer = { .json("[]") }
        await #expect(throws: Forge.Error.notFound) { try await gh.github.branches.create("x", in: repository, from: "nowhere") }
        #expect(gh.calls.count == 1)
    }

    @Test func deletingKeepsTheSlashesOfABranchName() async throws {
        let gh = StubGH()
        try await gh.github.branches.delete("feature/fast path", in: repository)
        #expect(gh.calls == [.rest("DELETE", "repos/swiftlang/swift-subprocess/git/refs/heads/feature/fast%20path")])
    }

    @Test(arguments: ["a//b", "feature/", "../main", ""])
    func aBranchNameWithAnEmptyOrDotPartIsNotFound(name: String) async {
        let gh = StubGH()
        await #expect(throws: Forge.Error.notFound) { try await gh.github.branches.delete(name, in: repository) }
        #expect(gh.calls.isEmpty)
    }

    @Test func deletingABranchThatIsAlreadyGoneIsNotFound() async {
        // GitHub answers 422, not 404, for a reference that doesn't exist: after a merge that deleted the branch, say.
        let gh = StubGH()
        gh.answer = {
            CommandResult(
                exitCode: 1,
                stdout: Data(#"{"message": "Reference does not exist", "documentation_url": "https://docs.github.com/rest/git/refs#delete-a-reference", "status": "422"}"#.utf8),
                stderr: "gh: Reference does not exist (HTTP 422)\n"
            )
        }
        await #expect(throws: Forge.Error.notFound) { try await gh.github.branches.delete("merged-already", in: repository) }
    }
}
