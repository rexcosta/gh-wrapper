import Foundation

/// Pull requests through GitHub's REST API, with `gh api`.
struct GitHubPullRequests: Forge.PullRequestsClient {
    let cli: GitHubCLI

    func list(in repository: Forge.RepositoryID, state: Forge.PullRequestState, limit: Int) async throws(Forge.Error) -> [Forge.PullRequest] {
        try await withForgeErrors {
            let path = try repository.restPath("pulls")
            return try await cli.allRESTPages(limit: limit, perPage: state.dropsSome ? 100 : nil, keeping: { state.keeps($0) }) { page, perPage in
                let answer: Data = try await cli.rest(.get, path, fields: [
                    .text("state", state.asked), .number("per_page", perPage), .number("page", page),
                ])
                return try GitHubCLI.restDecoder.decode([PullRequestAnswer].self, from: answer).map(\.pullRequest)
            }
        }
    }

    func get(_ number: Int, in repository: Forge.RepositoryID) async throws(Forge.Error) -> Forge.PullRequest {
        try await withForgeErrors {
            try await pullRequest(from: cli.rest(.get, repository.restPath("pulls", String(number))))
        }
    }

    func create(
        in repository: Forge.RepositoryID, title: String, body: String?, head: String, base: String, isDraft: Bool
    ) async throws(Forge.Error) -> Forge.PullRequest {
        try await withForgeErrors {
            var fields: [GitHubCLI.Field] = [.text("title", title), .text("head", head), .text("base", base)]
            if let body { fields.append(.text("body", body)) }
            fields.append(.bool("draft", isDraft))
            return try await pullRequest(from: cli.rest(.post, repository.restPath("pulls"), fields: fields))
        }
    }

    func update(
        _ number: Int, in repository: Forge.RepositoryID, title: String?, body: String?, base: String?
    ) async throws(Forge.Error) -> Forge.PullRequest {
        try await withForgeErrors {
            let fields: [GitHubCLI.Field] = [
                title.map { .text("title", $0) }, body.map { .text("body", $0) }, base.map { .text("base", $0) },
            ].compactMap { $0 }
            return try await pullRequest(from: cli.rest(.patch, repository.restPath("pulls", String(number)), fields: fields))
        }
    }

    func merge(_ number: Int, in repository: Forge.RepositoryID, method: Forge.MergeMethod) async throws(Forge.Error) {
        try await withForgeErrors {
            try await cli.rest(.put, repository.restPath("pulls", String(number), "merge"), fields: [.text("merge_method", method.name)])
        }
    }

    func close(_ number: Int, in repository: Forge.RepositoryID) async throws(Forge.Error) {
        try await withForgeErrors {
            try await cli.rest(.patch, repository.restPath("pulls", String(number)), fields: [.text("state", "closed")])
        }
    }

    func review(_ number: Int, in repository: Forge.RepositoryID, event: Forge.ReviewEvent, body: String?) async throws(Forge.Error) {
        try await withForgeErrors {
            // Without an event, GitHub leaves the review pending.
            var fields: [GitHubCLI.Field] = [.text("event", event.name)]
            if let body { fields.append(.text("body", body)) }
            try await cli.rest(.post, repository.restPath("pulls", String(number), "reviews"), fields: fields)
        }
    }

    /// Reads a pull request from GitHub's answer. The REST decoder is used directly, so a `DecodingError` stays itself.
    private func pullRequest(from answer: Data) throws -> Forge.PullRequest {
        try GitHubCLI.restDecoder.decode(PullRequestAnswer.self, from: answer).pullRequest
    }
}

private extension Forge.MergeMethod {
    /// GitHub's name for it.
    var name: String {
        switch self {
        case .merge: "merge"
        case .squash: "squash"
        case .rebase: "rebase"
        }
    }
}

private extension Forge.ReviewEvent {
    /// GitHub's name for it.
    var name: String {
        switch self {
        case .approve: "APPROVE"
        case .requestChanges: "REQUEST_CHANGES"
        case .comment: "COMMENT"
        }
    }
}

private extension Forge.PullRequestState {
    /// The state GitHub's list is asked for: merged pull requests are among the closed ones.
    var asked: String {
        switch self {
        case .open: "open"
        case .closed, .merged: "closed"
        case .all: "all"
        }
    }

    /// Whether GitHub's list has pull requests this one drops: merged and unmerged ones are both closed for GitHub.
    /// Such a list asks for full pages, so that fewer calls find enough.
    var dropsSome: Bool { self == .closed || self == .merged }

    /// Whether a pull request belongs in this list. GitHub can't leave out the merged or the unmerged ones itself.
    func keeps(_ pullRequest: Forge.PullRequest) -> Bool {
        switch self {
        case .open: pullRequest.state == .open
        case .closed: pullRequest.state == .closed
        case .merged: pullRequest.state == .merged
        case .all: true
        }
    }
}

/// A pull request as GitHub's REST API gives it: only what the model needs. `head.repo` is left out: it is null
/// when the fork was deleted.
private struct PullRequestAnswer: Decodable {
    struct Repository: Decodable { var name: String; var owner: AccountAnswer }
    struct Head: Decodable { var ref: String }
    struct Base: Decodable { var ref: String; var repo: Repository }

    var number: Int
    var title: String
    var body: String?
    var state: String
    var draft: Bool?
    var mergedAt: Date?
    var user: AccountAnswer?
    var head: Head
    var base: Base
    var htmlUrl: URL
    var createdAt: Date
    var updatedAt: Date

    var pullRequest: Forge.PullRequest {
        Forge.PullRequest(
            repository: Forge.RepositoryID(owner: base.repo.owner.login, name: base.repo.name),
            number: number,
            title: title,
            body: body.nonEmpty,
            state: mergedAt != nil ? .merged : state == "open" ? .open : .closed,
            isDraft: draft ?? false,
            author: user.author,
            head: head.ref,
            base: base.ref,
            url: htmlUrl,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}
