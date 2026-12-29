import Foundation
import IronroadCore
import Testing

@Suite("One final-level notification per raised skill")
struct LevelUpNotificationContentTests {
    private static let eventID = "evt_0123456789abcdef0123456789abcdef"

    @Test("A large jump and another raised skill produce distinct notices, then Fitness from a complete snapshot only", arguments: [1, 2])
    func canonicalNotices(_ schema: Int) throws {
        let outcome = try fixture(schema: schema)
        let original = try APIJSONCoding.encode(outcome)
        let notices = try LevelUpNotificationContent.notices(for: outcome)
        // The schema-2 snapshot lifts the weighted Power level from 6 to 8
        // (Chest 30, Back 8 and Forearms 99 beside level-1 lifting skills); a
        // schema-1 receipt has no snapshot, so it has no Fitness notice.
        let subjects: [LevelUpSubject] = schema == 2
            ? [.skill(.chest), .skill(.triceps), .fitness] : [.skill(.chest), .skill(.triceps)]
        #expect(notices.map(\.subject) == subjects)
        #expect(notices.map(\.eventID) == subjects.map { _ in Self.eventID })
        #expect(notices.map(\.notificationID) == subjects.map { Self.eventID + ".level." + $0.rawValue })
        #expect(notices.map(\.finalLevel) == (schema == 2 ? [30, 2, 8] : [30, 2]))
        #expect(notices.allSatisfy { $0.title == "Congratulations!" })
        #expect(notices.map(\.body) == (schema == 2
            ? ["Your Chest level is now 30.", "Your Triceps level is now 2.", "Your Power level is now 8."]
            : ["Your Chest level is now 30.", "Your Triceps level is now 2."]))
        let expectedFitness: WorkoutOutcomeFitnessLevelChange? = schema == 2 ? .init(before: 6, after: 8) : nil
        #expect(outcome.progression?.fitnessLevelChange == expectedFitness)
        #expect(outcome.progression?.fitnessLevelIncrease == outcome.progression?.fitnessLevelChange)
        #expect(try LevelUpNotificationContent.notices(for: outcome) == notices)
        #expect(try APIJSONCoding.encode(outcome) == original)
    }

    @Test("Power is judged by its own best, whatever the skills that rose with it had been")
    func regainedPower() throws {
        func power(best: Int, chest: Int) throws -> String {
            let notice = try #require(try LevelUpNotificationContent.notices(
                for: fixture(schema: 2, bests: [.chest: chest, .triceps: 2], power: best)).last)
            #expect(notice.subject == .fitness && notice.isRegained == (best >= 8))
            return "\(notice.title) \(notice.body)"
        }
        // Chest is higher than it ever was, and Power is not.
        #expect(try power(best: 9, chest: 29) == "Back to level 8 Your Power level was 9 at its best.")
        #expect(try power(best: 8, chest: 29) == "Back to level 8 Your Power level is at its best again.")
        // Both skills only climbed back, and never stood so high together.
        #expect(try power(best: 7, chest: 72) == "Congratulations! Your Power level is now 8.")
    }

    @Test("Beside a level lost, one held before says Back to it and a new one congratulates, paid by the workout or not")
    func mixed() throws {
        func words(awarded: Set<Skill>) throws -> [String] {
            let outcome = try fixture(schema: 2, bests: [.chest: 72, .triceps: 1], power: 8, awarded: awarded)
            #expect(outcome.progression?.levelFalls.map(\.skill) == [.back] && outcome.skillAwards.count == awarded.count)
            return try LevelUpNotificationContent.notices(for: outcome).map { "\($0.title) \($0.body)" }
        }
        let expected = ["Back to level 30 Your Chest level was 72 at its best.", "Congratulations! Your Triceps level is now 2.",
                        "Back to level 8 Your Power level is at its best again."]
        #expect(try words(awarded: [.chest, .triceps]) == expected)
        // Fading undone raises a skill that the workout paid nothing.
        #expect(try words(awarded: [.triceps]) == expected)
    }

    @Test("The list of notices congratulates nobody who lost a level, or only climbed back")
    func heading() throws {
        #expect(try LevelUpNotificationContent.heading(for: fixture(schema: 1)) == "Congratulations!")
        for outcome in try [fixture(schema: 1, bests: [.chest: 72, .triceps: 2]), fixture(schema: 2)] {
            #expect(LevelUpNotificationContent.heading(for: outcome) == outcome.presentation.title)
        }
        #expect(try fixture(schema: 2).presentation.title == "Levels up and down")
    }

    /// A receipt from before Power's best was kept says what it said then.
    @Test("A level held before says Back to it, and Power does too when nothing new was reached")
    func regained() throws {
        func words(chest: Int, triceps: Int) throws -> [String] {
            let notices = try LevelUpNotificationContent.notices(for: fixture(schema: 2, bests: [.chest: chest, .triceps: triceps]))
            #expect(notices.map(\.isRegained) == notices.map { $0.title != "Congratulations!" })
            return notices.map { "\($0.title) \($0.body)" }
        }
        #expect(try words(chest: 72, triceps: 2) == ["Back to level 30 Your Chest level was 72 at its best.",
            "Back to level 2 Your Triceps level is at its best again.", "Back to level 8 Your Power level is 8 again."])
        // Past its old best is new, however little of the climb was.
        #expect(try words(chest: 29, triceps: 2) == ["Congratulations! Your Chest level is now 30.",
            "Back to level 2 Your Triceps level is at its best again.", "Congratulations! Your Power level is now 8."])
    }

    @Test("The Fitness notice uses the shared copy, its own identity and the Fitness art")
    func fitnessNotice() throws {
        let notice = try LevelUpNotificationContent.make(eventID: Self.eventID, subject: .fitness, finalLevel: 12)
        #expect(notice.title == "Congratulations!")
        #expect(notice.body == "Your Power level is now 12.")
        #expect(notice.notificationID == Self.eventID + ".level.fitness")
        #expect(notice.subject.iconToken == .fitness)
        #expect(try WorkoutOutcomeIconToken(rawValue: "fitness") == .fitness)
        #expect(throws: WorkoutOutcomeContentError.self) { try WorkoutOutcomeIconToken(rawValue: "skill.fitness") }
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
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixtureEventID = "evt_00000000000000000000000000000002"
        for (suffix, bundle) in [("", "uk.co.ollie.ironroad"), ("-watch", "uk.co.ollie.ironroad.watch")] {
            var notices: [LevelUpNotificationPreview] = []
            for (filename, skill, level) in [("chest-level-30", Skill.chest, 30), ("triceps-level-2", Skill.triceps, 2)] {
                let url = root.appendingPathComponent("app/sources/Fixtures/Notifications/\(filename)\(suffix).apns")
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

    private func fixture(schema: Int, gains: Bool = true, bests: [Skill: Int] = [:], power: Int? = nil,
                         awarded: Set<Skill> = [.chest, .triceps]) throws -> WorkoutOutcomePayload {
        let finalized = Date(timeIntervalSince1970: 1_000)
        let progression = Skill.allCases.map { skill -> WorkoutOutcomeSkillProgression in
            let before = schema == 2 && skill == .back ? 10 : skill == .forearms ? 99 : 1
            let after = skill == .chest && gains ? 30 : skill == .triceps && gains ? 2
                : schema == 2 && skill == .back ? 8 : before
            return .init(skill: skill, totalXPBefore: Double(LevelCurve.xp(forLevel: before)),
                totalXPAfter: Double(LevelCurve.xp(forLevel: after)), levelBefore: before, levelAfter: after)
        }
        let awards = progression.filter { awarded.contains($0.skill) }.map { row in
            WorkoutOutcomeSkillAward(skill: row.skill,
                xpAwarded: schema == 1 ? row.xpChange : 100,
                totalXPBefore: row.totalXPBefore, totalXPAfter: row.totalXPAfter,
                levelBefore: row.levelBefore, levelAfter: row.levelAfter, bestLevelBefore: bests[row.skill])
        }
        let totalXP = awards.reduce(0) { $0 + $1.xpAwarded }
        var kept = Dictionary(uniqueKeysWithValues: bests.map { (LevelUpSubject.skill($0.key), $0.value) })
        kept[.fitness] = power
        let snapshot: WorkoutOutcomeProgressionSnapshot? = schema == 2 ? .init(asOf: finalized, skills: progression, bests: kept) : nil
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
