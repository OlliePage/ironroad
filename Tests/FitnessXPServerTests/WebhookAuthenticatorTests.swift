import Testing

@testable import FitnessXPServer

@Suite("Webhook authentication")
struct WebhookAuthenticatorTests {

    private let secret = "Bearer 7f3a9c2e5b1d8406af2c9e7b3d5108ac"

    @Test("The configured header authenticates")
    func exactMatch() {
        let auth = WebhookAuthenticator(expectedHeader: secret)
        #expect(auth.verify(header: secret) == .authenticated)
    }

    @Test("A missing header is distinguished from a wrong one")
    func missingHeader() {
        // Worth telling apart: absent means misconfiguration, wrong means
        // someone is knocking.
        let auth = WebhookAuthenticator(expectedHeader: secret)
        #expect(auth.verify(header: nil) == .missing)
        #expect(auth.verify(header: "Bearer wrong") == .mismatch)
    }

    @Test("Near misses are rejected", arguments: [
        "Bearer 7f3a9c2e5b1d8406af2c9e7b3d5108ad",  // final byte differs
        "bearer 7f3a9c2e5b1d8406af2c9e7b3d5108ac",  // case differs
        "Bearer 7f3a9c2e5b1d8406af2c9e7b3d5108ac ", // trailing space
        " Bearer 7f3a9c2e5b1d8406af2c9e7b3d5108ac", // leading space
        "7f3a9c2e5b1d8406af2c9e7b3d5108ac",         // prefix dropped
        ""
    ])
    func nearMisses(header: String) {
        let auth = WebhookAuthenticator(expectedHeader: secret)
        #expect(auth.verify(header: header) == .mismatch)
    }

    @Test("A prefix of the secret does not authenticate")
    func prefixRejected() {
        // The length guard must not be mistakable for a match.
        let auth = WebhookAuthenticator(expectedHeader: secret)
        #expect(auth.verify(header: "Bearer 7f3a") == .mismatch)
        #expect(auth.verify(header: secret + "extra") == .mismatch)
    }

    @Test("Multi-byte characters compare correctly")
    func unicode() {
        // Comparison is over UTF-8 bytes, not characters.
        let auth = WebhookAuthenticator(expectedHeader: "Bearer 🔑-secret-value-here-padding")
        #expect(auth.verify(header: "Bearer 🔑-secret-value-here-padding") == .authenticated)
        #expect(auth.verify(header: "Bearer 🔒-secret-value-here-padding") == .mismatch)
    }

    @Test("A strong secret raises no complaints")
    func strongSecret() {
        #expect(WebhookAuthenticator.validateSecretStrength(secret).isEmpty)
    }

    @Test("Weak secrets are caught at boot rather than never", arguments: [
        "Bearer test",
        "Bearer myauthtoken",
        "Bearer changeme",
        "Bearer short",
        "Bearer aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    ])
    func weakSecrets(secret: String) {
        #expect(!WebhookAuthenticator.validateSecretStrength(secret).isEmpty)
    }

    @Test("Strength is judged on the token, not the Bearer prefix")
    func prefixNotCounted() {
        // "Bearer " is seven free characters that prove nothing.
        let problems = WebhookAuthenticator.validateSecretStrength("Bearer abcdefghijklmnopqrstuvwx")
        #expect(!problems.isEmpty, "24 real characters is still short")
    }
}
