import CommandRunning
import Foundation
import Testing
@testable import GitWrapper

@Suite struct LocateGitTests {
    @Test func thePathWins() {
        let installed: Set = ["/custom/bin/git", "/opt/homebrew/bin/git", "/usr/bin/git"]
        #expect(GitCommandLine.locateGit(path: "/custom/bin:/usr/bin", developerDirectory: nil, isExecutable: installed.contains) == "/custom/bin/git")
    }

    @Test func applesStandInCountsOnlyWhenTheDeveloperToolsHaveGit() {
        let tools = "/Library/Developer/CommandLineTools"
        #expect(GitCommandLine.locateGit(path: "/usr/bin:/bin", developerDirectory: tools, isExecutable: ["/usr/bin/git"].contains) == nil)
        #expect(GitCommandLine.locateGit(path: "/usr/bin:/bin", developerDirectory: tools, isExecutable: ["/usr/bin/git", "\(tools)/usr/bin/git"].contains) == "/usr/bin/git")
        #expect(GitCommandLine.locateGit(path: "/bin", developerDirectory: tools, isExecutable: ["/usr/bin/git", "\(tools)/usr/bin/git"].contains) == "/usr/bin/git")
    }

    @Test func homebrewsGitServesAMacWithoutTheDeveloperTools() {
        let installed: Set = ["/usr/bin/git", "/opt/homebrew/bin/git"]
        #expect(GitCommandLine.locateGit(path: "/usr/bin:/bin", developerDirectory: "/Library/Developer/CommandLineTools", isExecutable: installed.contains) == "/opt/homebrew/bin/git")
    }

    @Test func aMacWithoutGitHasNone() async {
        let runner = StubRunner()
        let client = GitCommandLine(runner: runner, locateGit: { nil })
        #expect(!client.isInstalled)
        await #expect(throws: Git.Error.gitMissing) { try await client.status(at: URL(filePath: "/tmp")) }
        #expect(runner.calls.isEmpty)
    }

    @Test func applesStandInSpelledAnotherWayIsStillTheStandIn() {
        let installed: Set = ["/usr/bin/git", "/usr/bin//git", "/usr//bin/git", "/usr/bin/./git", "/bin/../usr/bin/git"]
        for path in ["/usr/bin/", "/usr//bin", "/usr/bin/.", "/bin/../usr/bin"] {
            #expect(GitCommandLine.locateGit(path: path, developerDirectory: "/Library/Developer/CommandLineTools", isExecutable: installed.contains) == nil)
        }
    }

    @Test func aDeveloperFolderWhoseGitIsTheStandInDoesntCount() {
        let installed: Set = ["/usr/bin/git", "//usr/bin/git"]
        for folder in ["", "/"] {
            #expect(GitCommandLine.locateGit(path: "/usr/bin", developerDirectory: folder, isExecutable: installed.contains) == nil)
        }
    }

    @Test func theLiveClientFindsThisMacsGit() {
        #expect(Git.client().isInstalled)
    }

    @Test func theLiveClientDoesNotUseTheTerminalUnlessAsked() throws {
        #expect(try #require(Git.client() as? GitCommandLine).settings.usesTerminal == false)
    }

    @Test(arguments: [false, true])
    func theLiveClientGivesItsChoiceToEachCommand(usesTerminal: Bool) async throws {
        let client = try #require(Git.client(settings: Git.Settings(usesTerminal: usesTerminal)) as? GitCommandLine)
        let runner = try #require(client.runner as? ProcessRunner)
        #expect(client.settings.usesTerminal == usesTerminal)
        #expect(runner.usesTerminal == usesTerminal)
        // What the commands get: git's questions are off without the terminal, and left as the app has them with it.
        let printed = try await runner.run("/usr/bin/env", [], timeout: 10)
        let prompts = String(decoding: printed.stdout, as: UTF8.self).split(separator: "\n").first { $0.hasPrefix("GIT_TERMINAL_PROMPT=") }
        let apps = ProcessInfo.processInfo.environment["GIT_TERMINAL_PROMPT"].map { "GIT_TERMINAL_PROMPT=\($0)" }
        #expect(prompts.map(String.init) == (usesTerminal ? apps : "GIT_TERMINAL_PROMPT=0"))
    }

    @Test func gitAsksNoQuestionsOnlyWithoutTheTerminal() {
        #expect(GitCommandLine.environment(usesTerminal: false) == ["GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C", "GIT_OPTIONAL_LOCKS": "0"])
        #expect(GitCommandLine.environment(usesTerminal: true) == ["LC_ALL": "C", "GIT_OPTIONAL_LOCKS": "0"])
    }
}

@Suite struct GitErrorTests {
    @Test func eachErrorHasWordsForPeople() {
        #expect(Git.Error.gitMissing.message == "git is not installed")
        #expect(Git.Error.notARepository.message == "This folder is not a git repository")
        #expect(Git.Error.nothingToCommit.message == "There is nothing to commit")
        #expect(Git.Error.authenticationFailed.message == "The remote refused the login")
        #expect(Git.Error.needsTerminal.message == "git needed a terminal to ask a question")
        #expect(Git.Error.rejected.message == "The remote refused the push")
        #expect(Git.Error.diverged.message == "This branch and its remote have both changed, so pull can't fast-forward")
        #expect(Git.Error.timedOut.message == "git took too long")
        #expect(Git.Error.notSupported("rebase(at:)").message == "rebase(at:) is not supported")
        #expect(Git.Error.cancelled.message == "Cancelled")
        #expect(Git.Error.failed("bad object").message == "bad object")
    }

    @Test func errorsCompareByCaseAndMessageButNotByTheErrorUnderneath() {
        struct Underneath: Swift.Error {}
        #expect(Git.Error.failed("x", underlying: Underneath()) == .failed("x"))
        #expect(Git.Error.failed("x") != .failed("y"))
        #expect(Git.Error.rejected != .diverged)
        #expect(Git.Error.needsTerminal == .needsTerminal)
        #expect(Git.Error.needsTerminal != .authenticationFailed)
        #expect(Git.Error.notSupported("a") == .notSupported("a"))
    }
}
