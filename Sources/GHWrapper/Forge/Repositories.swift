import Foundation

extension Forge {
    /// A repository on the forge.
    public struct Repository: Sendable, Hashable, Identifiable {
        public let id: RepositoryID
        public let url: URL
        /// nil when the repository has none.
        public let description: String?
        public let isPrivate: Bool
        public let defaultBranch: String?

        public var owner: String { id.owner }
        public var name: String { id.name }

        public init(id: RepositoryID, url: URL, description: String?, isPrivate: Bool, defaultBranch: String?) {
            self.id = id
            self.url = url
            self.description = description
            self.isPrivate = isPrivate
            self.defaultBranch = defaultBranch
        }
    }

    /// The repositories of the forge.
    public protocol RepositoriesClient: Sendable {
        /// The most recently pushed first. `owner` nil: the repositories of the account that is logged in, private ones
        /// included. Otherwise an organization's repositories, or a user's public ones.
        func list(owner: String?, limit: Int) async throws(Error) -> [Repository]
        func get(_ repository: RepositoryID) async throws(Error) -> Repository
        /// Clones into `destination`, a new folder. It may take long: up to `GitHub.Settings.cloneTimeout` for GitHub,
        /// 10 minutes by default.
        func clone(_ repository: RepositoryID, to destination: URL) async throws(Error)
        /// The fork, in the account that is logged in or in `organization`. The forge may still be copying it.
        func fork(_ repository: RepositoryID, into organization: String?) async throws(Error) -> Repository
    }
}

// The defaults: the account that is logged in, 30 repositories.
extension Forge.RepositoriesClient {
    /// The 30 most recently pushed repositories of the account that is logged in.
    public func list() async throws(Forge.Error) -> [Forge.Repository] {
        try await list(owner: nil, limit: 30)
    }

    /// The 30 most recently pushed repositories of `owner`.
    public func list(owner: String?) async throws(Forge.Error) -> [Forge.Repository] {
        try await list(owner: owner, limit: 30)
    }

    /// The most recently pushed repositories of the account that is logged in, up to `limit`.
    public func list(limit: Int) async throws(Forge.Error) -> [Forge.Repository] {
        try await list(owner: nil, limit: limit)
    }
}
