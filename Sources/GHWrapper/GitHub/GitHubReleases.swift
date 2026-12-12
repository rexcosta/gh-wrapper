import Foundation

/// Releases through GitHub's REST API, with `gh api`.
struct GitHubReleases: Forge.ReleasesClient {
    let cli: GitHubCLI

    func list(in repository: Forge.RepositoryID, limit: Int) async throws(Forge.Error) -> [Forge.Release] {
        try await withForgeErrors {
            let path = try repository.restPath("releases")
            return try await cli.allRESTPages(limit: limit) { page, perPage in
                let answer: Data = try await cli.rest(.get, path, fields: [.number("per_page", perPage), .number("page", page)])
                return try GitHubCLI.restDecoder.decode([ReleaseAnswer].self, from: answer).map(\.release)
            }
        }
    }

    func latest(in repository: Forge.RepositoryID) async throws(Forge.Error) -> Forge.Release? {
        do {
            return try await withForgeErrors {
                try await release(from: cli.rest(.get, repository.restPath("releases", "latest")))
            }
        } catch .notFound {
            // GitHub says the same for a repository without releases and for no repository at all: the repository tells
            // them apart.
            try await withForgeErrors { try await cli.rest(.get, repository.restPath()) }
            return nil
        }
    }

    func create(
        in repository: Forge.RepositoryID, tag: String, title: String, notes: String?, isDraft: Bool, isPrerelease: Bool
    ) async throws(Forge.Error) -> Forge.Release {
        try await withForgeErrors {
            var fields: [GitHubCLI.Field] = [.text("tag_name", tag), .text("name", title)]
            if let notes { fields.append(.text("body", notes)) }
            fields += [.bool("draft", isDraft), .bool("prerelease", isPrerelease)]
            return try await release(from: cli.rest(.post, repository.restPath("releases"), fields: fields))
        }
    }

    private func release(from answer: Data) throws -> Forge.Release {
        try GitHubCLI.restDecoder.decode(ReleaseAnswer.self, from: answer).release
    }
}

/// A release as GitHub's REST API gives it: only what the model needs.
private struct ReleaseAnswer: Decodable {
    var tagName: String
    var name: String?
    var htmlUrl: URL
    var draft: Bool
    var prerelease: Bool
    var publishedAt: Date?

    var release: Forge.Release {
        Forge.Release(tag: tagName, title: name.nonEmpty, url: htmlUrl, isDraft: draft, isPrerelease: prerelease, publishedAt: publishedAt)
    }
}
