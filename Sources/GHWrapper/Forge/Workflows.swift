import Foundation

extension Forge {
    /// An automated workflow of a repository (GitHub Actions on GitHub).
    public struct Workflow: Sendable, Hashable, Identifiable {
        public let id: Int
        public let name: String
        /// The file that defines it, in the repository.
        public let path: String

        public init(id: Int, name: String, path: String) {
            self.id = id
            self.name = name
            self.path = path
        }
    }

    /// One run of a workflow.
    public struct WorkflowRun: Sendable, Hashable, Identifiable {
        public enum Status: Sendable, Hashable { case queued, inProgress, completed, waiting, requested, pending, other(String) }
        public enum Conclusion: Sendable, Hashable {
            case success, failure, neutral, cancelled, skipped, timedOut, actionRequired, stale, startupFailure, other(String)
        }

        public let id: Int
        public let workflowID: Int
        public let status: Status
        /// nil until the run completes.
        public let conclusion: Conclusion?
        public let branch: String?
        public let url: URL
        public let createdAt: Date

        public init(id: Int, workflowID: Int, status: Status, conclusion: Conclusion?, branch: String?, url: URL, createdAt: Date) {
            self.id = id
            self.workflowID = workflowID
            self.status = status
            self.conclusion = conclusion
            self.branch = branch
            self.url = url
            self.createdAt = createdAt
        }
    }

    /// The workflows of a forge's repositories, and their runs.
    public protocol WorkflowsClient: Sendable {
        /// Every workflow.
        func list(in repository: RepositoryID) async throws(Error) -> [Workflow]
        /// Newest first. `workflow`: its file name ("ci.yml") or its ID; nil for the runs of every workflow.
        func runs(in repository: RepositoryID, workflow: String?, limit: Int) async throws(Error) -> [WorkflowRun]
        /// Starts a workflow that can be started by hand, on `branch`. Input names start with a letter or "_", and have
        /// only letters, digits, "-" and "_".
        func run(_ workflow: String, in repository: RepositoryID, on branch: String, inputs: [String: String]) async throws(Error)
        func cancelRun(_ runID: Int, in repository: RepositoryID) async throws(Error)
    }
}

// The defaults: every workflow's runs, 30 of them, and no inputs.
extension Forge.WorkflowsClient {
    /// The 30 newest runs of every workflow.
    public func runs(in repository: Forge.RepositoryID) async throws(Forge.Error) -> [Forge.WorkflowRun] {
        try await runs(in: repository, workflow: nil, limit: 30)
    }

    /// The 30 newest runs of `workflow`.
    public func runs(in repository: Forge.RepositoryID, workflow: String?) async throws(Forge.Error) -> [Forge.WorkflowRun] {
        try await runs(in: repository, workflow: workflow, limit: 30)
    }

    /// The newest runs of every workflow, up to `limit`.
    public func runs(in repository: Forge.RepositoryID, limit: Int) async throws(Forge.Error) -> [Forge.WorkflowRun] {
        try await runs(in: repository, workflow: nil, limit: limit)
    }

    /// Starts a workflow without inputs.
    public func run(_ workflow: String, in repository: Forge.RepositoryID, on branch: String) async throws(Forge.Error) {
        try await run(workflow, in: repository, on: branch, inputs: [:])
    }
}
