import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("The recorded rows behind a possible Rook encounter")
struct SQLiteRowRivalEvidenceTests {
    private typealias Fixture = SQLiteActivityTrackStoreTests
    private typealias World = Fixture.World

    private func runID(_ number: Int) -> UUID { UUID(uuidString: Fixture.uuid(number))! }

    private func row(_ number: Int, hoursAgo: Double, in world: World, for user: UserID = .owner) async throws -> String {
        let receipt = try #require(try await world.run(number, hoursAgo: hoursAgo, .rowing, recordedHere: true, for: user))
        #expect(try await world.save(number, hoursAgo: hoursAgo, machine: true, activity: .rowing, target: .metres(5_000), for: user) == .recorded)
        return receipt.activityID
    }

    @Test("A repeated Health copy resolves to the original row, even after retries, and checking changes nothing")
    func healthCopy() async throws {
        let world = try World(), ghostID = try await row(1, hoursAgo: 4, in: world)
        let first = try #require(try await world.run(2, hoursAgo: 1, .rowing))
        #expect(try await world.run(3, hoursAgo: 1, later: 1, .rowing, recordedHere: true)?.duplicate == true)
        #expect(try await world.store.rowRivalEvidence(runID: runID(3), ghostID: ghostID, for: .owner) == nil)
        #expect(try await world.save(3, hoursAgo: 1, later: 1, machine: true, activity: .rowing, target: .metres(5_000), wonBy: .ghost) == .recorded)
        // The target and personal ghost's winner are headers, outside the upload's duplicate check.
        #expect(try await world.save(3, hoursAgo: 1, later: 1, machine: true, activity: .rowing, target: .seconds(600), wonBy: .you) == .duplicate)
        #expect(try await world.save(3, hoursAgo: 1, later: 1, metres: 5_001, machine: true, activity: .rowing) == .conflict)
        let before = try await world.everything()
        let pair = try #require(try await world.store.rowRivalEvidence(runID: runID(3), ghostID: ghostID, for: .owner))
        #expect(pair.row.activityID == first.activityID && pair.row.track.recordID == "health-" + Fixture.uuid(2))
        #expect(pair.row.track.runID == Fixture.uuid(3) && pair.row.track.target.metres == 5_000)
        #expect(pair.ghost.activityID == ghostID && pair.ghost.track.raceSeconds == 1_800 && pair.ghost.track.metres.count == 180)
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: ghostID, for: .owner) == nil)
        #expect(try await world.everything() == before)
    }

    @Test("The same recorder UUID on another account cannot supply either boat, and the ghost must precede the row")
    func ownership() async throws {
        let world = try World(), first = try await row(1, hoursAgo: 4, in: world)
        let second = try await row(2, hoursAgo: 1, in: world)
        let theirs = try await row(3, hoursAgo: 4, in: world, for: Fixture.friend)
        let other = try await row(4, hoursAgo: 1, in: world, for: Fixture.friend)
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE activity_track SET run_id = ? WHERE run_id = ?", arguments: [Fixture.uuid(2), Fixture.uuid(4)])
        }
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: first, for: .owner)?.row.activityID == second)
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: theirs, for: Fixture.friend)?.row.activityID == other)
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: theirs, for: .owner) == nil)
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: first, for: Fixture.friend) == nil)
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: second, for: .owner) == nil)
        #expect(try await world.store.rowRivalEvidence(runID: runID(1), ghostID: second, for: .owner) == nil)
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = 1 WHERE workout_id = ?", arguments: [first])
        }
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: first, for: .owner) == nil)
    }

    @Test("A pending copy needs an answer, and two tracks for one activity leave no unique recording")
    func multipleTracks() async throws {
        let world = try World(), ghostID = try await row(1, hoursAgo: 4, in: world)
        let first = try #require(try await world.run(2, hoursAgo: 1, .rowing, recordedHere: true))
        #expect(try await world.run(3, hoursAgo: 1, later: 20, .rowing, recordedHere: true)?.linkState == .pending)
        #expect(try await world.save(3, hoursAgo: 1, later: 20, machine: true, activity: .rowing, target: .metres(5_000)) == .recorded)
        #expect(try await world.store.rowRivalEvidence(runID: runID(3), ghostID: ghostID, for: .owner) == nil)
        try await world.answer(3, .same)
        #expect(try await world.store.rowRivalEvidence(runID: runID(3), ghostID: ghostID, for: .owner)?.row.activityID == first.activityID)
        #expect(try await world.save(2, hoursAgo: 1, machine: true, activity: .rowing, target: .metres(5_000)) == .recorded)
        for number in [2, 3] {
            #expect(try await world.store.rowRivalEvidence(runID: runID(number), ghostID: ghostID, for: .owner) == nil)
        }
    }

    @Test("A saved track alone cannot stand in for an app-recorded machine row with matching times and a completed distance target")
    func incompleteEvidence() async throws {
        let world = try World(), ghostID = try await row(1, hoursAgo: 24, in: world)
        func reject(_ number: Int, recordedHere: Bool = true, target: WorkoutTarget = .metres(5_000), later: Double = 0,
                    metres: Double = 5_000, typed: Bool = false, machine: Bool = true, outdoors: Bool = false) async throws {
            let hours = Double(number)
            try await world.run(number, hoursAgo: hours, .rowing, recordedHere: recordedHere)
            #expect(try await world.save(number, hoursAgo: hours, later: later, metres: metres, typed: typed, machine: machine,
                                         outdoors: outdoors, activity: .rowing, target: target) == .recorded)
            #expect(try await world.store.rowRivalEvidence(runID: runID(number), ghostID: ghostID, for: .owner) == nil)
        }
        try await reject(2, recordedHere: false)
        try await reject(3, target: .seconds(1_800))
        try await reject(4, target: .metres(5_001))
        try await reject(5, later: 3)
        try await reject(6, metres: 5_100)
        try await reject(7, typed: true)
        try await reject(8, machine: false)
        try await reject(9, outdoors: true)
        try await reject(10, target: .metres(4_000))
    }

    @Test("An empty or backwards track and a reused recorder UUID are not evidence")
    func damagedTracks() async throws {
        let world = try World(), ghostID = try await row(1, hoursAgo: 4, in: world)
        _ = try await row(2, hoursAgo: 1, in: world)
        _ = try await row(3, hoursAgo: 2, in: world)
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE activity_track SET run_id = ? WHERE run_id = ?", arguments: [Fixture.uuid(2).uppercased(), Fixture.uuid(3)])
        }
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: ghostID, for: .owner) == nil)
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE activity_track SET run_id = ? WHERE record_id = ?", arguments: [Fixture.uuid(3), "health-" + Fixture.uuid(3)])
        }
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: ghostID, for: .owner) != nil)
        var points = (1...180).map { (Double($0) * 5_000 / 180).rounded() }
        points.swapAt(10, 11)
        for samples in [[], points] {
            let text = String(decoding: try JSONEncoder().encode(samples), as: UTF8.self)
            try await world.database.writer.write { db in
                try db.execute(sql: "UPDATE activity_track SET metres_json = ? WHERE run_id = ?", arguments: [text, Fixture.uuid(2)])
            }
            #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: ghostID, for: .owner) == nil)
        }
    }
}
