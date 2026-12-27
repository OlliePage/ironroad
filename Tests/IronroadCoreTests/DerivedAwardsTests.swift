import Foundation
import Testing

@testable import IronroadCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func makeRequest(
    awardID: String = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
    source: String = "healthkit.workout.endurance",
    skill: Skill = .endurance,
    xp: Double = 1_250.5,
    occurredAt: Date = now.addingTimeInterval(-60),
    formulaVersion: Int = 1
) -> DerivedAwardRequest {
    DerivedAwardRequest(
        awardID: awardID, source: source, skill: skill, xp: xp,
        occurredAt: occurredAt, formulaVersion: formulaVersion
    )
}

@Suite("Derived awards")
struct DerivedAwardsTests {

    @Test("The registry holds exactly the four HealthKit sources, each feeding one skill")
    func registryShape() {
        let all = DerivedAwardSources.all
        #expect(Set(all.map(\.id)) == Set([
            "healthkit.workout.endurance",
            "healthkit.workout.conditioning",
            "healthkit.mindful-minutes",
            "healthkit.flexibility"
        ]))
        #expect(DerivedAwardSources.source(id: "healthkit.workout.endurance")?.skills == [.endurance])
        #expect(DerivedAwardSources.source(id: "healthkit.workout.conditioning")?.skills == [.conditioning])
        #expect(DerivedAwardSources.source(id: "healthkit.mindful-minutes")?.skills == [.prayer])
        #expect(DerivedAwardSources.source(id: "healthkit.flexibility")?.skills == [.flexibility])
        #expect(DerivedAwardSources.source(id: "healthkit.rowing") == nil)

        // No source feeds a lifting skill.
        for source in all {
            #expect(source.skills.allSatisfy { !$0.isLifting })
        }
    }

    @Test("Every source title is clear of the fight's banned-vocabulary word list")
    func titlesPassCopyPolicy() {
        for source in DerivedAwardSources.all {
            let violations = FightSurfaceStyle.violations(in: source.title)
            #expect(violations.isEmpty, "\(source.id): \"\(source.title)\" contains \(violations)")
        }
    }

    @Test("sessionTitle returns the source's own title")
    func sessionTitleMirrorsSource() {
        for source in DerivedAwardSources.all {
            #expect(DerivedAwards.sessionTitle(for: source) == source.title)
        }
    }

    @Test("validate accepts the wire example and returns its resolved source")
    func validateAcceptsTheExample() throws {
        let request = DerivedAwardRequest(
            awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            source: "healthkit.workout.endurance",
            skill: .endurance,
            xp: 1_250.5,
            occurredAt: Date(timeIntervalSince1970: 1_788_590_400), // 2026-09-05T06:40:00Z
            formulaVersion: 1
        )
        let source = try DerivedAwards.validate(request, now: now)
        #expect(source.id == "healthkit.workout.endurance")
    }

    @Test("A malformed awardID is rejected: wrong prefix")
    func rejectsWrongPrefix() {
        let request = makeRequest(awardID: "hevy-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2")
        #expect(throws: DerivedAwardValidationError.malformedAwardID) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("A malformed awardID is rejected: uppercase UUID")
    func rejectsUppercaseUUID() {
        let request = makeRequest(awardID: "derived-8F2B41C0-7E9D-4A65-83BA-1E7C9D05F3A2")
        #expect(throws: DerivedAwardValidationError.malformedAwardID) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("The clean awardID passes validation")
    func cleanAwardIDPasses() throws {
        let request = makeRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2")
        _ = try DerivedAwards.validate(request, now: now)
    }

    // Under Foundation's ICU regex engine, an unanchored-at-the-end `$`
    // matches immediately before a trailing line terminator, so
    // `"derived-<uuid>\n"` would satisfy a `^…$` pattern while being a
    // different string from the clean id. `\A…\z` plus the "the match spans
    // the whole string" guard must reject all four line-terminator forms.
    @Test(
        "A trailing line terminator after an otherwise-clean awardID is rejected",
        arguments: ["\n", "\r\n", "\u{2028}", "\u{0085}"]
    )
    func rejectsTrailingLineTerminator(terminator: String) {
        let request = makeRequest(
            awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2" + terminator
        )
        #expect(throws: DerivedAwardValidationError.malformedAwardID) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("An unknown source is rejected")
    func rejectsUnknownSource() {
        let request = makeRequest(source: "healthkit.rowing")
        #expect(throws: DerivedAwardValidationError.unknownSource) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("A skill the source does not feed is rejected")
    func rejectsSkillNotFedBySource() {
        // The mindful-minutes source feeds prayer only.
        let request = makeRequest(source: "healthkit.mindful-minutes", skill: .endurance)
        #expect(throws: DerivedAwardValidationError.skillNotFedBySource) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("A lifting skill is always rejected, regardless of source")
    func rejectsLiftingSkill() {
        let request = makeRequest(skill: .chest)
        #expect(throws: DerivedAwardValidationError.liftingSkill) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("Non-finite xp is rejected")
    func rejectsNonFiniteXP() {
        let request = makeRequest(xp: .nan)
        #expect(throws: DerivedAwardValidationError.invalidXP) {
            try DerivedAwards.validate(request, now: now)
        }
        let infinite = makeRequest(xp: .infinity)
        #expect(throws: DerivedAwardValidationError.invalidXP) {
            try DerivedAwards.validate(infinite, now: now)
        }
    }

    @Test("Negative xp is rejected")
    func rejectsNegativeXP() {
        let request = makeRequest(xp: -1)
        #expect(throws: DerivedAwardValidationError.invalidXP) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("xp above the maximum is rejected")
    func rejectsXPAboveMaximum() {
        let request = makeRequest(xp: DerivedAwardConstants.default.maximumXPPerAward + 1)
        #expect(throws: DerivedAwardValidationError.xpAboveMaximum) {
            try DerivedAwards.validate(request, now: now)
        }
        // Exactly at the maximum is fine.
        let atMaximum = makeRequest(xp: DerivedAwardConstants.default.maximumXPPerAward)
        #expect(throws: Never.self) {
            _ = try DerivedAwards.validate(atMaximum, now: now)
        }
    }

    @Test("Six minutes in the future is rejected")
    func rejectsSixMinutesInTheFuture() {
        let request = makeRequest(occurredAt: now.addingTimeInterval(360))
        #expect(throws: DerivedAwardValidationError.occurredInTheFuture) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("Four minutes in the future is accepted")
    func acceptsFourMinutesInTheFuture() throws {
        let request = makeRequest(occurredAt: now.addingTimeInterval(240))
        _ = try DerivedAwards.validate(request, now: now)
    }

    @Test("Exactly maximumFutureSkewSeconds in the future is accepted")
    func acceptsExactlyTheMaximumSkew() throws {
        let request = makeRequest(
            occurredAt: now.addingTimeInterval(
                DerivedAwardConstants.default.maximumFutureSkewSeconds
            )
        )
        _ = try DerivedAwards.validate(request, now: now)
    }

    @Test("A thousandth of a second past maximumFutureSkewSeconds is rejected")
    func rejectsAWholeMillisecondPastTheMaximumSkew() {
        let request = makeRequest(
            occurredAt: now.addingTimeInterval(
                DerivedAwardConstants.default.maximumFutureSkewSeconds + 0.001
            )
        )
        #expect(throws: DerivedAwardValidationError.occurredInTheFuture) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("A very old date is accepted: HealthKit catch-up is the normal case")
    func acceptsAVeryOldDate() throws {
        let request = makeRequest(occurredAt: Date(timeIntervalSince1970: 0))
        _ = try DerivedAwards.validate(request, now: now)
    }

    @Test("Zero xp is accepted")
    func acceptsZeroXP() throws {
        let request = makeRequest(xp: 0)
        _ = try DerivedAwards.validate(request, now: now)
    }

    @Test("formulaVersion 0 is rejected")
    func rejectsFormulaVersionZero() {
        let request = makeRequest(formulaVersion: 0)
        #expect(throws: DerivedAwardValidationError.invalidFormulaVersion) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("A negative formulaVersion is rejected")
    func rejectsNegativeFormulaVersion() {
        let request = makeRequest(formulaVersion: -1)
        #expect(throws: DerivedAwardValidationError.invalidFormulaVersion) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("A mindful award at exactly v5's per-award ceiling (10,200 base) passes")
    func mindfulAwardAtV5CeilingPasses() throws {
        // 136 XP a credited minute × (60 full-rate + 30 half-rate / 2) = 10,200.
        let request = makeRequest(
            source: "healthkit.mindful-minutes", skill: .prayer, xp: 10_200, formulaVersion: 5
        )
        let source = try DerivedAwards.validate(request, now: now)
        #expect(source.id == "healthkit.mindful-minutes")
    }

    @Test("A mindful award one XP above v5's per-award ceiling is refused")
    func mindfulAwardAboveV5CeilingIsRefused() {
        let request = makeRequest(
            source: "healthkit.mindful-minutes", skill: .prayer, xp: 10_201, formulaVersion: 5
        )
        #expect(throws: DerivedAwardValidationError.xpAboveSourceMaximum) {
            try DerivedAwards.validate(request, now: now)
        }
    }

    @Test("The per-source ceiling only applies to mindful-minutes: an endurance award of 10,201 is unaffected")
    func endurance10201IsUnaffected() throws {
        let request = makeRequest(
            source: "healthkit.workout.endurance", skill: .endurance, xp: 10_201, formulaVersion: 5
        )
        let source = try DerivedAwards.validate(request, now: now)
        #expect(source.id == "healthkit.workout.endurance")
    }

    // MARK: - The sitting behind a mindful award

    private func sitting(
        source: String = "healthkit.mindful-minutes", skill: Skill = .prayer,
        startedAt: Date? = now.addingTimeInterval(-1_260), creditedMinutes: Double? = 20, localDay: String? = "2027-01-15"
    ) -> DerivedAwardRequest {
        DerivedAwardRequest(
            awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: source, skill: skill, xp: 1_360,
            occurredAt: now.addingTimeInterval(-60), formulaVersion: 5, startedAt: startedAt,
            creditedMinutes: creditedMinutes, localDay: localDay)
    }

    @Test("A sitting with its start, credited minutes and day passes, asleep for all of it or none")
    func acceptsASitting() throws {
        for request in [sitting(), sitting(creditedMinutes: 0), sitting(creditedMinutes: 20 + 0.9 / 60),
                        sitting(startedAt: now.addingTimeInterval(-60 - 86_400), creditedMinutes: 1_440)] {
            #expect(try DerivedAwards.validate(request, now: now).id == "healthkit.mindful-minutes")
        }
    }

    @Test("The three sitting fields come together or not at all, and only for mindful minutes")
    func refusesHalfASitting() {
        let refused: [(String, DerivedAwardRequest)] = [
            ("only a start", sitting(creditedMinutes: nil, localDay: nil)),
            ("only minutes", sitting(startedAt: nil, localDay: nil)),
            ("only a day", sitting(startedAt: nil, creditedMinutes: nil)),
            ("no start", sitting(startedAt: nil)),
            ("no minutes", sitting(creditedMinutes: nil)),
            ("no day", sitting(localDay: nil)),
            ("a run", sitting(source: "healthkit.workout.endurance", skill: .endurance)),
            ("starts as it ends", sitting(startedAt: now.addingTimeInterval(-60), creditedMinutes: 0)),
            ("starts after it ends", sitting(startedAt: now, creditedMinutes: 0)),
            ("longer than a day", sitting(startedAt: now.addingTimeInterval(-61 - 86_400))),
            ("no real start", sitting(startedAt: Date(timeIntervalSince1970: -.infinity))),
            ("more minutes than it lasted", sitting(creditedMinutes: 20.1)),
            ("fewer than none", sitting(creditedMinutes: -1)),
            ("no real minutes", sitting(creditedMinutes: .nan)),
            ("a day in words", sitting(localDay: "15 January")),
            ("a day and more", sitting(localDay: "2027-01-15\n")),
            ("another script's digits", sitting(localDay: "\u{0662}\u{0660}\u{0662}\u{0667}-01-15"))
        ]
        for (name, request) in refused {
            #expect(throws: DerivedAwardValidationError.invalidSitting, "\(name)") {
                try DerivedAwards.validate(request, now: now)
            }
        }
    }

    @Test("A request without the sitting fields keeps the exact bytes an installed app sends")
    func requestWithoutASittingKeepsItsBytes() throws {
        let request = makeRequest(source: "healthkit.mindful-minutes", skill: .prayer, xp: 1_360, formulaVersion: 5)
        let object = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(request)) as? [String: Any])
        #expect(Set(object.keys) == ["awardID", "source", "skill", "xp", "occurredAt", "formulaVersion"])

        let whole = sitting()
        let sent = try APIJSONCoding.encode(whole)
        #expect(try APIJSONCoding.decode(DerivedAwardRequest.self, from: sent) == whole)
        let keys = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any]).keys
        #expect(Set(keys).subtracting(object.keys) == ["startedAt", "creditedMinutes", "localDay"])
    }

    @Test("isDerivedAwardID recognises the prefix, and only the prefix")
    func isDerivedAwardIDRecognisesThePrefix() {
        #expect(DerivedAwards.isDerivedAwardID("derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"))
        #expect(DerivedAwards.isDerivedAwardID("derived-anything-at-all"))
        #expect(!DerivedAwards.isDerivedAwardID("8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"))
        #expect(!DerivedAwards.isDerivedAwardID(""))
    }

    @Test("The request round-trips through the shared JSON coding")
    func requestRoundTrips() throws {
        let request = makeRequest()
        let data = try APIJSONCoding.encode(request)
        let decoded = try APIJSONCoding.decode(DerivedAwardRequest.self, from: data)
        #expect(decoded == request)
    }

    @Test("The receipt round-trips through the shared JSON coding")
    func receiptRoundTrips() throws {
        let receipt = DerivedAwardReceiptPayload(
            awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            source: "healthkit.workout.endurance",
            skill: .endurance,
            xp: 1_250.5,
            occurredAt: now,
            formulaVersion: 1,
            duplicate: false,
            skillAfter: SkillPayload(
                skill: "endurance", displayName: "Endurance", level: 12,
                earnedXP: 1_250.5, grantedXP: 0, totalXP: 1_250.5,
                xpToNextLevel: 100, progress: 0.5
            )
        )
        let data = try APIJSONCoding.encode(receipt)
        let decoded = try APIJSONCoding.decode(DerivedAwardReceiptPayload.self, from: data)
        #expect(decoded == receipt)
    }

    @Test("A Health award names the session its skills came from")
    func healthAwardKindFollowsTheCreditedSkills() {
        let id = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        #expect(DerivedAwards.healthAwardKind(awardID: id, skills: [.prayer]) == .mindfulSession)
        #expect(DerivedAwards.healthAwardKind(awardID: id, skills: [.flexibility]) == .mobilitySession)
        #expect(DerivedAwards.healthAwardKind(awardID: id, skills: [.endurance]) == .recordedWorkout)
        #expect(DerivedAwards.healthAwardKind(awardID: id, skills: [.conditioning]) == .recordedWorkout)
        // A skill no Health source credits today, as a lifting skill will be
        // once cardio attribution lands, is still a recorded workout.
        #expect(DerivedAwards.healthAwardKind(awardID: id, skills: [.quads]) == .recordedWorkout)
        #expect(DerivedAwards.healthAwardKind(awardID: id, skills: []) == .recordedWorkout)
    }

    @Test("A Hevy workout is not a Health award, whatever it credited")
    func hevyWorkoutHasNoHealthAwardKind() {
        #expect(DerivedAwards.healthAwardKind(awardID: "7f1c2e", skills: [.prayer]) == nil)
    }
}
