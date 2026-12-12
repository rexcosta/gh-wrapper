import Foundation

/// Repositories through GitHub's REST API, and clones through `gh repo clone`.
struct GitHubRepositories: Forge.RepositoriesClient {
    let cli: GitHubCLI

    func list(owner: String?, limit: Int) async throws(Forge.Error) -> [Forge.Repository] {
        try await withForgeErrors {
            let (path, picked) = try await listing(of: owner)
            return try await cli.allRESTPages(limit: limit) { page, perPage in
                let answer: Data = try await cli.rest(.get, path, fields: [
                    picked, .text("sort", "pushed"), .number("per_page", perPage), .number("page", page),
                ])
                return try GitHubCLI.restDecoder.decode([RepositoryAnswer].self, from: answer).map(\.repository)
            }
        }
    }

    func get(_ repository: Forge.RepositoryID) async throws(Forge.Error) -> Forge.Repository {
        try await withForgeErrors {
            let answer: Data = try await cli.rest(.get, repository.restPath())
            return try GitHubCLI.restDecoder.decode(RepositoryAnswer.self, from: answer).repository
        }
    }

    func clone(_ repository: Forge.RepositoryID, to destination: URL) async throws(Forge.Error) {
        // gh reads an argument that starts with "-" as an option, and one with "://" as a URL: only a name GitHub
        // could have is passed on.
        guard Forge.RepositoryID(repository.description) != nil, !repository.owner.hasPrefix("-") else { throw .notFound }
        do {
            try await withForgeErrors {
                let result = try await cli.execute(["repo", "clone", repository.description, destination.path(percentEncoded: false)], timeout: cli.settings.cloneTimeout)
                // git's "Cloning into …" progress line is no reason.
                _ = try cli.output(of: result) { cli.reason(in: $0, skipping: { $0.hasPrefix("Cloning into") }) }
            }
        } catch .failed(let message, _) where message.hasPrefix("GraphQL: Could not resolve to a Repository") {
            // gh looks the repository up first.
            throw .notFound
        }
    }

    func fork(_ repository: Forge.RepositoryID, into organization: String?) async throws(Forge.Error) -> Forge.Repository {
        try await withForgeErrors {
            let fields: [GitHubCLI.Field] = organization.map { [.text("organization", $0)] } ?? []
            let answer: Data = try await cli.rest(.post, repository.restPath("forks"), fields: fields)
            return try GitHubCLI.restDecoder.decode(RepositoryAnswer.self, from: answer).repository
        }
    }

    /// Where an owner's repositories are listed, and the field that picks them. An organization's own list has every
    /// repository this account can see; a user's list has only public ones.
    private func listing(of owner: String?) async throws -> (path: String, picked: GitHubCLI.Field) {
        guard let owner else { return ("user/repos", .text("affiliation", "owner")) }
        let answer: Data = try await cli.rest(.get, encodedPath(["users", owner]))
        let account = try GitHubCLI.restDecoder.decode(OwnerAnswer.self, from: answer)
        return account.type == "Organization"
            ? (try encodedPath(["orgs", owner, "repos"]), .text("type", "all"))
            : (try encodedPath(["users", owner, "repos"]), .text("type", "owner"))
    }
}

/// A repository as GitHub's REST API gives it: only what the model needs. Search answers with the same shape.
struct RepositoryAnswer: Decodable {
    var name: String
    var owner: AccountAnswer
    var htmlUrl: URL
    var description: String?
    var `private`: Bool
    var defaultBranch: String?

    var repository: Forge.Repository {
        Forge.Repository(
            id: Forge.RepositoryID(owner: owner.login, name: name),
            url: htmlUrl,
            description: description.nonEmpty,
            isPrivate: `private`,
            defaultBranch: defaultBranch
        )
    }
}

/// Whether an account is a user or an organization.
private struct OwnerAnswer: Decodable {
    var type: String
}
