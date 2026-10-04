import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@Suite("Watch workout style exports")
@MainActor
struct WatchWorkoutStyleTests {
    @Test("Watch risk markers speak the registered warning without active decay")
    func forecastMarkerAccessibility() {
        var snapshot = PreviewSkillState.skills[0]
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        snapshot.decayWarning = .init(generatedAt: at, validUntil: at.addingTimeInterval(300), forecastAt: at.addingTimeInterval(172_800))
        #expect(WatchSkillTile(snapshot: snapshot).accessibilityValue.contains(SkillDecayForecastContent.warning))
        #expect(!snapshot.isDecaying)
        snapshot.decayWarning = nil
        #expect(!WatchSkillTile(snapshot: snapshot).accessibilityValue.contains(SkillDecayForecastContent.warning))
    }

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

    @Test("Export actual workout cards and launcher at small, wide and large-text sizes")
    func exportWorkoutComponents() throws {
        for (name, width, size): (String, CGFloat, DynamicTypeSize) in [
            ("small", 162, .medium), ("wide", 198, .medium),
            ("large-text", 162, .accessibility1)
        ] {
            try export(workoutComponents.environment(\.dynamicTypeSize, size),
                       width: width, name: "watch-workout-style-\(name).png")
            try export(WatchWorkoutDashboard(size: CGSize(width: width, height: width == 162 ? 197 : 242),
                                             headline: HomeHeadline(power: 62, total: 151), unseenCount: 2)
                .environment(\.dynamicTypeSize, size),
                       width: width, name: "watch-dashboard-\(name).png")
            try export(WatchWorkoutDetailHeader(title: "Reintro - Full Body A (4 to 6 weeks)",
                                               metadata: "9 SEP AT 12:31 | 55 MIN", xpText: "33,128")
                .environment(\.dynamicTypeSize, size),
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
