import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Current Stats receipt client")
struct WorkoutOutcomeProgressionClientTests {
    @Test("Kinetics receipts decode through detail, list and seen; requests opt in")
    func kineticsCapability() async throws {
        let seed = try phoneProgressionOutcomeFixture()
        var json = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(seed)) as? [String: Any])
        let forge = try Kinetics.forge(xp: seed.totalXP, bankedUnits: 3_990_000)
        json["kinetics"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(forge))
        let data = try JSONSerialization.data(withJSONObject: json)
        let recorder = ProgressionHTTPRecorder(data: data)
        let result = try await progressionClient(recorder).outcome(eventID: seed.id)
        #expect(result.kinetics == forge)
        #expect(await recorder.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Kinetics") == "1")
        let list = ProgressionHTTPRecorder(data: try progressionListData([result]))
        #expect(try await progressionClient(list).unseenOutcomes().outcomes.first?.kinetics == forge)
        json["seenAt"] = "1970-01-01T00:20:00Z"
        let write = ProgressionHTTPRecorder(data: try JSONSerialization.data(withJSONObject: json))
        #expect(try await progressionClient(write).markSeen(eventID: seed.id).kinetics == forge)
        #expect(await write.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Kinetics") == "1")
        let encoder = APIJSONCoding.makeEncoder()
        encoder.userInfo[Kinetics.omitFromOutcomeEncoding] = true
        let old = try #require(JSONSerialization.jsonObject(with: encoder.encode(result)) as? [String: Any])
        #expect(old["kinetics"] == nil)
    }

    @Test("Pet wins, broken gear, the bonus weekend and a comeback decode through detail, list and seen; requests opt in")
    func outcomeExtrasCapability() async throws {
        let seed = try phoneProgressionOutcomeFixture()
        let weekend = BonusWeekend(startsAt: Date(timeIntervalSince1970: 172_800))
        let comeback = Comeback(gapStartedAt: Date(timeIntervalSince1970: -700_000))
        var json = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(seed)) as? [String: Any])
        json["petWins"] = ["chest", "triceps"]
        json["brokenGear"] = ["strongmans_harness"]
        json["bonusWeekend"] = try JSONSerialization.jsonObject(with: APIJSONCoding.encode(weekend))
        json["comeback"] = try JSONSerialization.jsonObject(with: APIJSONCoding.encode(comeback))
        let read = ProgressionHTTPRecorder(data: try JSONSerialization.data(withJSONObject: json))
        let result = try await progressionClient(read).outcome(eventID: seed.id)
        #expect(result.petWins == [.chest, .triceps])
        #expect(result.brokenGear == ["strongmans_harness"])
        #expect(await read.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Broken-Gear") == "1")
        #expect(result.bonusWeekend == weekend)
        #expect(result.comeback == comeback)
        #expect(await read.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Outcome-Extras") == "1")

        // None of these may hide the results waiting beside it.
        let other = try phoneOutcomeFixture()
        let waiting: [Any] = [try JSONSerialization.jsonObject(with: APIJSONCoding.encode(other)), json]
        let items = waiting.map { ["kind": "outcome", "outcome": $0] as [String: Any] }
        let list = ProgressionHTTPRecorder(data: try JSONSerialization.data(withJSONObject: [
            "schemaVersion": 1, "outcomes": waiting, "items": items, "unseenCount": 2, "hasMore": false
        ] as [String: Any]))
        #expect(try await progressionClient(list).unseenOutcomes().outcomes == [other, result])
        #expect(await list.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Outcome-Extras") == "1")
        #expect(await list.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Broken-Gear") == "1")

        json["seenAt"] = "1970-01-01T00:20:00Z"
        let write = ProgressionHTTPRecorder(data: try JSONSerialization.data(withJSONObject: json))
        let seen = try await progressionClient(write).markSeen(eventID: seed.id)
        #expect(seen.petWins == result.petWins && seen.brokenGear == result.brokenGear)
        #expect(await write.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Broken-Gear") == "1")
        #expect(seen.bonusWeekend == weekend)
        #expect(seen.comeback == comeback)
        #expect(await write.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Outcome-Extras") == "1")
    }

    /// This reader refuses a field it does not know, and with it the whole list the result is in, so
    /// the server sends the bests only to an app that asks (`OutcomeRouteTests`).
    @Test("The bests a result is judged by decode through detail, list and seen; requests opt in")
    func bestsCapability() async throws {
        let bests: [LevelUpSubject: Int] = [.skill(.triceps): 5, .fitness: 2]
        let outcome = try phoneProgressionOutcomeFixture(bests: bests), other = try phoneOutcomeFixture()
        let read = ProgressionHTTPRecorder(data: try APIJSONCoding.encode(outcome))
        let result = try await progressionClient(read).outcome(eventID: outcome.id)
        #expect(result == outcome && result.progression?.bests == bests)
        let notices = try LevelUpNotificationContent.notices(for: result)
        #expect(notices.first { $0.subject == .skill(.triceps) }?.title == "Back to level 3")
        let list = ProgressionHTTPRecorder(data: try progressionListData([other, outcome]))
        #expect(try await progressionClient(list).unseenOutcomes().outcomes == [other, outcome])
        let seen = try phoneProgressionOutcomeFixture(seenAt: outcome.finalizedAt.addingTimeInterval(10), bests: bests)
        let write = ProgressionHTTPRecorder(data: try APIJSONCoding.encode(seen))
        #expect(try await progressionClient(write).markSeen(eventID: outcome.id) == seen)
        for recorder in [read, list, write] {
            #expect(await recorder.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Outcome-Bests") == "1")
        }
    }

    @Test("Schema two detail, mixed list and seen receipts preserve raw awards and signed Stats")
    func readsBothSchemasAndSeenWithScopedCredentials() async throws {
        let outcome = try phoneProgressionOutcomeFixture()
        let legacy = try phoneOutcomeFixture()
        let seen = try phoneProgressionOutcomeFixture(seenAt: outcome.finalizedAt.addingTimeInterval(10))
        let read = ProgressionHTTPRecorder(data: try APIJSONCoding.encode(outcome))
        #expect(try await progressionClient(read).outcome(eventID: outcome.id) == outcome)
        #expect(await read.requests.first?.value(forHTTPHeaderField: "Authorization") == "read-fixture")
        let list = ProgressionHTTPRecorder(data: try progressionListData([legacy, outcome]))
        #expect(try await progressionClient(list).unseenOutcomes().outcomes == [legacy, outcome])
        let write = ProgressionHTTPRecorder(data: try APIJSONCoding.encode(seen))
        #expect(try await progressionClient(write).markSeen(eventID: outcome.id) == seen)
        #expect(await write.requests.first?.value(forHTTPHeaderField: "Authorization") == "notification-fixture")
    }

    @Test("Every response path rejects unknown or invalid progression facts")
    func invalidProgressionIsRejectedOnEveryPath() async throws {
        try await expectRefusedOnEveryPath([
            { $0["unknownReceiptField"] = true },
            { $0["schemaVersion"] = 3 },
            { $0.removeValue(forKey: "progression") },
            { $0["progression"] = NSNull() },
            { value in var p = value["progression"] as! [String: Any]; p["unknownSnapshotField"] = true; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; p["bests"] = [String: Int](); value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; p["bests"] = ["unknownSubject": 2]; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; p["bests"] = ["fitness": 0]; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; var rows = p["skills"] as! [[String: Any]]; rows[0]["unknownSkillField"] = true; p["skills"] = rows; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; var rows = p["skills"] as! [[String: Any]]; rows.removeLast(); p["skills"] = rows; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; var rows = p["skills"] as! [[String: Any]]; rows[1] = rows[0]; p["skills"] = rows; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; p["asOf"] = "2000-01-01T00:00:00Z"; value["progression"] = p },
            { $0["totalLevelAfter"] = 20 },
            { value in var p = value["progression"] as! [String: Any]; var rows = p["skills"] as! [[String: Any]]; rows[0]["totalXPAfter"] = -1; p["skills"] = rows; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; var rows = p["skills"] as! [[String: Any]]; rows[0]["levelAfter"] = 99; p["skills"] = rows; value["progression"] = p }
        ])
    }

    @Test("Every response path rejects malformed pet wins, bonus weekends and comebacks, and still any unknown key")
    func malformedOutcomeExtrasAreRejectedOnEveryPath() async throws {
        let (starts, ends) = ("1970-01-03T00:00:00Z", "1970-01-05T00:00:00Z")
        let gap = "1969-12-20T00:00:00Z"
        try await expectRefusedOnEveryPath([
            { $0["petWins"] = NSNull() },
            { $0["petWins"] = [String]() },
            { $0["petWins"] = "chest" },
            { $0["petWins"] = ["unknownSkill"] },
            { $0["petWins"] = ["triceps", "chest"] },
            { $0["petWins"] = ["chest", "chest"] },
            { $0["bonusWeekend"] = NSNull() },
            { $0["bonusWeekend"] = ["startsAt": starts] },
            { $0["bonusWeekend"] = ["startsAt": starts, "endsAt": ends, "unknownWeekendField": true] },
            { $0["bonusWeekend"] = ["startsAt": ends, "endsAt": starts] },
            { $0["comeback"] = NSNull() },
            { $0["comeback"] = ["gapStartedAt": gap] },
            { $0["comeback"] = ["multiplier": 2] as [String: Any] },
            { $0["comeback"] = ["multiplier": 1, "gapStartedAt": gap] as [String: Any] },
            { $0["comeback"] = ["multiplier": 2, "gapStartedAt": gap, "unknownGapField": true] as [String: Any] },
            { $0["petWins"] = ["chest"]; $0["unknownReceiptField"] = true }
        ])
    }

    private func expectRefusedOnEveryPath(_ edits: [(inout [String: Any]) -> Void]) async throws {
        let outcome = try phoneProgressionOutcomeFixture()
        let seed = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(outcome)) as? [String: Any])
        for (variant, edit) in edits.enumerated() {
            for route in 0..<3 {
                var object = seed
                edit(&object)
                if route == 2 { object["seenAt"] = "1970-01-01T00:20:00Z" }
                let body: [String: Any] = route == 1
                    ? ["schemaVersion": 1, "outcomes": [object], "unseenCount": 1, "hasMore": false] : object
                let client = progressionClient(ProgressionHTTPRecorder(data: try JSONSerialization.data(withJSONObject: body)))
                do {
                    if route == 0 { _ = try await client.outcome(eventID: outcome.id) }
                    else if route == 1 { _ = try await client.unseenOutcomes() }
                    else { _ = try await client.markSeen(eventID: outcome.id) }
                    Issue.record("Invalid variant \(variant), route \(route) was accepted")
                } catch let error as WorkoutOutcomeClientError {
                    #expect(error == .malformedResponse)
                }
            }
        }
    }
}

