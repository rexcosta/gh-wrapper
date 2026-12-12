extension Forge {
    /// A branch of a repository, and the commit it points at.
    public struct Branch: Sendable, Hashable {
        public let name: String
        public let sha: String

        public init(name: String, sha: String) {
            self.name = name
            self.sha = sha
        }
    }

    /// The branches of a forge's repositories.
    public protocol BranchesClient: Sendable {
        /// Every branch.
        func list(in repository: RepositoryID) async throws(Error) -> [Branch]
        /// `reference`: a branch, a tag or a commit.
        func create(_ name: String, in repository: RepositoryID, from reference: String) async throws(Error)
        func delete(_ name: String, in repository: RepositoryID) async throws(Error)
    }
}
