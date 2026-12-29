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

        // The app closed with a set of a finished exercise open.
        body = resting.body
        try body.log(.repetitions(8), at: body.startedAt.addingTimeInterval(200))
        body.bringForward(body.blocks[0].id)
        body.correct(.init(block: body.blocks[0].id, row: body.blocks[0].rows[0].id))
        #expect(body.correcting != nil)
        let correcting = LiveWorkoutDraft(deviceID: "install", revision: 9, updatedAt: resting.updatedAt, body: body)
        #expect(LiveWorkoutDraft.read(try correcting.data()) == .draft(correcting))
    }

    @Test("A run comes back as a run, and half of one is damaged")
    func run() throws {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: 5_000,
                           startedAt: Date(timeIntervalSince1970: 1_798_394_400), distanceSource: .gps)
        body.reach(90, at: body.clock.startedAt.addingTimeInterval(30))
        let run = RunDraft(deviceID: "install", revision: 3, updatedAt: body.clock.startedAt, body: body)
        #expect(LiveWorkoutDraft.read(try run.data()) == .run(run))
        var other = try object(try draft())
        other["kind"] = "run"
        #expect(try read(other) == .damaged)
        other["schemaVersion"] = 2
        #expect(try read(other) == .leftAlone(kind: "run", schemaVersion: 2))
    }

    @Test("A newer app's draft is left alone")
    func leftAlone() throws {
        var other = try object(try draft())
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

    /// As the first version of this app writes one, with nothing in it that may
    /// be left out. An update must never find somebody's workout "damaged", so
    /// what a later version adds, here or in the figures, has to be optional. Do
    /// not change this text to make the test pass.
    private static let firstVersion = """
    {"schemaVersion":1,"kind":"lift","deviceID":"install","revision":7,"updatedAt":820087320,"body":{
      "id":"6F6B0C62-2F0B-4F0C-9E53-0B8C5E5B1A01","title":"Push A","startedAt":820087200,"shownXP":812.5,
      "blocks":[{"id":"6F6B0C62-2F0B-4F0C-9E53-0B8C5E5B1A02","templateID":"a","title":"A lift","restSeconds":120,"rows":[
        {"id":"6F6B0C62-2F0B-4F0C-9E53-0B8C5E5B1A03","loggedAt":820087260,"set":{"kind":"normal","weightKilograms":80,"repetitions":8}},
        {"id":"6F6B0C62-2F0B-4F0C-9E53-0B8C5E5B1A04","set":{"kind":"normal"}}]}],
      "figures":{
        "player":{"schemaVersion":1,"scoringVersion":9,"instant":820087200,"energyMultiplier":1,"flexibilityMinutesEarlierToday":0,
          "totalsBefore":[{"skill":"chest","earned":60000,"granted":0,"decayed":0,"muscleMemory":0}]},
        "exercises":[{"templateID":"a","title":"A lift","entryKind":"weighted","needsWeight":true,
          "shares":[{"skill":"chest","share":1}],"modifiers":[],"lastSets":[]}]}}}
    """

    @Test("A draft written by the first version is read by every later one")
    func oldDraft() throws {
        guard case .draft(let draft) = LiveWorkoutDraft.read(Data(Self.firstVersion.utf8)) else {
            Issue.record("The first version's draft is no longer read")
            return
        }
        #expect(draft.revision == 7 && draft.body.shownXP == 812.5)
        #expect(draft.body.blocks[0].loggedCount == 1 && draft.body.blocks[0].rows[0].set.repetitions == 8)
    }
}
