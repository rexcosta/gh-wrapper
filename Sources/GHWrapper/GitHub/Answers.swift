// Parts that several of GitHub's REST answers share.

/// An account in GitHub's answers.
struct AccountAnswer: Decodable {
    var login: String
}

extension Optional<AccountAnswer> {
    /// The login of an author; nil for a deleted account, which GitHub shows as "ghost".
    var author: String? { flatMap { $0.login == "ghost" ? nil : $0.login } }
}

extension Optional<String> {
    /// nil for "" too: GitHub sends either one for "none".
    var nonEmpty: String? { flatMap { $0.isEmpty ? nil : $0 } }
}
