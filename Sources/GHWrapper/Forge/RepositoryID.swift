extension Forge {
    /// A repository: its owner and its name.
    public struct RepositoryID: Hashable, Sendable, CustomStringConvertible, ExpressibleByStringLiteral {
        public var owner: String
        public var name: String

        public init(owner: String, name: String) {
            self.owner = owner
            self.name = name
        }

        /// "owner/name"; nil when the text is not in that form, or has characters GitHub doesn't allow in names.
        public init?(_ fullName: String) {
            let parts = fullName.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, Self.isOwner(parts[0]), Self.isName(parts[1]) else { return nil }
            self.init(owner: String(parts[0]), name: String(parts[1]))
        }

        /// A literal that is not "owner/name" is a programming error: it stops the app.
        public init(stringLiteral fullName: String) {
            guard let repository = Self(fullName) else { preconditionFailure("\"\(fullName)\" is not owner/name") }
            self = repository
        }

        /// "owner/name", with the letters as given.
        public var description: String { "\(owner)/\(name)" }

        /// Names are compared as GitHub compares them: letter case doesn't count.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.owner.lowercased() == rhs.owner.lowercased() && lhs.name.lowercased() == rhs.name.lowercased()
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(owner.lowercased())
            hasher.combine(name.lowercased())
        }

        /// ASCII letters, digits, "-" and "_": github.com's managed accounts have a "_".
        private static func isOwner(_ text: Substring) -> Bool {
            !text.isEmpty && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        }

        /// ASCII letters, digits, "-", "_" and ".", but not "." or "..".
        private static func isName(_ text: Substring) -> Bool {
            !text.isEmpty && text != "." && text != ".."
                && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == ".") }
        }
    }
}
