import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("What is said of a player's own Hevy")
struct HevyConnectionCopyTests {
    @Test("Every line passes the display copy policy, and every refusal has words")
    func policy() {
        let since = HevyConnectionCopy.connected(since: Date(timeIntervalSince1970: 1_798_804_800))
        for text in HevyConnectionCopy.staticCopy + [since, HevyConnectionCopy.connected(since: nil)] {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
            #expect(!text.contains("\u{2014}"))
        }
        for refusal in HevyConnectionRefusal.allCases {
            #expect(HevyConnectionCopy.staticCopy.contains(HevyConnectionCopy.words(for: refusal)))
        }
    }

    @Test("A first session is on its way while Hevy is read, queued and scored, and not once Hevy fails or is not connected")
    func firstSession() {
        let day = Date(timeIntervalSince1970: 1_798_804_800)
        #expect(WorkoutSyncPayload(configured: true).isBringingFirstSession)
        #expect(WorkoutSyncPayload(configured: true, bootstrapCompletedAt: day, queuedCount: 1).isBringingFirstSession)
        #expect(WorkoutSyncPayload(configured: true, bootstrapCompletedAt: day, processingCount: 1).isBringingFirstSession)
        #expect(!WorkoutSyncPayload(configured: true, bootstrapCompletedAt: day).isBringingFirstSession)
        #expect(!WorkoutSyncPayload(configured: true, failureCode: .sourceUnavailable).isBringingFirstSession)
        #expect(!WorkoutSyncPayload(configured: false).isBringingFirstSession)
    }
}
