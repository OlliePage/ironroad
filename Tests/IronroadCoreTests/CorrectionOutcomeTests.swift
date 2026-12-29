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
        #expect(correction.presentation.body.hasSuffix(" Chest fell from level 2 to 1; Triceps is now level 2."))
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

    private func result(_ id: String, ofWorkout workoutID: String) -> ProgressionInboxItem {
        let at = Date(timeIntervalSince1970: 50)
        return .outcome(WorkoutOutcomePayload(
            id: id, source: .hevy, sourceWorkoutID: workoutID, workoutID: workoutID, workoutTitle: "Bench Day",
            occurredAt: at, finalizedAt: at,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: 0, totalLevelBefore: Skill.allCases.count, totalLevelAfter: Skill.allCases.count, skillAwards: [], reward: nil,
            presentation: .init(
                contentVersion: 1, category: .workoutSummary, categoryIdentifier: .workoutSummary, title: "Workout scored",
                body: "+0 XP from Bench Day.", iconToken: .adventureLog, actionIdentifier: .viewWorkout,
                actionTitle: "View workout", route: .workoutOutcome),
            seenAt: nil))
    }

    /// The apps keep their own copy of a result, so the server leaving a
    /// deleted workout's out of the inbox does not reach one already read.
    @Test("A deletion takes its own workout's result with it, and an edit takes nothing")
    func deletionTakesItsResult() throws {
        let its = result("evt_1123456789abcdef0123456789abcdef", ofWorkout: "workout-1")
        let another = result("evt_2123456789abcdef0123456789abcdef", ofWorkout: "workout-2")
        let deletion = ProgressionInboxItem.correction(try fixture(cause: .hevyDelete))
        let edit = ProgressionInboxItem.correction(try fixture(cause: .hevyEdit))
        #expect([deletion, its, another].withoutDeletedWorkouts() == [deletion, another])
        #expect([edit, its, another].withoutDeletedWorkouts() == [edit, its, another])
        // One deleted on this device goes too, reported or not.
        #expect([its, another].withoutDeletedWorkouts(and: ["workout-1"]) == [another])
        #expect([deletion, its, another].withoutDeletedWorkouts(and: ["workout-2"]) == [deletion])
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
