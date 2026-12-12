import Foundation

extension Forge.Error {
    /// What a GitHub client throws for an error of `GitHubCLI`, of decoding, or of a cancelled task.
    init(converting error: any Swift.Error) {
        switch error {
        case let error as Forge.Error:
            self = error
        case let error as GitHubError:
            switch error {
            case .ghMissing: self = .notInstalled
            case .loggedOut: self = .loggedOut
            case .timedOut: self = .timedOut
            case .notFound: self = .notFound
            case .needsTerminal: self = .needsTerminal
            case .failed(let message): self = .failed(message, underlying: error)
            }
        case is CancellationError:
            self = .cancelled
        case is DecodingError:
            self = .failed("GitHub sent an answer this app cannot read", underlying: error)
        default:
            self = .failed(error.localizedDescription, underlying: error)
        }
    }
}

/// Runs `body`, and throws what it throws as a `Forge.Error`.
@discardableResult
func withForgeErrors<T>(_ body: () async throws -> T) async throws(Forge.Error) -> T {
    do {
        return try await body()
    } catch {
        throw Forge.Error(converting: error)
    }
}
