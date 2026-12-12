import CommandRunning
import Foundation

/// Runs the git on this Mac.
struct GitCommandLine: Git.Client {
    /// git speaks English so that its failures can be recognized, and takes no lock it can do without: reading the
    /// status then never gets in the way of the person's own git commands. Without the terminal, it asks no questions.
    static func environment(usesTerminal: Bool) -> [String: String] {
        var environment = ["LC_ALL": "C", "GIT_OPTIONAL_LOCKS": "0"]
        if !usesTerminal { environment["GIT_TERMINAL_PROMPT"] = "0" }
        return environment
    }

    /// The git installed on this Mac, with these settings.
    static func live(settings: Git.Settings) -> GitCommandLine {
        let runner = ProcessRunner(environment: environment(usesTerminal: settings.usesTerminal), usesTerminal: settings.usesTerminal)
        return GitCommandLine(runner: runner, locateGit: {
            let environment = ProcessInfo.processInfo.environment
            return locateGit(
                path: environment["PATH"] ?? "", developerDirectory: developerDirectory(environment: environment),
                isExecutable: FileManager.default.isExecutableFile(atPath:)
            )
        }, settings: settings)
    }

    let runner: any CommandRunner
    private let locateGit: @Sendable () -> String?
    /// Whether git and SSH may ask the person questions in the app's terminal, and how long each command may take.
    let settings: Git.Settings

    init(runner: any CommandRunner, locateGit: @escaping @Sendable () -> String?, settings: Git.Settings = .defaults) {
        self.runner = runner
        self.locateGit = locateGit
        self.settings = settings
    }

