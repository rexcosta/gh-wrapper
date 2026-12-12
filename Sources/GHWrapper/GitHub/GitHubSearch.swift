import Foundation

/// GitHub's search, through its REST API, with `gh api`.
struct GitHubSearch: Forge.SearchClient {
    /// GitHub serves the first 1000 results of a search, and refuses to page past them.
    private static let mostResults = 1000

    let cli: GitHubCLI

    func repositories(matching query: String, limit: Int) async throws(Forge.Error) -> [Forge.Repository] {
        try await withForgeErrors {
            try await cli.allRESTPages(limit: min(limit, Self.mostResults)) { page, perPage in
                let answer: Data = try await cli.rest(.get, "search/repositories", fields: [
                    .text("q", query), .number("per_page", perPage), .number("page", page),
                ])
                return try GitHubCLI.restDecoder.decode(SearchAnswer<RepositoryAnswer>.self, from: answer).items.map(\.repository)
            }
        }
    }

    func issues(matching query: String, limit: Int) async throws(Forge.Error) -> [Forge.Issue] {
        try await withForgeErrors {
            // "is:issue" leaves pull requests out, and any that come anyway are dropped.
            let issues = try await cli.allRESTPages(limit: min(limit, Self.mostResults), keeping: { !$0.isPullRequest }) { page, perPage in
                let answer: Data = try await cli.rest(.get, "search/issues", fields: [
                    .text("q", "\(query) is:issue"), .number("per_page", perPage), .number("page", page),
                ])
                return try GitHubCLI.restDecoder.decode(SearchAnswer<IssueAnswer>.self, from: answer).items
            }
            return issues.map(\.issue)
        }
    }
}

/// A page of search results, as GitHub's REST API gives it.
private struct SearchAnswer<Item: Decodable>: Decodable {
    var items: [Item]
}
