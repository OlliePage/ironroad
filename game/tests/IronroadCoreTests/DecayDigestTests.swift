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
            skills: changes, presentation: try DecayDigestContentV1.make(skills: changes, forecastAt: forecastAt), seenAt: seenAt)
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

    @Test("Named, definite copy for one, two and several skills, with no hedge word (nt-decay-warning-ux, D1/D2)")
    func namedDefiniteCopyAndPolicy() throws {
        // 1970-01-03T00:01:40Z: a Saturday, so the deadline text is stable
        // and distinct from any of the fixture's other fixed instants.
        let forecastAt = Date(timeIntervalSince1970: 172_900)
        let one = try DecayDigestContentV1.make(skills: Array(changes.prefix(1)), forecastAt: forecastAt)
        let many = try DecayDigestContentV1.make(skills: changes, forecastAt: forecastAt)
        #expect(one.title == "Chest is in atrophy")
        #expect(one.body == "Level 3 drops to 1 by Saturday. Any effort that earns Chest XP holds it.")
        #expect(many.title == "Chest and Back are in atrophy")
        // Never "a level": a held skill can be set to drop more than one
        // (should-fix, second review), so the two/several-skill bodies never
        // claim a magnitude the digest hasn't checked.
        #expect(many.body == "Both are due to drop by Saturday unless you practise them.")
        #expect(one.iconToken == .skill(.chest))
        #expect(many.iconToken == .skill(.chest))

        let all = Skill.allCases.map {
            WorkoutOutcomeSkillProgression(skill: $0, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 2, levelAfter: 1)
        }
        let everyone = try DecayDigestContentV1.make(skills: all, forecastAt: forecastAt)
        #expect(everyone.title == "Chest, Back and \(all.count - 2) more are in atrophy")
        #expect(everyone.body == "All \(all.count) are due to drop by Saturday unless you practise them.")

        for content in [one, many, everyone] {
            #expect(content.actionTitle == "View skills")
            #expect(content.categoryIdentifier == .decayWarning)
            #expect(content.actionIdentifier == .viewSkill)
            for text in [content.title, content.body, content.actionTitle] {
                #expect(DisplayCopyPolicy.violations(in: text).isEmpty)
                // D1: no hedge word, ever — the drop is a fact, not a maybe.
                #expect(CopyTokeniser.violations(in: text, bannedWords: ["may", "might", "could"]).isEmpty)
            }
        }
        // D2 reverses decision 23 and "counting rather than naming": the
        // push and receipt now name the skill(s) at risk.
        #expect(one.title.contains("Chest"))
        #expect(many.title.contains("Chest") && many.title.contains("Back"))

        #expect(throws: (any Error).self) { try DecayDigestContentV1.make(skills: [], forecastAt: forecastAt) }
        // The registry samples its own fixed instant (never the wall clock),
        // so its registered strings are compared by shape, not by literal
        // equality with this test's own `forecastAt`.
        let registered = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "decayDigestContent" }
        #expect(!registered.isEmpty)
        #expect(registered.contains { $0.text.hasSuffix("is in atrophy") })
        #expect(registered.contains { $0.text.hasSuffix("are in atrophy") })
        for (_, text) in registered {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty)
            #expect(CopyTokeniser.violations(in: text, bannedWords: ["may", "might", "could"]).isEmpty)
        }
        let assumption = DecayDigestContentV1.forecastAssumption(forecastAt: forecastAt)
        #expect(assumption == "Unless you practise, by Saturday:")
        #expect(DisplayCopyPolicy.violations(in: assumption).isEmpty)
        #expect(CopyTokeniser.violations(in: assumption, bannedWords: ["may", "might", "could"]).isEmpty)
    }

    @Test("The deadline weekday is Europe/London-anchored, so a late-night digest under British Summer Time already names the next local day (nt-decay-warning-ux, should-fix, third review)")
    func deadlineTextIsAnchoredToLondonNotUTC() {
        // 2026-09-26T23:30:00Z is a Saturday in UTC, but London is on
        // British Summer Time (UTC+1) in September, so it is already
        // 2026-09-27 00:30 local — Sunday. This is the exact scenario the
        // second review's finding described: a digest made late at night
        // during BST must not tell a London reader "by Saturday" about a
        // drop that, for them, lands on Sunday.
        let duringBST = Date(timeIntervalSince1970: 1_790_465_400)
        #expect(DecayDigestContentV1.deadlineText(duringBST) == "Sunday")

        // 2026-01-03T23:30:00Z is also a Saturday in UTC, and London is on
        // plain GMT (UTC+0) in January, so local time stays 23:30 the same
        // Saturday. Pairing this with the BST case above proves the
        // function reads the real Europe/London IANA rules — DST-aware,
        // not a year-round "+1 hour" that would wrongly roll this one over
        // to Sunday too.
        let duringGMT = Date(timeIntervalSince1970: 1_767_483_000)
        #expect(DecayDigestContentV1.deadlineText(duringGMT) == "Saturday")
    }

    @Test("Every skill's single-skill body is definite, named, exact and policy-clean (nt-decay-warning-ux, D1/D2, should-fix)")
    func everySingleSkillBodyIsClean() throws {
        let forecastAt = Date(timeIntervalSince1970: 172_900)
        for skill in Skill.allCases {
            let row = WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 2, levelAfter: 1)
            let content = try DecayDigestContentV1.make(skills: [row], forecastAt: forecastAt)
            #expect(content.title == "\(skill.displayName) is in atrophy")
            // Exact, not `hasPrefix`: the second review found the fallback
            // clause broken for Flexibility ("...Saturday. unless you
            // practise.", a lower-case clause after a full stop) precisely
            // because only the prefix was ever checked. Every skill,
            // Flexibility included, must produce one well-formed sentence.
            let expectedHint = skill == .prayer
                ? "A few mindful minutes holds it."
                : "Any effort that earns \(skill.displayName) XP holds it."
            #expect(content.body == "Level 2 drops to 1 by Saturday. \(expectedHint)")
            #expect(content.iconToken == .skill(skill))
            #expect(DisplayCopyPolicy.violations(in: content.body).isEmpty)
            #expect(CopyTokeniser.violations(in: content.body, bannedWords: ["may", "might", "could"]).isEmpty)
        }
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
        let presentation = try DecayDigestContentV1.make(skills: changes, forecastAt: Date(timeIntervalSince1970: 172900))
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
