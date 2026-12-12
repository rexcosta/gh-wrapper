import Foundation

extension Forge {
    /// Something on the forge the account is told about.
    public struct Notification: Sendable, Hashable, Identifiable {
        /// What a notification is about.
        public enum Kind: Sendable, Hashable { case pullRequest, issue, release, commit, discussion, other(String) }

        public let id: String
        public let title: String
        public let unread: Bool
        public let repository: RepositoryID
        public let kind: Kind
        /// Why it came, as the forge says it: "mention", "review_requested", …
        public let reason: String
        public let updatedAt: Date

        public init(id: String, title: String, unread: Bool, repository: RepositoryID, kind: Kind, reason: String, updatedAt: Date) {
            self.id = id
            self.title = title
            self.unread = unread
            self.repository = repository
            self.kind = kind
            self.reason = reason
            self.updatedAt = updatedAt
        }
    }

    /// The notifications of the account that is logged in.
    public protocol NotificationsClient: Sendable {
        /// The most recently updated first. `includingRead` false: unread ones only.
        func list(includingRead: Bool, limit: Int) async throws(Error) -> [Notification]
        func markAsRead(_ id: String) async throws(Error)
    }
}

// The defaults: unread notifications, 30 of them.
extension Forge.NotificationsClient {
    /// The 30 most recently updated unread notifications.
    public func list() async throws(Forge.Error) -> [Forge.Notification] {
        try await list(includingRead: false, limit: 30)
    }

    /// The 30 most recently updated notifications.
    public func list(includingRead: Bool) async throws(Forge.Error) -> [Forge.Notification] {
        try await list(includingRead: includingRead, limit: 30)
    }

    /// The most recently updated unread notifications, up to `limit`.
    public func list(limit: Int) async throws(Forge.Error) -> [Forge.Notification] {
        try await list(includingRead: false, limit: limit)
    }
}
