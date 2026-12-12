import CommandRunning
import Foundation
import Testing
@testable import GitWrapper

@Suite struct RemoteTests {
    /// A bare remote, and a clone of it that has pushed its first commit.
    private func remoteAndClone() async throws -> (remote: TestRepository, clone: TestRepository) {
        let remote = try await TestRepository.bare()
        let seed = try await TestRepository.make()
        _ = try await seed.git("push", remote.url.path(percentEncoded: false), "main")
        return (remote, try await TestRepository.clone(of: remote))
    }

    @Test func aFirstPushSetsTheUpstream() async throws {
        let (remote, clone) = try await remoteAndClone()
        _ = try await clone.git("switch", "-c", "topic")
        clone.write("topic.txt", "t\n")
        try await clone.client.stage(["topic.txt"], at: clone.url)
        try await clone.client.commit(message: "topic", at: clone.url)
        try await clone.client.push(at: clone.url)
        #expect(try await clone.client.status(at: clone.url).upstream == "origin/topic")
        #expect(try await remote.git("branch", "--list", "topic").contains("topic"))
    }

    @Test func fetchingAndPullingBringTheRemotesCommits() async throws {
        let (remote, clone) = try await remoteAndClone()
        let other = try await TestRepository.clone(of: remote)
        other.write("theirs.txt", "x\n")
        _ = try await other.git("add", "theirs.txt")
        _ = try await other.git("commit", "-m", "theirs")
        _ = try await other.git("push")
        try await clone.client.fetch(at: clone.url)
        #expect(try await clone.client.status(at: clone.url).behind == 1)
        try await clone.client.pull(at: clone.url)
        #expect(try await clone.client.status(at: clone.url).behind == 0)
    }

    @Test func aPullThatCantFastForwardIsDivergedAndAPushIsRejected() async throws {
        let (remote, clone) = try await remoteAndClone()
        let other = try await TestRepository.clone(of: remote)
        other.write("theirs.txt", "x\n")
        _ = try await other.git("add", "theirs.txt")
        _ = try await other.git("commit", "-m", "theirs")
        _ = try await other.git("push")
        clone.write("mine.txt", "y\n")
        try await clone.client.stage(["mine.txt"], at: clone.url)
        try await clone.client.commit(message: "mine", at: clone.url)
        await #expect(throws: Git.Error.rejected) { try await clone.client.push(at: clone.url) }
        await #expect(throws: Git.Error.diverged) { try await clone.client.pull(at: clone.url) }
    }

