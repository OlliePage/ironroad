import Foundation
import Testing
@testable import IronroadCore

@Suite("Live skill decay forecast contract")
struct SkillDecayForecastTests {
    private let generatedAt = Date(timeIntervalSince1970: 1_800_000_000)
    private let changes = [
        WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: 174.5, totalXPAfter: 83, levelBefore: 3, levelAfter: 2),
        WorkoutOutcomeSkillProgression(skill: .back, totalXPBefore: 100, totalXPAfter: 82, levelBefore: 2, levelAfter: 1)
    ]

    private func fixture(skills: [WorkoutOutcomeSkillProgression]? = nil) -> SkillDecayForecastPayload {
        .init(generatedAt: generatedAt, skills: skills ?? changes)
    }

    private func current(skill: String = "chest", totalXP: Double = 174.5, level: Int = 3) -> SkillPayload {
        .init(skill: skill, displayName: skill, level: level, earnedXP: totalXP, grantedXP: 0,
              totalXP: totalXP, xpToNextLevel: 102, progress: 0)
    }

    @Test("Warning freshness has inclusive generation and exclusive five-minute expiry")
    func freshnessBoundaries() throws {
        let forecast = try fixture().validated()
        #expect(forecast.forecastAt == generatedAt.addingTimeInterval(172_800))
        #expect(forecast.validUntil == generatedAt.addingTimeInterval(300))
        #expect(!forecast.isFresh(at: generatedAt.addingTimeInterval(-0.001)))
        #expect(forecast.isFresh(at: generatedAt))
        #expect(forecast.isFresh(at: generatedAt.addingTimeInterval(299.999)))
        #expect(!forecast.isFresh(at: generatedAt.addingTimeInterval(300)))
        #expect(!forecast.isFresh(at: generatedAt.addingTimeInterval(172_800)))
        for invalid in [Double.nan, .infinity, -.infinity, -62_135_596_801, 253_402_300_800] {
            #expect(!forecast.isFresh(at: Date(timeIntervalSince1970: invalid)))
        }
    }

    @Test("An empty forecast is valid and distinguishes no risks from missing server support")
    func emptyAndLegacy() throws {
        let empty = try fixture(skills: []).validated()
        #expect(empty.isFresh(at: generatedAt))
        let old = try JSONDecoder().decode(SkillsPayload.self, from: Data(#"{"skills":[],"totalLevel":15}"#.utf8))
        #expect(old.decayForecast == nil)
        try old.validateDecayForecast()
        let current = SkillsPayload(skills: [], totalLevel: 15, decayForecast: empty)
        try current.validateDecayForecast()
        #expect(try JSONDecoder().decode(SkillsPayload.self, from: JSONEncoder().encode(current)) == current)
    }

    @Test("Both legacy numeric dates and API RFC3339 roundtrip the same warning snapshot")
    func wireRoundtrip() throws {
        let forecast = try fixture(skills: [changes[0]]).validated()
        let payload = SkillsPayload(skills: [current()], totalLevel: 17, decayForecast: forecast)
        #expect(try JSONDecoder().decode(SkillsPayload.self, from: JSONEncoder().encode(payload)) == payload)
        #expect(try APIJSONCoding.decode(SkillsPayload.self, from: APIJSONCoding.encode(payload)) == payload)
        let numeric = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(forecast)) as? [String: Any])
        #expect(numeric["generatedAt"] is NSNumber)
        let dated = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(forecast)) as? [String: Any])
        #expect(dated["generatedAt"] is String)
    }

    @Test("Malformed rows cannot acquire freshness or cross the wire")
    func invalidRows() throws {
        let malformed: [[WorkoutOutcomeSkillProgression]] = [
            [changes[0], changes[0]], Array(changes.reversed()),
            [.init(skill: .chest, totalXPBefore: 100, totalXPAfter: 99, levelBefore: 2, levelAfter: 2)],
            [.init(skill: .chest, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2)],
            [.init(skill: .chest, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 99, levelAfter: 1)],
            [.init(skill: .chest, totalXPBefore: .nan, totalXPAfter: 0, levelBefore: 2, levelAfter: 1)],
            [.init(skill: .chest, totalXPBefore: .infinity, totalXPAfter: 0, levelBefore: 2, levelAfter: 1)],
            [.init(skill: .chest, totalXPBefore: Double(Int.max), totalXPAfter: 0, levelBefore: 2, levelAfter: 1)],
            [.init(skill: .chest, totalXPBefore: 100, totalXPAfter: -1, levelBefore: 2, levelAfter: 1)]
        ]
        for skills in malformed {
            let invalid = fixture(skills: skills)
            #expect(throws: (any Error).self) { try invalid.validated() }
            #expect(!invalid.isFresh(at: generatedAt))
            #expect(throws: (any Error).self) { try JSONEncoder().encode(invalid) }
        }
        var raw = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(fixture())) as? [String: Any])
        raw["skills"] = [["skill": "unknown", "totalXPBefore": 100, "totalXPAfter": 0, "levelBefore": 2, "levelAfter": 1]]
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(SkillDecayForecastPayload.self, from: JSONSerialization.data(withJSONObject: raw))
        }
    }

    @Test("Forecast horizon, freshness duration, schema and timestamp bounds are enforced")
    func invalidEnvelope() throws {
        let baseline = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(fixture())) as? [String: Any])
        let cases: [[String: Any]] = [
            ["schemaVersion": 2], ["forecastAt": generatedAt.addingTimeInterval(172_799).timeIntervalSinceReferenceDate],
            ["forecastAt": generatedAt.addingTimeInterval(172_801).timeIntervalSinceReferenceDate],
            ["validUntil": generatedAt.addingTimeInterval(299).timeIntervalSinceReferenceDate],
            ["validUntil": generatedAt.addingTimeInterval(301).timeIntervalSinceReferenceDate],
            ["generatedAt": NSNull()], ["skills": NSNull()]
        ]
        for change in cases {
            #expect(throws: (any Error).self) {
                try JSONDecoder().decode(SkillDecayForecastPayload.self,
                    from: JSONSerialization.data(withJSONObject: baseline.merging(change) { _, new in new }))
            }
        }
        for seconds in [Double.nan, .infinity, -.infinity, -62_135_596_801, 253_402_300_800] {
            let date = Date(timeIntervalSince1970: seconds)
            for invalid in [
                SkillDecayForecastPayload(generatedAt: date, skills: []),
                SkillDecayForecastPayload(generatedAt: generatedAt, forecastAt: date, skills: []),
                SkillDecayForecastPayload(generatedAt: generatedAt, validUntil: date, skills: [])
            ] {
                #expect(throws: (any Error).self) { try invalid.validated() }
                #expect(!invalid.isFresh(at: generatedAt))
            }
        }
    }

    @Test("Forecast baselines must match exactly one current known skill")
    func inconsistentBaselines() throws {
        let forecast = fixture(skills: [changes[0]])
        for rows: [SkillPayload] in [[], [current(skill: "unknown")], [current(), current()],
                                    [current(totalXP: 174.4)], [current(level: 2)]] {
            let inconsistent = SkillsPayload(skills: rows, totalLevel: 17, decayForecast: forecast)
            #expect(throws: (any Error).self) { try inconsistent.validateDecayForecast() }
            #expect(throws: (any Error).self) { try JSONEncoder().encode(inconsistent) }
        }
        let valid = SkillsPayload(skills: [current()], totalLevel: 17, decayForecast: forecast)
        var raw = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(valid)) as? [String: Any])
        raw["skills"] = []
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(SkillsPayload.self, from: JSONSerialization.data(withJSONObject: raw))
        }
    }

    @Test("Live warning copy is registered and does not name a training action")
    func warningCopy() {
        #expect(DisplayCopyPolicy.violations(in: SkillDecayForecastContent.warning).isEmpty)
        let strings = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "skillDecayForecast" }
        #expect(strings.contains { $0.text == SkillDecayForecastContent.warning })
    }

    @Test("The tile's VoiceOver warning is definite, not hedged (nt-decay-warning-ux, D1)")
    func warningCopyIsDefinite() {
        #expect(SkillDecayForecastContent.warning == "Drops a level within 48 hours unless you practise")
        #expect(CopyTokeniser.violations(in: SkillDecayForecastContent.warning, bannedWords: ["may", "might", "could"]).isEmpty)
    }
}
