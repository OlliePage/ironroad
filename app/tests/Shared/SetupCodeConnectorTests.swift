import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Setup code connector")
struct SetupCodeConnectorTests {
    private func makeSettings() throws -> (ConnectionSettings, UserDefaults, String) {
        let suite = "SetupCodeConnectorTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in 0 })
        return (settings, defaults, suite)
    }

    private let full = ServerWorldCredentials(urlString: "https://ironroad-dev.fly.dev",
        readKey: "5b7e2f04ca91e08c34a715bd71d69fb2", appWriteKey: "e08c34a715bd5b7e2f04ca9171d69fb2",
        notificationWriteKey: "71d69fb2408e5b7e2f04ca91e08c34a7")

    @Test("A full code connects in one step and says which world")
    func fullCode() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        let outcome = SetupCodeConnector.connect(try SetupCode.encode(full), settings: settings)
        #expect(outcome == .connected(summary: ConnectionCopy.connectedTest, canWrite: true))
        #expect(settings.configuration != nil)
        #expect(settings.writeConfiguration != nil)
    }

    @Test("A code pasted with whitespace and line breaks still connects")
    func messyPaste() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        let code = try SetupCode.encode(full)
        let mid = code.index(code.startIndex, offsetBy: 20)
        let outcome = SetupCodeConnector.connect("  \n\(code[..<mid])\n\(code[mid...])  ", settings: settings)
        #expect(outcome == .connected(summary: ConnectionCopy.connectedTest, canWrite: true))
    }

    @Test("A read-only code connects and reports it cannot write")
    func readOnly() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        let readOnly = ServerWorldCredentials(urlString: full.urlString, readKey: full.readKey,
            appWriteKey: "", notificationWriteKey: "")
        let outcome = SetupCodeConnector.connect(try SetupCode.encode(readOnly), settings: settings)
        #expect(outcome == .connected(summary: ConnectionCopy.connectedTest, canWrite: false))
        #expect(settings.writeConfiguration == nil)
    }

    @Test("A bad code fails with the decoder's own words and saves nothing")
    func badCode() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        let outcome = SetupCodeConnector.connect("hello", settings: settings)
        guard case .failed(let message) = outcome else { Issue.record("expected failure"); return }
        #expect(message.contains("IRONROAD1"))
        #expect(settings.configuration == nil)
    }

    @Test("Pasting a different code leaves a working connection untouched until confirmation")
    func replacementWaitsForConfirmation() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        _ = SetupCodeConnector.connect(try SetupCode.encode(full), settings: settings)
        let previousVersion = settings.configurationVersion
        let replacement = ServerWorldCredentials(urlString: ServerWorld.production.defaultURLString,
            readKey: "a-different-read-key", appWriteKey: "", notificationWriteKey: "")

        let outcome = SetupCodeConnector.connect(try SetupCode.encode(replacement), settings: settings)

        #expect(outcome == .confirmationRequired(summary: ConnectionCopy.connectedProduction, canWrite: false))
        #expect(settings.serverURLString == full.urlString)
        #expect(settings.readKey == full.readKey)
        #expect(settings.writeConfiguration != nil)
        #expect(settings.configurationVersion == previousVersion)
    }

    @Test("Confirming a read-only replacement uses the approved configuration version")
    func confirmedReplacement() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        _ = SetupCodeConnector.connect(try SetupCode.encode(full), settings: settings)
        let replacement = ServerWorldCredentials(urlString: full.urlString,
            readKey: "read-only-replacement", appWriteKey: "", notificationWriteKey: "")
        let code = try SetupCode.encode(replacement)
        let version = settings.configurationVersion
        _ = SetupCodeConnector.connect(code, settings: settings)
        let outcome = SetupCodeConnector.connect(code, settings: settings, replacingConfigurationVersion: version)
        #expect(outcome == .connected(summary: ConnectionCopy.connectedTest, canWrite: false))
        #expect(settings.readKey == replacement.readKey)
        #expect(settings.writeConfiguration == nil)
    }

    @Test("A stale confirmation cannot replace a newer working connection")
    func staleConfirmation() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        _ = SetupCodeConnector.connect(try SetupCode.encode(full), settings: settings)
        let version = settings.configurationVersion
        let replacement = ServerWorldCredentials(urlString: ServerWorld.production.defaultURLString,
            readKey: "replacement-read", appWriteKey: "", notificationWriteKey: "")
        let code = try SetupCode.encode(replacement)
        _ = SetupCodeConnector.connect(code, settings: settings)
        #expect(settings.save(serverURLString: full.urlString, readKey: "newer-connection",
                              appWriteKey: full.appWriteKey, notificationWriteKey: full.notificationWriteKey,
                              accountTag: nil, appleUserID: nil))
        let currentVersion = settings.configurationVersion
        let outcome = SetupCodeConnector.connect(code, settings: settings, replacingConfigurationVersion: version)
        #expect(outcome == .confirmationRequired(summary: ConnectionCopy.connectedProduction, canWrite: false))
        #expect(settings.readKey == "newer-connection")
        #expect(settings.configurationVersion == currentVersion)
    }

    @Test("A malformed replacement never requests confirmation or changes a working connection")
    func malformedReplacement() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        _ = SetupCodeConnector.connect(try SetupCode.encode(full), settings: settings)
        let version = settings.configurationVersion
        guard case .failed = SetupCodeConnector.connect("broken", settings: settings) else {
            Issue.record("Expected decoder failure"); return
        }
        #expect(settings.readKey == full.readKey)
        #expect(settings.configurationVersion == version)
    }

    @Test("Pasting the same saved credentials does not require a replacement confirmation")
    func unchangedConnection() throws {
        let (settings, defaults, suite) = try makeSettings()
        defer { defaults.removePersistentDomain(forName: suite) }
        let code = try SetupCode.encode(full)
        _ = SetupCodeConnector.connect(code, settings: settings)
        let version = settings.configurationVersion
        #expect(SetupCodeConnector.connect(code, settings: settings)
            == .connected(summary: ConnectionCopy.connectedTest, canWrite: true))
        #expect(settings.configurationVersion == version)
    }
}
