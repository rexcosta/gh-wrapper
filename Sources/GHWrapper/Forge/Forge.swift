/// The generic part of the API: the models, the filters, `RepositoryID` and the protocols, with names that are not
/// tied to GitHub. "Forge" is the usual word for sites like GitHub, GitLab and Gitea.
public enum Forge {}

extension Forge {
    /// Which pull requests a list asks for. `.closed` is closed without merging, `.merged` is merged.
    public enum PullRequestState: Sendable, Hashable { case open, closed, merged, all }

    /// Which issues a list asks for.
    public enum IssueState: Sendable, Hashable { case open, closed, all }

    /// How a pull request is merged.
    public enum MergeMethod: Sendable, Hashable { case merge, squash, rebase }

    /// What a review says.
    public enum ReviewEvent: Sendable, Hashable { case approve, requestChanges, comment }
}
