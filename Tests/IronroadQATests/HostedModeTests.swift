import Foundation
import Testing

@testable import IronroadQA

/// The QA server binds loopback and nothing else, because it holds a parallel
/// copy of the game ledger. Hosting one copy away from the desk means opting
/// out of that, and these pin that the opt-out is deliberate: `HOST` alone can
/// never do it, only the variable named for the purpose, and with nothing set
/// the answer is still loopback.
@Suite("Hosted mode")
struct HostedModeTests {
    /// The rest of the environment `fromEnvironment` insists on before it
    /// will build anything, so these tests can vary only the address.
    private func environment(_ extra: [String: String] = [:]) -> [String: String] {
        // Distinct, high-entropy values: production's own configuration
        // check rejects a weak or repeated secret, and rightly so.
        var base = [
            "HEVY_WEBHOOK_SECRET": "9f2c7a41e0b6d385c14a7e92f60b8d37a5c1e4b920f7d6a3",
            "READ_API_KEY": "3b81d6f04e29a7c5b0e83f16d47a9c2e5081b4f7a6d3c9e2",
            "APP_WRITE_API_KEY": "c40a91e7b28d5f36049ac1e8b7d23306a95e4c1b8d7f2a63",
            "NOTIFICATION_WRITE_API_KEY": "7e153c9a4d80b62f1a7c38e05d94b2f6c081a53e7b9d462a",
            "BODY_MASS_KG": "109"
        ]
        for (key, value) in extra { base[key] = value }
        return base
    }

    private func host(_ extra: [String: String] = [:]) throws -> String {
        try QAServerConfiguration.fromEnvironment(
            environment(extra),
            fileExists: { _ in true }
        ).host
    }

    @Test("With nothing set, it binds loopback")
    func defaultsToLoopback() throws {
        #expect(try host() == "127.0.0.1")
    }

    @Test("HOST in the environment cannot move it, however it is spelled")
    func hostIsStillIgnored() throws {
        for attempt in ["0.0.0.0", "::", "192.168.1.10", "example.com", ""] {
            #expect(
                try host(["HOST": attempt]) == "127.0.0.1",
                "HOST=\(attempt) must not reach the bind address"
            )
        }
    }

    @Test("The variable named for the purpose does move it")
    func hostedBindOptsOut() throws {
        #expect(
            try host([QAServerConfiguration.Defaults.hostedBindVariable: "0.0.0.0"]) == "0.0.0.0"
        )
    }

    @Test("A blank opt-out is not an opt-out")
    func blankHostedBindIsIgnored() throws {
        for blank in ["", "   "] {
            #expect(
                try host([QAServerConfiguration.Defaults.hostedBindVariable: blank]) == "127.0.0.1",
                "a blank opt-out must leave loopback in place"
            )
        }
    }

    @Test("Behind a proxy that terminates TLS, no certificate file is required")
    func proxyTerminatedTLSNeedsNoCertificate() throws {
        // On Fly the platform terminates TLS, so there is no certificate on
        // the machine. Insisting one exists would refuse to boot a correctly
        // configured deployment -- and did, until this was fixed.
        let configuration = try QAServerConfiguration.fromEnvironment(
            environment([
                QAServerConfiguration.Defaults.hostedBindVariable: "0.0.0.0",
                QAServerConfiguration.Defaults.proxyTerminatesTLSVariable: "1"
            ]),
            fileExists: { _ in false }
        )
        #expect(configuration.host == "0.0.0.0")
    }

    @Test("At the desk, a missing certificate is still refused")
    func desksStillNeedTheirCertificate() {
        // The desk case terminates TLS itself, so the file genuinely has to
        // be there. Only the deliberate opt-out skips the check.
        for value in [nil, "", "   ", "0"] {
            var extra: [String: String] = [:]
            if let value {
                extra[QAServerConfiguration.Defaults.proxyTerminatesTLSVariable] = value
            }
            #expect(throws: QAServerConfiguration.ConfigurationError.self) {
                _ = try QAServerConfiguration.fromEnvironment(
                    environment(extra),
                    fileExists: { _ in false }
                )
            }
        }
    }

    @Test("The server and its configuration read the opt-out the same way")
    func oneReadingOfTheOptOut() {
        // The entrypoint decides whether to serve plain HTTP; the
        // configuration decides whether a certificate is required. They call
        // this, so they cannot drift apart.
        let variable = QAServerConfiguration.Defaults.proxyTerminatesTLSVariable
        #expect(QAServerConfiguration.Defaults.proxyTerminatesTLS(in: [:]) == false)
        #expect(QAServerConfiguration.Defaults.proxyTerminatesTLS(in: [variable: ""]) == false)
        #expect(QAServerConfiguration.Defaults.proxyTerminatesTLS(in: [variable: "  "]) == false)
        #expect(QAServerConfiguration.Defaults.proxyTerminatesTLS(in: [variable: "0"]) == false)
        #expect(QAServerConfiguration.Defaults.proxyTerminatesTLS(in: [variable: "1"]))
        #expect(QAServerConfiguration.Defaults.proxyTerminatesTLS(in: [variable: "true"]))
    }

    @Test("Opting out weakens nothing else the rig owns")
    func hostedModeKeepsTheOtherGuarantees() throws {
        let configuration = try QAServerConfiguration.fromEnvironment(
            environment([
                QAServerConfiguration.Defaults.hostedBindVariable: "0.0.0.0",
                "HEVY_API_KEY": "a-real-looking-key-that-must-not-survive"
            ]),
            fileExists: { _ in true }
        )
        #expect(configuration.host == "0.0.0.0")
        // The Hevy placeholder is enforced in the derived environment the
        // production configuration is then built from, which
        // QAServerConfigurationTests already covers; what matters here is
        // that asking for a public bind did not disturb the rest of the
        // derivation, so the data directory and port are still the rig's.
        #expect(configuration.port == QAServerConfiguration.Defaults.default.port)
        #expect(configuration.dataDirectory.path.contains("qa"))
    }
}
