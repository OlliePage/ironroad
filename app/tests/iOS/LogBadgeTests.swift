import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

/// The app each workout came from, wherever a workout is shown.
@MainActor
final class LogBadgeTests: XCTestCase {
    private static let ended = Date(timeIntervalSince1970: 1_792_068_900)

    private func ride(_ badge: String?, title: String = "Cycling", id: String = "activity-health-ride", from start: TimeInterval = -900,
                      hasNewBest: Bool = false) -> WorkoutSummaryPayload {
        var row = WorkoutSummaryPayload(id: id, title: title, startedAt: Self.ended.addingTimeInterval(start), endedAt: Self.ended,
            exerciseCount: 0, attributions: [.init(skill: .endurance, xp: 3_210)], detailsAvailable: false, badge: badge)
        row.hasNewBest = hasNewBest
        return row
    }

    /// A badge says which app it was, so the words do not say it again. They
    /// stay where there is none: a page kept from before, or a badge this app
    /// does not know.
    func testABadgeStandsInForTheWords() {
        func line(_ row: WorkoutSummaryPayload) -> String { PhoneWorkoutRow(workout: row).metadata }
        XCTAssertEqual(line(ride("health")), "15 min")
        XCTAssertEqual(line(ride("hevy", id: "activity-hevy-w-4")), "15 min")
        XCTAssertEqual(line(ride("health", from: 0)), "")
        XCTAssertEqual(line(ride(nil)), "Recorded in Apple Health\n15 min")
        XCTAssertEqual(line(ride("lantern")), "Recorded in Apple Health\n15 min")
        XCTAssertEqual(line(ride("ironroad", id: "ironroad-1")), "0 exercises  ·  15 min")

        func home(_ badge: String?) -> String { PhoneHomeLatestWorkoutCard(workout: ride(badge)).metadata }
        XCTAssertFalse(home("health").contains("Recorded"), home("health"))
        XCTAssertTrue(home("lantern").contains("Recorded in Apple Health"), home("lantern"))
    }

    func testReceiptAndImportMarkAreIndependent() {
        let local = ride("ironroad", id: "ironroad-1")
        XCTAssertEqual(local.logBadge, .ironroad)
        XCTAssertNil(local.importMark())
        XCTAssertNil(ride("lantern").importMark())
        XCTAssertEqual(ride("hevy").importMark(), .hevy)
        let remote = ride("health")
        let detail = WorkoutDetailPayload(id: remote.id, title: remote.title, startedAt: remote.startedAt,
            endedAt: remote.endedAt, attributions: remote.attributions, exercises: [],
            detailsAvailable: false, detailMessage: nil, badge: "ironroad")
        XCTAssertEqual(remote.importMark(), .health)
        XCTAssertNil(remote.importMark(detail: detail))
        XCTAssertEqual(remote.importMark(), .health)
        XCTAssertEqual(XPAmount(value: 226_857, size: .small).text, "+226,857 XP")
    }

    /// Every place a workout is shown, on both devices.
    private func places(_ row: WorkoutSummaryPayload) -> [(name: String, view: AnyView)] {
        // The list on an 11-inch iPad on its side.
        let pad = LogLook(isPad: true, width: 300, isCompact: true)
        return [
            ("the Log", AnyView(PhoneWorkoutRow(workout: row).frame(width: 320))),
            ("Home", AnyView(PhoneHomeLatestWorkoutCard(workout: row).frame(width: 348))),
            ("the iPad's Log", AnyView(PadLogWorkoutCard(workout: row, accountScope: "", isChosen: false, neck: nil, drop: nil, open: {})
                .environment(\.logLook, pad).frame(width: 300))),
        ]
    }

