import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@Suite("Watch workout style exports")
@MainActor
struct WatchWorkoutStyleTests {
    @Test("Empty exercise panel copy names Apple Health for a derived award and keeps the Hevy summary copy otherwise")
    func healthDetailCopy() {
        let healthCopy = WatchWorkoutDetailCopy.emptyExercisePanel(
            workoutID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            detailMessage: nil
        )
        #expect(healthCopy.title == "RECORDED IN APPLE HEALTH")
        #expect(healthCopy.message == "Recorded in Apple Health and scored on your iPhone. There is no set list for this session.")

        let hevyCopy = WatchWorkoutDetailCopy.emptyExercisePanel(workoutID: "hevy-1", detailMessage: nil)
        #expect(hevyCopy.title == "SUMMARY SAVED")
        #expect(hevyCopy.message == "This workout predates detailed set history. Its awarded XP is still included.")
    }

    private static let ended = Date(timeIntervalSince1970: 1_792_068_900)

    private func entry(_ id: String, lasting seconds: Double? = nil, exercises: Int = 0,
                       detailsAvailable: Bool = true) -> WorkoutSummaryPayload {
        WorkoutSummaryPayload(id: id, title: "Cycling", startedAt: seconds.map { Self.ended.addingTimeInterval(-$0) },
                              endedAt: Self.ended, exerciseCount: exercises, attributions: [],
                              detailsAvailable: detailsAvailable)
    }

    @Test("A row with no exercises to count shows its length, or else the app that recorded it")
    func rowMetadata() {
        func line(_ workout: WorkoutSummaryPayload) -> String { WatchWorkoutMetadata.row(workout) }
        #expect(line(entry("activity-health-ride", lasting: 900)).hasSuffix(" | 15 MIN"))
        #expect(line(entry("activity-health-ride", lasting: 45)).hasSuffix(" | APPLE HEALTH"))
        #expect(line(entry("derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", lasting: 0)).hasSuffix(" | APPLE HEALTH"))
        #expect(line(entry("activity-hevy-w-4")).hasSuffix(" | HEVY"))
        #expect(line(entry("w", lasting: 3_600, exercises: 4)).hasSuffix(" | 4 EXERCISES"))
    }

    @Test("A page header leaves out a length under a minute")
    func pageMetadata() {
        func header(lasting seconds: Double?) -> String {
            WatchWorkoutMetadata.page(startedAt: seconds.map { Self.ended.addingTimeInterval(-$0) }, endedAt: Self.ended)
        }
        let dateAlone = header(lasting: nil)
        #expect(header(lasting: 900) == dateAlone + " | 15 MIN")
        #expect(header(lasting: 60) == dateAlone + " | 1 MIN")
        #expect(header(lasting: 45) == dateAlone)
        #expect(header(lasting: 0) == dateAlone)
    }

    /// Vision is not on the Watch, so a row is compared with itself drawn as if
    /// its details were there.
    @Test("Only a workout that lost its exercises is marked SUMMARY ONLY")
    func summaryOnlyMark() throws {
        func picture(_ workout: WorkoutSummaryPayload) throws -> Data {
            let renderer = ImageRenderer(content: WatchWorkoutRow(workout: workout).frame(width: 198)
                .environment(\.colorScheme, .dark))
            let image = try #require(renderer.cgImage)
            return try #require(image.dataProvider?.data) as Data
        }
        // Compared outside #expect, which on failure would work out the
        // difference between two whole pictures.
        let healthEntryIsMarked = try picture(entry("activity-health-ride", detailsAvailable: false))
            != picture(entry("activity-health-ride"))
        let workoutIsMarked = try picture(entry("w", exercises: 4, detailsAvailable: false))
            != picture(entry("w", exercises: 4))
        #expect(!healthEntryIsMarked)
        #expect(workoutIsMarked)
    }

    /// The iPhone's Energy page does the same, so both name an entry alike.
    @Test("The Energy page gives a workout its short title, and leaves every other entry whole")
    func energyEntryTitles() throws {
        func picture(_ kind: RecoveryEnergyEvent.Kind, _ title: String) throws -> Data {
            let event = RecoveryEnergyEvent(id: "energy", kind: kind, effectiveAt: Self.ended, requestedDelta: -30,
                                            title: title, detail: nil, sleepDurationSeconds: nil)
            let entry = RecoveryEnergyLedgerEntry(event: event, balanceBefore: 60, appliedDelta: -30, balanceAfter: 30)
            let renderer = ImageRenderer(content: WatchEnergyChangePanel(entry: entry).frame(width: 198)
                .environment(\.colorScheme, .dark))
            let image = try #require(renderer.cgImage)
            return try #require(image.dataProvider?.data) as Data
        }
        let long = "Reintro - Full Body A (4 to 6 weeks)"
        let workoutIsShortened = try picture(.workout, long) == picture(.workout, "Full Body A")
        let sleepIsShortened = try picture(.sleep, long) == picture(.sleep, "Full Body A")
        #expect(workoutIsShortened)
        #expect(!sleepIsShortened)
    }

    @Test("Export actual workout cards and launcher at small and wide sizes")
    func exportWorkoutComponents() throws {
        for (name, width): (String, CGFloat) in [("small", 162), ("wide", 198)] {
            try export(workoutComponents,
                       width: width, name: "watch-workout-style-\(name).png")
            try export(WatchWorkoutDashboard(size: CGSize(width: width, height: width == 162 ? 197 : 242),
                                             headline: HomeHeadline(power: 62, total: 151), unseenCount: 2),
                       width: width, name: "watch-dashboard-\(name).png")
            try export(WatchWorkoutDetailHeader(title: "Reintro - Full Body A (4 to 6 weeks)",
                                               metadata: "9 SEP AT 12:31 | 55 MIN", xpText: "33,128"),
                       width: width, name: "watch-workout-detail-style-\(name).png")
        }
    }

    private var workoutComponents: some View {
        VStack(spacing: 7) {
            WatchWorkoutStatsCard(totalLevel: 151, message: nil)
            WatchWorkoutNavigationLabel(assetName: "NavQuests", title: "RESULTS") {
                Text("2 unread at last check")
            }
            WatchWorkoutPanel(title: "HEVY SYNC", seed: 3_723) {
                Text("Ironroad checks Hevy automatically.")
                Text("Hevy checked 9 Sep, 16:30").foregroundStyle(IronroadStyle.muted)
            }
            WatchWorkoutPanel(title: "RECENT WORKOUTS", seed: 3_724) {
                WatchWorkoutRecordLabel(title: "Full body strength", date: Date(timeIntervalSince1970: 1_789_000_000),
                                        detail: "497 workout XP")
            }
            WatchWorkoutNavigationLabel(assetName: "NavSettings", title: "SETTINGS") {
                Text("Connection & alerts")
            }
        }
    }

    private func export<Content: View>(_ content: Content, width: CGFloat, name: String) throws {
        // This exports real production component composition for visual review,
        // without asserting decorative constants. Connection and scrolling
        // proof use actual Watch captures, not unsupported renderer placeholders.
        let renderer = ImageRenderer(content: content.padding(2).frame(width: width)
            .background(WatchWorkoutStyle.background).environment(\.colorScheme, .dark))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let output = directory.appendingPathComponent(name)
        let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}
