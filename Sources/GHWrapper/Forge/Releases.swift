import Foundation

extension Forge {
    /// A release of a repository.
    public struct Release: Sendable, Hashable {
        public let tag: String
        /// nil when the release has none.
        public let title: String?
        public let url: URL
        public let isDraft: Bool
        public let isPrerelease: Bool
        /// nil for a draft.
        public let publishedAt: Date?

        public init(tag: String, title: String?, url: URL, isDraft: Bool, isPrerelease: Bool, publishedAt: Date?) {
            self.tag = tag
            self.title = title
            self.url = url
            self.isDraft = isDraft
            self.isPrerelease = isPrerelease
            self.publishedAt = publishedAt
        }
    }

    /// The releases of a forge's repositories.
    public protocol ReleasesClient: Sendable {
        /// Newest first, drafts included.
        func list(in repository: RepositoryID, limit: Int) async throws(Error) -> [Release]
        /// The newest published release that isn't a prerelease; nil when the repository has none.
        func latest(in repository: RepositoryID) async throws(Error) -> Release?
        func create(
            in repository: RepositoryID, tag: String, title: String, notes: String?, isDraft: Bool, isPrerelease: Bool
        ) async throws(Error) -> Release
    }
}

// The default: 30 releases.
extension Forge.ReleasesClient {
    /// The 30 newest releases.
    public func list(in repository: Forge.RepositoryID) async throws(Forge.Error) -> [Forge.Release] {
        try await list(in: repository, limit: 30)
    }
}
