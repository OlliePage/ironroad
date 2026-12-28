import Foundation
import Testing
@testable import Ironroad

@Suite("Setup link")
struct SetupLinkTests {
    /// Made by `setup_code.py --link` from the made-up keys of `SetupCodeTests`.
    private let fromScript = "ironroad://connect?code=IRONROAD1.eyJhIjoiYXBwa2V5MDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMCIsIm4iOiJub3RpZmtleTAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwIiwiciI6InJlYWRrZXkwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAiLCJ1IjoiaHR0cHM6Ly9pcm9ucm9hZC1kZXYuZmx5LmRldiIsInYiOjF9"

    @Test("The script's link carries its setup code, letter for letter")
    func theScriptsLink() throws {
        let url = try #require(URL(string: fromScript))
        #expect(SetupLink.isLink(url))
        let code = try #require(SetupLink.code(in: url))
        #expect("ironroad://connect?code=" + code == fromScript)
        #expect(try SetupCode.decode(code).urlString == ServerWorld.dev.defaultURLString)
    }

    @Test("A link with anything added to it, or left out, carries no code", arguments: [
        "ironroad://connect", "ironroad://connect?code=", "ironroad://connect?key=IRONROAD1.abc", "ironroad://connect/now?code=IRONROAD1.abc",
        "ironroad://connect?code=IRONROAD1.abc&go=1", "ironroad://connect?code=IRONROAD1.abc#now", "ironroad://connect?code=IRONROAD1.a%20b",
        "ironroad://connect:80?code=IRONROAD1.abc", "ironroad://somebody@connect?code=IRONROAD1.abc", "ironroad://connect?code=https://elsewhere.invalid",
        "ironroad://connect?code=IRONROAD1." + String(repeating: "a", count: 4_096)
    ])
    func strict(link: String) throws {
        let url = try #require(URL(string: link))
        // It was still meant for this page, which can say what is wrong with it.
        #expect(SetupLink.isLink(url) && SetupLink.code(in: url) == nil)
    }

    @Test("The app's other links, and other apps' and websites', are not setup links", arguments: [
        "ironroad://widget/skills", "ironroad://train/workout", "ironroad://complication/energy", "ironroad://connected?code=IRONROAD1.abc",
        "https://connect?code=IRONROAD1.abc", "other://connect?code=IRONROAD1.abc"
    ])
    func otherLinks(link: String) throws {
        #expect(!SetupLink.isLink(try #require(URL(string: link))))
    }
}
