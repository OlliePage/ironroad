import CryptoKit
import Foundation
import XCTest

/// Captures the shipping row and its navigated detail hero on a real SE40 viewport.
/// The owning native lifecycle receipt binds this evidence to the exact source.
@MainActor
final class IronroadApprovedLiftArtworkWatchAcceptanceTests: XCTestCase {
    private static var pairCapturedBytes = 0
    private static var pairEvidenceBytes = 0
    private static let pairLimit = 8 * 1_024 * 1_024
    private static var pairNames: Set<String> = []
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
    func testApproved19OctoberShippingWatchRowsAndDetailHeroes() throws {
        for (id, name) in [("91237BDD", "Calf Press"), ("FA5D0DE1", "Deadlift High Pull")] {
            let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch"); self.app = app
            app.launchArguments = ["--watch-master-proof", "receipt", "--ironroad-selected-art", id,
                "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
            app.launch()
            XCTAssertEqual(Int(app.frame.width.rounded()), 162, "Use the actual 40mm Watch SE viewport")
            let row = app.descendants(matching: .any).matching(identifier: "watch.workout.exercise.0").firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), id)
            XCTAssertTrue(row.label.localizedCaseInsensitiveContains(name))
            let positioning = try positionPairRow(row, in: app)
            try capture(id, name, "workout-row-26pt", app, batch: "approved2", positioning: positioning)
            if row.isHittable { row.tap() }
            else { row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            XCTAssertTrue(app.staticTexts["EXERCISE"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts[name.uppercased()].firstMatch.exists)
            try capture(id, name, "exercise-hero-34pt", app, batch: "approved2")
            app.terminate()
        }
        XCTAssertEqual(Self.pairNames.count, 4, "Both newly selected pictures require their shipping row and navigated hero")
    }

    private func positionPairRow(_ row: XCUIElement, in app: XCUIApplication) throws -> [String: Any] {
        let scrolls = app.scrollViews
        // The shipping header says WORKOUT; exact mixed case selects the native title.
        let titles = app.staticTexts.matching(NSPredicate(format: "label == %@", "Workout"))
        let margin: CGFloat = 12
        typealias Frames = (row: CGRect, scroll: CGRect, header: CGRect, app: CGRect, safe: CGRect)
        func valid(_ r: CGRect) -> Bool {
            [r.minX, r.minY, r.width, r.height, r.maxX, r.maxY].allSatisfy { $0.isFinite }
                && !r.isNull && !r.isInfinite && r.width > 0 && r.height > 0
        }
        func frames() throws -> Frames {
            guard row.exists, scrolls.count == 1, titles.count == 1 else {
                throw Failure.rowPosition("Missing or ambiguous row, scroll view or native Workout title")
            }
            let r = row.frame, s = scrolls.element(boundBy: 0).frame
            let h = titles.element(boundBy: 0).frame, a = app.frame
            guard [r, s, h, a].allSatisfy(valid), a.contains(h),
                  h.maxY <= a.minY + a.height * 0.4 else {
                throw Failure.rowPosition("Invalid native header or content geometry")
            }
            let intersection = a.intersection(s)
            let top = max(intersection.minY, h.maxY + margin)
            let safe = CGRect(x: intersection.minX + 2, y: top,
                width: intersection.width - 4, height: intersection.maxY - 4 - top)
            guard valid(intersection), valid(safe), r.width <= safe.width, r.height <= safe.height,
                  r.minX >= safe.minX, r.maxX <= safe.maxX else {
                throw Failure.rowPosition("Complete row cannot fit the navigation-safe scroll viewport")
            }
            return (r, s, h, a, safe)
        }
        func stable(_ a: Frames, _ b: Frames) -> Bool {
            zip([a.row, a.scroll, a.header, a.app, a.safe], [b.row, b.scroll, b.header, b.app, b.safe])
                .allSatisfy { x, y in
                    zip([x.minX, x.minY, x.width, x.height], [y.minX, y.minY, y.width, y.height])
                        .allSatisfy { pair in abs(pair.0 - pair.1) <= 0.5 }
                }
        }
        func raw(_ r: CGRect) -> [String: CGFloat] {
            ["x": r.minX, "y": r.minY, "width": r.width, "height": r.height]
        }
        var gestures = 0
        for _ in 0...8 {
            let first = try frames()
            if first.safe.contains(first.row) {
                Thread.sleep(forTimeInterval: 0.25)
                let settled = try frames()
                if settled.safe.contains(settled.row), stable(first, settled) {
                    return ["nativeHeaderAPI": "unique exact staticTexts label Workout",
                        "nativeHeaderFrame": raw(settled.header), "rowFrame": raw(settled.row),
                        "scrollFrame": raw(settled.scroll), "appFrame": raw(settled.app),
                        "priorRowFrame": raw(first.row), "priorHeaderFrame": raw(first.header),
                        "priorScrollFrame": raw(first.scroll), "priorSafeViewportFrame": raw(first.safe),
                        "priorAppFrame": raw(first.app),
                        "safeViewportFrame": raw(settled.safe), "headerFadeMarginPoints": margin,
                        "gestureCount": gestures, "maximumGestures": 8,
                        "stableSampleIntervalSeconds": 0.25, "stableTolerancePoints": 0.5]
                }
                continue
            }
            guard gestures < 8 else { break }
            let down = first.row.minY < first.safe.minY
            let gap = down ? first.safe.minY - first.row.minY : first.row.maxY - first.safe.maxY
            let distance = min(24, max(12, gap + 4))
            let start = CGPoint(x: first.safe.midX, y: first.safe.midY)
            let end = CGPoint(x: start.x, y: start.y + (down ? distance : -distance))
            guard first.safe.contains(start), first.safe.contains(end) else {
                throw Failure.rowPosition("No safe short directed drag fits the viewport")
            }
            let origin = app.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: start.x - first.app.minX, dy: start.y - first.app.minY))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(
                    CGVector(dx: end.x - first.app.minX, dy: end.y - first.app.minY)))
            gestures += 1
        }
        throw Failure.rowPosition("No stable navigation-safe row after bounded positioning")
    }

    private func capture(_ id: String, _ name: String, _ surface: String, _ app: XCUIApplication, batch: String = "approved12", positioning: [String: Any]? = nil) throws {
        let pair = batch == "approved2"
        let label = "\(batch)-watch-\(id)-\(surface)"
        let inserted = pair ? Self.pairNames.insert(label).inserted : Self.names.insert(label).inserted
        XCTAssertTrue(inserted)
        let captured = pair ? Self.pairCapturedBytes : Self.capturedBytes
        let limit = pair ? Self.pairLimit : Self.limit
        let png = XCUIScreen.main.screenshot().pngRepresentation
        guard png.count >= 24, captured + png.count <= limit else { throw Failure.captureBudget }
        XCTAssertEqual(Array(png.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        func dimension(_ offset: Int) -> Int { png[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) } }
        XCTAssertLessThan(dimension(16), 1_000, "A Phone screenshot cannot qualify the Watch surface")
        XCTAssertLessThan(dimension(20), 1_000)
        if pair { Self.pairCapturedBytes += png.count }
        else { Self.capturedBytes += png.count }
        var proof: [String: Any] = ["templateID": id, "name": name, "surface": surface, "platform": "watchOS",
            "sourceBinding": "Owning exact source-freeze and native lifecycle receipt",
            "arguments": app.launchArguments, "fullScreenUnmodified": true,
            "viewportWidthPoints": app.frame.width, "viewportHeightPoints": app.frame.height,
            "pixelWidth": dimension(16), "pixelHeight": dimension(20), "pngBytes": png.count,
            "pngSHA256": SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined(),
            "cumulativeWatchPNGBytes": captured + png.count, "watchEvidenceCapBytes": limit]
        if let positioning { proof["positioning"] = positioning }
        let encoded = try JSONSerialization.data(withJSONObject: proof, options: [.sortedKeys])
        let evidence = pair ? Self.pairEvidenceBytes : Self.evidenceBytes
        guard evidence + png.count + encoded.count <= limit else { throw Failure.captureBudget }
        if pair { Self.pairEvidenceBytes += png.count + encoded.count }
        else { Self.evidenceBytes += png.count + encoded.count }
        let image = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        image.name = label; image.lifetime = .keepAlways; add(image)
        let metadata = XCTAttachment(data: encoded, uniformTypeIdentifier: "public.json")
        metadata.name = label + "-provenance"; metadata.lifetime = .keepAlways; add(metadata)
    }
    private enum Failure: Error { case captureBudget, rowPosition(String) }
}
