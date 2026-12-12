import Foundation

/// Issues through GitHub's REST API, with `gh api`.
struct GitHubIssues: Forge.IssuesClient {
    let cli: GitHubCLI

    func list(in repository: Forge.RepositoryID, state: Forge.IssueState, limit: Int) async throws(Forge.Error) -> [Forge.Issue] {
        try await withForgeErrors {
            let path = try repository.restPath("issues")
            // GitHub's issue list has pull requests too, which are dropped: full pages need fewer calls.
            let issues = try await cli.allRESTPages(limit: limit, perPage: 100, keeping: { !$0.isPullRequest }) { page, perPage in
                let answer: Data = try await cli.rest(.get, path, fields: [
                    .text("state", state.name), .number("per_page", perPage), .number("page", page),
                ])
                return try GitHubCLI.restDecoder.decode([IssueAnswer].self, from: answer)
            }
            return issues.map(\.issue)
        }
    }

    func get(_ number: Int, in repository: Forge.RepositoryID) async throws(Forge.Error) -> Forge.Issue {
        try await withForgeErrors {
            try await issue(from: cli.rest(.get, repository.restPath("issues", String(number))))
        }
    }

    func create(
        in repository: Forge.RepositoryID, title: String, body: String?, labels: [String], assignees: [String]
    ) async throws(Forge.Error) -> Forge.Issue {
        try await withForgeErrors {
            var fields: [GitHubCLI.Field] = [.text("title", title)]
            if let body { fields.append(.text("body", body)) }
            fields += labels.map { .text("labels[]", $0) } + assignees.map { .text("assignees[]", $0) }
            return try await issue(from: cli.rest(.post, repository.restPath("issues"), fields: fields))
        }
    }

    func close(_ number: Int, in repository: Forge.RepositoryID) async throws(Forge.Error) {
        try await withForgeErrors {
            try await cli.rest(.patch, repository.restPath("issues", String(number)), fields: [.text("state", "closed")])
        }
    }

    func addComment(to number: Int, in repository: Forge.RepositoryID, body: String) async throws(Forge.Error) {
        try await withForgeErrors {
            try await cli.rest(.post, repository.restPath("issues", String(number), "comments"), fields: [.text("body", body)])
        }
    }

    /// Reads an issue from GitHub's answer. GitHub answers for a pull request's number too: that is not an issue.
    private func issue(from answer: Data) throws -> Forge.Issue {
        let issue = try GitHubCLI.restDecoder.decode(IssueAnswer.self, from: answer)
        guard !issue.isPullRequest else { throw Forge.Error.notFound }
        return issue.issue
    }
}

private extension Forge.IssueState {
    /// GitHub's name for it.
    var name: String {
        switch self {
        case .open: "open"
        case .closed: "closed"
        case .all: "all"
        }
    }
}

/// An issue as GitHub's REST API gives it: only what the model needs. Search answers with the same shape.
struct IssueAnswer: Decodable {
    /// A label: an object with a name, or a name alone.
    struct Label: Decodable {
        private enum CodingKeys: String, CodingKey { case name }
        var name: String

        init(from decoder: any Decoder) throws {
            if let name = try? decoder.singleValueContainer().decode(String.self) {
                self.name = name
            } else {
                name = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .name)
            }
        }
    }

    /// Only there for a pull request.
    struct PullRequestLink: Decodable {}

    var number: Int
    var title: String
    var body: String?
    var state: String
    var user: AccountAnswer?
    var labels: [Label]?
    var assignees: [AccountAnswer]?
    var htmlUrl: URL
    var repositoryUrl: URL
    var createdAt: Date
    var updatedAt: Date
    var pullRequest: PullRequestLink?

    var isPullRequest: Bool { pullRequest != nil }

    var issue: Forge.Issue {
        // "https://api.github.com/repos/<owner>/<name>"
        let path = repositoryUrl.pathComponents
        return Forge.Issue(
            repository: Forge.RepositoryID(owner: path.dropLast().last ?? "", name: path.last ?? ""),
            number: number,
            title: title,
            body: body.nonEmpty,
            state: state == "open" ? .open : .closed,
            author: user.author,
            labels: (labels ?? []).map(\.name),
            assignees: (assignees ?? []).map(\.login),
            url: htmlUrl,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}
