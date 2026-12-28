import Foundation
import IronroadCore
import Testing

@Suite("What the notices about fading say")
struct FadingNoticeCopyTests {
    /// Sunday 27 December 2026, 18:00 in London.
    private let sunday = Date(timeIntervalSince1970: 1_798_394_400)
    private func drop(_ skill: Skill, _ level: Int, inDays days: Double) -> FadingNoticeCopy.Drop {
        .init(skill: skill, level: level, date: sunday.addingTimeInterval(days * 86_400))
    }
    private func workout(_ title: String, _ skills: [Skill]) -> HoldingWorkout {
        HoldingWorkout(id: "routine:\(title)", title: title, skills: skills, lastDoneAt: nil)
    }

    @Test("The weekly warning names the soonest drop, its day and the workouts that hold what is going")
    func warning() throws {
        let words = try #require(FadingNoticeCopy.warning(
            drops: [drop(.endurance, 41, inDays: 2.1), drop(.back, 58, inDays: 2)],
            workouts: [workout("Push A", [.chest]), workout("A run", [.endurance]), workout("Pull B", [.back, .biceps])], now: sunday))
        #expect(words.title == "Back drops to 58 on Tuesday")
        #expect(words.body == "\(Skill.endurance.displayName) drops too. Pull B holds Back. A run holds \(Skill.endurance.displayName).")
    }

    @Test("One workout that holds everything says so once, and tomorrow is named as tomorrow")
    func oneWorkoutHoldsAll() throws {
        let words = try #require(FadingNoticeCopy.warning(drops: [drop(.back, 58, inDays: 1), drop(.biceps, 30, inDays: 2)],
                                                          workouts: [workout("Pull B", [.back, .biceps])], now: sunday))
        #expect(words == .init(title: "Back drops to 58 tomorrow", body: "Biceps drops too. Pull B holds both."))
    }

    @Test("With no workout of the player's that helps, it still says what to do")
    func noWorkout() throws {
        let words = try #require(FadingNoticeCopy.warning(drops: [drop(.back, 58, inDays: 1), drop(.biceps, 30, inDays: 2)],
                                                          workouts: [workout("Legs", [.quads])], now: sunday))
        #expect(words.body == "Biceps drops too. Practise them to hold them.")
        #expect(FadingNoticeCopy.warning(drops: [], workouts: [], now: sunday) == nil)
    }

    @Test("Many drops stay short enough for a Lock Screen")
    func manyDrops() throws {
        let drops = Skill.allCases.enumerated().map { drop($1, 40, inDays: 1 + Double($0) / 100) }
        let words = try #require(FadingNoticeCopy.warning(drops: drops, workouts: [workout("Everything", Skill.allCases)], now: sunday))
        #expect(words.body.hasSuffix("and \(Skill.allCases.count - 3) more drop too. Everything holds them all."))
        #expect(words.body.count < 120)
    }

    private let left = [StillFadingSkill(skill: .quads, levelsLost: 1), StillFadingSkill(skill: .calves, levelsLost: 0)]

    @Test("A workout that wins a level back leads with it, and one that only holds says how many it saved")
    func saved() throws {
        let back = SavedSkill(skill: .chest, levelBefore: 54, levelAfter: 56, bestLevel: 56)
        let held = SavedSkill(skill: .triceps, levelBefore: 40, levelAfter: 41, bestLevel: 44)
        #expect(FadingNoticeCopy.saved(.init(saved: [back, held], stillFading: left), workoutTitle: "Push A")
            == .init(title: "Chest is back to 56", body: "Push A saved Chest and Triceps. 2 skills are still in atrophy."))
        #expect(FadingNoticeCopy.saved(.init(saved: [held], stillFading: [left[0]]), workoutTitle: "Push A")
            == .init(title: "Triceps is holding", body: "Push A saved Triceps. 1 skill is still in atrophy."))
        #expect(FadingNoticeCopy.saved(.init(saved: [], stillFading: left), workoutTitle: "Push A") == nil)
    }

    @Test("Loot and a new best keep their own words, with the saving after them")
    func kept() {
        let payload = WorkoutSavedPayload(saved: [.init(skill: .chest, levelBefore: 56, levelAfter: 57, bestLevel: 56)], stillFading: [])
        #expect(FadingNoticeCopy.saved(payload, workoutTitle: "Push A", keeping: .init(title: "Loot is ready", body: "A box waits."))
            == .init(title: "Loot is ready", body: "A box waits. Push A saved Chest. Nothing is in atrophy now."))
    }
}