    private func picture(_ view: some View) throws -> UIImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return try XCTUnwrap(renderer.uiImage)
    }

    /// Pixels of Apple Health's heart, whose pink nothing else here has.
    private func heart(in image: UIImage) throws -> Int {
        let cg = try XCTUnwrap(image.cgImage)
        var pixels = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: cg.width, height: cg.height, bitsPerComponent: 8,
            bytesPerRow: cg.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return stride(from: 0, to: pixels.count, by: 4).count {
            abs(Int(pixels[$0]) - 0xFF) < 8 && abs(Int(pixels[$0 + 1]) - 0x2D) < 8 && abs(Int(pixels[$0 + 2]) - 0x55) < 8
        }
    }

    func testEachPlaceDrawsTheBadgeItWasSent() throws {
        for (health, hevy) in zip(places(ride("health")), places(ride("hevy"))) {
            let picture = try picture(health.view)
            add(pictureAttachment(picture, name: "badge-on-\(health.name)"))
            XCTAssertGreaterThan(try heart(in: picture), 400, health.name)
            XCTAssertEqual(try heart(in: self.picture(hevy.view)), 0, hevy.name)
        }
    }

    /// One this app does not know leaves the row as if none had been sent: no
    /// empty box, and no gap where one would be.
    func testABadgeThisAppDoesNotKnowDrawsNothing() throws {
        for (unknown, none) in zip(places(ride("lantern")), places(ride(nil))) {
            XCTAssertEqual(try picture(unknown.view).pngData(), try picture(none.view).pngData(), unknown.name)
        }
    }

    /// The page shows the badge its own read carries, and before that the row's.
    func testTheWorkoutsOwnPageDrawsItsBadgeOnce() async throws {
        try ReleaseCheck.leavesOut("counts the coloured points of a badge")
        for (row, page, expected) in [("health", "health", true), ("health", nil, true), (nil, "health", true),
                                      ("lantern", "lantern", false), (nil, nil, false)] as [(String?, String?, Bool)] {
            let summary = ride(row)
            let detail = WorkoutDetailPayload(id: summary.id, title: summary.title, startedAt: summary.startedAt, endedAt: summary.endedAt,
                attributions: summary.attributions, exercises: [], detailsAvailable: false, detailMessage: nil, badge: page)
            let fixture = WorkoutReadFixture()
            defer { fixture.removeCache() }
            let host = try WorkoutViewHost(NavigationStack {
                PhoneWorkoutDetailScreen(summary: summary, settings: fixture.settings, xpFinalizationRevision: 0,
                                         detailRequest: { _, _, _ in detail })
            })
            defer { host.close() }
            let name = "page-\(row ?? "none")-\(page ?? "none")"
            let read = try await host.renderedPage(test: self, name: name, until: { $0.contains("xp gained") })
            XCTAssertTrue(read.text.contains("cycling"), read.text)
            let pixels = try heart(in: read.image)
            // The mark is 28 points: a second would double this.
            if expected { XCTAssertTrue((400...1_400).contains(pixels), "\(name): \(pixels)") } else { XCTAssertEqual(pixels, 0, name) }
        }
    }

    /// The list can still say Health when the workout page knows it was recorded here.
    func testNativeDetailClearsTheSummaryMarkWithoutAddingACaption() async throws {
        try ReleaseCheck.leavesOut("reads the source of a row on the workout page")
        for look in [LogLook(), LogLook(isPad: true, width: 344, isCompact: true)] {
            let row = ride(look.isPad ? "ironroad" : "health", title: "Rowing machine")
            let detail = WorkoutDetailPayload(id: row.id, title: row.title, startedAt: row.startedAt, endedAt: row.endedAt,
                attributions: row.attributions, exercises: [], detailsAvailable: false, detailMessage: nil,
                badge: look.isPad ? nil : "ironroad")
            let fixture = WorkoutReadFixture()
            defer { fixture.removeCache() }
            let host = try WorkoutViewHost(NavigationStack {
                PhoneWorkoutDetailScreen(summary: row, settings: fixture.settings, xpFinalizationRevision: 0,
                                         detailRequest: { _, _, _ in detail })
            }.environment(\.logLook, look).frame(width: look.isPad ? 344 : 390))
            defer { host.close() }
            let read = try await host.renderedPage(test: self, name: "row-recorded-here-\(look.isPad)",
                until: { $0.contains("xp gained") })
            XCTAssertFalse(read.text.contains("recorded in ironroad"), read.text)
            XCTAssertEqual(try heart(in: read.image), 0)
        }
    }

    /// Beside a six-figure award, a badge and a rosette the name still shows its last word.
    func testALongNameWrapsBesideTheBadge() async throws {
        try ReleaseCheck.leavesOut("reads a long name beside a badge")
        let long = "Upper Body Strength and Conditioning with Extra Core Finisher"
        var row = WorkoutSummaryPayload(id: "w", title: long, startedAt: Self.ended.addingTimeInterval(-3_600), endedAt: Self.ended,
            exerciseCount: 5, attributions: [.init(skill: .chest, xp: 226_857)], detailsAvailable: true, badge: "hevy")
        row.hasNewBest = true
        for place in places(row) {
            let host = try WorkoutViewHost(place.view)
            defer { host.close() }
            let text = try await host.renderedText(test: self, name: "long-name-on-\(place.name)", until: { $0.contains("finisher") })
            XCTAssertTrue(text.contains("finisher"), "\(place.name): \(text)")
            XCTAssertNotNil(text.range(of: #"226[,.\s]*857"#, options: .regularExpression), "\(place.name): \(text)")
        }
        // And at the head of its own page, which is as narrow on an iPad.
        let detail = WorkoutDetailPayload(id: row.id, title: long, startedAt: row.startedAt, endedAt: row.endedAt,
            attributions: row.attributions, exercises: [], detailsAvailable: false, detailMessage: nil, badge: "hevy")
        for look in [LogLook(), LogLook(isPad: true, width: 344, isCompact: true)] {
            let fixture = WorkoutReadFixture()
            defer { fixture.removeCache() }
            let host = try WorkoutViewHost(NavigationStack {
                PhoneWorkoutDetailScreen(summary: row, settings: fixture.settings, xpFinalizationRevision: 0,
                                         detailRequest: { _, _, _ in detail })
            }.environment(\.logLook, look))
            defer { host.close() }
            let name = "long-name-on-the-page-\(look.isPad ? "iPad" : "iPhone")"
            let text = try await host.renderedText(test: self, name: name, until: { $0.contains("finisher") })
            XCTAssertTrue(text.contains("finisher"), "\(name): \(text)")
        }
    }

    /// A list kept on the device before badges were sent still opens, and one
    /// kept since comes back with them.
    func testAKeptLogOpensFromBeforeAndAfter() throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let cache = fixture.historyCache
        try cache.save(.init(workouts: [ride(nil)]), at: Self.ended, scope: "before")
        let kept = try String(contentsOf: cache.fileURL(scope: "before"), encoding: .utf8)
        XCTAssertFalse(kept.contains("badge"), "What an app from before the badge kept has no such key: \(kept)")
        XCTAssertEqual(try cache.load(scope: "before")?.value.workouts, [ride(nil)])
        try cache.save(.init(workouts: [ride("health"), ride("lantern", id: "x")]), at: Self.ended, scope: "after")
        XCTAssertEqual(try cache.load(scope: "after")?.value.workouts.map(\.badge), ["health", "lantern"])
    }
}
