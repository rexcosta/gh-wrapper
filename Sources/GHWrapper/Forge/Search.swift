extension Forge {
    /// The forge's search, across every repository the account can see.
    public protocol SearchClient: Sendable {
        /// The best matches first. The forge decides how many results it serves: GitHub serves 1000 at most.
        func repositories(matching query: String, limit: Int) async throws(Error) -> [Repository]
        /// Issues only: pull requests that the search also finds are left out.
        func issues(matching query: String, limit: Int) async throws(Error) -> [Issue]
    }
}

// The default: 30 results.
extension Forge.SearchClient {
    /// The 30 best matching repositories.
    public func repositories(matching query: String) async throws(Forge.Error) -> [Forge.Repository] {
        try await repositories(matching: query, limit: 30)
    }

    /// The 30 best matching issues.
    public func issues(matching query: String) async throws(Forge.Error) -> [Forge.Issue] {
        try await issues(matching: query, limit: 30)
    }
}
