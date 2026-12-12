import CommandRunning
import Foundation
import Testing
@testable import GitWrapper

@Suite struct StatusTests {
    /// Recorded from git 2.54: main, one commit ahead of origin/main, with each kind of change.
    private let recorded = [
        "# branch.oid ac5b2e035bf5bce412b031adea622d364dd99570", "# branch.head main", "# branch.upstream origin/main", "# branch.ab +1 -0",
        "1 MM N... 100644 100644 100644 78981922613b2afb6025042ff6bd878ac1994e85 9ad2ebbaff6f3397bb65002dcf4294d8d6243982 a.txt",
        "1 .M N... 100644 100644 100644 61780798228d17af2d34fce4cfbdf35556832472 61780798228d17af2d34fce4cfbdf35556832472 b.txt",
        "1 D. N... 100644 000000 000000 f2ad6c76f0115a6ba5b00456a849810e7ec0af20 0000000000000000000000000000000000000000 c.txt",
        "2 R. N... 100644 100644 100644 4bcfe98e640c8284511312660fb8709b0afa888e 4bcfe98e640c8284511312660fb8709b0afa888e R100 e file.txt", "d file.txt",
        "1 A. N... 000000 100644 100644 0000000000000000000000000000000000000000 3e757656cf36eca53338e520d134963a44f793f8 new.txt",
        "? untracked\nline.txt",
    ]

    private func porcelain(_ records: [String]) -> Data { Data(records.map { $0 + "\0" }.joined().utf8) }

    @Test func eachKindOfChangeIsRead() {
        let status = Git.Status(porcelain: porcelain(recorded))
        #expect(status == Git.Status(
            branch: "main", upstream: "origin/main", ahead: 1, behind: 0,
            changes: [
                .init(path: "a.txt", originalPath: nil, staged: .modified, unstaged: .modified),
                .init(path: "b.txt", originalPath: nil, staged: nil, unstaged: .modified),
                .init(path: "c.txt", originalPath: nil, staged: .deleted, unstaged: nil),
                .init(path: "e file.txt", originalPath: "d file.txt", staged: .renamed, unstaged: nil),
                .init(path: "new.txt", originalPath: nil, staged: .added, unstaged: nil),
            ],
            untracked: ["untracked\nline.txt"]
        ))
        #expect(!status.isClean)
    }

    @Test func aConflictIsConflictedOnBothSides() {
        let status = Git.Status(porcelain: porcelain([
            "# branch.oid 06c46d160d6c72101aa64d15983894366c8c471d", "# branch.head main",
            "u UU N... 100644 100644 100644 100644 df967b96a579e45a18b8251732d16804b2e56a55 351be5bf6e17c59ea560546d69654115ecb2fd8d e45c9c2666d44e0327c1f9c239a74c508336053e f.txt",
        ]))
        #expect(status.changes == [.init(path: "f.txt", originalPath: nil, staged: .conflicted, unstaged: .conflicted)])
        #expect(status.upstream == nil)
    }

    @Test func aDetachedHeadOrANewRepositoryIsRead() {
        #expect(Git.Status(porcelain: porcelain(["# branch.oid abc", "# branch.head (detached)"])).branch == nil)
        let new = Git.Status(porcelain: porcelain(["# branch.oid (initial)", "# branch.head main"]))
        #expect(new == Git.Status(branch: "main", upstream: nil, ahead: 0, behind: 0, changes: [], untracked: []))
        #expect(new.isClean)
    }

    @Test func aRealRepositoryReportsItsChanges() async throws {
        let repository = try await TestRepository.make()
        #expect(try await repository.client.status(at: repository.url).isClean)
        repository.write("README.md", "changed\n")
        repository.write("-n", "looks like an option\n")
        let status = try await repository.client.status(at: repository.url)
        #expect(status.branch == "main")
        #expect(status.changes == [.init(path: "README.md", originalPath: nil, staged: nil, unstaged: .modified)])
        #expect(status.untracked == ["-n"])
    }

    @Test func theCurrentBranchAndTheBranchesAreRead() async throws {
        let repository = try await TestRepository.make()
        _ = try await repository.git("branch", "feature/x")
        #expect(try await repository.client.currentBranch(at: repository.url) == "main")
        #expect(try await repository.client.branches(at: repository.url) == ["feature/x", "main"])
        _ = try await repository.git("-c", "advice.detachedHead=false", "checkout", "--detach")
        #expect(try await repository.client.currentBranch(at: repository.url) == nil)
    }

    @Test func aFolderThatIsNotARepositorySaysSo() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "not-a-repository-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        await #expect(throws: Git.Error.notARepository) { try await TestRepository.client.status(at: folder) }
    }

    @Test func eachCommandRunsGitInTheFolderWithThirtySeconds() async throws {
        let runner = StubRunner()
        runner.answer = { CommandResult(exitCode: 0, stdout: Data("main\n".utf8)) }
        _ = try await runner.client.currentBranch(at: URL(filePath: "/tmp/my repo"))
        #expect(runner.calls == [.init(executable: "/usr/bin/git", arguments: ["-C", "/tmp/my repo", "branch", "--show-current"], timeout: 30)])
    }

    @Test func readingTheStatusLeavesTheIndexAlone() async throws {
        let repository = try await TestRepository.make()
        // An older date on README.md makes git refresh the index the next time it looks, if it may take the lock.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: repository.url.appending(path: "README.md").path(percentEncoded: false))
        let index = repository.url.appending(path: ".git/index").path(percentEncoded: false)
        let before = try FileManager.default.attributesOfItem(atPath: index)[.modificationDate] as? Date
        _ = try await repository.client.status(at: repository.url)
        #expect(try FileManager.default.attributesOfItem(atPath: index)[.modificationDate] as? Date == before)
    }
}
