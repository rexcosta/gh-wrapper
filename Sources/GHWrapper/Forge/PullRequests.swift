import Foundation

extension Forge {
    /// Changes from one branch, offered to another.
    public struct PullRequest: Sendable, Hashable {
        public enum State: Sendable, Hashable { case open, closed, merged }

        public let repository: RepositoryID
        public let number: Int
        public let title: String
        /// nil when empty.
        public let body: String?
        public let state: State
        public let isDraft: Bool
        /// A login; nil for a deleted account.
        public let author: String?
        /// The branch the changes come from.
        public let head: String
        /// The branch they go into.
        public let base: String
        public let url: URL
        public let createdAt: Date
        public let updatedAt: Date

        public init(
            repository: RepositoryID, number: Int, title: String, body: String?, state: State, isDraft: Bool,
            author: String?, head: String, base: String, url: URL, createdAt: Date, updatedAt: Date
        ) {
            self.repository = repository
            self.number = number
            self.title = title
            self.body = body
            self.state = state
            self.isDraft = isDraft
            self.author = author
            self.head = head
            self.base = base
            self.url = url
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    /// The pull requests of a forge's repositories.
    public protocol PullRequestsClient: Sendable {
        /// Newest first. `.closed` is closed without merging, `.merged` is merged. A `limit` of `Int.max` reads every one.
        func list(in repository: RepositoryID, state: PullRequestState, limit: Int) async throws(Error) -> [PullRequest]
        func get(_ number: Int, in repository: RepositoryID) async throws(Error) -> PullRequest
        /// `head`: the branch with the changes; for a branch in a fork, "owner:branch".
        func create(
            in repository: RepositoryID, title: String, body: String?, head: String, base: String, isDraft: Bool
        ) async throws(Error) -> PullRequest
        /// nil leaves a value as it is; an empty `body` clears it.
        func update(
            _ number: Int, in repository: RepositoryID, title: String?, body: String?, base: String?
        ) async throws(Error) -> PullRequest
        /// Throws `failed`, with the forge's reason, when the pull request can't be merged.
        func merge(_ number: Int, in repository: RepositoryID, method: MergeMethod) async throws(Error)
        func close(_ number: Int, in repository: RepositoryID) async throws(Error)
        /// A forge may need a `body` to request changes or to comment: GitHub does.
        func review(_ number: Int, in repository: RepositoryID, event: ReviewEvent, body: String?) async throws(Error)
    }
}

// The defaults: open pull requests, 30 of them. A requirement can't have default arguments, and an extension method
// with a requirement's full signature would become its default implementation, and call itself.
extension Forge.PullRequestsClient {
    /// The 30 newest open pull requests.
    public func list(in repository: Forge.RepositoryID) async throws(Forge.Error) -> [Forge.PullRequest] {
        try await list(in: repository, state: .open, limit: 30)
    }

    /// The 30 newest pull requests in `state`.
    public func list(in repository: Forge.RepositoryID, state: Forge.PullRequestState) async throws(Forge.Error) -> [Forge.PullRequest] {
        try await list(in: repository, state: state, limit: 30)
    }

    /// The newest open pull requests, up to `limit`.
    public func list(in repository: Forge.RepositoryID, limit: Int) async throws(Forge.Error) -> [Forge.PullRequest] {
        try await list(in: repository, state: .open, limit: limit)
    }
}
