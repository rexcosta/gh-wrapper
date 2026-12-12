import Foundation

/// The characters that stay as they are in a part of a path. `CharacterSet.alphanumerics` would also keep letters
/// that aren't ASCII.
private let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

/// A REST path from its parts, each percent-encoded, so that a value can't add a part, a query or a placeholder of
/// `gh`. A part that is empty, "." or ".." names nothing on GitHub, and could reach another endpoint: it throws
/// `notFound` before `gh` runs.
func encodedPath(_ parts: [String]) throws(Forge.Error) -> String {
    var path: [String] = []
    for part in parts {
        guard !part.isEmpty, part != ".", part != "..",
              let encoded = part.addingPercentEncoding(withAllowedCharacters: unreserved) else { throw .notFound }
        path.append(encoded)
    }
    return path.joined(separator: "/")
}

extension Forge.RepositoryID {
    /// "repos/<owner>/<name>/<more>…", encoded as `encodedPath` does.
    func restPath(_ more: String...) throws(Forge.Error) -> String {
        try encodedPath(["repos", owner, name] + more)
    }
}
