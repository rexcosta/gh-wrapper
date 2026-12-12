import Foundation

/// Notifications through GitHub's REST API, with `gh api`.
struct GitHubNotifications: Forge.NotificationsClient {
    let cli: GitHubCLI

    func list(includingRead: Bool, limit: Int) async throws(Forge.Error) -> [Forge.Notification] {
        try await withForgeErrors {
            // GitHub serves at most 50 notifications a page.
            try await cli.allRESTPages(limit: limit, perPage: min(limit, 50)) { page, perPage in
                let answer: Data = try await cli.rest(.get, "notifications", fields: [
                    .bool("all", includingRead), .number("per_page", perPage), .number("page", page),
                ])
                return try GitHubCLI.restDecoder.decode([NotificationAnswer].self, from: answer).map(\.notification)
            }
        }
    }

    func markAsRead(_ id: String) async throws(Forge.Error) {
        let path = try encodedPath(["notifications", "threads", id])
        try await withForgeErrors { try await cli.rest(.patch, path) }
    }
}

/// A notification as GitHub's REST API gives it: only what the model needs.
private struct NotificationAnswer: Decodable {
    struct Repository: Decodable {
        var name: String
        var owner: AccountAnswer
    }

    struct Subject: Decodable {
        var title: String
        var type: String
    }

    var id: String
    var repository: Repository
    var subject: Subject
    var reason: String
    var unread: Bool
    var updatedAt: Date

    var notification: Forge.Notification {
        Forge.Notification(
            id: id, title: subject.title, unread: unread, repository: Forge.RepositoryID(owner: repository.owner.login, name: repository.name),
            kind: Forge.Notification.Kind(subject.type), reason: reason, updatedAt: updatedAt
        )
    }
}

private extension Forge.Notification.Kind {
    /// From GitHub's name for it.
    init(_ name: String) {
        switch name {
        case "PullRequest": self = .pullRequest
        case "Issue": self = .issue
        case "Release": self = .release
        case "Commit": self = .commit
        case "Discussion": self = .discussion
        default: self = .other(name)
        }
    }
}
