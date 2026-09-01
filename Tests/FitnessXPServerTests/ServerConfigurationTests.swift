import Foundation
import Testing

@testable import FitnessXPServer

private let strongSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

private func environment(
    key: String? = "hevy-key",
    secret: String? = strongSecret,
    extra: [String: String] = [:]
) -> [String: String] {
    var environment = extra
    if let key { environment["HEVY_API_KEY"] = key }
    if let secret { environment["HEVY_WEBHOOK_SECRET"] = secret }
    return environment
}

@Suite("Server configuration")
struct ServerConfigurationTests {

    @Test("A complete environment produces a configuration with sensible defaults")
    func defaults() throws {
        let configuration = try ServerConfiguration.fromEnvironment(environment())

        #expect(configuration.hevyAPIKey == "hevy-key")
        #expect(configuration.webhookSecret == strongSecret)
        #expect(configuration.port == 8080)
        #expect(configuration.webhookPath == "/webhooks/hevy")
        // Loopback would make the server unreachable from outside a container.
        #expect(configuration.host == "0.0.0.0")
    }

    @Test("A missing Hevy key refuses to boot")
    func missingAPIKey() {
        // The alternative is a server that answers 200 to every delivery and
        // scores nothing — the silent failure the spec forbids.
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(key: nil))
        }
        guard case .missing(let variable, _) = error else {
            Issue.record("Expected .missing, got \(String(describing: error))")
            return
        }
        #expect(variable == "HEVY_API_KEY")
    }

    @Test("A missing webhook secret refuses to boot")
    func missingSecret() {
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(secret: nil))
        }
        guard case .missing(let variable, _) = error else {
            Issue.record("Expected .missing, got \(String(describing: error))")
            return
        }
        #expect(variable == "HEVY_WEBHOOK_SECRET")
    }

    @Test("A blank value counts as missing")
    func blankIsMissing() {
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(key: "   "))
        }
    }

    @Test("A weak webhook secret refuses to boot")
    func weakSecretRejected() {
        // This is the value that gets set to something short during setup and
        // never revisited, on a public endpoint where forged ingest is
        // permanent.
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(secret: "Bearer myauthtoken"))
        }
        guard case .weakWebhookSecret = error else {
            Issue.record("Expected .weakWebhookSecret, got \(String(describing: error))")
            return
        }
    }

    @Test("A weak secret can be allowed explicitly, for local work")
    func weakSecretOverride() throws {
        let configuration = try ServerConfiguration.fromEnvironment(
            environment(secret: "Bearer myauthtoken", extra: ["ALLOW_WEAK_WEBHOOK_SECRET": "1"])
        )
        #expect(configuration.webhookSecret == "Bearer myauthtoken")
    }

    @Test("PORT is read when set", arguments: [("3000", 3_000), ("80", 80)])
    func portIsRead(raw: String, expected: Int) throws {
        let configuration = try ServerConfiguration.fromEnvironment(
            environment(extra: ["PORT": raw])
        )
        #expect(configuration.port == expected)
    }

    @Test("A nonsense PORT is rejected", arguments: ["", "eighty", "0", "70000", "-1"])
    func badPortRejected(raw: String) {
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["PORT": raw]))
        }
    }

    @Test("A webhook path must be rooted")
    func webhookPathMustBeRooted() {
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(
                environment(extra: ["HEVY_WEBHOOK_PATH": "webhooks/hevy"])
            )
        }
    }

    @Test("The webhook path can be overridden")
    func webhookPathOverride() throws {
        let configuration = try ServerConfiguration.fromEnvironment(
            environment(extra: ["HEVY_WEBHOOK_PATH": "/hooks/x9f2"])
        )
        #expect(configuration.webhookPath == "/hooks/x9f2")
    }
}
