import CryptoKit
import Foundation
import XCTest

/// Installed production screens with the exact AD-045 sample requests.
/// Screenshots retain the entire original screen PNG, without crop or resize.
@MainActor
final class IronroadApprovedLiftArtworkAcceptanceTests: XCTestCase {
    private struct Entry {
        let id: String
        let name: String
        var skill: String? = nil
        var movement: String? = nil
        // UI destinations use the payload's public movement key, not the
        // canonical grouping key kept inside LiftRecords.
        var key: String { movement! }
    }
    private static let entries: [Entry] = [
        .init(id: "BB792A36", name: "Burpee"),
        .init(id: "115CC72C", name: "Burpee Broad Jumps"),
        .init(id: "86B00DDE", name: "Burpee Over the Bar"),
        .init(id: "D3095577", name: "Clean and Press"),
        .init(id: "0E4523F4", name: "Wrist Roller", skill: "forearms", movement: "wrist-roller"),
        .init(id: "F51D9080", name: "Ball Slams"),
        .init(id: "B3B1D947", name: "Bear Crawl"),
        .init(id: "062AB91A", name: "Seated Calf Raise", skill: "calves", movement: "seated-calf-raise"),
        .init(id: "7DA843A3", name: "Downward Dog"),
        .init(id: "50C613D0", name: "Farmers Walk"),
        .init(id: "BE3615CF", name: "Handstand Hold"),
        .init(id: "F3717B0E", name: "Dumbbell Snatch")
    ]
    private static var capturedBytes = 0
    private static var evidenceBytes = 0
    private static var capturedNames: Set<String> = []
    // The owning run reserves 128MiB across platforms, 112MiB Phone + 16MiB Watch.
    private static let captureLimit = 112 * 1_024 * 1_024
    private var app: XCUIApplication?

    override func setUp() { continueAfterFailure = false }
    override func tearDown() { app?.terminate(); app = nil }

    func testAllTwelveRealWorkoutRowsAndExerciseNavigation() throws {
        XCTAssertEqual(Set(Self.entries.map(\.id)).count, 12)
        for entry in Self.entries {
            let app = launch(entry, surface: "workout")
            let row = element("phone.workout.exercise.0", in: app)
            XCTAssertTrue(row.waitForExistence(timeout: 15), entry.id)
            reveal(row, in: app)
            XCTAssertTrue(row.label.localizedCaseInsensitiveContains(entry.name), "Wrong exercise row for \(entry.id)")
            try capture(entry, surface: "workout-row", in: app)
            tapVisible(row, in: app)
            let detail = app.staticTexts["EXERCISE 1"].firstMatch
            XCTAssertTrue(detail.waitForExistence(timeout: 10), "Real exercise navigation must complete")
            XCTAssertTrue(app.staticTexts[entry.name.uppercased()].firstMatch.exists)
            try capture(entry, surface: "exercise-detail", in: app)
            app.terminate()
        }
    }

