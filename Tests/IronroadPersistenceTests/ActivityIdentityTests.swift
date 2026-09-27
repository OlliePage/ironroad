import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Activity identity: linking, revision and settlement")
struct ActivityIdentityTests {

    @Test func activityRevisionIsARecordableProjectionReason() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            _ = try recordProjectionRun(reason: .activityRevision, now: Date(timeIntervalSince1970: 1_758_300_000),
                                        workoutsReplayed: 0, levelsChanged: [:], in: db, for: .owner)
        }
    }
}
