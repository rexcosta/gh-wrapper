import Foundation

extension Forge {
    /// An issue of a repository. Pull requests are not issues here.
    public struct Issue: Sendable, Hashable {
        public enum State: Sendable, Hashable { case open, closed }

        public let repository: RepositoryID
        public let number: Int
        public let title: String
        /// nil when empty.
        public let body: String?
        public let state: State
        /// A login; nil for a deleted account.
        public let author: String?
        public let labels: [String]
        /// Logins.
        public let assignees: [String]
        public let url: URL
        public let createdAt: Date
        public let updatedAt: Date

        public init(
            repository: RepositoryID, number: Int, title: String, body: String?, state: State, author: String?,
            labels: [String], assignees: [String], url: URL, createdAt: Date, updatedAt: Date
        ) {
            self.repository = repository
            self.number = number
            self.title = title
            self.body = body
            self.state = state
            self.author = author
            self.labels = labels
            self.assignees = assignees
            self.url = url
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    /// The issues of a forge's repositories.
    public protocol IssuesClient: Sendable {
        /// Newest first, without pull requests. A `limit` of `Int.max` reads every one.
        func list(in repository: RepositoryID, state: IssueState, limit: Int) async throws(Error) -> [Issue]
        /// Throws `notFound` for a pull request's number too.
        func get(_ number: Int, in repository: RepositoryID) async throws(Error) -> Issue
        func create(
            in repository: RepositoryID, title: String, body: String?, labels: [String], assignees: [String]
        ) async throws(Error) -> Issue
        func close(_ number: Int, in repository: RepositoryID) async throws(Error)
        /// Works on pull requests too.
        func addComment(to number: Int, in repository: RepositoryID, body: String) async throws(Error)
    }
}

// The defaults: open issues, 30 of them.
extension Forge.IssuesClient {
    /// The 30 newest open issues.
    public func list(in repository: Forge.RepositoryID) async throws(Forge.Error) -> [Forge.Issue] {
        try await list(in: repository, state: .open, limit: 30)
    }

    /// The 30 newest issues in `state`.
    public func list(in repository: Forge.RepositoryID, state: Forge.IssueState) async throws(Forge.Error) -> [Forge.Issue] {
        try await list(in: repository, state: state, limit: 30)
    }

    /// The newest open issues, up to `limit`.
    public func list(in repository: Forge.RepositoryID, limit: Int) async throws(Forge.Error) -> [Forge.Issue] {
        try await list(in: repository, state: .open, limit: limit)
    }
}
