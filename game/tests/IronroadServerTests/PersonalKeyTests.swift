import Foundation
import Testing

@testable import IronroadServer

/// A key is compared before `#expect` sees it, here and wherever else a test
/// holds one, because a failed `#expect` prints what it was given.
@Suite("A player's own key")
struct PersonalKeyTests {
    @Test("A key is irk1_ and 32 random bytes, 48 characters in all, and no two are the same")
    func shape() {
        let keys = (0..<200).map { _ in PersonalKey() }
        let wellFormed = keys.allSatisfy { key in
            key.text.utf8.count == 48 && key.text.hasPrefix("irk1_")
                && Base64URL.decode(key.text.dropFirst("irk1_".count))?.count == 32
        }
        #expect(wellFormed)
        let different = Set(keys.map(\.text)).count
        #expect(different == 200)

        let signIn = SignInKeys()
        let ofOneSignIn = Set(signIn.byScope.map(\.key.text)).count
        #expect(ofOneSignIn == 3)
        #expect(signIn.byScope.map(\.scope) == [.read, .appWrite, .notificationWrite])
    }

    @Test("What is kept of a key is the SHA-256 of the whole header value")
    func fingerprint() {
        // Worked out with `sha256sum` and not with this code.
        let expected = "e6243cd08c244abd38f338f802a47b7cdfb7858b91f43146b449c97e7c3a7fe3"
        #expect(PersonalKey.fingerprint(of: "irk1_example").map { String(format: "%02x", $0) }.joined() == expected)
    }

    @Test("Only a header that begins irk1_, exactly, is looked up as a player's own", arguments: [
        ("irk1_", true), ("irk1_example", true), ("irk1", false), ("IRK1_example", false), (" irk1_example", false),
        ("Bearer irk1_example", false), ("", false), ("read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2", false)
    ])
    func marked(header: String, isOne: Bool) {
        #expect(PersonalKey.isOne(header) == isOne)
    }

    @Test("A key does not print itself, alone or inside anything that holds it")
    func neverPrints() {
        let keys = SignInKeys()
        for (_, key) in keys.byScope {
            let shown = printings(of: key) + printings(of: keys) + printings(of: [key]) + printings(of: Optional(key))
                + printings(of: keys.byScope)
            let secret = String(key.text.dropFirst("irk1_".count))
            let isShown = shown.contains { $0.contains(secret) }
            #expect(!isShown)
        }
        #expect("\(keys.read)" == "<redacted player's key>")
    }
}