    func testTwoLegitimateLogRowsNavigateToTheirOwnRecords() throws {
        for entry in Self.entries where entry.skill != nil {
            let app = launch(entry, surface: "log")
            XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10))
            // The enclosing List may propagate its ID to its buttons, as in
            // the established diaries test. Match the actual visible lift name.
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", entry.name + ",")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), entry.id)
            reveal(row, in: app)
            try capture(entry, surface: "log-row", in: app)
            tapVisible(row, in: app)
            let record = element("phone.lift.\(entry.key).record", in: app)
            XCTAssertTrue(record.waitForExistence(timeout: 10), "Only the tapped canonical lift must open")
            try capture(entry, surface: "log-record", in: app)
            app.terminate()
        }
    }

    func testTwoLegitimateSkillRowsNavigateToTheirOwnRecords() throws {
        for entry in Self.entries where entry.skill != nil {
            let app = launch(entry, surface: "skill")
            let skill = try XCTUnwrap(entry.skill)
            XCTAssertTrue(element("phone.skill.\(skill).detail", in: app).waitForExistence(timeout: 10))
            // The real section follows the skill hero and history. Its parent
            // identifier can also propagate to child buttons, as on the Log list.
            let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", entry.name + ","))
            let row = rows.firstMatch
            reveal(row, in: app)
            XCTAssertEqual(rows.count, 1, "Only the selected skill's actual lift row must match")
            XCTAssertTrue(row.label.localizedCaseInsensitiveContains(entry.name))
            try capture(entry, surface: "skill-row", in: app)
            tapVisible(row, in: app)
            XCTAssertTrue(element("phone.lift.\(entry.key).record", in: app).waitForExistence(timeout: 10))
            try capture(entry, surface: "skill-record", in: app)
            app.terminate()
        }
    }

    private func launch(_ entry: Entry, surface: String) -> XCUIApplication {
        app?.terminate()
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-diaries-review-lifts",
            "--ironroad-selected-art", entry.id, "--ironroad-selected-art-surface", surface,
            "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
        app.launch()
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    private func reveal(_ target: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 {
            let viewport = app.frame.insetBy(dx: 8, dy: 70)
            if target.exists && !target.frame.isEmpty && viewport.contains(target.frame) { return }
            let scroll = app.scrollViews.firstMatch
            if target.exists && target.frame.midY < viewport.minY { scroll.swipeDown() }
            else { scroll.swipeUp() }
        }
        // Preserve a bounded hierarchy in the existing UI command log when a
        // lookup fails, so a further attempt never repeats an opaque failure.
        var hierarchy = Data(app.debugDescription.utf8.prefix(16_384))
        while !hierarchy.isEmpty && String(data: hierarchy, encoding: .utf8) == nil {
            hierarchy.removeLast()
        }
        print("Selected-art row lookup hierarchy: " + (String(data: hierarchy, encoding: .utf8) ?? ""))
        XCTFail("Expected artwork row did not enter the normal visible viewport")
    }
    private func tapVisible(_ target: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(target.exists && !target.frame.isEmpty && app.frame.contains(target.frame))
        // The normal shell can have XCTest hit-test false negatives; a supported
        // coordinate tap is followed by an actual destination assertion above.
        if target.isHittable { target.tap() }
        else { target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }
    private func capture(_ entry: Entry, surface: String, in app: XCUIApplication) throws {
        let name = "approved12-phone-\(entry.id)-\(surface)"
        XCTAssertTrue(Self.capturedNames.insert(name).inserted, "No duplicate capture of the same surface")
        let png = XCUIScreen.main.screenshot().pngRepresentation
        XCTAssertEqual(Array(png.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        XCTAssertGreaterThanOrEqual(png.count, 24)
        guard png.count >= 24, Self.capturedBytes + png.count <= Self.captureLimit else {
            throw CaptureFailure.evidenceBudget
        }
        Self.capturedBytes += png.count
        func dimension(_ offset: Int) -> Int { png[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) } }
        let proof: [String: Any] = ["templateID": entry.id, "name": entry.name,
            "surface": surface, "platform": "iOS", "fixture": "AD-045 exact built-in sample requests",
            "sourceBinding": "Owning exact source-freeze and native lifecycle receipt",
            "arguments": app.launchArguments, "pixelWidth": dimension(16), "pixelHeight": dimension(20),
            "fullScreenUnmodified": true, "pngBytes": png.count,
            "pngSHA256": SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined(),
            "cumulativePhonePNGBytes": Self.capturedBytes, "phoneEvidenceCapBytes": Self.captureLimit,
            "capturedAt": ISO8601DateFormatter().string(from: Date())]
        let encoded = try JSONSerialization.data(withJSONObject: proof, options: [.sortedKeys])
        guard Self.evidenceBytes + png.count + encoded.count <= Self.captureLimit else {
            throw CaptureFailure.evidenceBudget
        }
        Self.evidenceBytes += png.count + encoded.count
        let image = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        image.name = name; image.lifetime = .keepAlways; add(image)
        let metadata = XCTAttachment(data: encoded, uniformTypeIdentifier: "public.json")
        metadata.name = name + "-provenance"; metadata.lifetime = .keepAlways; add(metadata)
    }
    private enum CaptureFailure: Error { case evidenceBudget }
}