private func progressionClient(_ recorder: ProgressionHTTPRecorder) -> WorkoutOutcomeClient {
    .init(baseURL: URL(string: "https://progression.invalid")!, readKey: "read-fixture",
          notificationWriteKey: "notification-fixture", appWriteKey: "app-fixture",
          transport: .init(send: { try await recorder.send($0) }))
}

private actor ProgressionHTTPRecorder {
    let data: Data
    private(set) var requests: [URLRequest] = []
    init(data: Data) { self.data = data }
    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        return (data, try #require(HTTPURLResponse(url: request.url!, statusCode: 200,
            httpVersion: "HTTP/2", headerFields: ["Content-Type": "application/json"])))
    }
}

func progressionListData(_ outcomes: [WorkoutOutcomePayload]) throws -> Data {
    let values = try outcomes.map { try JSONSerialization.jsonObject(with: APIJSONCoding.encode($0)) }
    return try JSONSerialization.data(withJSONObject: [
        "schemaVersion": 1, "outcomes": values, "unseenCount": outcomes.count, "hasMore": false
    ])
}

func phoneProgressionOutcomeFixture(id: String = phoneEventID(91), seenAt: Date? = nil,
                                    bests: [LevelUpSubject: Int] = [:]) throws -> WorkoutOutcomePayload {
    let date = Date(timeIntervalSince1970: 1_100)
    let rows = Skill.allCases.map { skill in
        WorkoutOutcomeSkillProgression(skill: skill,
            totalXPBefore: skill == .chest ? 174 : 0,
            totalXPAfter: skill == .chest ? 83 : (skill == .triceps ? 174 : 0),
            levelBefore: skill == .chest ? 3 : 1,
            levelAfter: skill == .chest ? 2 : (skill == .triceps ? 3 : 1))
    }
    return try WorkoutOutcomePayload(schemaVersion: 2, id: id, source: .hevy,
        sourceWorkoutID: "progression-workout", workoutID: "progression-workout", workoutTitle: "Current Stats fixture",
        occurredAt: date.addingTimeInterval(-100), finalizedAt: date,
        energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: 25, totalLevelBefore: 17, totalLevelAfter: 18,
        skillAwards: [.init(skill: .chest, xpAwarded: 25, totalXPBefore: 174, totalXPAfter: 83, levelBefore: 3, levelAfter: 2)],
        reward: nil,
        presentation: .init(contentVersion: 1, category: .levelUp, categoryIdentifier: .levelUp,
            title: "Stats updated", body: "Stored workout result.", iconToken: .skill(.triceps),
            actionIdentifier: .viewLevels, actionTitle: "View levels", route: .workoutOutcome),
        seenAt: seenAt, progression: .init(asOf: date, skills: rows, bests: bests)).validated()
}
