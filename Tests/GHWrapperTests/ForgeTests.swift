import Foundation
import Testing
@testable import GHWrapper

@Suite struct RepositoryIDTests {
    @Test func aLiteralNamesTheOwnerAndTheRepository() {
        let repository: Forge.RepositoryID = "swiftlang/swift-subprocess"
        #expect(repository == Forge.RepositoryID(owner: "swiftlang", name: "swift-subprocess"))
        #expect(repository.description == "swiftlang/swift-subprocess")
    }

    @Test(arguments: ["octocat/hello-world", "octocat_acme/my.repo", "Octo-Cat/Hello_World", "a/b"])
    func textInTheOwnerSlashNameFormIsRead(text: String) {
        #expect(Forge.RepositoryID(text)?.description == text)
    }

    @Test(arguments: [
        "", "octocat", "octocat/", "/hello", "octocat/hello/more", "octo cat/hello", "octocat/hel lo", "octo.cat/hello",
        "octocat/.", "octocat/..", "octocat/hello?x", "octocat/{repo}", "https://github.com/octocat/hello", "octocat/héllo",
    ])
    func textNotInThatFormIsRefused(text: String) {
        #expect(Forge.RepositoryID(text) == nil)
    }

    @Test func namesIgnoreLetterCaseAsOnGitHub() {
        let typed = Forge.RepositoryID(owner: "SwiftLang", name: "Swift-Subprocess")
        #expect(typed == "swiftlang/swift-subprocess")
        #expect(Set([typed, "swiftlang/swift-subprocess"]).count == 1)
        #expect(typed.description == "SwiftLang/Swift-Subprocess")
    }

    @Test func aLiteralNotInThatFormStopsTheApp() async {
        await #expect(processExitsWith: .failure) { _ = Forge.RepositoryID(stringLiteral: "octocat") }
    }
}

@Suite struct ForgeErrorTests {
    @Test func eachErrorHasWordsForPeople() {
        #expect(Forge.Error.notInstalled.message == "A tool this app needs is not installed")
        #expect(Forge.Error.loggedOut.message == "Not logged in")
        #expect(Forge.Error.timedOut.message == "The server took too long to answer")
        #expect(Forge.Error.notFound.message == "Not found, or this account can't see it")
        #expect(Forge.Error.needsTerminal.message == "A tool needed a terminal to ask a question")
        #expect(Forge.Error.notSupported("merge(_:in:method:)").message == "merge(_:in:method:) is not supported")
        #expect(Forge.Error.cancelled.message == "Cancelled")
        #expect(Forge.Error.failed("Something went wrong").message == "Something went wrong")
    }

    @Test func onlyAMissingToolOrLoginIsASetupProblem() {
        let errors: [Forge.Error] = [.notInstalled, .loggedOut, .timedOut, .notFound, .needsTerminal, .notSupported("x"), .cancelled, .failed("x")]
        #expect(errors.map(\.isSetupProblem) == [true, true, false, false, false, false, false, false])
    }

    @Test func errorsCompareByCaseAndMessageButNotByTheErrorUnderneath() {
        struct Underneath: Swift.Error {}
        #expect(Forge.Error.failed("x", underlying: Underneath()) == .failed("x"))
        #expect(Forge.Error.failed("x") != .failed("y"))
        #expect(Forge.Error.notSupported("a") != .notSupported("b"))
        #expect(Forge.Error.notFound != .cancelled)
        #expect(Forge.Error.needsTerminal == .needsTerminal)
        #expect(Forge.Error.needsTerminal != .loggedOut)
    }
}
