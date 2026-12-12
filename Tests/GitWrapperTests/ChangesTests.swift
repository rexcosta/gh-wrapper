import Foundation
import Testing
@testable import GitWrapper

@Suite struct ChangesTests {
    @Test func checkingOutSwitchesBranches() async throws {
        let repository = try await TestRepository.make()
        _ = try await repository.git("branch", "feature/x")
        try await repository.client.checkout(branch: "feature/x", at: repository.url)
        #expect(try await repository.client.currentBranch(at: repository.url) == "feature/x")
    }

    @Test func checkingOutARemoteBranchMakesALocalOne() async throws {
        let remote = try await TestRepository.make()
        _ = try await remote.git("branch", "only-there")
        let clone = try await TestRepository.clone(of: remote)
        try await clone.client.checkout(branch: "only-there", at: clone.url)
        #expect(try await clone.client.currentBranch(at: clone.url) == "only-there")
    }

    @Test(arguments: ["-x", "--force", "a..b", "with space"])
    func aBranchNameThatLooksLikeAnOptionIsRefused(name: String) async throws {
        let repository = try await TestRepository.make()
        let error = await #expect(throws: Git.Error.self) { try await repository.client.checkout(branch: name, at: repository.url) }
        guard case .failed(let message, _)? = error else { Issue.record("not failed: \(String(describing: error))"); return }
        #expect(message.contains("is not a valid branch name"))
        #expect(try await repository.client.currentBranch(at: repository.url) == "main")
    }

    @Test func aPathThatLooksLikeAnOptionIsStaged() async throws {
        let repository = try await TestRepository.make()
        repository.write("-n", "x\n")
        repository.write("a file.txt", "y\n")
        try await repository.client.stage(["-n", "a file.txt"], at: repository.url)
        let status = try await repository.client.status(at: repository.url)
        #expect(status.changes.map(\.path).sorted() == ["-n", "a file.txt"])
        #expect(status.changes.allSatisfy { $0.staged == .added })
    }

    @Test func stagingNothingRunsNothing() async throws {
        let runner = StubRunner()
        try await runner.client.stage([], at: URL(filePath: "/tmp"))
        #expect(runner.calls.isEmpty)
    }

    @Test func aCommitRecordsWhatIsStaged() async throws {
        let repository = try await TestRepository.make()
        repository.write("notes.txt", "notes\n")
        try await repository.client.stage(["."], at: repository.url)
        try await repository.client.commit(message: "-m looks like an option", at: repository.url)
        #expect(try await repository.git("log", "-1", "--format=%s") == "-m looks like an option\n")
        #expect(try await repository.client.status(at: repository.url).isClean)
    }

    @Test func aHookThatAsksWithoutATerminalSaysSo() async throws {
        let repository = try await TestRepository.make()
        repository.write(".git/hooks/pre-commit", "#!/bin/sh\nread answer < /dev/tty\n")
        let hook = repository.url.appending(path: ".git/hooks/pre-commit").path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook)
        repository.write("notes.txt", "n\n")
        try await repository.client.stage(["notes.txt"], at: repository.url)
        await #expect(throws: Git.Error.needsTerminal) { try await repository.client.commit(message: "m", at: repository.url) }
    }

    @Test func committingNothingSaysSo() async throws {
        let repository = try await TestRepository.make()
        await #expect(throws: Git.Error.nothingToCommit) { try await repository.client.commit(message: "empty", at: repository.url) }
        repository.write("untracked.txt", "u\n")
        await #expect(throws: Git.Error.nothingToCommit) { try await repository.client.commit(message: "empty", at: repository.url) }
    }

    @Test func aCommitMayTakeTenMinutesForItsHooks() async throws {
        let runner = StubRunner()
        try await runner.client.commit(message: "m", at: URL(filePath: "/tmp/r"))
        #expect(runner.calls == [.init(executable: "/usr/bin/git", arguments: ["-C", "/tmp/r", "commit", "-m", "m"], timeout: 600)])
    }

    @Test func aPathWithBracketsIsNotAPattern() async throws {
        let repository = try await TestRepository.make()
        repository.write("photo[1].jpg", "a\n")
        repository.write("photo1.jpg", "b\n")
        try await repository.client.stage(["photo[1].jpg"], at: repository.url)
        let status = try await repository.client.status(at: repository.url)
        #expect(status.changes.map(\.path) == ["photo[1].jpg"])
        #expect(status.untracked == ["photo1.jpg"])
    }

    @Test func aPathThatLooksLikePathspecMagicIsAPath() async throws {
        let repository = try await TestRepository.make()
        repository.write(":!README.md", "a\n")
        repository.write("secret.env", "b\n")
        try await repository.client.stage([":!README.md"], at: repository.url)
        let status = try await repository.client.status(at: repository.url)
        #expect(status.changes.map(\.path) == [":!README.md"])
        #expect(status.untracked == ["secret.env"])
    }

    @Test func whatStatusListsCanBeStagedFromAnyFolder() async throws {
        let repository = try await TestRepository.make()
        let docs = repository.folder("docs")
        repository.write("README.md", "changed\n")
        repository.write("docs/new.txt", "n\n")
        let status = try await repository.client.status(at: docs)
        try await repository.client.stage(status.changes.map(\.path) + status.untracked, at: docs)
        let staged = try await repository.client.status(at: docs)
        #expect(staged.changes == [
            .init(path: "README.md", originalPath: nil, staged: .modified, unstaged: nil),
            .init(path: "docs/new.txt", originalPath: nil, staged: .added, unstaged: nil),
        ])
        #expect(staged.untracked.isEmpty)
    }

    @Test func aDotStagesTheWholeRepositoryFromAnyFolder() async throws {
        let repository = try await TestRepository.make()
        let docs = repository.folder("docs")
        repository.write("top.txt", "t\n")
        repository.write("docs/inner.txt", "i\n")
        try await repository.client.stage(["."], at: docs)
        let status = try await repository.client.status(at: docs)
        #expect(status.changes.map(\.path).sorted() == ["docs/inner.txt", "top.txt"])
        #expect(status.untracked.isEmpty)
    }

    @Test func aCheckoutMayTakeTenMinutesForItsHooksAndLargeFiles() async throws {
        let runner = StubRunner()
        try await runner.client.checkout(branch: "main", at: URL(filePath: "/tmp/r"))
        #expect(runner.calls == [
            .init(executable: "/usr/bin/git", arguments: ["-C", "/tmp/r", "check-ref-format", "--branch", "main"], timeout: 30),
            .init(executable: "/usr/bin/git", arguments: ["-C", "/tmp/r", "switch", "main"], timeout: 600),
        ])
    }
}
