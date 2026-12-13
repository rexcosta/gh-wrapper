# Contributing to gh-wrapper

## What you need

- macOS 14 or later
- Xcode 26 or later, for Swift 6.2
- The GitHub CLI, only for the live tests: `brew install gh`

## Build and test

Open `Package.swift` in Xcode, choose the `gh-wrapper-Package` scheme and press ⌘U to run all the tests.

From Terminal:

```sh
swift build --build-tests
swift test
```

If the tests don't compile with the Command Line Tools, use Xcode's toolchain: put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the command.

The tests don't need `gh` or the network: a stub stands in for `gh`, and the git tests use real git in temporary folders. The live tests are the exception. They run only when `GH_WRAPPER_LIVE_REPO` names a scratch repository, and they open, merge and close real pull requests there: see [Tests](README.md#tests) in the README.

## Code

`CLAUDE.md` describes the architecture and the rules of the code. If a change alters public behavior, update `README.md` in the same pull request.

## Branches and pull requests

- `main` accepts changes only through a pull request. Nobody pushes to it.
- Start each change on a new branch from the latest `main`. Give the branch a short name that says what it changes, such as `gitwrapper`.
- Open a pull request. The template asks for a summary, the changes, a test plan and notes.
- A change that needs another change that is not merged yet can start from that change's branch. Set the base of its pull request to that branch. Merge such a stack in order, from the bottom, with **Create a merge commit**. A squash or a rebase merge makes new commits, and the next pull request of the stack does not have them.
- After the merge, delete the branch.

## Commits

- Write the subject as an instruction, such as "Add the GitWrapper target", in 72 characters or fewer.
- The repository is public, so each commit shows its email address. To keep your own address private, use the noreply address that GitHub gives you: turn on **Keep my email addresses private** in the email settings of your GitHub account, and set that address with `git config user.email`. With that setting, merges in the browser use it too.

## Editor settings

`.editorconfig` gives the style of the files: 4 spaces in Swift, 2 in JSON, and a newline at the end of each file. Xcode 16 and later follow it.

## Working notes

Git ignores `docs/superpowers`. Designs and plans that you write while you work can stay there, on your Mac.
