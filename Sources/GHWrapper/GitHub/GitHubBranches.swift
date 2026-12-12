import Foundation

/// Branches through GitHub's REST API, with `gh api`.
struct GitHubBranches: Forge.BranchesClient {
    let cli: GitHubCLI

    func list(in repository: Forge.RepositoryID) async throws(Forge.Error) -> [Forge.Branch] {
        try await withForgeErrors {
            let path = try repository.restPath("branches")
            return try await cli.allRESTPages(limit: .max) { page, perPage in
                let answer: Data = try await cli.rest(.get, path, fields: [.number("per_page", perPage), .number("page", page)])
                return try GitHubCLI.restDecoder.decode([BranchAnswer].self, from: answer).map {
                    Forge.Branch(name: $0.name, sha: $0.commit.sha)
                }
            }
        }
    }

    func create(_ name: String, in repository: Forge.RepositoryID, from reference: String) async throws(Forge.Error) {
        try await withForgeErrors {
            // The commit of a branch, a tag or a SHA. In the query, a reference keeps its slashes.
            let answer: Data = try await cli.rest(.get, repository.restPath("commits"), fields: [
                .text("sha", reference), .number("per_page", 1),
            ])
            guard let commit = try GitHubCLI.restDecoder.decode([CommitAnswer].self, from: answer).first else {
                throw Forge.Error.notFound
            }
            try await cli.rest(.post, repository.restPath("git", "refs"), fields: [
                .text("ref", "refs/heads/\(name)"), .text("sha", commit.sha),
            ])
        }
    }

    func delete(_ name: String, in repository: Forge.RepositoryID) async throws(Forge.Error) {
        // The slashes of a branch's name stay path separators: "feature/x" is refs/heads/feature/x.
        let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let path = try encodedPath(["repos", repository.owner, repository.name, "git", "refs", "heads"] + parts)
        do {
            try await withForgeErrors { try await cli.rest(.delete, path) }
        } catch .failed(let message, _) where message.hasPrefix("Reference does not exist") {
            // GitHub answers 422, not 404, for a branch that is already gone.
            throw .notFound
        }
    }
}

/// A branch as GitHub's REST API gives it.
private struct BranchAnswer: Decodable {
    var name: String
    var commit: CommitAnswer
}

/// A commit as GitHub's REST API gives it: its SHA.
private struct CommitAnswer: Decodable {
    var sha: String
}
