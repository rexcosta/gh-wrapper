import CommandRunning
import Foundation

extension GitHub {
    /// What a package user can change in the GitHub clients, for `GitHub(settings:)` and `GitHubCLI(settings:)`.
    /// Start from `defaults` and change only what you need. Times are in seconds: a time under 1 second, or NaN,
    /// becomes 1 second, and `.infinity` means no limit.
    public struct Settings: Sendable, Equatable {
        /// Whether `gh` and what it starts (git, SSH, hooks) share the app's terminal. Off: nothing waits for a person,
        /// and a question that has to be asked throws `needsTerminal`. On, for a command-line tool: the git that gh
        /// starts may ask in the app's terminal, and a call waits for the answer up to its time limit. gh's own
        /// questions stay off either way: its answers are read, not shown. Off by default. A runner of your own decides
        /// for itself: `GitHubCLI(runner:locateGH:settings:)` doesn't read this.
        public var usesTerminal: Bool
        /// For each `gh` command without a limit of its own: 30 seconds by default. A typed call can run several, such
        /// as one per page of a list.
        public var timeout: TimeInterval { didSet { timeout = timeout.asTimeLimit } }
        /// For `graphql`: 2 minutes by default.
        public var graphqlTimeout: TimeInterval { didSet { graphqlTimeout = graphqlTimeout.asTimeLimit } }
        /// For `clone`: 10 minutes by default.
        public var cloneTimeout: TimeInterval { didSet { cloneTimeout = cloneTimeout.asTimeLimit } }
        /// For `logIn`: 16 minutes by default. GitHub's login codes last 15, and `gh` says so when one expires.
        public var loginTimeout: TimeInterval { didSet { loginTimeout = loginTimeout.asTimeLimit } }

        public init(
            usesTerminal: Bool = false, timeout: TimeInterval = 30, graphqlTimeout: TimeInterval = 120,
            cloneTimeout: TimeInterval = 600, loginTimeout: TimeInterval = 960
        ) {
            self.usesTerminal = usesTerminal
            self.timeout = timeout.asTimeLimit
            self.graphqlTimeout = graphqlTimeout.asTimeLimit
            self.cloneTimeout = cloneTimeout.asTimeLimit
            self.loginTimeout = loginTimeout.asTimeLimit
        }

        /// No terminal, and the limits each field names.
        public static let defaults = Settings()
    }
}
