import CommandRunning
import Foundation
@testable import GitWrapper

/// A repository in a temporary folder, deleted with this object. Its git ignores the person's own settings.
final class TestRepository: Sendable {
    /// An empty folder for XDG_CONFIG_HOME: the person's ~/.config/git (ignore, attributes, config) stays out too.
    private static let emptyConfigFolder: String = {
        let url = URL(filePath: NSTemporaryDirectory()).appending(path: "git-wrapper-empty-config")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path(percentEncoded: false)
    }()

    /// git's environment in tests: none of the person's settings, and a fixed author.
    static let environment = GitCommandLine.environment(usesTerminal: false).merging([
        "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "XDG_CONFIG_HOME": emptyConfigFolder,
        "GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com",
        "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com",
    ]) { _, test in test }

    private static let gitPath = GitCommandLine.locateGit(
        path: ProcessInfo.processInfo.environment["PATH"] ?? "",
        developerDirectory: GitCommandLine.developerDirectory(environment: ProcessInfo.processInfo.environment),
        isExecutable: FileManager.default.isExecutableFile(atPath:)
    )

    /// The client under test, with the test environment.
    static let client = GitCommandLine(runner: ProcessRunner(environment: environment), locateGit: { gitPath })

    let url: URL
    var client: GitCommandLine { Self.client }

    private init(url: URL) { self.url = url }

    deinit { try? FileManager.default.removeItem(at: url) }

    /// A new repository on main, with README.md committed as "first".
    static func make() async throws -> TestRepository {
        let repository = try emptyFolder()
        try await repository.git("init", "-b", "main")
        repository.write("README.md", "first\n")
        try await repository.git("add", "README.md")
        try await repository.git("commit", "-m", "first")
        return repository
    }

    /// A bare repository, to be a remote.
    static func bare() async throws -> TestRepository {
        let repository = try emptyFolder()
        try await repository.git("init", "--bare", "-b", "main")
        return repository
    }

    /// A clone of `remote`, whose `origin` is `remote`.
    static func clone(of remote: TestRepository) async throws -> TestRepository {
        let repository = try emptyFolder()
        try await repository.git("clone", remote.url.path(percentEncoded: false), ".")
        return repository
    }

    /// Real git in this folder. Throws when git fails.
    @discardableResult
    func git(_ arguments: String...) async throws -> String {
        guard let gitPath = Self.gitPath else { throw GitFailure(arguments: arguments, stderr: "no git on this Mac") }
        let result = try await ProcessRunner(environment: Self.environment).run(gitPath, ["-C", url.path(percentEncoded: false)] + arguments, timeout: 60)
        guard result.exitCode == 0 else { throw GitFailure(arguments: arguments, stderr: result.stderr) }
        return String(decoding: result.stdout, as: UTF8.self)
    }

    func write(_ name: String, _ text: String) {
        try! Data(text.utf8).write(to: url.appending(path: name))
    }

    /// A new folder in the repository, to call the client from below its top folder.
    func folder(_ name: String) -> URL {
        let folder = url.appending(path: name, directoryHint: .isDirectory)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func emptyFolder() throws -> TestRepository {
        let url = URL(filePath: NSTemporaryDirectory()).appending(path: "git-wrapper-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return TestRepository(url: url)
    }
}

/// A git command of a test's setup that failed.
struct GitFailure: Error, CustomStringConvertible {
    var arguments: [String]
    var stderr: String
    var description: String { "git \(arguments.joined(separator: " ")) failed: \(stderr)" }
}
