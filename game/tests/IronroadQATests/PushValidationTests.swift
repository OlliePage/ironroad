import Foundation
import Testing

@testable import IronroadQA

/// `PushPayloadValidation` and `PushBundleSelection` are the two decisions
/// `ironroad-qa push` makes before ever invoking `xcrun` — pure data-in/
/// data-out logic, so both are exercised here directly rather than only by
/// running the CLI against a real payload file.
@Suite("Push payload validation")
struct PushValidationTests {

    private static func jsonData(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }

    @Test("The default payload size ceiling is 4,096 bytes, simctl's own limit")
    func defaultMaximumPayloadBytesIsSimctlsLimit() {
        // Every other size test here injects its own ceiling
        // (`Constants(maximumPayloadBytes:)`), so none of them can fail if
        // this default drifts — this is the one test that pins the
        // production default itself.
        #expect(PushPayloadValidation.Constants.default.maximumPayloadBytes == 4_096)
    }

    @Test("A valid {\"aps\": …} object under the size ceiling is accepted")
    func validPayloadAccepted() throws {
        let data = Self.jsonData(["aps": ["alert": "hi"]])
        try PushPayloadValidation.validate(data: data, path: "payload.apns")
    }

    @Test("Data that is not JSON at all is refused as not-an-object-with-aps")
    func nonJSONRefused() {
        let data = Data("# QA fixtures\n\nNot JSON.\n".utf8)
        #expect(throws: PushPayloadError.notAnObjectWithApsKey(path: "README.md")) {
            try PushPayloadValidation.validate(data: data, path: "README.md")
        }
    }

    @Test("Valid JSON that is not a top-level object is refused as not-an-object-with-aps")
    func nonObjectJSONRefused() {
        let data = Data("[1, 2, 3]".utf8)
        #expect(throws: PushPayloadError.notAnObjectWithApsKey(path: "array.apns")) {
            try PushPayloadValidation.validate(data: data, path: "array.apns")
        }
    }

    @Test("A JSON object with no \"aps\" key is refused as not-an-object-with-aps, not accepted")
    func missingApsKeyRefused() {
        let data = Self.jsonData(["Simulator Target Bundle": "uk.co.ollie.ironroad"])
        #expect(throws: PushPayloadError.notAnObjectWithApsKey(path: "no-aps.apns")) {
            try PushPayloadValidation.validate(data: data, path: "no-aps.apns")
        }
    }

    @Test("A payload over the size ceiling is refused as too large, with the actual and maximum byte counts")
    func oversizedPayloadRefused() {
        let padding = String(repeating: "x", count: 100)
        let data = Self.jsonData(["aps": ["alert": padding]])
        let constants = PushPayloadValidation.Constants(maximumPayloadBytes: 10)
        #expect(throws: PushPayloadError.tooLarge(path: "big.apns", bytes: data.count, maximum: 10)) {
            try PushPayloadValidation.validate(data: data, path: "big.apns", constants: constants)
        }
    }

    @Test("A payload exactly at the size ceiling is accepted, not refused as too large")
    func exactlyAtCeilingAccepted() throws {
        let data = Self.jsonData(["aps": ["alert": "hi"]])
        let constants = PushPayloadValidation.Constants(maximumPayloadBytes: data.count)
        try PushPayloadValidation.validate(data: data, path: "exact.apns", constants: constants)
    }

    @Test("JSON-shape is checked before size, so an oversized non-object reports the shape failure")
    func shapeCheckedBeforeSize() {
        let data = Data(String(repeating: "x", count: 100).utf8)
        let constants = PushPayloadValidation.Constants(maximumPayloadBytes: 10)
        #expect(throws: PushPayloadError.notAnObjectWithApsKey(path: "junk.apns")) {
            try PushPayloadValidation.validate(data: data, path: "junk.apns", constants: constants)
        }
    }

    @Test("The not-an-object description names the path and both the JSON-object and aps-key requirements")
    func notAnObjectDescriptionNamesPath() {
        let error = PushPayloadError.notAnObjectWithApsKey(path: "tools/qa/fixtures/README.md")
        #expect(error.description == "tools/qa/fixtures/README.md is not a JSON object with an \"aps\" key.")
    }

    @Test("The too-large description names the path, the actual size and the maximum")
    func tooLargeDescriptionNamesSizes() {
        let error = PushPayloadError.tooLarge(path: "big.apns", bytes: 5_000, maximum: 4_096)
        #expect(error.description.contains("big.apns"))
        #expect(error.description.contains("5000"))
        #expect(error.description.contains("4096"))
    }

    // Gated on the fixture's existence for the reason `CommittedFixturesTests`
    // gates on `tools/qa/fixtures`: a checkout without `tools/qa/push`, such as the
    // Dockerfile's `build` stage, should skip rather than fail. The Linux CI
    // job tests in the `test` stage, which copies `tools/qa/push` in.
    static let pushFixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadQATests
        .deletingLastPathComponent()   // tests
        .deletingLastPathComponent()   // game
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("tools/qa", isDirectory: true)
        .appendingPathComponent("push", isDirectory: true)
        .appendingPathComponent("workout-scored-example.apns")

    static var pushFixtureExists: Bool {
        FileManager.default.fileExists(atPath: pushFixtureURL.path)
    }

    @Test(
        "The committed push fixture both the guide and the plan tell the operator to push decodes as a valid payload",
        .enabled(if: PushValidationTests.pushFixtureExists,
                 "tools/qa/push is not present in this checkout (the Dockerfile's build stage does not copy it)")
    )
    func committedPushFixtureValidates() throws {
        let data = try Data(contentsOf: Self.pushFixtureURL)
        try PushPayloadValidation.validate(data: data, path: Self.pushFixtureURL.path)
    }
}

