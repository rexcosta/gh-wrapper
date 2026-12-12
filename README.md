# gh-wrapper

A Swift package that runs the [GitHub CLI](https://cli.github.com) (`gh`). It has typed calls for GitHub's account, repositories, pull requests, issues, branches, workflows, releases, search and notifications, through `GitHub()`, and a generic layer that runs any `gh` command, makes REST and GraphQL calls, logs `gh` in and says what went wrong. The login stays with `gh`, which keeps the token: the package never sees it.

The typed calls have generic names, in the `Forge` namespace: `Forge.PullRequest`, `Forge.PullRequestsClient`, `Forge.Error`, and so on. Each area is a small protocol, so an app can fake the one it uses.

A separate product, `GitWrapper`, has a client for local git repositories: `Git.client()`. It doesn't need `gh` or GitHub.

## Requirements

- macOS 14 or later
- Swift 6.2 or later
- `gh` 2.40 or later (2.40 added `gh auth logout --user`): `brew install gh`
- For `GitWrapper`: git, from the developer tools (`xcode-select --install`) or `brew install git`

## What it does

### Typed calls

`GitHub()` gives one client per area. Lists give the newest 30 by default: pass `limit:` for more, and `Int.max` reads every one.

- **Account:** `isAuthenticated` reads the current user. `logOut` logs out the account in use, and does nothing when no one is logged in. `setUpGit` makes git use gh's login, so push and pull work without a token.
- **Repositories:** `list()` gives your own repositories, private ones included. `list(owner:)` gives an organization's repositories, or a user's public ones. Lists are ordered by the last push. `clone` may take up to 10 minutes by default (`cloneTimeout`, see "Settings").
- **Pull requests:** `list`, `get`, `create`, `update`, `merge`, `close` and `review`. Lists give open pull requests unless you pass `state:`. `.closed` means closed without merging, and `.merged` means merged.
- **Issues:** `list`, `get`, `create`, `close` and `addComment`. Pull requests are left out, and `get` of a pull request's number is `.notFound`.
- **Branches:** `list` gives every branch. `create` starts a branch from a branch, a tag or a commit, and names can have slashes.
- **Workflows:** `list`, `runs`, `run` and `cancelRun`. A workflow is its file name (`"ci.yml"`) or its ID. Input names follow GitHub's rule: a letter or `_`, then letters, digits, `-` and `_`.
- **Releases:** `list`, `latest` and `create`. `latest` is nil when the repository has no release, and `.notFound` when there is no such repository.
- **Search:** `repositories(matching:)` and `issues(matching:)`, which adds `is:issue`. GitHub serves 1000 results at most.
- **Notifications:** `list` gives unread ones unless you pass `includingRead: true`. `markAsRead` takes a notification's ID.
- **Authors:** the author of a deleted account is nil.
- **Repositories' names:** a `Forge.RepositoryID` can be a literal, `"owner/name"`. A literal in another form stops the app. For text that people type, use `Forge.RepositoryID(text)`, which gives nil for text in another form. Names ignore letter case, as on GitHub.
- **Errors:** every typed call throws a `Forge.Error`, as a typed throw, so `catch` gets a `Forge.Error`. Its `message` has words an app can show, and `isSetupProblem` says whether `gh` is missing or not logged in. When GitHub refuses a change, the message is GitHub's reason, such as "No commits between main and fix", or the field it refused, such as "head is invalid". `failed` also carries the error underneath: the `GitHubError`, or the `DecodingError` that names the field that couldn't be read.

### The generic layer: `GitHubCLI`

- **Finding `gh`:** an app started from the Finder doesn't get the shell's `PATH`, so `GitHubCLI()` also looks in the folders that Homebrew, MacPorts and others use. `isInstalled` says whether it found `gh`.
- **Running it:** `run` runs any `gh` command with [swift-subprocess](https://github.com/swiftlang/swift-subprocess) and returns what it printed. `gh` asks no questions, offers no updates and prints no colors.
- **REST:** `rest` calls GitHub's REST API with a method, a path and fields. Text goes with `-f`, so `gh` never reads it from a file or turns it into a number. Numbers and booleans go with `-F`. The method and the API version are always sent. The decoding `rest` reads snake_case keys as camelCase (`html_url` as `htmlUrl`) and ISO 8601 dates. `allRESTPages` reads a list page by page, up to a limit. A list that drops some items can ask for full pages with `perPage: 100`.
- **GraphQL:** `graphql` sends a query with its variables and decodes the `data` of the answer, with ISO 8601 dates. Strings go with `-f`, so an account named `123` stays a string. Numbers go with `-F`. `allPages` reads a list page by page, up to a limit.
- **Logging in:** `logIn` runs `gh auth login --web` and gives you the code that the person types on GitHub.
- **Errors:** a failure comes as a `GitHubError`: `gh` is missing, it isn't logged in, GitHub took too long to answer, GitHub has no such item (HTTP 404), or it failed with GitHub's reason or the first line `gh` printed about it. A cancelled task stays a `CancellationError`.

### Git: `GitWrapper`

- **Calls:** `Git.client()` gives `status`, `currentBranch`, `branches`, `checkout`, `stage`, `commit`, `pull`, `push` and `fetch`, each run in the folder you pass.
- **Status:** the branch, its upstream, how far ahead and behind it is, each change (staged and unstaged, renames with their original path, conflicts) and the untracked files. Paths with spaces or newlines are read exactly. Status paths are relative to the repository's top folder, whichever folder you pass, and `stage` takes paths the same way, so what `status` lists can go straight to `stage`. Reading the status takes no lock, so it never gets in the way of your own git commands.
- **Pull** fast-forwards only: when the branch and its remote have both changed, it throws `.diverged` instead of merging. A branch's **first push** publishes it on `origin` under its own name and sets that as its upstream; so does the first push of a branch whose upstream has another name, such as one started from `origin/main`.
- **No prompts:** git's terminal prompts are off, and SSH runs in batch mode, keeping your `core.sshCommand`. A login git can't use without asking throws `.authenticationFailed`. With `usesTerminal` on in the settings, both may ask instead (see "The terminal").
- **Names stay names:** `stage` takes paths after `--`, and never as patterns or pathspec magic: `photo[1].jpg` is that file only. `checkout` checks a branch name with `git check-ref-format` first, and `push` names `HEAD`, never the branch.
- **Time:** by default, 30 seconds for local commands (`timeout`), and 10 minutes (`longTimeout`) for `pull`, `push` and `fetch`, and for `commit` and `checkout`, whose hooks may run tests or download large files. See "Settings".
- **Errors:** every call throws a `Git.Error`, with `message`: git is missing, not a repository, nothing to commit, the remote refused the login or the push, a question needed a terminal, the branches diverged, or git's own words.
- **Finding git:** like `gh`, in the `PATH` and the usual folders. Apple's `/usr/bin/git` counts only when the developer tools have git, so checking never opens their install dialog.

### The terminal

By default, `GitHub()` and `Git.client()` start `gh` and `git` without your app's terminal, so nothing waits for a person. A program that has to ask something anyway, such as a hook that reads the terminal, fails at once, and the call throws `.needsTerminal`. A call that is cancelled or times out also stops what `gh` or `git` started, such as ssh.

A command-line tool can turn on `usesTerminal` in the settings to share its terminal instead. git and SSH may then ask there for a passphrase, a login or a hook's answer, and the call waits for the answer, up to its time limit. Ctrl-C in that terminal stops them too; a cancelled call stops only `gh` or `git` itself.

One question is out of the package's reach: the passphrase for a signed commit, which gpg-agent asks for on its own. With pinentry-mac it is a dialog; a terminal pinentry can still ask in a terminal.

### Settings

`GitHub(settings:)`, `GitHubCLI(settings:)` and `Git.client(settings:)` take the choices and limits of their client. Start from `.defaults` and change only what you need:

```swift
var settings = GitHub.Settings.defaults
settings.usesTerminal = true   // for a command-line tool (see "The terminal")
settings.cloneTimeout = 30 * 60
let github = GitHub(settings: settings)

let git = Git.client(settings: Git.Settings(longTimeout: 20 * 60))
```

- **`GitHub.Settings`:** `usesTerminal` (off), `timeout` (30 seconds, for each `gh` command without a limit of its own; a typed call can run several, such as one per page of a list), `graphqlTimeout` (2 minutes), `cloneTimeout` (10 minutes) and `loginTimeout` (16 minutes: GitHub's login codes last 15).
- **`Git.Settings`:** `usesTerminal` (off), `timeout` (30 seconds, for local commands) and `longTimeout` (10 minutes, for `pull`, `push`, `fetch`, `commit` and `checkout`).
- Times are in seconds. A time under 1 second, or NaN, becomes 1 second, and `.infinity` means no limit. `run`, `rest` and `graphql` also take a `timeout:` for one call.
- With a `CommandRunner` of your own, the runner decides about the terminal: `GitHubCLI(runner:locateGH:settings:)` doesn't read `usesTerminal`.

## Example

```swift
import GHWrapper

let github = GitHub()
do {
    let pullRequests = try await github.pullRequests.list(in: "swiftlang/swift-subprocess")
    for pullRequest in pullRequests { print("#\(pullRequest.number) \(pullRequest.title)") }

    if let release = try await github.releases.latest(in: "swiftlang/swift-subprocess") {
        print("Latest release: \(release.tag)")
    }
} catch {
    // `error` is a Forge.Error.
    print(error.isSetupProblem ? "Install gh and log in first" : error.message)
}
```

For anything the typed calls don't cover, use the generic layer, `github.cli`:

```swift
struct Answer: Decodable {
    struct Viewer: Decodable { var login: String }
    var viewer: Viewer
}

let answer: Answer = try await github.cli.graphql("query { viewer { login } }")
print(answer.viewer.login)   // octocat
```

And a local repository, with `GitWrapper`:

```swift
import Foundation
import GitWrapper

let git = Git.client()
let folder = URL(filePath: "/path/to/repository")
let status = try await git.status(at: folder)
if !status.isClean {
    try await git.stage(["."], at: folder)
    try await git.commit(message: "Save my work", at: folder)
    try await git.push(at: folder)
}
```

## Testing your own code

Pass your code the area it needs, such as `any Forge.PullRequestsClient`, and in its tests pass a fake that conforms to that one protocol. The models have public initializers, so a fake can make them:

```swift
struct FakePullRequests: Forge.PullRequestsClient {
    var pullRequests: [Forge.PullRequest]

    func list(in repository: Forge.RepositoryID, state: Forge.PullRequestState, limit: Int) async throws(Forge.Error) -> [Forge.PullRequest] {
        pullRequests
    }

    // …and the protocol's other methods.
}
```

A method added to a protocol later will come with a default that throws `Forge.Error.notSupported`, so your fakes keep compiling.

To test against `gh`'s exact output instead, make a `GitHubCLI` with a `CommandRunner` of your own that answers like `gh`, and pass it to `GitHub(cli:)`.

## Use it in a project

Add the package to your `Package.swift`:

```swift
dependencies: [.package(url: "https://github.com/rexcosta/gh-wrapper", branch: "main")],
targets: [
    .target(name: "YourTarget", dependencies: [.product(name: "GHWrapper", package: "gh-wrapper")]),
]
```

The package has no tagged version yet, so this follows `main`. When a version is tagged, use `from: "<version>"` in place of `branch: "main"`.

The `GitWrapper` product has the git client; it doesn't depend on `GHWrapper`. The `CommandRunning` product has the command runner alone (`CommandRunner` and `ProcessRunner`), without the GitHub parts. `ProcessRunner` starts each command without your app's terminal, unless you pass `usesTerminal: true`.

## Tests

```sh
swift test
```

If `swift test` says it requires Xcode, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of it. The tests don't need `gh`: a stub stands in for it.

The live tests run against the real GitHub, and only when `GH_WRAPPER_LIVE_REPO` names a scratch repository that your `gh` account can change:

```sh
GH_WRAPPER_LIVE_REPO=owner/name swift test --filter LivePullRequestsTests
```

They open, merge and close pull requests in that repository, and the merges add commits to its default branch. The repository needs at least one commit.
