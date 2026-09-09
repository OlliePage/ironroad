import Foundation
import Testing
@testable import IronroadCore

@Suite("Correction outcome wire and copy contract")
struct CorrectionOutcomeTests {
    private let changes = [
        WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 2, levelAfter: 1),
        WorkoutOutcomeSkillProgression(skill: .triceps, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2)
    ]

    private func fixture(cause: CorrectionCause = .hevyEdit) throws -> CorrectionOutcomePayload {
        CorrectionOutcomePayload(id: "evt_0123456789abcdef0123456789abcdef", cause: cause,
            sourceWorkoutID: cause == .hevyEdit || cause == .hevyDelete ? "workout-1" : nil,
            occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: Date(timeIntervalSince1970: 200),
            skills: changes, presentation: try CorrectionContentV1.make(cause: cause, skills: changes), seenAt: nil)
    }

    @Test("Every correction cause preserves signed levels and its stored View levels action", arguments: CorrectionCause.allCases)
    func roundTrip(cause: CorrectionCause) throws {
        let correction = try fixture(cause: cause).validated()
        let item = ProgressionInboxItem.correction(correction)
        #expect(try APIJSONCoding.decode(ProgressionInboxItem.self, from: APIJSONCoding.encode(item)) == item)
        #expect(correction.skills.map(\.levelChange) == [-1, 1])
        #expect(correction.presentation.actionIdentifier == .viewLevels)
        #expect(correction.presentation.categoryIdentifier.rawValue == "IRONROAD_CORRECTION_V1")
        #expect(item.workoutOutcome == nil)
        let json = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(correction)) as? [String: Any])
        #expect(json["kind"] as? String == "correction")
        #expect(json["totalXP"] == nil && json["energyXP"] == nil && json["reward"] == nil)
        for text in [correction.presentation.title, correction.presentation.body, correction.presentation.actionTitle] {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty)
        }
    }

    @Test("A present malformed tagged item cannot decode as a legacy workout")
    func malformedTaggedItemsFail() throws {
        let valid = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(ProgressionInboxItem.correction(fixture()))) as? [String: Any])
        for replacements: [String: Any] in [["kind": "unknown"], ["kind": "outcome"], ["correction": NSNull()], ["outcome": NSNull()]] {
            let json = valid.merging(replacements) { _, new in new }
            #expect(throws: (any Error).self) {
                _ = try APIJSONCoding.decode(ProgressionInboxItem.self, from: JSONSerialization.data(withJSONObject: json))
            }
        }
    }

    @Test("Malformed correction snapshots and timestamps are rejected")
    func malformedCorrectionFails() throws {
        let valid = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(fixture())) as? [String: Any])
        let sameLevel: [[String: Any]] = [["skill": "chest", "totalXPBefore": 0, "totalXPAfter": 20, "levelBefore": 1, "levelAfter": 1]]
        let repeated = try JSONSerialization.jsonObject(with: APIJSONCoding.encode([changes[0], changes[0]]))
        for replacements: [String: Any] in [["skills": []], ["skills": sameLevel], ["skills": repeated],
                                           ["schemaVersion": 2], ["sourceWorkoutID": NSNull()],
                                           ["seenAt": "1970-01-01T00:01:40Z"]] {
            let json = valid.merging(replacements) { _, new in new }
            #expect(throws: (any Error).self) {
                _ = try APIJSONCoding.decode(CorrectionOutcomePayload.self, from: JSONSerialization.data(withJSONObject: json))
            }
        }
    }
}