@Suite("Push outcome messages")
struct PushOutcomeMessageTests {

    @Test("noPayload names the path and ends with a full stop")
    func noPayloadNamesPath() {
        #expect(PushOutcomeMessage.noPayload(at: "tools/qa/push/missing.apns") == "No payload at tools/qa/push/missing.apns.")
    }

    @Test("couldNotRead names the path and includes the underlying error")
    func couldNotReadNamesPathAndError() {
        struct StubError: Error, CustomStringConvertible {
            var description: String { "stub read failure" }
        }
        let message = PushOutcomeMessage.couldNotRead("tools/qa/push/a-directory.apns", error: StubError())
        #expect(message.hasPrefix("Could not read tools/qa/push/a-directory.apns: "))
        #expect(message.contains("stub read failure"))
    }

    @Test("pushed names the payload path and the device")
    func pushedNamesPathAndDevice() {
        #expect(PushOutcomeMessage.pushed("tools/qa/push/workout-scored-example.apns", to: "booted")
            == "Pushed tools/qa/push/workout-scored-example.apns to booted.")
    }
}

@Suite("Push bundle selection")
struct PushBundleSelectionTests {

    @Test("An explicit --bundle always wins, even when the payload carries its own key")
    func explicitBundleWins() {
        let resolved = PushBundleSelection.resolve(
            explicitBundleID: "uk.co.ollie.ironroad.watch",
            payloadCarriesSimulatorTargetBundle: true,
            defaultBundleID: "uk.co.ollie.ironroad"
        )
        #expect(resolved == "uk.co.ollie.ironroad.watch")
    }

    @Test("With no --bundle, a payload carrying its own key resolves to nil so simctl reads the payload")
    func payloadKeyOmitsBundleArgument() {
        let resolved = PushBundleSelection.resolve(
            explicitBundleID: nil,
            payloadCarriesSimulatorTargetBundle: true,
            defaultBundleID: "uk.co.ollie.ironroad"
        )
        #expect(resolved == nil)
    }

    @Test("With neither --bundle nor a payload key, the settings default is used")
    func defaultUsedAsLastResort() {
        let resolved = PushBundleSelection.resolve(
            explicitBundleID: nil,
            payloadCarriesSimulatorTargetBundle: false,
            defaultBundleID: "uk.co.ollie.ironroad"
        )
        #expect(resolved == "uk.co.ollie.ironroad")
    }

    @Test("A payload carrying \"Simulator Target Bundle\" is detected")
    func detectsSimulatorTargetBundleKey() {
        let data = try! JSONSerialization.data(withJSONObject: [
            "Simulator Target Bundle": "uk.co.ollie.ironroad",
            "aps": ["alert": "hi"]
        ])
        #expect(PushBundleSelection.payloadCarriesSimulatorTargetBundle(in: data))
    }

    @Test("A payload without \"Simulator Target Bundle\" is not detected")
    func detectsAbsenceOfSimulatorTargetBundleKey() {
        let data = try! JSONSerialization.data(withJSONObject: ["aps": ["alert": "hi"]])
        #expect(!PushBundleSelection.payloadCarriesSimulatorTargetBundle(in: data))
    }

    @Test("Data that is not a JSON object at all is reported as not carrying the key, not thrown")
    func nonObjectDataReportsFalse() {
        let data = Data("not json".utf8)
        #expect(!PushBundleSelection.payloadCarriesSimulatorTargetBundle(in: data))
    }
}
