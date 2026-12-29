import Foundation
import Testing

@testable import IronroadServer

@Suite("base64url")
struct Base64URLTests {
    /// RFC 4648's own examples (section 10) with the padding off, and one
    /// value whose spelling differs from ordinary base64.
    @Test("It writes and reads the published examples", arguments: [
        ("", ""), ("f", "Zg"), ("fo", "Zm8"), ("foo", "Zm9v"),
        ("foob", "Zm9vYg"), ("fooba", "Zm9vYmE"), ("foobar", "Zm9vYmFy"),
        ("~~~???", "fn5-Pz8_")
    ])
    func examples(plain: String, encoded: String) {
        #expect(Base64URL.encode(plain.utf8) == encoded)
        #expect(Base64URL.decode(encoded) == Data(plain.utf8))
    }

    @Test("It reads one spelling of a value and no other", arguments: [
        "Zg==", "Zg=", "=", "Zh", "fn5+Pz8_", "fn5-Pz8/", "Zm9v\n", " Zm9v", "Zm 9v", "Z", "Zm9v!", "Zm9v\u{0}", "Zé"
    ])
    func otherSpellings(encoded: String) {
        #expect(Base64URL.decode(encoded) == nil)
    }
}
