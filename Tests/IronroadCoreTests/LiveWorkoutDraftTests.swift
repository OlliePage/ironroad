import Foundation
import Testing

@testable import IronroadCore

struct LiveWorkoutDraftTests {
    private func draft() throws -> LiveWorkoutDraft {
        var workout = TrainSample.workout([
            .init("a", sets: 2, rest: 90), .init("run", sets: 1, metres: 400, kind: .distance),
        ], at: Date(timeIntervalSince1970: 1_798_394_400.123_456))
        try workout.log(.repetitions(8), at: workout.startedAt.addingTimeInterval(61.7))
        return .init(deviceID: "install", revision: 7, updatedAt: workout.startedAt, body: workout)
    }

    private func object(_ draft: LiveWorkoutDraft) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: draft.data()) as? [String: Any])
    }

    private func read(_ object: [String: Any]) throws -> LiveWorkoutDraft.Reading {
        LiveWorkoutDraft.read(try JSONSerialization.data(withJSONObject: object))
    }

    @Test("A draft comes back as it was, with its rest or its clock running")
    func roundTrip() throws {
        let resting = try draft()
        #expect(resting.body.rest != nil)
        #expect(LiveWorkoutDraft.read(try resting.data()) == .draft(resting))

        var body = resting.body
        body.bringForward(body.blocks[1].id)
        body.startClock(at: body.startedAt.addingTimeInterval(90))
        #expect(body.distanceClock != nil)
        let running = LiveWorkoutDraft(deviceID: "install", revision: 8, updatedAt: resting.updatedAt, body: body)
        #expect(LiveWorkoutDraft.read(try running.data()) == .draft(running))
    }

    @Test("A run, or a newer app's draft, is left alone")
    func leftAlone() throws {
        var other = try object(try draft())
        other["kind"] = "run"
        other["body"] = ["path": []]
        #expect(try read(other) == .leftAlone(kind: "run", schemaVersion: 1))
        other = try object(try draft())
        other["schemaVersion"] = 2
        #expect(try read(other) == .leftAlone(kind: "lift", schemaVersion: 2))
    }

    @Test("Half a file is damaged, and an extra field is not")
    func damaged() throws {
        let draft = try draft(), data = try draft.data()
        #expect(LiveWorkoutDraft.read(data.prefix(data.count / 2)) == .damaged)
        var other = try object(draft)
        var body = try #require(other["body"] as? [String: Any])
        body["aFieldOfALaterVersion"] = true
        other["body"] = body
        #expect(try read(other) == .draft(draft))
        body["blocks"] = "nonsense"
        other["body"] = body
        #expect(try read(other) == .damaged)
    }
}
