import Foundation

/// git, run on this Mac, for local repositories. It works with any remote, and doesn't need GHWrapper.
public enum Git {
    /// A client that runs the git installed on this Mac, with these settings: whether git shares the app's terminal,
    /// and how long each command may take (see `Settings`).
    public static func client(settings: Settings = .defaults) -> any Git.Client {
        GitCommandLine.live(settings: settings)
    }
}

extension Git {
    // Inside `extension Git`, `Error` is `Git.Error`.
    /// What can be done in a local repository. Every method runs git in `directory`.
    public protocol Client: Sendable {
        /// Whether git is on this Mac. Looks at the disk only, and never opens the "install developer tools" dialog.
        var isInstalled: Bool { get }
        func status(at directory: URL) async throws(Error) -> Status
        /// nil when no branch is checked out (a detached HEAD, common in CI).
        func currentBranch(at directory: URL) async throws(Error) -> String?
        func branches(at directory: URL) async throws(Error) -> [String]
        /// Also makes a local branch from a matching remote one. Hooks run too: it may take up to the settings'
        /// `longTimeout`, 10 minutes by default.
        func checkout(branch: String, at directory: URL) async throws(Error)
        /// Paths are relative to the repository's top folder, as `status` gives them, whichever folder `directory` is.
        /// They're paths, not patterns: `["."]` stages everything in the repository.
        func stage(_ paths: [String], at directory: URL) async throws(Error)
        /// Commit hooks run too: it may take up to the settings' `longTimeout`, 10 minutes by default.
        func commit(message: String, at directory: URL) async throws(Error)
        /// Fast-forward only: throws `diverged` instead of merging or rebasing.
        func pull(at directory: URL) async throws(Error)
        /// A branch's first push, or the first push of a branch whose upstream has another name, publishes it on `origin`
        /// under its own name and sets that as its upstream.
        func push(at directory: URL) async throws(Error)
        func fetch(at directory: URL) async throws(Error)
    }
}
