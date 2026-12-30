import Foundation
import Testing

/// Source scan over the apps. It was an iPhone test until 23 December 2026: a
/// simulator that cannot read the drive the checkout is on hangs on it for ever,
/// and a release waits for the iPhone tests.
@Suite("Heart-rate query scan")
struct HeartRateQueryScanTests {
    /// The first is bounded by one workout. The others show the player their own
    /// heart during a run recorded here or a lift on the Watch, each from that
    /// workout's own session alone, and never send it.
    private static let readers = ["HealthKitWorkoutClient.swift", "SessionHeartRateSource.swift", "WatchWorkoutSession.swift"]

    @Test("Heart rate is read in three files, each bounded by a workout")
    func noUnscopedHeartRateQueryExists() throws {
        // Decision 16's guard: ambient heart rate never scores. The workout
        // client's sample query is bounded by one workout's interval. The
        // resting-rate read lives there too: a daily summary figure that is
        // an input to the scale, never a minute that scores.
        let apps = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("app/sources")
        let enumerator = try #require(FileManager.default.enumerator(at: apps, includingPropertiesForKeys: nil))
        var readers: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            if try String(contentsOf: url, encoding: .utf8).range(of: #"\.heartRate\b"#, options: .regularExpression) != nil {
                readers.append(url.lastPathComponent)
            }
        }
        // Naming them as well shows that the scan really read the apps.
        #expect(readers.sorted() == Self.readers, "heart rate is read somewhere else: \(readers)")
    }
}
