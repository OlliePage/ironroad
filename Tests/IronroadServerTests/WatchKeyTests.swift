import Foundation
import Testing

@testable import IronroadServer

/// A key is compared before `#expect` sees it, for the reason given in
/// `PersonalKeyTests`.
@Suite("A Watch's own key")
struct WatchKeyTests {
    @Test("A key is irw1_ and 32 random bytes, 48 characters in all, and no two are the same")
    func shape() {
        let keys = (0..<200).map { _ in WatchKey() }
        let wellFormed = keys.allSatisfy { key in
            key.text.utf8.count == 48 && key.text.hasPrefix("irw1_")
                && Base64URL.decode(key.text.dropFirst("irw1_".count))?.count == 32
        }
        #expect(wellFormed)
        let different = Set(keys.map(\.text)).count
        #expect(different == 200)
    }

    @Test("What is kept of a key is the SHA-256 of the whole header value")
    func fingerprint() {
        // Worked out with `shasum -a 256` and not with this code.
        let expected = "0ae18d7700ec844c267bd0472b7aa65061fce2b99bc0c8e3229d8ed6b269f2c9"
        #expect(WatchKey.fingerprint(of: "irw1_example").map { String(format: "%02x", $0) }.joined() == expected)
    }

    @Test("Only a header that begins irw1_, exactly, is looked up as a Watch's, and never as a player's own", arguments: [
        ("irw1_", true), ("irw1_example", true), ("irw1", false), ("IRW1_example", false), (" irw1_example", false),
        ("Bearer irw1_example", false), ("", false), ("irk1_example", false), ("read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2", false)
    ])
    func marked(header: String, isOne: Bool) {
        #expect(WatchKey.isOne(header) == isOne)
        #expect(!(isOne && PersonalKey.isOne(header)))
    }

    @Test("A key does not print itself, alone or inside anything that holds it")
    func neverPrints() {
        let key = WatchKey()
        let shown = printings(of: key) + printings(of: [key]) + printings(of: Optional(key)) + printings(of: ["watchKey": key])
        let secret = String(key.text.dropFirst("irw1_".count))
        let isShown = shown.contains { $0.contains(secret) }
        #expect(!isShown)
        #expect("\(key)" == "<redacted Watch key>")
    }
}
