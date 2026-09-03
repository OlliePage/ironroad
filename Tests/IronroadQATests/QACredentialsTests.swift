import Foundation
import Testing

@testable import IronroadQA

/// `NOTIFICATION_WRITE_API_KEY` is required unconditionally by
/// `ServerConfiguration.fromEnvironment` (reached through
/// `QAServerConfiguration.fromEnvironment` by delegation), but `QACredentials`
/// deliberately does not generate one — see its own documentation. This is
/// the same house pattern `QAServerConfigurationTests.swift` uses for its own
/// `environment(extra:)` helper: a fixed, strong, out-of-band value merged in
/// only so the ROUND-TRIP test can prove what it actually claims (that the
/// four generated values themselves pass every rule production applies to
/// them), without `QACredentials` having to manufacture a fifth credential it
/// was never asked to own.
private let outOfBandNotificationKey = "notify-key-2b7e94f1a6c8d05e3f9b17a4c2e60d8b"

@Suite("QA credential generation")
struct QACredentialsTests {

    @Test("Three distinct values")
    func threeDistinctValues() {
        let credentials = QACredentials.generate()
        #expect(credentials.webhookSecret != credentials.readAPIKey)
        #expect(credentials.webhookSecret != credentials.appWriteAPIKey)
        #expect(credentials.readAPIKey != credentials.appWriteAPIKey)
    }

    @Test("Each token is 48 lower-case hex characters")
    func tokensAreLowercaseHex() {
        let credentials = QACredentials.generate()
        let hexCharacters = Set("0123456789abcdef")

        #expect(credentials.webhookSecret.hasPrefix("Bearer "))
        let webhookToken = String(credentials.webhookSecret.dropFirst("Bearer ".count))
        #expect(webhookToken.count == 48)
        #expect(webhookToken.allSatisfy { hexCharacters.contains($0) })

        #expect(credentials.readAPIKey.count == 48)
        #expect(credentials.readAPIKey.allSatisfy { hexCharacters.contains($0) })

        #expect(credentials.appWriteAPIKey.count == 48)
        #expect(credentials.appWriteAPIKey.allSatisfy { hexCharacters.contains($0) })
    }

    // The two tests this file used to have here — "the webhook secret
    // passes production's own strength check" and "the read and write keys
    // meet production's length and variety floor" — called those rules
    // through `QACredentials.generate()`'s own *output*. `generate()` now
    // (and did at the time) `precondition`s on exactly these same rules
    // before ever returning, and a default `Constants` can never trip that
    // precondition, so both tests could only ever crash the process, never
    // observe a real failure (Task 24 review, the two Minor test-quality
    // findings). `meetsCredentialFloorAcceptsAGoodString`/`RejectsAWeakString`
    // below replace them by calling the extracted rule directly, with inputs
    // that were never routed through `generate()` at all — and
    // `generatedCredentialsPassQAServerConfiguration` further down already
    // proves the *consequence* that mattered (that `generate()`'s real
    // output survives production's own validation), through a path that
    // throws a catchable error rather than crashing.

    @Test("meetsCredentialFloor accepts a value with enough length and variety")
    func meetsCredentialFloorAcceptsAGoodString() {
        #expect(QACredentials.meetsCredentialFloor("abcdefghijklmnopqrstuvwxyz012345"))
    }

    @Test("meetsCredentialFloor rejects a value that is too short")
    func meetsCredentialFloorRejectsAShortString() {
        // 31 characters, one short of the 32-character floor, but with
        // plenty of distinct characters — isolates the length check.
        #expect(!QACredentials.meetsCredentialFloor("abcdefghijklmnopqrstuvwxyz01234"))
    }

    @Test("meetsCredentialFloor rejects a value with too little character variety")
    func meetsCredentialFloorRejectsALowVarietyString() {
        // 40 characters (comfortably past the length floor) but only one
        // distinct character — isolates the variety check.
        #expect(!QACredentials.meetsCredentialFloor(String(repeating: "a", count: 40)))
    }

    @Test("environmentValues carries exactly the four keys reset writes")
    func environmentValuesHasExactlyFourKeys() {
        let credentials = QACredentials.generate()
        let values = credentials.environmentValues(bodyMassKilograms: "80")

        #expect(Set(values.keys) == [
            "HEVY_WEBHOOK_SECRET",
            "READ_API_KEY",
            "APP_WRITE_API_KEY",
            "BODY_MASS_KG"
        ])
        #expect(values["HEVY_WEBHOOK_SECRET"] == credentials.webhookSecret)
        #expect(values["READ_API_KEY"] == credentials.readAPIKey)
        #expect(values["APP_WRITE_API_KEY"] == credentials.appWriteAPIKey)
        #expect(values["BODY_MASS_KG"] == "80")
    }

    @Test("Two generate() calls differ")
    func twoGenerateCallsDiffer() {
        let first = QACredentials.generate()
        let second = QACredentials.generate()
        #expect(first != second)
        #expect(first.webhookSecret != second.webhookSecret)
        #expect(first.readAPIKey != second.readAPIKey)
        #expect(first.appWriteAPIKey != second.appWriteAPIKey)
    }

    @Test("The test that matters: generated credentials pass QAServerConfiguration's own validation")
    func generatedCredentialsPassQAServerConfiguration() throws {
        let credentials = QACredentials.generate()
        var environment = credentials.environmentValues(bodyMassKilograms: "80")
        // See this file's header comment: NOTIFICATION_WRITE_API_KEY is
        // production's own unconditional requirement, not something
        // `QACredentials` generates, so it is merged in here exactly the way
        // `QAServerConfigurationTests.environment(extra:)` merges it for
        // every one of its own calls.
        environment["NOTIFICATION_WRITE_API_KEY"] = outOfBandNotificationKey

        let configuration = try QAServerConfiguration.fromEnvironment(
            environment,
            fileExists: { _ in true }
        )
        #expect(configuration.webhookSecret == credentials.webhookSecret)
        #expect(configuration.readAPIKey == credentials.readAPIKey)
        #expect(configuration.appWriteAPIKey == credentials.appWriteAPIKey)
        #expect(configuration.bodyMassKilograms == 80)
    }
}
