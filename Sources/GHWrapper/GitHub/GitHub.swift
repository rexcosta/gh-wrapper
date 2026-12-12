/// The clients for github.com, which run `gh`. Each area is given as its protocol: pass the one your code needs, and
/// its tests can pass a fake.
public struct GitHub: Sendable {
    public let account: any Forge.AccountClient
    public let repositories: any Forge.RepositoriesClient
    public let pullRequests: any Forge.PullRequestsClient
    public let issues: any Forge.IssuesClient
    public let branches: any Forge.BranchesClient
    public let workflows: any Forge.WorkflowsClient
    public let releases: any Forge.ReleasesClient
    public let search: any Forge.SearchClient
    public let notifications: any Forge.NotificationsClient
    /// The generic layer, for anything the typed calls don't cover.
    public let cli: GitHubCLI

    /// Builds the clients for the `gh` installed on this Mac, with these settings: whether gh shares the app's
    /// terminal, and how long each call may take (see `Settings`).
    public init(settings: Settings = .defaults) {
        self.init(cli: GitHubCLI(settings: settings))
    }

    /// Builds the gh-backed clients, which share `cli`.
    public init(cli: GitHubCLI) {
        self.cli = cli
        account = GitHubAccount(cli: cli)
        repositories = GitHubRepositories(cli: cli)
        pullRequests = GitHubPullRequests(cli: cli)
        issues = GitHubIssues(cli: cli)
        branches = GitHubBranches(cli: cli)
        workflows = GitHubWorkflows(cli: cli)
        releases = GitHubReleases(cli: cli)
        search = GitHubSearch(cli: cli)
        notifications = GitHubNotifications(cli: cli)
    }
}
