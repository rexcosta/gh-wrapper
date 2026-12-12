extension Forge {
    /// What a person types on the forge, and where, to let its tool log in.
    public typealias LoginCode = GHWrapper.LoginCode

    /// An account on the forge.
    public struct User: Sendable, Hashable {
        public let login: String
        public let name: String?
        /// The public profile email: often nil.
        public let email: String?

        public init(login: String, name: String?, email: String?) {
            self.login = login
            self.name = name
            self.email = email
        }
    }

    /// The account the client works as.
    public protocol AccountClient: Sendable {
        /// Whether the tool behind this client is on this Mac (`gh` for GitHub). Looks at the disk only.
        var isInstalled: Bool { get }
        /// Whether an account is logged in. Throws for anything but a missing login.
        func isAuthenticated() async throws(Error) -> Bool
        func currentUser() async throws(Error) -> User
        /// Logs in through the browser. `onCode` gets what the person must type; the call returns once they did.
        func logIn(onCode: @escaping @Sendable (LoginCode) -> Void) async throws(Error)
        /// Logs out the account in use. Does nothing when no one is logged in.
        func logOut() async throws(Error)
        /// Lets git use this login, so push and pull work without a token (`gh auth setup-git` for GitHub).
        func setUpGit() async throws(Error)
    }
}
