extension Git {
    /// What every method of `Git.Client` throws.
    public enum Error: Swift.Error, Equatable {
        case gitMissing
        case notARepository
        case nothingToCommit
        /// The remote refused the login, or git found none it could use without asking.
        case authenticationFailed
        /// git, or a program it started (a hook, SSH), needed a terminal to ask the person something, and had none.
        case needsTerminal
        /// The remote refused the push: someone else pushed first, or a rule protects the branch.
        case rejected
        /// The branch and its remote have both changed, and pull fast-forwards only.
        case diverged
        /// No answer in time: git may still have done part of it.
        case timedOut
        /// A method added later that this client doesn't implement. Names the method.
        case notSupported(String)
        /// The task was cancelled.
        case cancelled
        /// Anything else: git's words, and the error underneath when there is one.
        case failed(String, underlying: (any Swift.Error)? = nil)

        /// Words an app can show to people.
        public var message: String {
            switch self {
            case .gitMissing: "git is not installed"
            case .notARepository: "This folder is not a git repository"
            case .nothingToCommit: "There is nothing to commit"
            case .authenticationFailed: "The remote refused the login"
            case .needsTerminal: "git needed a terminal to ask a question"
            case .rejected: "The remote refused the push"
            case .diverged: "This branch and its remote have both changed, so pull can't fast-forward"
            case .timedOut: "git took too long"
            case .notSupported(let method): "\(method) is not supported"
            case .cancelled: "Cancelled"
            case .failed(let message, _): message
            }
        }

        /// Compares the case and the message. `underlying` is left out: errors can't be compared. There is an arm for
        /// each case and no `default`, so a new case can't be forgotten here.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case (.gitMissing, .gitMissing), (.notARepository, .notARepository), (.nothingToCommit, .nothingToCommit),
                 (.authenticationFailed, .authenticationFailed), (.needsTerminal, .needsTerminal), (.rejected, .rejected),
                 (.diverged, .diverged),
                 (.timedOut, .timedOut), (.cancelled, .cancelled):
                true
            case (.notSupported(let a), .notSupported(let b)), (.failed(let a, _), .failed(let b, _)):
                a == b
            case (.gitMissing, _), (.notARepository, _), (.nothingToCommit, _), (.authenticationFailed, _), (.needsTerminal, _),
                 (.rejected, _), (.diverged, _), (.timedOut, _), (.notSupported, _), (.cancelled, _), (.failed, _):
                false
            }
        }
    }
}