    /// An app started from the Finder doesn't get the shell's PATH, so the folders package managers use are searched
    /// too. /usr/bin/git is Apple's stand-in: without the developer tools, running it opens their install dialog, so
    /// it counts only when the developer tools have git.
    static func locateGit(path: String, developerDirectory: String?, isExecutable: (String) -> Bool) -> String? {
        let standIn = "/usr/bin/git"
        // An empty folder, or one whose git is the stand-in itself ("/"), has no git of its own.
        let developerToolsHaveGit = developerDirectory.map { folder in
            let git = plain("\(folder)/usr/bin/git")
            return !folder.isEmpty && git != standIn && isExecutable(git)
        } ?? false
        let folders = path.split(separator: ":").map(String.init) + ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]
        for git in folders.map({ "\($0)/git" }) {
            if plain(git) == standIn {
                if developerToolsHaveGit { return standIn }
            } else if isExecutable(git) {
                return git
            }
        }
        return developerToolsHaveGit ? standIn : nil
    }

    /// The same path, written plainly: "/usr/bin//git", "/usr/bin/./git" and "/bin/../usr/bin/git" are "/usr/bin/git".
    private static func plain(_ path: String) -> String {
        (path as NSString).standardizingPath
    }

    /// Where the developer tools are: DEVELOPER_DIR, or the folder `xcode-select` chose, or the Command Line Tools.
    /// Reading the link is a look at the disk; `xcode-select -p` would start a process.
    static func developerDirectory(environment: [String: String]) -> String {
        environment["DEVELOPER_DIR"].flatMap { $0.isEmpty ? nil : $0 }
            ?? (try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link"))
            ?? "/Library/Developer/CommandLineTools"
    }

    var isInstalled: Bool { locateGit() != nil }

    func status(at directory: URL) async throws(Git.Error) -> Git.Status {
        try await Git.Status(porcelain: git(["status", "--porcelain=v2", "--branch", "-z"], at: directory))
    }

    func currentBranch(at directory: URL) async throws(Git.Error) -> String? {
        let name = try await String(decoding: git(["branch", "--show-current"], at: directory), as: UTF8.self)
            .trimmingCharacters(in: .newlines)
        return name.isEmpty ? nil : name
    }

    func branches(at directory: URL) async throws(Git.Error) -> [String] {
        try await String(decoding: git(["for-each-ref", "--format=%(refname:short)", "refs/heads/"], at: directory), as: UTF8.self)
            .split(separator: "\n").map(String.init)
    }

    func checkout(branch: String, at directory: URL) async throws(Git.Error) {
        // Checked first: a name that starts with "-" would be read as an option, and git refuses it here.
        _ = try await git(["check-ref-format", "--branch", branch], at: directory)
        // Hooks and large-file downloads run inside it.
        _ = try await git(["switch", branch], at: directory, timeout: settings.longTimeout)
    }

    func stage(_ paths: [String], at directory: URL) async throws(Git.Error) {
        guard !paths.isEmpty else { return }
        // Paths are from the top folder, as status gives them, so git runs there: with literal pathspecs, ":(top)x"
        // would be a file name too. After "--", a path can't be read as an option; with literal pathspecs, it isn't a
        // pattern ("photo[1].jpg", "*.txt") or pathspec magic (":!x") either.
        _ = try await git(["--literal-pathspecs", "add", "--"] + paths, at: topFolder(of: directory))
    }

    /// The top folder of the repository that holds `directory`.
    private func topFolder(of directory: URL) async throws(Git.Error) -> URL {
        var path = try await String(decoding: git(["rev-parse", "--show-toplevel"], at: directory), as: UTF8.self)
        // Only the newline that ends git's line: a folder's name may end with whitespace.
        if path.hasSuffix("\n") { path.removeLast() }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    func commit(message: String, at directory: URL) async throws(Git.Error) {
        // Commit hooks run inside it, and they may run tests.
        _ = try await git(["commit", "-m", message], at: directory, timeout: settings.longTimeout)
    }

    func pull(at directory: URL) async throws(Git.Error) {
        // Fast-forward only: no merge commit, and no rebase that could stop on a conflict.
        _ = try await git(batchSSH(at: directory) + ["pull", "--ff-only"], at: directory, timeout: settings.longTimeout)
    }

    func push(at directory: URL) async throws(Git.Error) {
        var arguments = ["push"]
        if let branch = try await currentBranch(at: directory) {
            let upstream = try await run(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"], at: directory, timeout: settings.timeout)
            let name = String(decoding: upstream.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            // A branch's first push, or the first push of a branch whose upstream has another name (one started from
            // origin/main), publishes it on origin under its own name. HEAD, not the name: git would read a name that
            // starts with "-" as an option.
            if upstream.exitCode != 0 || !name.hasSuffix("/\(branch)") { arguments += ["--set-upstream", "origin", "HEAD"] }
        }
        _ = try await git(batchSSH(at: directory) + arguments, at: directory, timeout: settings.longTimeout)
    }

    func fetch(at directory: URL) async throws(Git.Error) {
        _ = try await git(batchSSH(at: directory) + ["fetch"], at: directory, timeout: settings.longTimeout)
    }

    /// `-c core.sshCommand=<command> -o BatchMode=yes`: SSH fails instead of asking for a passphrase or about a host key.
    /// The person's own `core.sshCommand` is kept; exit 1 from `git config --get` means they have none. With the
    /// terminal, nothing: SSH may ask there.
    private func batchSSH(at directory: URL) async throws(Git.Error) -> [String] {
        guard !settings.usesTerminal else { return [] }
        let setting = try await run(["config", "--get", "core.sshCommand"], at: directory, timeout: settings.timeout)
        let command = setting.exitCode == 0 ? String(decoding: setting.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return ["-c", "core.sshCommand=\(command.isEmpty ? "ssh" : command) -o BatchMode=yes"]
    }

    /// Runs git in `directory` and returns what it printed; a failure becomes its `Git.Error`. Without a `timeout`, it
    /// uses the settings' `timeout`.
    func git(_ arguments: [String], at directory: URL, timeout: TimeInterval? = nil) async throws(Git.Error) -> Data {
        let result = try await run(arguments, at: directory, timeout: timeout ?? settings.timeout)
        guard result.exitCode == 0 else { throw Self.error(for: result) }
        return result.stdout
    }

    /// Runs `git -C <directory>` with these arguments, whatever its exit code.
    func run(_ arguments: [String], at directory: URL, timeout: TimeInterval) async throws(Git.Error) -> CommandResult {
        let executable = try executable()
        do {
            return try await runner.run(executable, ["-C", directory.path(percentEncoded: false)] + arguments, timeout: timeout)
        } catch CommandError.timedOut {
            throw .timedOut
        } catch is CancellationError {
            throw .cancelled
        } catch {
            throw .failed(error.localizedDescription, underlying: error)
        }
    }

    /// What a failed git command means, from its English output (LC_ALL=C).
    static func error(for result: CommandResult) -> Git.Error {
        let output = result.stderr + "\n" + String(decoding: result.stdout, as: UTF8.self)
        func says(_ phrases: String...) -> Bool { phrases.contains { output.contains($0) } }
        if says("not a git repository") { return .notARepository }
        if says("nothing to commit", "nothing added to commit", "no changes added to commit") { return .nothingToCommit }
        // A program that wanted to ask the person something found no terminal: a hook that reads /dev/tty, or git's
        // own question when its prompts are on. "Device not configured" is how macOS says there is none.
        if says("/dev/tty", "Device not configured") { return .needsTerminal }
        if says("Authentication failed", "could not read Username", "could not read Password", "Permission denied (publickey", "Host key verification failed") {
            return .authenticationFailed
        }
        if says("Not possible to fast-forward") { return .diverged }
        // "failed to push some refs" follows any failed push, a hook that failed on this Mac included.
        if says("[rejected]", "[remote rejected]") { return .rejected }
        let lines = result.stderr.split(separator: "\n").map(String.init)
        if let line = lines.first(where: { $0.hasPrefix("fatal: ") || $0.hasPrefix("error: ") }) { return .failed(String(line.dropFirst(7))) }
        if let line = lines.first(where: { !$0.allSatisfy(\.isWhitespace) }) { return .failed(line) }
        return .failed("git exited with code \(result.exitCode)")
    }

    /// The path of git, or `gitMissing`.
    private func executable() throws(Git.Error) -> String {
        guard let git = locateGit() else { throw .gitMissing }
        return git
    }
}
