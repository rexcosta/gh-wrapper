import Foundation
import Testing
@testable import GHWrapper

@Suite struct RepositoriesTests {
    private let swiftSubprocess = Forge.Repository(
        id: "swiftlang/swift-subprocess", url: URL(string: "https://github.com/swiftlang/swift-subprocess")!,
        description: "Subprocess is a cross-platform package for spawning processes in Swift.", isPrivate: false, defaultBranch: "main"
    )

    @Test func aRepositoryIsReadFromGitHubsAnswer() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("repository") }
        #expect(try await gh.github.repositories.get("swiftlang/swift-subprocess") == swiftSubprocess)
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess")])
    }

    @Test func theLoggedInAccountsOwnRepositoriesIncludePrivateOnes() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("repositories") }
        let repositories = try await gh.github.repositories.list()
        #expect(repositories == [
            swiftSubprocess,
            Forge.Repository(id: "octocat/notes", url: URL(string: "https://github.com/octocat/notes")!, description: nil, isPrivate: true, defaultBranch: nil),
        ])
        #expect(gh.calls == [.rest("GET", "user/repos", ["-f", "affiliation=owner", "-f", "sort=pushed", "-F", "per_page=30", "-F", "page=1"])])
    }

    @Test(arguments: [
        ("Organization", "orgs/swiftlang/repos", "type=all"),
        ("User", "users/swiftlang/repos", "type=owner"),
    ])
    func anOwnersRepositoriesComeFromTheListForItsKind(kind: String, path: String, type: String) async throws {
        let gh = StubGH()
        gh.answers = [.json(#"{"login": "swiftlang", "type": "\#(kind)"}"#)]
        gh.answer = { .fixture("repositories") }
        _ = try await gh.github.repositories.list(owner: "swiftlang", limit: 5)
        #expect(gh.calls == [.rest("GET", "users/swiftlang"), .rest("GET", path, ["-f", type, "-f", "sort=pushed", "-F", "per_page=5", "-F", "page=1"])])
    }

    @Test(arguments: ["..", ""])
    func anOwnerThatCantExistIsNotFoundWithoutAskingGitHub(owner: String) async {
        let gh = StubGH()
        await #expect(throws: Forge.Error.notFound) { try await gh.github.repositories.list(owner: owner) }
        #expect(gh.calls.isEmpty)
    }

    @Test func anOwnerWithASlashStaysInOnePart() async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 1, stderr: "gh: Not Found (HTTP 404)\n") }
        await #expect(throws: Forge.Error.notFound) { try await gh.github.repositories.list(owner: "a/b") }
        #expect(gh.calls == [.rest("GET", "users/a%2Fb")])
    }

    @Test func cloningUsesGHsCloneAndTakesUpToTenMinutes() async throws {
        let gh = StubGH()
        try await gh.github.repositories.clone("swiftlang/swift-subprocess", to: URL(filePath: "/tmp/clones/swift subprocess"))
        #expect(gh.calls == [
            StubGH.Call(executable: "/bin/gh", arguments: ["repo", "clone", "swiftlang/swift-subprocess", "/tmp/clones/swift subprocess"], timeout: 600),
        ])
    }

    @Test(arguments: [
        Forge.RepositoryID(owner: "-x", name: "y"), Forge.RepositoryID(owner: "https:", name: "/evil.example/x"), Forge.RepositoryID(owner: "a b", name: "c"),
    ])
    func aRepositoryGitHubCantHaveIsNotCloned(repository: Forge.RepositoryID) async {
        let gh = StubGH()
        await #expect(throws: Forge.Error.notFound) { try await gh.github.repositories.clone(repository, to: URL(filePath: "/tmp/x")) }
        #expect(gh.calls.isEmpty)
    }

    @Test func forkingIntoAnOrganizationNamesIt() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("repository") }
        _ = try await gh.github.repositories.fork("swiftlang/swift-subprocess", into: "my-org")
        let fork = try await gh.github.repositories.fork("swiftlang/swift-subprocess", into: nil)
        #expect(fork == swiftSubprocess)
        #expect(gh.calls == [
            .rest("POST", "repos/swiftlang/swift-subprocess/forks", ["-f", "organization=my-org"]),
            .rest("POST", "repos/swiftlang/swift-subprocess/forks"),
        ])
    }

    @Test func cloningARepositoryThatIsMissingIsNotFound() async {
        // gh looks the repository up first, through GraphQL.
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 1, stderr: "GraphQL: Could not resolve to a Repository with the name 'octocat/nothing'. (repository)\n") }
        await #expect(throws: Forge.Error.notFound) { try await gh.github.repositories.clone("octocat/nothing", to: URL(filePath: "/tmp/x")) }
    }

    @Test func aCloneWhoseHookNeededATerminalSaysSo() async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 1, stderr: "Cloning into '/tmp/x'...\n/Users/x/.githooks/post-checkout: line 2: /dev/tty: Device not configured\n") }
        await #expect(throws: Forge.Error.needsTerminal) { try await gh.github.repositories.clone("octocat/hello", to: URL(filePath: "/tmp/x")) }
    }

    @Test func aCloneThatFailsGivesGitsReason() async {
        let gh = StubGH()
        gh.answer = {
            CommandResult(exitCode: 128, stderr: "Cloning into '/tmp/x'...\ngit@github.com: Permission denied (publickey).\nfatal: Could not read from remote repository.\n")
        }
        await #expect(throws: Forge.Error.failed("git@github.com: Permission denied (publickey).")) {
            try await gh.github.repositories.clone("octocat/hello", to: URL(filePath: "/tmp/x"))
        }
    }
}
