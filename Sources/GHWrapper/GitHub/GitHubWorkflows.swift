import Foundation

/// GitHub Actions workflows through GitHub's REST API, with `gh api`.
struct GitHubWorkflows: Forge.WorkflowsClient {
    let cli: GitHubCLI

    func list(in repository: Forge.RepositoryID) async throws(Forge.Error) -> [Forge.Workflow] {
        try await withForgeErrors {
            let path = try repository.restPath("actions", "workflows")
            return try await cli.allRESTPages(limit: .max) { page, perPage in
                let answer: Data = try await cli.rest(.get, path, fields: [.number("per_page", perPage), .number("page", page)])
                return try GitHubCLI.restDecoder.decode(WorkflowsAnswer.self, from: answer).workflows.map {
                    Forge.Workflow(id: $0.id, name: $0.name, path: $0.path)
                }
            }
        }
    }

    func runs(in repository: Forge.RepositoryID, workflow: String?, limit: Int) async throws(Forge.Error) -> [Forge.WorkflowRun] {
        try await withForgeErrors {
            let path = if let workflow {
                try repository.restPath("actions", "workflows", workflow, "runs")
            } else {
                try repository.restPath("actions", "runs")
            }
            return try await cli.allRESTPages(limit: limit) { page, perPage in
                let answer: Data = try await cli.rest(.get, path, fields: [.number("per_page", perPage), .number("page", page)])
                return try GitHubCLI.restDecoder.decode(RunsAnswer.self, from: answer).workflowRuns.map(\.run)
            }
        }
    }

    func run(_ workflow: String, in repository: Forge.RepositoryID, on branch: String, inputs: [String: String]) async throws(Forge.Error) {
        // A name with "[", "]" or "=" would change the field gh sends, and GitHub allows none of them.
        let inputs = inputs.sorted { $0.key < $1.key }
        if let input = inputs.first(where: { !Self.isInputName($0.key) }) {
            throw .failed("\"\(input.key)\" is not a workflow input name")
        }
        try await withForgeErrors {
            let fields: [GitHubCLI.Field] = [.text("ref", branch)] + inputs.map { .text("inputs[\($0.key)]", $0.value) }
            try await cli.rest(.post, repository.restPath("actions", "workflows", workflow, "dispatches"), fields: fields)
        }
    }

    func cancelRun(_ runID: Int, in repository: Forge.RepositoryID) async throws(Forge.Error) {
        try await withForgeErrors {
            try await cli.rest(.post, repository.restPath("actions", "runs", String(runID), "cancel"))
        }
    }

    /// GitHub's rule for input names: a letter or "_", then letters, digits, "-" and "_".
    private static func isInputName(_ name: String) -> Bool {
        guard let first = name.first, first.isASCII, first.isLetter || first == "_" else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}

/// A page of workflows, as GitHub's REST API gives it.
private struct WorkflowsAnswer: Decodable {
    struct Workflow: Decodable {
        var id: Int
        var name: String
        var path: String
    }

    var workflows: [Workflow]
}

/// A page of runs, as GitHub's REST API gives it.
private struct RunsAnswer: Decodable {
    struct Run: Decodable {
        var id: Int
        var workflowId: Int
        var status: String
        var conclusion: String?
        var headBranch: String?
        var htmlUrl: URL
        var createdAt: Date

        var run: Forge.WorkflowRun {
            Forge.WorkflowRun(
                id: id, workflowID: workflowId, status: Forge.WorkflowRun.Status(status), conclusion: conclusion.map(Forge.WorkflowRun.Conclusion.init),
                branch: headBranch, url: htmlUrl, createdAt: createdAt
            )
        }
    }

    var workflowRuns: [Run]
}

private extension Forge.WorkflowRun.Status {
    /// From GitHub's name for it.
    init(_ name: String) {
        switch name {
        case "queued": self = .queued
        case "in_progress": self = .inProgress
        case "completed": self = .completed
        case "waiting": self = .waiting
        case "requested": self = .requested
        case "pending": self = .pending
        default: self = .other(name)
        }
    }
}

private extension Forge.WorkflowRun.Conclusion {
    /// From GitHub's name for it.
    init(_ name: String) {
        switch name {
        case "success": self = .success
        case "failure": self = .failure
        case "neutral": self = .neutral
        case "cancelled": self = .cancelled
        case "skipped": self = .skipped
        case "timed_out": self = .timedOut
        case "action_required": self = .actionRequired
        case "stale": self = .stale
        case "startup_failure": self = .startupFailure
        default: self = .other(name)
        }
    }
}
