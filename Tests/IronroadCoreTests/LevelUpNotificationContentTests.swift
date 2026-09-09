import Foundation
import IronroadCore
import Testing

@Suite("One final-level notification per raised skill")
struct LevelUpNotificationContentTests {
    private static let eventID = "evt_0123456789abcdef0123456789abcdef"

    @Test("A large jump and another raised skill produce two distinct notices, not threshold spam", arguments: [1, 2])
    func canonicalNotices(_ schema: Int) throws {
        let outcome = try fixture(schema: schema)
        let original = try APIJSONCoding.encode(outcome)
        let notices = try LevelUpNotificationContent.notices(for: outcome)
        #expect(notices.count == 2)
        #expect(notices.map(\.eventID) == [Self.eventID, Self.eventID])
        #expect(notices.map(\.notificationID) == [Self.eventID + ".level.chest", Self.eventID + ".level.triceps"])
        #expect(notices.map(\.skill) == [.chest, .triceps])
        #expect(notices.map(\.finalLevel) == [30, 2])
        #expect(notices.map(\.title) == ["Congratulations!", "Congratulations!"])
        #expect(notices.map(\.body) == ["Your Chest level is now 30.", "Your Triceps level is now 2."])
        #expect(try LevelUpNotificationContent.notices(for: outcome) == notices)
        #expect(try APIJSONCoding.encode(outcome) == original)
    }

    @Test("The shared copy includes only the selected skill and final level", arguments: Skill.allCases)
    func knownSkills(_ skill: Skill) throws {
        let notice = try LevelUpNotificationContent.make(eventID: Self.eventID, skill: skill, finalLevel: 99)
        #expect(notice.title == "Congratulations!")
        #expect(notice.body == "Your \(skill.displayName) level is now 99.")
        #expect(notice.notificationID == Self.eventID + ".level." + skill.rawValue)
        #expect(notice.notificationID.utf8.count <= 64)
        #expect(notice.finalLevel == 99)
    }

    @Test("Invalid parent identity and out-of-range final levels are refused")
    func invalidInputs() {
        for level in [Int.min, 0, 100, Int.max] {
            #expect(throws: WorkoutOutcomeContentError.self) {
                try LevelUpNotificationContent.make(eventID: Self.eventID, skill: .chest, finalLevel: level)
            }
        }
        #expect(throws: WorkoutOutcomeContentError.self) {
            try LevelUpNotificationContent.make(eventID: "evt_invalid", skill: .chest, finalLevel: 30)
        }
    }

    @Test("No increase or an already capped skill emits no notice")
    func noIncreases() throws {
        #expect(try LevelUpNotificationContent.notices(for: fixture(schema: 2, gains: false)).isEmpty)
    }

    @Test("Committed phone and Watch fixtures represent two notices of one canonical workout")
    func nativeFixturePair() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixtureEventID = "evt_00000000000000000000000000000002"
        for (suffix, bundle) in [("", "uk.co.ollie.ironroad"), ("-watch", "uk.co.ollie.ironroad.watch")] {
            var notices: [LevelUpNotificationPreview] = []
            for (filename, skill, level) in [("chest-level-30", Skill.chest, 30), ("triceps-level-2", Skill.triceps, 2)] {
                let url = root.appendingPathComponent("Apps/Fixtures/Notifications/\(filename)\(suffix).apns")
                let payload = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [AnyHashable: Any])
                let aps = try #require(payload["aps"] as? [String: Any])
                let alert = try #require(aps["alert"] as? [String: String])
                let title = try #require(alert["title"]), body = try #require(alert["body"])
                let category = try #require(aps["category"] as? String)
                let preview = try #require(LevelUpNotificationPreview.parse(userInfo: payload, title: title,
                    body: body, categoryIdentifier: category))
                #expect(preview == (try LevelUpNotificationContent.make(eventID: fixtureEventID, skill: skill, finalLevel: level)))
                #expect(payload["Simulator Target Bundle"] as? String == bundle)
                #expect(aps["mutable-content"] as? Int == (suffix.isEmpty ? 1 : nil))
                notices.append(preview)
            }
            #expect(Set(notices.map(\.notificationID)).count == 2)
            #expect(Set(notices.map(\.eventID)) == [fixtureEventID])
        }
    }

    private func fixture(schema: Int, gains: Bool = true) throws -> WorkoutOutcomePayload {
        let finalized = Date(timeIntervalSince1970: 1_000)
        let progression = Skill.allCases.map { skill -> WorkoutOutcomeSkillProgression in
            let before = schema == 2 && skill == .back ? 10 : skill == .forearms ? 99 : 1
            let after = skill == .chest && gains ? 30 : skill == .triceps && gains ? 2
                : schema == 2 && skill == .back ? 8 : before
            return .init(skill: skill, totalXPBefore: Double(LevelCurve.xp(forLevel: before)),
                totalXPAfter: Double(LevelCurve.xp(forLevel: after)), levelBefore: before, levelAfter: after)
        }
        let awards = progression.filter { $0.skill == .chest || $0.skill == .triceps }.map { row in
            WorkoutOutcomeSkillAward(skill: row.skill,
                xpAwarded: schema == 1 ? row.xpChange : 100,
                totalXPBefore: row.totalXPBefore, totalXPAfter: row.totalXPAfter,
                levelBefore: row.levelBefore, levelAfter: row.levelAfter)
        }
        let totalXP = awards.reduce(0) { $0 + $1.xpAwarded }
        let snapshot: WorkoutOutcomeProgressionSnapshot? = schema == 2 ? .init(asOf: finalized, skills: progression) : nil
        let presentation = try WorkoutOutcomePresenter.make(facts: .init(workoutTitle: "Recorded workout", totalXP: totalXP,
            skillAwards: awards, reward: nil, progression: snapshot), preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV2()).presentation
        return try WorkoutOutcomePayload(schemaVersion: schema, id: Self.eventID, source: .hevy,
            sourceWorkoutID: "one-workout", workoutID: "one-workout", workoutTitle: "Recorded workout",
            occurredAt: finalized, finalizedAt: finalized,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: totalXP, totalLevelBefore: progression.reduce(0) { $0 + $1.levelBefore },
            totalLevelAfter: progression.reduce(0) { $0 + $1.levelAfter }, skillAwards: awards,
            reward: nil, presentation: presentation, seenAt: nil, progression: snapshot).validated()
    }
}
