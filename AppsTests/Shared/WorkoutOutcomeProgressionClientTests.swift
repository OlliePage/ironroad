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
        let outcome = try phoneProgressionOutcomeFixture()
        let seed = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(outcome)) as? [String: Any])
        let edits: [(inout [String: Any]) -> Void] = [
            { $0["unknownReceiptField"] = true },
            { $0["schemaVersion"] = 3 },
            { $0.removeValue(forKey: "progression") },
            { $0["progression"] = NSNull() },
            { value in var p = value["progression"] as! [String: Any]; p["unknownSnapshotField"] = true; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; var rows = p["skills"] as! [[String: Any]]; rows[0]["unknownSkillField"] = true; p["skills"] = rows; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; var rows = p["skills"] as! [[String: Any]]; rows.removeLast(); p["skills"] = rows; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; var rows = p["skills"] as! [[String: Any]]; rows[1] = rows[0]; p["skills"] = rows; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; p["asOf"] = "2000-01-01T00:00:00Z"; value["progression"] = p },
            { $0["totalLevelAfter"] = 20 },
            { value in var p = value["progression"] as! [String: Any]; var rows = p["skills"] as! [[String: Any]]; rows[0]["totalXPAfter"] = -1; p["skills"] = rows; value["progression"] = p },
            { value in var p = value["progression"] as! [String: Any]; var rows = p["skills"] as! [[String: Any]]; rows[0]["levelAfter"] = 99; p["skills"] = rows; value["progression"] = p }
        ]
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
                    Issue.record("Invalid progression variant \(variant), route \(route) was accepted")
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

func phoneProgressionOutcomeFixture(id: String = phoneEventID(91), seenAt: Date? = nil) throws -> WorkoutOutcomePayload {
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
        seenAt: seenAt, progression: .init(asOf: date, skills: rows)).validated()
}
