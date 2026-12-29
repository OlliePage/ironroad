import Foundation
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("How a player's Hevy key is kept")
struct HevyKeyVaultTests {
    private static let key = "2f6a4c1e-77b0-4d19-8e35-a1b2c3d4e5f6"
    private static let friend = try! UserID("friend")

    private static func vault(_ first: UInt8 = 1) throws -> HevyKeyVault {
        try #require(HevyKeyVault(secret: Data((0..<32).map { first &+ $0 })))
    }

    @Test("A sealed key opens for its own player alone, and never looks the same twice")
    func sealedForOnePlayer() throws {
        let vault = try Self.vault(), key = try #require(HevyKey(Self.key))
        let sealed = try vault.seal(key, for: Self.friend), again = try vault.seal(key, for: Self.friend)
        let another = try UserID("another")
        #expect(vault.open(sealed, for: Self.friend) == key)
        #expect(sealed.range(of: Data(Self.key.utf8)) == nil)
        #expect(again != sealed)
        // The same bytes copied into another player's row.
        #expect(vault.open(sealed, for: another) == nil)
        #expect(vault.open(sealed, for: .owner) == nil)
    }

    @Test("A changed secret or a damaged row opens nothing, and does not fail")
    func opensNothing() throws {
        let vault = try Self.vault(), key = try #require(HevyKey(Self.key))
        let sealed = try vault.seal(key, for: Self.friend), changed = try Self.vault(2)
        #expect(changed.open(sealed, for: Self.friend) == nil)
        var damaged = sealed
        damaged[damaged.count - 1] ^= 1
        #expect(vault.open(damaged, for: Self.friend) == nil)
        #expect(vault.open(Data(), for: Self.friend) == nil)
    }

    @Test("The fingerprint is the same for the same key, whoever gives it, and says nothing without the secret")
    func fingerprint() throws {
        let vault = try Self.vault(), changed = try Self.vault(2)
        let key = try #require(HevyKey(Self.key))
        let untidy = try #require(HevyKey("  \(Self.key)\n")), other = try #require(HevyKey(Self.key + "0"))
        #expect(vault.fingerprint(of: untidy) == vault.fingerprint(of: key))
        #expect(vault.fingerprint(of: other) != vault.fingerprint(of: key))
        #expect(changed.fingerprint(of: key) != vault.fingerprint(of: key))
    }

    @Test("Only what could be a header is a key", arguments: ["", "short", "two words here", "line\nbreak-in-it", "caf\u{e9}-caf\u{e9}-caf\u{e9}",
                                                               String(repeating: "a", count: 257)])
    func notAKey(pasted: String) {
        #expect(HevyKey(pasted) == nil)
    }

    @Test("A key, what a phone sends it in, and the secret never print themselves")
    func neverPrints() throws {
        let secret = Data((0..<32).map { UInt8($0) + 65 })
        let vault = try #require(HevyKeyVault(secret: secret)), key = try #require(HevyKey(Self.key))
        var printed = printings(of: key)
        printed += printings(of: HevyConnectionRequest(key: Self.key))
        printed += printings(of: vault)
        printed += printings(of: [key])
        for hidden in [Self.key, String(Self.key.prefix(8)), String(decoding: secret, as: UTF8.self), secret.base64EncodedString()] {
            #expect(!printed.contains { $0.contains(hidden) })
        }
    }

    @Test("The secret is exactly 32 bytes", arguments: [0, 16, 31, 33])
    func secretLength(count: Int) {
        #expect(HevyKeyVault(secret: Data(repeating: 7, count: count)) == nil)
    }
}
