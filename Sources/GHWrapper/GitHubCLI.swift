import CommandRunning
import Foundation

public enum GitHubError: Error, Equatable {
    case ghMissing
    case loggedOut
    /// No answer in time. GitHub may have done what it was asked.
    case timedOut
    /// HTTP 404: GitHub has no such item, or this account can't see it.
    case notFound
    /// gh, or a program it started (git, SSH, a hook), needed a terminal to ask the person something, and had none.
    case needsTerminal
    case failed(String)

    public var message: String {
        switch self {
        case .ghMissing: "The GitHub CLI (gh) is not installed"
        case .loggedOut: "gh is not logged in"
        case .timedOut: "GitHub took too long to answer"
        case .notFound: "GitHub has no such item, or this account can't see it"
        case .needsTerminal: "gh needed a terminal to ask a question"
        case .failed(let message): message
        }
    }

    /// Whether nothing can be read until the person sets up `gh`.
    public var isSetupProblem: Bool { self == .ghMissing || self == .loggedOut }
}

/// What a person types on GitHub, and where, to let `gh` log in.
public struct LoginCode: Equatable, Sendable {
    public var code: String
    public var url: URL

    public init(code: String, url: URL) {
        self.code = code
        self.url = url
    }
}

/// Runs the GitHub CLI, `gh`. The login stays with `gh`, which keeps the token: this never sees it.
public struct GitHubCLI: Sendable {
    /// `gh` asks no questions, offers no updates and prints no colors. Without the terminal, the git it starts asks no
    /// questions either.
    static func environment(usesTerminal: Bool) -> [String: String] {
        var environment = ["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1"]
        if !usesTerminal { environment["GIT_TERMINAL_PROMPT"] = "0" }
        return environment
    }

    let runner: any CommandRunner
    private let locateGH: @Sendable () -> String?
    /// What this CLI was built with: whether gh shares the app's terminal, and how long each `gh` command may take.
    /// With a runner of your own, the runner decides about the terminal.
    public let settings: GitHub.Settings

    /// A `gh` that `runner` runs and `locateGH` finds, such as a stub in tests. The runner decides about the terminal,
    /// so `settings.usesTerminal` isn't read here.
    public init(runner: any CommandRunner, locateGH: @escaping @Sendable () -> String?, settings: GitHub.Settings = .defaults) {
        self.runner = runner
        self.locateGH = locateGH
        self.settings = settings
    }

    /// The `gh` installed on this Mac, with these settings (see `GitHub.Settings`).
    public init(settings: GitHub.Settings = .defaults) {
        self.init(
            runner: ProcessRunner(
                environment: Self.environment(usesTerminal: settings.usesTerminal), usesTerminal: settings.usesTerminal
            ),
            locateGH: {
                Self.locateGH(
                    path: ProcessInfo.processInfo.environment["PATH"] ?? "", home: NSHomeDirectory(),
                    isExecutable: FileManager.default.isExecutableFile(atPath:)
                )
            },
            settings: settings
        )
    }

