import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Recovery Energy scope identity")
struct RecoveryEnergyScopeIdentityTests {
    @Test("Different credentials at one origin cannot share a ledger or outbox")
    func credentialsSeparateScopes() {
        let url = URL(string: "https://fitness.example")
        let first = RecoveryEnergyScopeIdentity.make(baseURL: url, readKey: "first-key")
        let second = RecoveryEnergyScopeIdentity.make(baseURL: url, readKey: "second-key")

        #expect(first != second)
        #expect(!first.contains("first-key"))
        #expect(!second.contains("second-key"))
    }

    @Test("Equivalent HTTPS origins and trimmed credentials share a scope")
    func normalisesOriginAndCredential() {
        let implicit = RecoveryEnergyScopeIdentity.make(
            baseURL: URL(string: "https://FITNESS.example/path/"),
            readKey: "  stable-key\n"
        )
        let explicit = RecoveryEnergyScopeIdentity.make(
            baseURL: URL(string: "https://fitness.example:443/path"),
            readKey: "stable-key"
        )

        #expect(implicit == explicit)
    }

    @Test("Different base paths at one host cannot share account state")
    func pathSeparatesScopes() {
        let first = RecoveryEnergyScopeIdentity.make(
            baseURL: URL(string: "https://fitness.example/api-a/"),
            readKey: "stable-key"
        )
        let second = RecoveryEnergyScopeIdentity.make(
            baseURL: URL(string: "https://fitness.example/api-b"),
            readKey: "stable-key"
        )

        #expect(first != second)
    }

    @Test("An incomplete connection never acquires a durable account scope")
    func unconfiguredConnection() {
        #expect(RecoveryEnergyScopeIdentity.make(
            baseURL: nil,
            readKey: "key"
        ) == "unconfigured")
        #expect(RecoveryEnergyScopeIdentity.make(
            baseURL: URL(string: "https://fitness.example"),
            readKey: "   "
        ) == "unconfigured")
    }

    // SHA-256 of "stable-key". The names on every phone were made this way, so
    // a different answer here would make a working app look empty.
    private static let owner = "89c23917b952649d1bb8297f0dc0abe2aebdaa13d4726ab3b9cc0f8547cf43c0"
    private static let friend = String(repeating: "0f", count: 32)
    private let server = URL(string: "https://ironroad.fly.dev")

    @Test("The name made from a shared key is the one already on every phone")
    func pinnedName() {
        #expect(RecoveryEnergyScopeIdentity.make(baseURL: server, readKey: " stable-key\n")
            == "https://ironroad.fly.dev#credential-\(Self.owner)")
    }

    @Test("The owner keeps the same name on signing in, on a new key, and back on the shared one")
    func ownerKeepsTheirName() {
        let before = RecoveryEnergyScopeIdentity.make(baseURL: server, readKey: "stable-key")
        for key in ["irk1_first", "irk1_second", " irk1_second\n"] {
            #expect(RecoveryEnergyScopeIdentity.make(baseURL: server, readKey: key, accountTag: Self.owner) == before)
        }
        #expect(RecoveryEnergyScopeIdentity.make(baseURL: server, readKey: "stable-key", accountTag: Self.owner) == before)
    }

    @Test("Two players never share a name, nor does one player on two servers")
    func playersAndServersStaySeparate() {
        let names = [(server, Self.owner), (server, Self.friend),
                     (URL(string: "https://ironroad-dev.fly.dev"), Self.friend)].map {
            RecoveryEnergyScopeIdentity.make(baseURL: $0.0, readKey: "irk1_example", accountTag: $0.1)
        }
        #expect(Set(names).count == 3)
        #expect(!names.contains { $0.contains("irk1_") })
    }

    @Test("A player's own key without a proper tag is nobody, never a new player",
          arguments: [nil, "", "abc", String(repeating: "0F", count: 32), String(repeating: "0", count: 65)])
    func personalKeyNeedsItsTag(tag: String?) {
        #expect(!AccountTag.isComplete(readKey: "irk1_example", tag: tag))
        #expect(RecoveryEnergyScopeIdentity.make(baseURL: server, readKey: "irk1_example", accountTag: tag)
            == RecoveryEnergyScopeIdentity.unconfigured)
    }

    @Test("A tag left over from another player never names a shared key's files")
    func sharedKeyIgnoresATag() {
        #expect(AccountTag.effective(Self.friend, for: "stable-key") == nil)
        #expect(AccountTag.isComplete(readKey: "stable-key", tag: nil))
        #expect(RecoveryEnergyScopeIdentity.make(baseURL: server, readKey: "stable-key", accountTag: Self.friend)
            == RecoveryEnergyScopeIdentity.make(baseURL: server, readKey: "stable-key"))
    }
}
