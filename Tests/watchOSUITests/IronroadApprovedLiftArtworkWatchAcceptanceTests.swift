import CryptoKit
import Foundation
import XCTest

/// Captures the shipping row and its navigated detail hero on a real SE40 viewport.
/// The owning native lifecycle receipt binds this evidence to the exact source.
@MainActor
final class IronroadApprovedLiftArtworkWatchAcceptanceTests: XCTestCase {
    private static var capturedBytes = 0
    private static var evidenceBytes = 0
    private static let limit = 16 * 1_024 * 1_024
    private static var names: Set<String> = []
    private var app: XCUIApplication?
    private let entries = [
        ("BB792A36", "Burpee"), ("115CC72C", "Burpee Broad Jumps"),
        ("86B00DDE", "Burpee Over the Bar"), ("D3095577", "Clean and Press"),
        ("0E4523F4", "Wrist Roller"), ("F51D9080", "Ball Slams"),
        ("B3B1D947", "Bear Crawl"), ("062AB91A", "Seated Calf Raise"),
        ("7DA843A3", "Downward Dog"), ("50C613D0", "Farmers Walk"),
        ("BE3615CF", "Handstand Hold"), ("F3717B0E", "Dumbbell Snatch")
    ]
    override func setUp() { continueAfterFailure = false }
    override func tearDown() { app?.terminate(); app = nil }

    func testAllTwelveShippingWatchRowsAndDetailHeroes() throws {
        for (id, name) in entries {
            let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch"); self.app = app
            app.launchArguments = ["--watch-master-proof", "receipt", "--ironroad-selected-art", id,
                "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
            app.launch()
            XCTAssertEqual(Int(app.frame.width.rounded()), 162, "Use the actual 40mm Watch SE viewport")
            let row = app.descendants(matching: .any).matching(identifier: "watch.workout.exercise.0").firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "Watch bootstrap and real receipt must complete")
            for _ in 0..<8 {
                if row.exists && !row.frame.isEmpty && app.frame.insetBy(dx: 2, dy: 12).contains(row.frame) { break }
                app.scrollViews.firstMatch.swipeUp()
            }
            XCTAssertTrue(row.exists && !row.frame.isEmpty && app.frame.contains(row.frame))
            XCTAssertTrue(row.label.localizedCaseInsensitiveContains(name))
            try capture(id, name, "workout-row-26pt", app)
            if row.isHittable { row.tap() }
            else { row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            XCTAssertTrue(app.staticTexts["EXERCISE"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts[name.uppercased()].firstMatch.exists)
            try capture(id, name, "exercise-hero-34pt", app)
            app.terminate()
        }
        XCTAssertEqual(Self.names.count, 24, "Every approved picture requires its row and navigated hero")
    }
    private func capture(_ id: String, _ name: String, _ surface: String, _ app: XCUIApplication) throws {
        let label = "approved12-watch-\(id)-\(surface)"
        XCTAssertTrue(Self.names.insert(label).inserted)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        guard png.count >= 24, Self.capturedBytes + png.count <= Self.limit else { throw Failure.captureBudget }
        XCTAssertEqual(Array(png.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        func dimension(_ offset: Int) -> Int { png[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) } }
        XCTAssertLessThan(dimension(16), 1_000, "A Phone screenshot cannot qualify the Watch surface")
        XCTAssertLessThan(dimension(20), 1_000)
        Self.capturedBytes += png.count
        let proof: [String: Any] = ["templateID": id, "name": name, "surface": surface, "platform": "watchOS",
            "sourceBinding": "Owning exact source-freeze and native lifecycle receipt",
            "arguments": app.launchArguments, "fullScreenUnmodified": true,
            "viewportWidthPoints": app.frame.width, "viewportHeightPoints": app.frame.height,
            "pixelWidth": dimension(16), "pixelHeight": dimension(20), "pngBytes": png.count,
            "pngSHA256": SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined(),
            "cumulativeWatchPNGBytes": Self.capturedBytes, "watchEvidenceCapBytes": Self.limit]
        let encoded = try JSONSerialization.data(withJSONObject: proof, options: [.sortedKeys])
        guard Self.evidenceBytes + png.count + encoded.count <= Self.limit else { throw Failure.captureBudget }
        Self.evidenceBytes += png.count + encoded.count
        let image = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        image.name = label; image.lifetime = .keepAlways; add(image)
        let metadata = XCTAttachment(data: encoded, uniformTypeIdentifier: "public.json")
        metadata.name = label + "-provenance"; metadata.lifetime = .keepAlways; add(metadata)
    }
    private enum Failure: Error { case captureBudget }
}