    /// An app started from the Finder does not get the shell's PATH, so the folders
    /// package managers use are searched too.
    public static func locateGH(path: String, home: String, isExecutable: (String) -> Bool) -> String? {
        let usual = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "\(home)/.local/bin", "\(home)/bin"]
        return (path.split(separator: ":").map(String.init) + usual).map { "\($0)/gh" }.first(where: isExecutable)
    }

    // MARK: Setup

    /// Whether this Mac has `gh`. Looks at the disk only, so it can be asked at any time.
    public var isInstalled: Bool { locateGH() != nil }

    /// Logs `gh` in through the browser. `onCode` gets what the person must type on GitHub;
    /// the call returns once they did. `gh` keeps the token.
    public func logIn(onCode: @escaping @Sendable (LoginCode) -> Void) async throws {
        let prompt = LoginPrompt(onCode: onCode)
        let result = try await execute(["auth", "login", "--web"], timeout: settings.loginTimeout, onErrorLine: prompt.read)

        guard result.exitCode == 0 else {
            throw GitHubError.failed(reason(in: result, skipping: LoginPrompt.isNotice))
        }
    }

    // MARK: Running gh

    /// The nodes of every page, read one page after the other until there are no more, or until
    /// there are `limit` nodes or more.
    public func allPages<Node>(limit: Int = .max, _ load: @Sendable (String?) async throws -> Page<Node>) async throws -> [Node] {
        var nodes: [Node] = []
        var cursor: String?

        repeat {
            let page = try await load(cursor)
            nodes += page.nodes.compactMap { $0 }
            cursor = page.pageInfo.hasNextPage ? page.pageInfo.endCursor : nil
        } while cursor != nil && nodes.count < limit

        return nodes
    }

    /// Asks GitHub's GraphQL API, and decodes what the answer has in `data`. Without a `timeout`, it uses the settings'
    /// `graphqlTimeout`. A time under 1 second, or NaN, is 1 second.
    public func graphql<T: Decodable>(
        _ query: String, variables: [String: String?] = [:], numbers: [String: Int] = [:], timeout: TimeInterval? = nil
    ) async throws -> T {
        // -f keeps every value a string; -F would turn an account named "123" into a number. Numbers
        // need -F, because GitHub refuses a string where its query asks for an Int.
        let fields = variables.compactMap { key, value in value.map { ["-f", "\(key)=\($0)"] } }.flatMap { $0 }
            + numbers.flatMap { ["-F", "\($0.key)=\($0.value)"] }
        let output = try await run(["api", "graphql", "-f", "query=\(query)"] + fields, timeout: timeout ?? settings.graphqlTimeout)

        do {
            return try Response<T>.decoder.decode(Response<T>.self, from: output).data
        } catch {
            throw GitHubError.failed("GitHub sent an answer this app cannot read")
        }
    }

    /// Runs `gh` with these arguments, and returns what it printed. Without a `timeout`, it uses the settings'
    /// `timeout`. A time under 1 second, or NaN, is 1 second.
    public func run(_ arguments: [String], timeout: TimeInterval? = nil) async throws -> Data {
        let result = try await execute(arguments, timeout: timeout ?? settings.timeout)
        return try output(of: result) { reason(in: $0) }
    }

    /// What `gh` printed, or the error its exit code and its messages mean. `reason` words any other failure.
    func output(of result: CommandResult, reason: (CommandResult) -> String) throws -> Data {
        // gh exits with 4 when it has no login, and `gh auth setup-git` says so in words.
        if result.exitCode == 4 || result.stderr.contains("HTTP 401") || result.stderr.contains("You are not logged into") {
            throw GitHubError.loggedOut
        }
        guard result.exitCode == 0 else {
            if result.stderr.contains("HTTP 404") { throw GitHubError.notFound }
            // A program gh started wanted to ask the person something and found no terminal: a hook that reads
            // /dev/tty, or git's own question when its prompts are on. "Device not configured" is how macOS says so.
            if ["/dev/tty", "Device not configured"].contains(where: result.stderr.contains) { throw GitHubError.needsTerminal }
            throw GitHubError.failed(reason(result))
        }

        return result.stdout
    }

    func execute(
        _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws -> CommandResult {
        guard let executable = locateGH() else { throw GitHubError.ghMissing }

        do {
            // At least 1 second (`asTimeLimit`) here too: a runner of your own gets what `ProcessRunner` would use.
            return try await runner.run(executable, arguments, timeout: timeout.asTimeLimit, onErrorLine: onErrorLine)
        } catch CommandError.timedOut {
            throw GitHubError.timedOut
        } catch let error as CancellationError {
            throw error
        } catch {
            throw GitHubError.failed(error.localizedDescription)
        }
    }

    /// The first line `gh` printed about a failure, without the words that only say where it happened.
    func reason(in result: CommandResult, skipping isSkipped: (String) -> Bool = { _ in false }) -> String {
        let lines = result.stderr.split(separator: "\n").map(String.init)
        guard let line = lines.first(where: { !$0.isBlank && !isSkipped($0) }) else {
            return "gh exited with code \(result.exitCode)"
        }
        let prefix = ["gh: ", "failed to authenticate via web browser: "].first(where: line.hasPrefix) ?? ""
        return String(line.dropFirst(prefix.count))
    }
}

/// Finds the code and the address in what `gh auth login --web` prints, one line at a time.
private final class LoginPrompt: @unchecked Sendable {
    private let onCode: @Sendable (LoginCode) -> Void
    private let lock = NSLock()
    private var code: String?

    init(onCode: @escaping @Sendable (LoginCode) -> Void) {
        self.onCode = onCode
    }

    /// Whether a line only guides the person, and so cannot be the reason of a failure.
    static func isNotice(_ line: String) -> Bool {
        line.hasPrefix("!") || line.hasPrefix("Open this URL")
    }

    /// `gh` prints the code first. Its words differ when it also copies the code.
    @Sendable func read(_ line: String) {
        if line.contains("ne-time code"), let match = line.firstMatch(of: /[A-Z0-9]{4}-[A-Z0-9]{4}/) {
            lock.withLock { code = String(match.output) }
        } else if line.hasPrefix("Open this URL"), let match = line.firstMatch(of: /https:\/\/\S+/),
            let url = URL(string: String(match.output)), let code = lock.withLock({ code }) {
            onCode(LoginCode(code: code, url: url))
        }
    }
}

private extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}
