import Foundation
import Testing
@testable import IronroadCore

@Suite("Decay digest forecast, wire and counted copy")
struct DecayDigestTests {
    private let changes = [
        WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: 200, totalXPAfter: 0, levelBefore: 3, levelAfter: 1),
        WorkoutOutcomeSkillProgression(skill: .back, totalXPBefore: 100, totalXPAfter: 82, levelBefore: 2, levelAfter: 1)
    ]

    private func fixture(occurredAt: Date = Date(timeIntervalSince1970: 100),
                         finalizedAt: Date = Date(timeIntervalSince1970: 100),
                         forecastAt: Date = Date(timeIntervalSince1970: 172900),
                         seenAt: Date? = nil) throws -> DecayDigestOutcomePayload {
        DecayDigestOutcomePayload(id: "evt_0123456789abcdef0123456789abcdef",
            occurredAt: occurredAt, finalizedAt: finalizedAt, forecastAt: forecastAt,
            skills: changes, presentation: try DecayDigestContentV1.make(skills: changes), seenAt: seenAt)
    }

    @Test("Forecast counts distinct drops in Skill order, preserves fractional XP and ignores XP-only losses")
    func forecastOnlyLevelDrops() throws {
        let current: [Skill: SkillTotals] = [
            .back: .init(skill: .back, earned: 100, granted: 0),
            .chest: .init(skill: .chest, earned: 200, granted: 0),
            .triceps: .init(skill: .triceps, earned: 150, granted: 0)
        ]
        let future: [Skill: SkillTotals] = [
            .back: .init(skill: .back, earned: 100, granted: 0, decayed: 17.5),
            .chest: .init(skill: .chest, earned: 200, granted: 0, decayed: 200),
            .triceps: .init(skill: .triceps, earned: 150, granted: 0, decayed: 1)
        ]
        let result = try DecayDigest.forecast(current: current, future: future)
        #expect(result.map(\.skill) == [.chest, .back])
        #expect(result.map(\.levelChange) == [-2, -1])
        #expect(result.map(\.totalXPAfter) == [0, 82.5])
        #expect(current[.chest]?.total == 200)
        #expect(try DecayDigest.forecast(current: current, future: current).isEmpty)
        #expect(try DecayDigest.forecast(current: [:], future: [:]).isEmpty)
        let floor: [Skill: SkillTotals] = [.chest: .init(skill: .chest, earned: 0, granted: 0)]
        #expect(try DecayDigest.forecast(current: floor, future: floor).isEmpty)
    }

    @Test("Malformed snapshots fail before emitting even a valid drop")
    func invalidForecastInputs() throws {
        let valid: [Skill: SkillTotals] = [.chest: .init(skill: .chest, earned: 100, granted: 0)]
        let malformed: [[Skill: SkillTotals]] = [
            [.chest: .init(skill: .back, earned: 0, granted: 0)],
            [.chest: .init(skill: .chest, earned: .nan, granted: 0)],
            [.chest: .init(skill: .chest, earned: .infinity, granted: 0)],
            [.chest: .init(skill: .chest, earned: -1, granted: 0)],
            [.chest: .init(skill: .chest, earned: 0, granted: -1)],
            [.chest: .init(skill: .chest, earned: 100, granted: 0, decayed: -1)],
            [.chest: .init(skill: .chest, earned: 100, granted: 0, muscleMemory: .nan)],
            [.chest: .init(skill: .chest, earned: Double(Int.max), granted: 0)]
        ]
        for invalid in malformed {
            #expect(throws: (any Error).self) { try DecayDigest.forecast(current: invalid, future: valid) }
            #expect(throws: (any Error).self) { try DecayDigest.forecast(current: valid, future: invalid) }
        }
        #expect(throws: (any Error).self) { try DecayDigest.forecast(current: valid, future: [:]) }
        #expect(throws: (any Error).self) {
            try DecayDigest.forecast(
                current: [.chest: .init(skill: .chest, earned: 100, granted: 0),
                          .back: .init(skill: .back, earned: 0, granted: 0)],
                future: [.chest: .init(skill: .chest, earned: 100, granted: 0, decayed: 100),
                         .back: .init(skill: .back, earned: .nan, granted: 0)])
        }
        #expect(throws: (any Error).self) {
            try DecayDigest.forecast(current: valid, future: [.chest: .init(skill: .chest, earned: 101, granted: 0)])
        }
    }

    @Test("Counted copy handles one, several and every skill without names")
    func countedCopyAndPolicy() throws {
        let one = try DecayDigestContentV1.make(skills: Array(changes.prefix(1)))
        let many = try DecayDigestContentV1.make(skills: changes)
        #expect(one.body == "1 skill may drop a level in the next two days.")
        #expect(many.body == "2 skills may drop a level in the next two days.")
        let all = Skill.allCases.map {
            WorkoutOutcomeSkillProgression(skill: $0, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 2, levelAfter: 1)
        }
        for content in [one, many, try DecayDigestContentV1.make(skills: all)] {
            #expect(content.title == "Your skills")
            #expect(content.actionTitle == "View skills")
            #expect(content.categoryIdentifier == .decayWarning)
            #expect(content.actionIdentifier == .viewSkill)
            #expect(content.iconToken == .adventureLog)
            for text in [content.title, content.body, content.actionTitle] {
                #expect(DisplayCopyPolicy.violations(in: text).isEmpty)
                for skill in Skill.allCases { #expect(!text.lowercased().contains(skill.displayName.lowercased())) }
            }
        }
        #expect(throws: (any Error).self) { try DecayDigestContentV1.make(skills: []) }
        let registered = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "decayDigestContent" }
        #expect(!registered.isEmpty)
        #expect(registered.contains { $0.text == one.body })
        #expect(registered.contains { $0.text == many.body })
        #expect(registered.contains { $0.text == DecayDigestContentV1.forecastAssumption })
        #expect(DisplayCopyPolicy.violations(in: DecayDigestContentV1.forecastAssumption).isEmpty)
    }

    @Test("Digest roundtrips through tagged inbox and keeps forecast detail")
    func roundTrip() throws {
        let payload = try fixture(seenAt: Date(timeIntervalSince1970: 200)).validated()
        let item = ProgressionInboxItem.decayDigest(payload)
        #expect(try APIJSONCoding.decode(ProgressionInboxItem.self, from: APIJSONCoding.encode(item)) == item)
        #expect(item.workoutOutcome == nil)
        #expect(item.id == payload.id)
        #expect(item.presentation == payload.presentation)
        #expect(item.seenAt == Date(timeIntervalSince1970: 200))
        #expect(item.finalizedAt == Date(timeIntervalSince1970: 100))
    }

    @Test("Malformed rows, count copy and tag cannot cross the wire")
    func malformedPayloads() throws {
        let valid = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(fixture())) as? [String: Any])
        let rows: [[WorkoutOutcomeSkillProgression]] = [[], [changes[0], changes[0]], Array(changes.reversed()),
            [.init(skill: .chest, totalXPBefore: 100, totalXPAfter: 99, levelBefore: 2, levelAfter: 2)],
            [.init(skill: .chest, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2)],
            [.init(skill: .chest, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 99, levelAfter: 1)]]
        var mutations: [[String: Any]] = [["schemaVersion": 2], ["kind": "correction"], ["id": "invalid"],
            ["forecastAt": "1970-01-03T00:01:39Z"], ["forecastAt": "1970-01-03T00:01:41Z"],
            ["finalizedAt": "1970-01-01T00:01:39Z"], ["seenAt": "1970-01-01T00:01:39Z"]]
        for row in rows { mutations.append(["skills": try JSONSerialization.jsonObject(with: APIJSONCoding.encode(row))]) }
        var copy = try #require(valid["presentation"] as? [String: Any])
        copy["body"] = "Chest may drop a level."
        mutations.append(["presentation": copy])
        for mutation in mutations {
            #expect(throws: (any Error).self) {
                try APIJSONCoding.decode(DecayDigestOutcomePayload.self,
                    from: JSONSerialization.data(withJSONObject: valid.merging(mutation) { _, new in new }))
            }
        }
    }

    @Test("Nonfinite, negative or oversized XP cannot validate even before encoding")
    func invalidPayloadXP() throws {
        let presentation = try DecayDigestContentV1.make(skills: changes)
        for xp in [Double.nan, .infinity, -.infinity, -1, Double(Int.max)] {
            for row in [
                WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: xp, totalXPAfter: 0, levelBefore: 2, levelAfter: 1),
                WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: 100, totalXPAfter: xp, levelBefore: 2, levelAfter: 1)
            ] {
                let invalid = DecayDigestOutcomePayload(id: "evt_0123456789abcdef0123456789abcdef",
                    occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: Date(timeIntervalSince1970: 100),
                    forecastAt: Date(timeIntervalSince1970: 172900), skills: [row], presentation: presentation, seenAt: nil)
                #expect(throws: (any Error).self) { try invalid.validated() }
            }
        }
    }

    @Test("Nonfinite and out-of-range timestamps cannot encode")
    func invalidTimestamps() throws {
        for seconds in [Double.nan, .infinity, -.infinity, -62_135_596_801, 253_402_300_800] {
            let date = Date(timeIntervalSince1970: seconds)
            #expect(throws: (any Error).self) { try fixture(occurredAt: date).validated() }
            #expect(throws: (any Error).self) { try fixture(finalizedAt: date).validated() }
            #expect(throws: (any Error).self) { try fixture(forecastAt: date).validated() }
            #expect(throws: (any Error).self) { try fixture(seenAt: date).validated() }
        }
    }

    @Test("Unknown kinds and every mixed-kind field are rejected including null fields")
    func strictTaggedUnion() throws {
        let valid = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(ProgressionInboxItem.decayDigest(fixture()))) as? [String: Any])
        for replacements: [String: Any] in [["kind": "unknown"], ["kind": "outcome"], ["kind": "correction"],
                                           ["decayDigest": NSNull()], ["outcome": NSNull()], ["correction": NSNull()]] {
            #expect(throws: (any Error).self) {
                try APIJSONCoding.decode(ProgressionInboxItem.self,
                    from: JSONSerialization.data(withJSONObject: valid.merging(replacements) { _, new in new }))
            }
        }
        let correction = CorrectionOutcomePayload(id: "evt_1123456789abcdef0123456789abcdef", cause: .rescore,
            sourceWorkoutID: nil, occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: Date(timeIntervalSince1970: 100),
            skills: changes, presentation: try CorrectionContentV1.make(cause: .rescore, skills: changes), seenAt: nil)
        var legacy = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(ProgressionInboxItem.correction(correction))) as? [String: Any])
        legacy["decayDigest"] = NSNull()
        #expect(throws: (any Error).self) {
            try APIJSONCoding.decode(ProgressionInboxItem.self, from: JSONSerialization.data(withJSONObject: legacy))
        }
    }
}
