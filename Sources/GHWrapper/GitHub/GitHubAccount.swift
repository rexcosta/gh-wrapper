import Foundation

/// The account `gh` is logged in as on github.com.
struct GitHubAccount: Forge.AccountClient {
    let cli: GitHubCLI

    var isInstalled: Bool { cli.isInstalled }

    func isAuthenticated() async throws(Forge.Error) -> Bool {
        do {
            _ = try await currentUser()
            return true
        } catch .loggedOut {
            return false
        }
    }

    func currentUser() async throws(Forge.Error) -> Forge.User {
        try await withForgeErrors {
            let answer: Data = try await cli.rest(.get, "user")
            let user = try GitHubCLI.restDecoder.decode(UserAnswer.self, from: answer)
            return Forge.User(login: user.login, name: user.name, email: user.email)
        }
    }

    func logIn(onCode: @escaping @Sendable (Forge.LoginCode) -> Void) async throws(Forge.Error) {
        try await withForgeErrors { try await cli.logIn(onCode: onCode) }
    }

    func logOut() async throws(Forge.Error) {
        let login: String
        do {
            login = try await currentUser().login
        } catch .loggedOut {
            return
        }
        // With several accounts, gh won't choose one without a prompt: the account is named.
        try await withForgeErrors { try await cli.run(["auth", "logout", "--hostname", "github.com", "--user", login]) }
    }

    func setUpGit() async throws(Forge.Error) {
        try await withForgeErrors { try await cli.run(["auth", "setup-git", "--hostname", "github.com"]) }
    }
}

/// The account GitHub answers with: only what the model needs.
private struct UserAnswer: Decodable {
    var login: String
    var name: String?
    var email: String?
}
