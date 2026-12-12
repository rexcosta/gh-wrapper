import Foundation
import Testing
@testable import GHWrapper

@Suite struct WorkflowsTests {
    private let repository: Forge.RepositoryID = "swiftlang/swift-subprocess"

    /// The one run of an answer whose status and conclusion are these.
    private func run(status: String, conclusion: String?) async throws -> Forge.WorkflowRun {
        let gh = StubGH()
        let conclusion = conclusion.map { "\"\($0)\"" } ?? "null"
        gh.answer = {
            .json(#"""
                {"total_count": 1, "workflow_runs": [{"id": 1, "workflow_id": 7, "head_branch": null, "status": "\#(status)",
                 "conclusion": \#(conclusion), "html_url": "https://github.com/o/r/actions/runs/1", "created_at": "2026-12-11T00:00:00Z"}]}
                """#)
        }
        return try #require(try await gh.github.workflows.runs(in: repository).first)
    }

    @Test func everyWorkflowIsRead() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("workflows") }
        #expect(try await gh.github.workflows.list(in: repository) == [
            Forge.Workflow(id: 156424978, name: "Pull request", path: ".github/workflows/pull_request.yml"),
            Forge.Workflow(id: 262170756, name: "Dependabot Updates", path: "dynamic/dependabot/dependabot-updates"),
        ])
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/actions/workflows", ["-F", "per_page=100", "-F", "page=1"])])
    }

    @Test func theRunsOfEveryWorkflowAreRead() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("runs") }
        #expect(try await gh.github.workflows.runs(in: repository) == [
            Forge.WorkflowRun(
                id: 48738492521, workflowID: 262170756, status: .completed, conclusion: .success, branch: "main",
                url: URL(string: "https://github.com/swiftlang/swift-subprocess/actions/runs/48738492521")!,
                createdAt: try Date("2026-12-11T07:42:08Z", strategy: .iso8601)
            ),
            Forge.WorkflowRun(
                id: 48229665750, workflowID: 156424978, status: .completed, conclusion: .actionRequired, branch: "inherit-env-keep-bytes",
                url: URL(string: "https://github.com/swiftlang/swift-subprocess/actions/runs/48229665750")!,
                createdAt: try Date("2026-12-09T04:35:48Z", strategy: .iso8601)
            ),
        ])
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/actions/runs", ["-F", "per_page=30", "-F", "page=1"])])
    }

    @Test func theRunsOfOneWorkflowComeFromItsOwnList() async throws {
        let gh = StubGH()
        gh.answer = { .json(#"{"total_count": 0, "workflow_runs": []}"#) }
        _ = try await gh.github.workflows.runs(in: repository, workflow: "pull_request.yml", limit: 5)
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/actions/workflows/pull_request.yml/runs", ["-F", "per_page=5", "-F", "page=1"])])
    }

    @Test(arguments: [
        ("queued", Forge.WorkflowRun.Status.queued), ("in_progress", .inProgress), ("completed", .completed), ("waiting", .waiting),
        ("requested", .requested), ("pending", .pending), ("hibernating", .other("hibernating")),
    ])
    func eachStatusIsRead(raw: String, status: Forge.WorkflowRun.Status) async throws {
        #expect(try await run(status: raw, conclusion: nil).status == status)
    }

    @Test(arguments: [
        ("success", Forge.WorkflowRun.Conclusion.success), ("failure", .failure), ("neutral", .neutral), ("cancelled", .cancelled),
        ("skipped", .skipped), ("timed_out", .timedOut), ("action_required", .actionRequired), ("stale", .stale),
        ("startup_failure", .startupFailure), ("exploded", .other("exploded")),
    ])
    func eachConclusionIsRead(raw: String, conclusion: Forge.WorkflowRun.Conclusion) async throws {
        #expect(try await run(status: "completed", conclusion: raw).conclusion == conclusion)
    }

    @Test func aRunNotDoneYetHasNoConclusion() async throws {
        let unfinished = try await run(status: "in_progress", conclusion: nil)
        #expect(unfinished.conclusion == nil)
        #expect(unfinished.branch == nil)
    }

    @Test func runningAWorkflowSendsItsBranchAndInputsAsText() async throws {
        let gh = StubGH()
        try await gh.github.workflows.run("pull_request.yml", in: repository, on: "main", inputs: ["level": "2", "env": "@prod"])
        try await gh.github.workflows.run("pull_request.yml", in: repository, on: "release/1.0")
        #expect(gh.calls == [
            .rest("POST", "repos/swiftlang/swift-subprocess/actions/workflows/pull_request.yml/dispatches", ["-f", "ref=main", "-f", "inputs[env]=@prod", "-f", "inputs[level]=2"]),
            .rest("POST", "repos/swiftlang/swift-subprocess/actions/workflows/pull_request.yml/dispatches", ["-f", "ref=release/1.0"]),
        ])
    }

    @Test(arguments: ["a]b", "a=b", "x[y", "", "1st", "a b"])
    func anInputNameAWorkflowCantHaveIsRefused(name: String) async {
        let gh = StubGH()
        await #expect(throws: Forge.Error.failed("\"\(name)\" is not a workflow input name")) {
            try await gh.github.workflows.run("ci.yml", in: repository, on: "main", inputs: [name: "x"])
        }
        #expect(gh.calls.isEmpty)
    }

    @Test func cancellingARunPostsToItsCancel() async throws {
        let gh = StubGH()
        try await gh.github.workflows.cancelRun(48738492521, in: repository)
        #expect(gh.calls == [.rest("POST", "repos/swiftlang/swift-subprocess/actions/runs/48738492521/cancel")])
    }
}
