import Foundation

extension Git {
    /// The state of a repository: its branch, and what changed since its last commit. Paths are relative to the
    /// repository's top folder, whichever folder was asked; a new folder is listed once, as "name/".
    public struct Status: Sendable, Hashable {
        /// A file that changed.
        public struct Change: Sendable, Hashable {
            public enum Kind: Sendable, Hashable { case added, modified, deleted, renamed, copied, typeChanged, conflicted }

            public let path: String
            /// For renames and copies.
            public let originalPath: String?
            /// The change in the index, which the next commit takes; nil when none.
            public let staged: Kind?
            /// The change in the files, not staged yet; nil when none.
            public let unstaged: Kind?

            public init(path: String, originalPath: String?, staged: Kind?, unstaged: Kind?) {
                self.path = path
                self.originalPath = originalPath
                self.staged = staged
                self.unstaged = unstaged
            }
        }

        /// nil when no branch is checked out.
        public let branch: String?
        public let upstream: String?
        /// Commits the branch has that its upstream hasn't.
        public let ahead: Int
        /// Commits the upstream has that the branch hasn't.
        public let behind: Int
        public let changes: [Change]
        public let untracked: [String]

        public var isClean: Bool { changes.isEmpty && untracked.isEmpty }

        public init(branch: String?, upstream: String?, ahead: Int, behind: Int, changes: [Change], untracked: [String]) {
            self.branch = branch
            self.upstream = upstream
            self.ahead = ahead
            self.behind = behind
            self.changes = changes
            self.untracked = untracked
        }
    }
}

extension Git.Status {
    /// Reads `git status --porcelain=v2 --branch -z`: records separated by NUL; a rename's original path is the record
    /// after it. Unknown records are skipped.
    init(porcelain output: Data) {
        var branch: String?, upstream: String?, ahead = 0, behind = 0
        var changes: [Change] = [], untracked: [String] = []
        var records = String(decoding: output, as: UTF8.self).split(separator: "\0").map(String.init)[...]
        while let record = records.popFirst() {
            if record.hasPrefix("# branch.head ") {
                let name = String(record.dropFirst("# branch.head ".count))
                branch = name == "(detached)" ? nil : name
            } else if record.hasPrefix("# branch.upstream ") {
                upstream = String(record.dropFirst("# branch.upstream ".count))
            } else if record.hasPrefix("# branch.ab ") {
                let counts = record.dropFirst("# branch.ab ".count).split(separator: " ")   // "+1 -0"
                ahead = counts.first.flatMap { Int($0.dropFirst()) } ?? 0
                behind = counts.dropFirst().first.flatMap { Int($0.dropFirst()) } ?? 0
            } else if record.hasPrefix("1 ") {
                let fields = record.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: false)
                if fields.count == 9 { changes.append(Change(path: String(fields[8]), originalPath: nil, xy: fields[1])) }
            } else if record.hasPrefix("2 ") {
                let fields = record.split(separator: " ", maxSplits: 9, omittingEmptySubsequences: false)
                let original = records.popFirst()
                if fields.count == 10 { changes.append(Change(path: String(fields[9]), originalPath: original, xy: fields[1])) }
            } else if record.hasPrefix("u ") {
                let fields = record.split(separator: " ", maxSplits: 10, omittingEmptySubsequences: false)
                if fields.count == 11 { changes.append(Change(path: String(fields[10]), originalPath: nil, staged: .conflicted, unstaged: .conflicted)) }
            } else if record.hasPrefix("? ") {
                untracked.append(String(record.dropFirst(2)))
            }
        }
        self.init(branch: branch, upstream: upstream, ahead: ahead, behind: behind, changes: changes, untracked: untracked)
    }
}

extension Git.Status.Change {
    /// A change from its "XY" field: X is the staged kind, Y the unstaged one, and "." no change.
    fileprivate init(path: String, originalPath: String?, xy: Substring) {
        let kinds = xy.map(Kind.init)
        self.init(path: path, originalPath: originalPath, staged: kinds.first ?? nil, unstaged: kinds.dropFirst().first ?? nil)
    }
}

extension Git.Status.Change.Kind {
    fileprivate init?(_ code: Character) {
        switch code {
        case "M": self = .modified
        case "T": self = .typeChanged
        case "A": self = .added
        case "D": self = .deleted
        case "R": self = .renamed
        case "C": self = .copied
        case "U": self = .conflicted
        default: return nil
        }
    }
}
