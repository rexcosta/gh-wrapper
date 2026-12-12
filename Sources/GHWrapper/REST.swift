import CommandRunning
import Foundation

extension GitHubCLI {
    /// The version of GitHub's REST API every call asks for, so its answers keep their shape.
    static let restAPIVersion = "2026-03-10"

    public enum HTTPMethod: String, Sendable {
        case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE"
    }

    /// A parameter of a REST call. Lists: `.text("labels[]", "bug")`, once per item. Maps: `.text("inputs[name]", "value")`.
    public struct Field: Sendable {
        let arguments: [String]

        /// Text, sent with `-f`: `gh` never reads it from a file or turns it into a number.
        public static func text(_ name: String, _ value: String) -> Field { Field(arguments: ["-f", "\(name)=\(value)"]) }
        /// A number, sent with `-F`.
        public static func number(_ name: String, _ value: Int) -> Field { Field(arguments: ["-F", "\(name)=\(value)"]) }
        /// `true` or `false`, sent with `-F`.
        public static func bool(_ name: String, _ value: Bool) -> Field { Field(arguments: ["-F", "\(name)=\(value)"]) }
    }

    /// Calls GitHub's REST API, and returns what `gh` printed: nothing after HTTP 204. The method is always given,
    /// because `gh` turns a call with fields into a POST. The fields of a GET go into its query. Without a `timeout`,
    /// it uses the settings' `timeout`. A time under 1 second, or NaN, is 1 second.
    @discardableResult
    public func rest(_ method: HTTPMethod, _ path: String, fields: [Field] = [], timeout: TimeInterval? = nil) async throws -> Data {
        let arguments = ["api", path, "--method", method.rawValue, "-H", "X-GitHub-Api-Version: \(Self.restAPIVersion)"]
            + fields.flatMap(\.arguments)
        let result = try await execute(arguments, timeout: timeout ?? settings.timeout)
        return try output(of: result) { Self.refusal(in: $0.stdout) ?? reason(in: $0) }
    }

    /// Calls GitHub's REST API, and decodes the answer: snake_case keys as camelCase (`html_url` as `htmlUrl`),
    /// and dates in ISO 8601.
    public func rest<T: Decodable>(_ method: HTTPMethod, _ path: String, fields: [Field] = [], timeout: TimeInterval? = nil) async throws -> T {
        let answer: Data = try await rest(method, path, fields: fields, timeout: timeout)
        do {
            return try Self.restDecoder.decode(T.self, from: answer)
        } catch {
            throw GitHubError.failed("GitHub sent an answer this app cannot read")
        }
    }

    /// Reads a REST list page by page. `load` gets the page number, from 1, and the page size, and returns that page's
    /// items. Reading stops after a page with fewer items than the page size, or once `limit` items are kept. Items that
    /// `isKept` refuses are dropped and don't count toward the limit. Returns at most `limit` items, and none when
    /// `limit` is below 1.
    ///
    /// `perPage` is the page size, from 1 to 100. By default it is the limit, up to 100, which suits a list that keeps
    /// every item. A list that drops items needs fewer calls with full pages: `perPage: 100`.
    public func allRESTPages<Item>(
        limit: Int, perPage: Int? = nil, keeping isKept: @Sendable (Item) -> Bool = { _ in true },
        _ load: @Sendable (_ page: Int, _ perPage: Int) async throws -> [Item]
    ) async throws -> [Item] {
        guard limit > 0 else { return [] }
        // At least 1: an empty page then always ends the list.
        let perPage = max(1, min(100, perPage ?? limit))
        var kept: [Item] = []
        var page = 1

        while kept.count < limit {
            let items = try await load(page, perPage)
            kept += items.filter(isKept)
            // A short page is the last one: the items it brought, not the ones kept, say so.
            guard items.count >= perPage else { break }
            page += 1
        }

        return Array(kept.prefix(limit))
    }

    /// Reads REST answers: snake_case keys as camelCase (`html_url` as `htmlUrl`, not `htmlURL`), and dates in ISO 8601.
    static var restDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Why GitHub refused a call, in its own words: the `errors` of its answer. On standard error, `gh` only says
    /// "Validation Failed (HTTP 422)".
    private static func refusal(in answer: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: answer) as? [String: Any],
              let errors = object["errors"] as? [Any] else { return nil }
        let reasons = errors.compactMap { error -> String? in
            if let text = error as? String { return text }
            guard let error = error as? [String: Any] else { return nil }
            if let message = error["message"] as? String { return message }
            return describe(field: error["field"] as? String, resource: error["resource"] as? String, code: error["code"] as? String)
        }
        return reasons.isEmpty ? nil : reasons.joined(separator: "; ")
    }

    /// An error that has no message, in words: the field it names, and GitHub's code for what is wrong with it.
    private static func describe(field: String?, resource: String?, code: String?) -> String? {
        if code == "missing", let name = field ?? resource { return "\(name) does not exist" }
        guard let field, let code else { return nil }
        switch code {
        case "missing_field": return "\(field) is missing"
        case "invalid": return "\(field) is invalid"
        case "already_exists": return "\(field) already exists"
        case "unprocessable": return "\(field) can't be used"
        default: return "\(field): \(code)"
        }
    }
}