    @Test func networkCommandsRunSSHInBatchModeKeepingTheUsersCommand() async throws {
        let runner = StubRunner()
        runner.answers = [CommandResult(exitCode: 0, stdout: Data("ssh -i ~/.ssh/work\n".utf8))]
        try await runner.client.fetch(at: URL(filePath: "/tmp/r"))
        runner.answers = [CommandResult(exitCode: 1)]
        try await runner.client.pull(at: URL(filePath: "/tmp/r"))
        #expect(runner.calls == [
            .init(executable: "/usr/bin/git", arguments: ["-C", "/tmp/r", "config", "--get", "core.sshCommand"], timeout: 30),
            .init(executable: "/usr/bin/git", arguments: ["-C", "/tmp/r", "-c", "core.sshCommand=ssh -i ~/.ssh/work -o BatchMode=yes", "fetch"], timeout: 600),
            .init(executable: "/usr/bin/git", arguments: ["-C", "/tmp/r", "config", "--get", "core.sshCommand"], timeout: 30),
            .init(executable: "/usr/bin/git", arguments: ["-C", "/tmp/r", "-c", "core.sshCommand=ssh -o BatchMode=yes", "pull", "--ff-only"], timeout: 600),
        ])
    }

    @Test func withTheTerminalSSHMayAsk() async throws {
        let runner = StubRunner()
        let client = GitCommandLine(runner: runner, locateGit: { "/usr/bin/git" }, settings: Git.Settings(usesTerminal: true))
        try await client.fetch(at: URL(filePath: "/tmp/r"))
        try await client.pull(at: URL(filePath: "/tmp/r"))
        #expect(runner.calls == [
            .init(executable: "/usr/bin/git", arguments: ["-C", "/tmp/r", "fetch"], timeout: 600),
            .init(executable: "/usr/bin/git", arguments: ["-C", "/tmp/r", "pull", "--ff-only"], timeout: 600),
        ])
    }

    @Test(arguments: [
        ("fatal: could not read Username for 'https://github.com': terminal prompts disabled\n", Git.Error.authenticationFailed),
        ("fatal: could not read Username for 'https://github.com': Device not configured\n", .needsTerminal),
        (".git/hooks/pre-push: line 2: /dev/tty: Device not configured\nerror: failed to push some refs to 'r'\n", .needsTerminal),
        ("husky > pre-push hook failed\nError: ENXIO: no such device or address, open '/dev/tty'\n", .needsTerminal),
        ("git@github.com: Permission denied (publickey).\nfatal: Could not read from remote repository.\n", .authenticationFailed),
        ("remote: Invalid username or token.\nfatal: Authentication failed for 'https://github.com/o/r.git/'\n", .authenticationFailed),
        ("Host key verification failed.\nfatal: Could not read from remote repository.\n", .authenticationFailed),
        (" ! [remote rejected] main -> main (protected branch hook declined)\nerror: failed to push some refs to 'r'\n", .rejected),
        ("hint: Diverging branches can't be fast-forwarded\nfatal: Not possible to fast-forward, aborting.\n", .diverged),
        ("warning: x\nfatal: unable to access 'https://github.com/o/r.git/': Could not resolve host: github.com\n", .failed("unable to access 'https://github.com/o/r.git/': Could not resolve host: github.com")),
        ("error: pathspec 'x' did not match any file(s) known to git\n", .failed("pathspec 'x' did not match any file(s) known to git")),
        ("hook says no\nerror: failed to push some refs to 'github.com:o/r.git'\n", .failed("failed to push some refs to 'github.com:o/r.git'")),
        ("error: src refspec main does not match any\nerror: failed to push some refs to 'r'\n", .failed("src refspec main does not match any")),
        ("", .failed("git exited with code 1")),
    ])
    func eachFailureBecomesItsError(stderr: String, expected: Git.Error) async {
        let runner = StubRunner()
        runner.answers = [CommandResult(exitCode: 1)]   // no core.sshCommand
        runner.answer = { CommandResult(exitCode: 1, stderr: stderr) }
        await #expect(throws: expected) { try await runner.client.fetch(at: URL(filePath: "/tmp/r")) }
    }

    @Test(arguments: [(CommandError.timedOut as any Error, Git.Error.timedOut), (CancellationError(), .cancelled)])
    func aTimeoutOrACancelledTaskBecomesItsError(thrown: any Error, expected: Git.Error) async {
        let runner = StubRunner()
        runner.answer = { throw thrown }
        await #expect(throws: expected) { try await runner.client.status(at: URL(filePath: "/tmp/r")) }
    }

    @Test func aBranchStartedFromItsRemotesMainIsPublishedUnderItsOwnName() async throws {
        let (remote, clone) = try await remoteAndClone()
        try await clone.git("switch", "-c", "topic", "origin/main")   // its upstream is origin/main
        clone.write("topic.txt", "t\n")
        try await clone.client.stage(["topic.txt"], at: clone.url)
        try await clone.client.commit(message: "topic", at: clone.url)
        try await clone.client.push(at: clone.url)
        #expect(try await clone.client.status(at: clone.url).upstream == "origin/topic")
        #expect(try await remote.git("branch", "--list", "topic").contains("topic"))
    }

    @Test func aPushWithItsUpstreamSendsTheCommits() async throws {
        let (remote, clone) = try await remoteAndClone()
        clone.write("mine.txt", "y\n")
        try await clone.client.stage(["mine.txt"], at: clone.url)
        try await clone.client.commit(message: "mine", at: clone.url)
        try await clone.client.push(at: clone.url)
        #expect(try await remote.git("log", "-1", "--format=%s", "main") == "mine\n")
    }

    @Test func aFirstPushNamesHEADAndNeverTheBranch() async throws {
        // A branch named "--mirror" can't be made with git's everyday commands, but its low-level ones can make it.
        let runner = StubRunner()
        runner.answers = [
            CommandResult(exitCode: 0, stdout: Data("--mirror\n".utf8)),
            CommandResult(exitCode: 128, stderr: "fatal: no upstream configured for branch '--mirror'\n"),
            CommandResult(exitCode: 1),
        ]
        try await runner.client.push(at: URL(filePath: "/tmp/r"))
        #expect(runner.calls.map(\.arguments) == [
            ["-C", "/tmp/r", "branch", "--show-current"],
            ["-C", "/tmp/r", "rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"],
            ["-C", "/tmp/r", "config", "--get", "core.sshCommand"],
            ["-C", "/tmp/r", "-c", "core.sshCommand=ssh -o BatchMode=yes", "push", "--set-upstream", "origin", "HEAD"],
        ])
        #expect(runner.calls.last?.timeout == 600)
    }
}
