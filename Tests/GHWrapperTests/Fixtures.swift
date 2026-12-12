import Foundation
import GHWrapper

/// A REST answer kept in Fixtures/<name>.json: a real one, trimmed.
func fixture(_ name: String) -> Data {
    let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
    return try! Data(contentsOf: url)
}

extension CommandResult {
    /// What gh prints for a call that worked: the JSON in Fixtures/<name>.json.
    static func fixture(_ name: String) -> CommandResult { CommandResult(exitCode: 0, stdout: GHWrapperTests.fixture(name)) }
    /// What gh prints for a call that worked: this JSON.
    static func json(_ text: String) -> CommandResult { CommandResult(exitCode: 0, stdout: Data(text.utf8)) }
}
