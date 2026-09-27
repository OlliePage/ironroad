import Foundation
import Testing

@testable import IronroadQA

/// This file used to define an out-of-band `NOTIFICATION_WRITE_API_KEY` and
/// merge it into the round-trip test's environment by hand, because
/// `QACredentials` did not generate one. That hand-injection is deleted, and
/// its deletion is the point: the test named "the test that matters" supplied
/// the one credential whose absence actually broke a fresh rig, so the single
/// test positioned to catch that gap was structurally incapable of failing on
/// it. `QACredentials.generate()` now produces the key, and the round-trip
/// test below feeds `environmentValues` to production's own validator
/// untouched — so it fails if anything `reset` writes is ever insufficient to
/// boot a server.

@Suite("QA credential generation")
struct QACredentialsTests {

    @Test("Three distinct values")
    func threeDistinctValues() {
        let credentials = QACredentials.generate()
        // Production's `scopedCredentials` conflict check
        // (`ServerConfiguration.fromEnvironment`, `:293-308`) requires these
        // three to be pairwise distinct from each other and from the
        // webhook secret; separately, `readKey != secret` (`:257`) and
        // `writeKey != secret` (`:274`) enforce the same rule again for
        // those two specifically. The webhook secret itself is deliberately
        // excluded from this set, not merely covered elsewhere: it is
        // always `"Bearer " + hex` while these three are bare hex, so no
        // choice of `Constants.tokenBytes` could ever make it collide with
        // one of them, and asserting that here would be vacuous.
        let values = [
            credentials.readAPIKey,
            credentials.appWriteAPIKey,
            credentials.notificationWriteAPIKey,
            credentials.contentPublishAPIKey
        ]
        #expect(Set(values).count == values.count)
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

        #expect(credentials.notificationWriteAPIKey.count == 48)
        #expect(credentials.notificationWriteAPIKey.allSatisfy { hexCharacters.contains($0) })

        #expect(credentials.contentPublishAPIKey.count == 48)
        #expect(credentials.contentPublishAPIKey.allSatisfy { hexCharacters.contains($0) })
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

    @Test("environmentValues carries exactly the six keys reset writes")
    func environmentValuesHasExactlySixKeys() {
        let credentials = QACredentials.generate()
        let values = credentials.environmentValues(bodyMassKilograms: "80")

        #expect(Set(values.keys) == [
            "HEVY_WEBHOOK_SECRET",
            "READ_API_KEY",
            "APP_WRITE_API_KEY",
            "NOTIFICATION_WRITE_API_KEY",
            "CONTENT_PUBLISH_API_KEY",
            "BODY_MASS_KG"
        ])
        #expect(values["HEVY_WEBHOOK_SECRET"] == credentials.webhookSecret)
        #expect(values["READ_API_KEY"] == credentials.readAPIKey)
        #expect(values["APP_WRITE_API_KEY"] == credentials.appWriteAPIKey)
        #expect(values["NOTIFICATION_WRITE_API_KEY"] == credentials.notificationWriteAPIKey)
        #expect(values["CONTENT_PUBLISH_API_KEY"] == credentials.contentPublishAPIKey)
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
        #expect(first.notificationWriteAPIKey != second.notificationWriteAPIKey)
        #expect(first.contentPublishAPIKey != second.contentPublishAPIKey)
    }

    @Test("The test that matters: generated credentials pass QAServerConfiguration's own validation")
    func generatedCredentialsPassQAServerConfiguration() throws {
        let credentials = QACredentials.generate()
        // Nothing is added to this environment. What `reset` writes is
        // exactly what production is asked to validate — that is the claim
        // this test's name makes, and now the only thing it can pass on.
        let environment = credentials.environmentValues(bodyMassKilograms: "80")

        let configuration = try QAServerConfiguration.fromEnvironment(
            environment,
            fileExists: { _ in true }
        )
        #expect(configuration.webhookSecret == credentials.webhookSecret)
        #expect(configuration.readAPIKey == credentials.readAPIKey)
        #expect(configuration.appWriteAPIKey == credentials.appWriteAPIKey)
        #expect(configuration.notificationWriteAPIKey == credentials.notificationWriteAPIKey)
        #expect(configuration.contentPublishAPIKey == credentials.contentPublishAPIKey)
        #expect(configuration.bodyMassKilograms == 80)
    }
}
