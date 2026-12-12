import Foundation
@testable import GHWrapper

/// Answers every command the same way, after it prints `errorLines` to standard error one by one,
/// and records each command it was asked to run.
final class StubGH: CommandRunner, @unchecked Sendable {
    struct Call: Equatable {
        var executable: String
        var arguments: [String]
        var timeout: TimeInterval
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    var errorLines: [String] = []
    var answer: @Sendable () throws -> CommandResult = { CommandResult(exitCode: 0) }
    /// Answers in turn, one per command, before `answer` answers the rest.
    var answers: [CommandResult] = []

    var calls: [Call] { lock.withLock { recorded } }
    /// A client of this stub, as if `gh` were installed at /bin/gh.
    var cli: GitHubCLI { GitHubCLI(runner: self, locateGH: { "/bin/gh" }) }

    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        let queued = lock.withLock {
            recorded.append(Call(executable: executable, arguments: arguments, timeout: timeout))
            return answers.isEmpty ? nil : answers.removeFirst()
        }
        errorLines.forEach(onErrorLine)
        return try queued ?? answer()
    }
}

extension StubGH.Call {
    /// The call `GitHubCLI.rest` makes.
    static func rest(_ method: String, _ path: String, _ fields: [String] = [], timeout: TimeInterval = 30) -> Self {
        Self(executable: "/bin/gh", arguments: ["api", path, "--method", method, "-H", "X-GitHub-Api-Version: 2026-03-10"] + fields, timeout: timeout)
    }
}

extension StubGH {
    /// The typed clients, over this stub.
    var github: GitHub { GitHub(cli: cli) }
}
