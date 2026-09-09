import Foundation
import ImageIO
import SwiftUI
import Testing
@testable import Ironroad

@Suite("Watch workout style exports")
@MainActor
struct WatchWorkoutStyleTests {
    @Test("Export actual workout cards and field wrappers at small, wide and large-text sizes")
    func exportWorkoutAndConnectionComponents() throws {
        for (name, width, size): (String, CGFloat, DynamicTypeSize) in [
            ("small", 162, .medium), ("wide", 198, .medium),
            ("large-text", 162, .accessibility1)
        ] {
            try export(workoutComponents.environment(\.dynamicTypeSize, size),
                       width: width, name: "watch-workout-style-\(name).png")
            try export(WatchWorkoutDashboard(size: CGSize(width: width, height: width == 162 ? 197 : 242),
                                             totalLevel: 151, unseenCount: 2)
                .environment(\.dynamicTypeSize, size),
                       width: width, name: "watch-dashboard-\(name).png")
            try export(connectionComponents.environment(\.dynamicTypeSize, size),
                       width: width, name: "watch-connection-style-\(name).png")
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

    private var connectionComponents: some View {
        VStack(spacing: 7) {
            WatchWorkoutPanel(title: "THIS WATCH", seed: 3_711) {
                Text("Connect this Watch directly to Ironroad.")
                WatchWorkoutField(title: "SERVER") {
                    TextField("HTTPS server address", text: .constant("https://ironroad.test"))
                }
                WatchWorkoutField(title: "ACCESS KEY") {
                    SecureField("Access key", text: .constant("local-style-fixture"))
                }
                WatchWorkoutField(title: "ALERTS KEY · OPTIONAL") {
                    SecureField("Alerts key (optional)", text: .constant(""))
                }
                Text("The alerts key enables notifications and keeps your read status up to date.")
                    .foregroundStyle(IronroadStyle.muted)
                Button("Test connection") {}
                    .buttonStyle(WatchWorkoutButtonStyle())
                Button("Save on this Watch") {}
                    .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
            }
            WatchWorkoutPanel(title: "IPHONE · OPTIONAL", seed: 3_714) {
                Text("Saved on this Watch")
                Button("Use iPhone settings") {}
                    .buttonStyle(WatchWorkoutButtonStyle())
                    .disabled(true)
                Text("No companion settings are available. You can connect this Watch above.")
                    .foregroundStyle(IronroadStyle.muted)
            }
        }
    }

    private func export<Content: View>(_ content: Content, width: CGFloat, name: String) throws {
        // This exports real production component composition for visual review,
        // without asserting decorative constants. Native editor/scrolling proof
        // is a separate actual Watch capture and functional acceptance.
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
