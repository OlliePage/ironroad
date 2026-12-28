import Foundation
import Testing

/// Source scan over the apps. It was an iPhone test until 23 December 2026: a
/// simulator that cannot read the drive the checkout is on hangs on it for ever,
/// and a release waits for the iPhone tests.
@Suite("Heart-rate query scan")
struct HeartRateQueryScanTests {
    private static let workoutClient = "HealthKitWorkoutClient.swift"
    /// Shows the heart during a lift, from Apple's own session, and never sends it.
    private static let watchSession = "WatchWorkoutSession.swift"

    @Test("Every heart-rate query in the app lives in the workout client or the Watch's session, bounded by a workout")
    func noUnscopedHeartRateQueryExists() throws {
        // Decision 16's guard: ambient heart rate never scores. The only
        // file allowed to name the heart-rate type is the workout client,
        // whose sample query is bounded by one workout's interval. The
        // resting-rate read lives there too: a daily summary figure that is
        // an input to the scale, never a minute that scores.
        let apps = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Apps")
        let enumerator = try #require(FileManager.default.enumerator(at: apps, includingPropertiesForKeys: nil))
        var readers: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            if try String(contentsOf: url, encoding: .utf8).contains(".heartRate") {
                readers.append(url.lastPathComponent)
            }
        }
        // Naming the client as well shows that the scan really read the apps.
        #expect(Set(readers) == [Self.workoutClient, Self.watchSession], "heart rate is read outside the workout client: \(readers)")
    }
}
