import Foundation
import Testing
@testable import FitnessXPAppOrchestration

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
}
