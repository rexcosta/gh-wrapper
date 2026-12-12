# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

Use Xcode's toolchain for every build and test. `xcode-select` points at the Command Line Tools, where SwiftPM can't find Swift Testing's `TestingMacros` plugin, so the test targets don't compile there. That failure is not a code bug.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build --build-tests                                 # everything, tests included
swift test                                                # all tests
swift test --filter StatusTests                           # one suite
swift test --filter 'StatusTests/eachKindOfChangeIsRead'  # one test
```

`LivePullRequestsTests` run only when `GH_WRAPPER_LIVE_REPO=owner/name` is set. They open, merge and close real pull requests in that repository. Keep the variable unset, and run them only when the user asks.

## Architecture

A Swift package for macOS 14+, in Swift 6 language mode: every public type is `Sendable`, and the typed APIs use typed throws. Three targets, each also a product:

- **`CommandRunning`:** the `CommandRunner` protocol and `ProcessRunner` (swift-subprocess). Every command goes through a `CommandRunner`, which gives timeouts, cancellation and the test stubs.
- **`GHWrapper`:** runs `gh`. It re-exports `CommandRunning` (`Exports.swift`).
- **`GitWrapper`:** runs `git` for local repositories. It depends on `CommandRunning` only, never on `GHWrapper`.

### GHWrapper has two layers

- **Generic: `GitHubCLI`** (`GitHubCLI.swift`, `REST.swift`, `GraphQL.swift`). `run`, `rest`, `graphql`, paging and `logIn`. It throws an untyped `GitHubError`, which `output(of:reason:)` reads from gh's exit code and standard error.
- **Typed:** `Sources/GHWrapper/Forge/` is the public API, in the `Forge` namespace, with names not tied to GitHub: models, filters, `RepositoryID`, `Forge.Error`, and one small protocol per area (`Forge.PullRequestsClient`, …). `Sources/GHWrapper/GitHub/` has the gh-backed types (`GitHubPullRequests`, …). They are internal: the factory `GitHub` gives each area as `any Forge.<Area>Client`.

A gh-backed method:

- wraps its body in `withForgeErrors { }`, which turns `GitHubError`, `DecodingError` and `CancellationError` into `Forge.Error`. A method that catches errors itself (`isAuthenticated`, `logOut`, `releases.latest`) must let `.cancelled` through;
- calls REST with `cli.rest(…)`, on a path from `repository.restPath(…)` or `encodedPath`: each part is percent-encoded, and "", "." or ".." throws `notFound`;
- sends text from the app with `.text` (`-f`). `.number` and `.bool` (`-F`) are only for values the package makes: `-F` reads `@file` and turns text into numbers;
- decodes a private `…Answer: Decodable` with `GitHubCLI.restDecoder`, and maps it to the model;
- reads lists with `allRESTPages(limit:perPage:keeping:)`. Items GitHub can't filter out (merged or unmerged closed pull requests, pull requests in issue lists) are dropped there and don't count toward the limit.

`rest` always passes `--method`, because gh turns any call with fields into a POST, and pins `X-GitHub-Api-Version` (`GitHubCLI.restAPIVersion`).

To grow the API:

- A method added to an existing protocol gets a default in a protocol extension that throws `.notSupported("<method>")`, so apps' fakes keep compiling.
- Overloads with defaults (a `list` of 30) are extension methods with fewer parameters. One with the requirement's full signature would become its default implementation, and call itself.
- A new error case needs its `message`, an arm in the hand-written `==` (it ignores `underlying`), and its mapping in `Forge.Error(converting:)`.
- A new limit, such as a timeout, is a field of `GitHub.Settings` or `Git.Settings` with today's value as its default, not a `static let`. For a time limit, its `didSet` and the `init` apply `asTimeLimit`, so it is at least 1 second.

### GitWrapper

`Git.client(settings:)` gives `any Git.Client`, implemented by the internal `GitCommandLine`. It runs `git -C <folder> …` with `LC_ALL=C`, because `GitCommandLine.error(for:)` recognizes failures by git's English words, and with `GIT_OPTIONAL_LOCKS=0`.

- Paths go after `--` with `--literal-pathspecs`. `stage` runs in the repository's top folder: its paths are relative to it, as `status` gives them.
- `checkout` checks the name with `git check-ref-format` first, and `push` names `HEAD`, never the branch: a name that starts with "-" would be an option.
- `locateGit` counts `/usr/bin/git` only when the developer tools have git: running Apple's stand-in opens their install dialog.

### The terminal

`usesTerminal` is off by default in `GitHub.Settings`, `Git.Settings` and `ProcessRunner`. Off: each command starts in a session of its own, without a terminal; `GIT_TERMINAL_PROMPT=0` and SSH's `BatchMode=yes` are set; a program that needed to ask ("/dev/tty", "Device not configured") throws `needsTerminal`; and a cancel or a timeout signals the whole process group. On: git and SSH may ask in the app's terminal. gh's own prompts are always off.

## Rules

- The package never reads, stores or passes on a GitHub token: `gh` keeps the login.
- Never build a command from a string or run it through a shell: arguments go to `gh` and `git` one by one.
- No singletons: no `static let shared`, `live` or `default` instance of a client or runner. Callers build `GitHub()`, `GitHubCLI()` or `Git.client()` and pass them in. Plain constants are fine. The plans still mention `GitHubCLI.live`, which was removed: don't add it back.
- Keep `README.md` and the design spec in step with changes to public behavior.
- Doc comments, the README and the spec use short, plain sentences that say what a thing does and why. Write new ones the same way.

## Tests

Swift Testing (`@Suite`, `@Test`, `#expect`), not XCTest. Except the live tests, no test needs `gh` or the network.

- **GitHub clients:** `StubGH` stands in for `gh`. Tests check the exact arguments (`StubGH.Call.rest(…)`) and decode trimmed real answers from `Tests/GHWrapperTests/Fixtures/` (`.fixture("name")`).
- **Cancelling:** each client has a test that a cancelled task throws `.cancelled` (`CancellingTests`).
- **Git client:** real git in temporary folders (`TestRepository`, which ignores the user's git settings), with a bare repository as the remote. `StubRunner` where only the arguments matter.

## Docs

These docs are local: `.gitignore` keeps `docs/superpowers/` and `.superpowers/` out of the repository.

- `docs/superpowers/specs/2026-12-10-github-and-git-clients-design.md`: the design, with what was decided and why. Read it before changing the public API.
- `docs/superpowers/plans/`: the plans each step was built from. History: the code and the spec are current.
- `.superpowers/sdd/`: ignored working folders of past runs (snapshots, logs, and `progress.md` with deferred items and rulings).

## PRs

- Do not use `git push` for the `main` branch. Make each change in a branch, and send the branch as a PR.
- Before you make a PR, use the `pr-description` agent. Tell the agent which checks you did.
- Show the title and the body from the agent to the user before you make the PR.
- Do not merge a PR. The user merges the PRs.
