import Foundation

// The shapes that GitHub's GraphQL answers share.

struct Response<T: Decodable>: Decodable {
    var data: T

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// GitHub puts null in a list for an item the account may not see.
public struct Nodes<Node: Decodable>: Decodable {
    public var nodes: [Node?]
    public var found: [Node] { nodes.compactMap { $0 } }
}

public struct Page<Node: Decodable>: Decodable {
    public struct Info: Decodable, Sendable {
        public var hasNextPage: Bool
        public var endCursor: String?
    }

    public var pageInfo: Info
    public var nodes: [Node?]
}

extension Nodes: Sendable where Node: Sendable {}
extension Page: Sendable where Node: Sendable {}
