import Foundation
import Testing

@testable import IronroadQA

@Suite("QA tool settings")
struct QAToolSettingsTests {

    @Test("An empty environment resolves every default")
    func defaults() {
        let settings = QAToolSettings.fromEnvironment([:])

        #expect(settings.serverURL == "https://localhost:8443")
        #expect(settings.fixturesDirectory.path.hasSuffix("tools/qa/fixtures"))
        #expect(settings.dataDirectory.path.hasSuffix("tools/qa/data"))
        #expect(settings.certificatePath == "tools/qa/certs/localhost.crt")
        #expect(settings.webhookPath == "/webhooks/hevy")
        #expect(settings.bundleID == "uk.co.ollie.ironroad")
        #expect(settings.ingestPollInterval == 0.05)
        #expect(settings.ingestPollTimeout == 30)
    }

    @Test("QA_SERVER_URL overrides the default")
    func serverURLOverride() {
        let settings = QAToolSettings.fromEnvironment(["QA_SERVER_URL": "https://example.test:9443"])
        #expect(settings.serverURL == "https://example.test:9443")
    }

    @Test("QA_FIXTURES_DIR overrides the default")
    func fixturesDirectoryOverride() {
        let settings = QAToolSettings.fromEnvironment(["QA_FIXTURES_DIR": "/tmp/fixtures"])
        #expect(settings.fixturesDirectory.path == "/tmp/fixtures")
    }

    @Test("QA_DATA_DIR overrides the default")
    func dataDirectoryOverride() {
        let settings = QAToolSettings.fromEnvironment(["QA_DATA_DIR": "/tmp/data"])
        #expect(settings.dataDirectory.path == "/tmp/data")
    }

    @Test("A QA_DATA_DIR containing .. is collapsed to a single, self-contained path")
    func dataDirectoryWithDotDotIsStandardized() {
        // Task 24 review, Important 6: an un-standardized `dataDirectory`
        // whose `.path` literally contains `stash/..` stops resolving any
        // path built from it the moment `reset` deletes `stash` itself,
        // since the OS can no longer traverse ".." through a directory that
        // no longer exists — silently skipping every later deletion target.
        // Collapsing it here, once, up front removes the dependency on
        // `stash` continuing to exist at all.
        let settings = QAToolSettings.fromEnvironment(["QA_DATA_DIR": "/tmp/elsewhere/stash/.."])
        #expect(settings.dataDirectory.path == "/tmp/elsewhere")
    }

    @Test("QA_TLS_CERTIFICATE overrides the default")
    func certificatePathOverride() {
        let settings = QAToolSettings.fromEnvironment(["QA_TLS_CERTIFICATE": "/tmp/cert.pem"])
        #expect(settings.certificatePath == "/tmp/cert.pem")
    }

    @Test("HEVY_WEBHOOK_PATH overrides the default")
    func webhookPathOverride() {
        let settings = QAToolSettings.fromEnvironment(["HEVY_WEBHOOK_PATH": "/webhooks/other"])
        #expect(settings.webhookPath == "/webhooks/other")
    }

    @Test("A present but blank QA_DATA_DIR falls back to the default rather than the working directory")
    func blankDataDirectoryFallsBackToDefault() {
        // Without the blank check, `environment["QA_DATA_DIR"] ?? default`
        // would return "" unchanged, and URL(fileURLWithPath: "") resolves
        // to the process's current working directory — exactly the defect
        // that, in `QAServerConfiguration`, put a destructive `reset` ahead
        // of the working directory.
        let settings = QAToolSettings.fromEnvironment(["QA_DATA_DIR": ""])
        #expect(settings.dataDirectory.path.hasSuffix("tools/qa/data"))
        #expect(settings.dataDirectory.path != FileManager.default.currentDirectoryPath)
    }

    @Test("A whitespace-only QA_SERVER_URL also falls back to the default")
    func whitespaceOnlyServerURLFallsBackToDefault() {
        let settings = QAToolSettings.fromEnvironment(["QA_SERVER_URL": "   "])
        #expect(settings.serverURL == "https://localhost:8443")
    }

    @Test("Custom Defaults change every field an empty environment resolves to")
    func customDefaults() {
        let defaults = QAToolSettings.Defaults(
            serverURL: "https://custom.test",
            fixturesDirectory: "custom/fixtures",
            dataDirectory: "custom/data",
            certificatePath: "custom/cert.pem",
            webhookPath: "/custom/hook",
            environmentFileName: "custom.env",
            bundleID: "uk.co.example.custom",
            ingestPollInterval: 0.1,
            ingestPollTimeout: 5
        )
        let settings = QAToolSettings.fromEnvironment([:], defaults: defaults)

        #expect(settings.serverURL == "https://custom.test")
        #expect(settings.fixturesDirectory.path.hasSuffix("custom/fixtures"))
        #expect(settings.dataDirectory.path.hasSuffix("custom/data"))
        #expect(settings.certificatePath == "custom/cert.pem")
        #expect(settings.webhookPath == "/custom/hook")
        #expect(settings.bundleID == "uk.co.example.custom")
        #expect(settings.ingestPollInterval == 0.1)
        #expect(settings.ingestPollTimeout == 5)
        #expect(settings.environmentFile.lastPathComponent == "custom.env")
    }

    @Test("environmentFile names qa.env beneath the data directory")
    func environmentFileName() {
        let settings = QAToolSettings.fromEnvironment([:])
        #expect(settings.environmentFile.lastPathComponent == "qa.env")
        #expect(settings.environmentFile.deletingLastPathComponent().path == settings.dataDirectory.path)
    }
}
