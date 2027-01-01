import Foundation
import Testing
@testable import IronroadCore

struct RivalProgressTests {
    private let date = Date(timeIntervalSince1970: 1_798_761_600)
    private let bench = "79D0BB3A"

    private func career(_ seed: UInt64 = 7, weeklyXP: Int = 0, days: Int = 4) -> RivalCareer {
        RivalCareer(seed: seed, daysPerWeek: days, weeklyXP: weeklyXP, levels: [], difficulty: .normal)
    }

    @Test("Only the opening levels cross over, and previews never pay a reward")
    func opening() throws {
        let levels = FriendLevels(levelsBySkill: [.chest: 23, .back: 48, .endurance: 11])
        var one = RivalCareer(seed: 3, daysPerWeek: 3, weeklyXP: 0, levels: levels.skills, difficulty: .normal)
        #expect(one.season.levels == levels)
        #expect(career().season.levels.totalLevel == 15)
        let plan = one.forecast(from: date, days: 42)
        #expect(!plan.isEmpty)
        #expect(one.lastReceipt == nil && one.season.rivalXP == 0 && one.season.equipped.isEmpty)
        let day = try one.advance(playerXP: 0, at: date, equipped: [], sharedLifts: [bench: [.init(kilograms: 25, reps: 8)]])
        let receipt = try #require(one.lastReceipt)
        #expect(receipt.before[.chest] == Double(LevelCurve.xp(forLevel: 23)))
        #expect(receipt.before[.endurance] == Double(LevelCurve.xp(forLevel: 11)))
        #expect(receipt.previous.isEmpty && receipt.worn.isEmpty)
        #expect(day.xp > 0 && day.xp == one.season.rivalXP)
    }

    @Test("A first bench press and a new best pay the player's score, even across a saved checkpoint")
    func sharedWorkout() throws {
        var rook = career()
        var player = Projection.Accumulator(versions: ScoringVersion.registry)
        for (index, kg) in [20.0, 22.5].enumerated() {
            let instant = date.addingTimeInterval(Double(index) * 86_400)
            let sets = Array(repeating: RookLift(kilograms: kg, reps: 8), count: 3)
            let day = try rook.advance(playerXP: 1, at: instant, equipped: [], sharedLifts: [bench: sets], bonusWeekend: true)
            let workout = try #require(day.workout)
            let receipt = try #require(rook.lastReceipt)
            let exercise = LiftingXP.Exercise(id: bench, sets: Array(repeating: .init(
                weightKilograms: kg, repetitions: 8, kind: .normal), count: 3),
                attribution: ExerciseAttributionTable.builtIn.shares(for: bench))
            try player.append(.workout(.init(
                id: "human", occurredAt: instant, scoringVersion: ScoringVersion.withOutfits.id,
                exercises: [exercise], energyMultiplier: 1.1, bodyMassKilograms: 75, deleted: false,
                trainingMultiplier: BonusWeekend.multiplier)))
            #expect(receipt.base == player.lastWorkoutScoringResult?.unmodified.xpBySkill)
            #expect(receipt.after == player.currentTotals.mapValues(\.total))
            #expect(workout.lifts?[bench] == sets)
            let improved = workout.work.contains { $0.hasPrefix("Personal best") }
            #expect(improved == (index == 1))
            let earned = try #require(player.lastWorkoutScoringResult?.unmodified.xpBySkill)
            var rolls = receipt.rewards.rolls.makeIterator()
            let human = SessionRewardDraws.draw(
                baseXPBySkill: earned, occurredAt: instant, clueScrollRules: .default, mixingEnabled: true,
                dropRoll: { rolls.next() ?? 1 }, gearRoll: { receipt.rewards.gearRolls[$0.rawValue] ?? 1 })
            var found = human.equipmentDrops.map { $0.itemID.rawValue }
            found += human.gearRolls.filter { $0.won && ItemCatalog.item($0.itemID)?.slot != nil }.map { $0.itemID.rawValue }
            if let basis = player.lastBaseAward?.outfitFindBasis, let drop = receipt.rewards.outfit?.find(on: basis) {
                found.append(drop.itemID.rawValue)
            }
            #expect(found == workout.found)
            let left = rolls.next()
            #expect(left == nil && human.gearRolls.count == receipt.rewards.gearRolls.count)
            #expect(workout.energyAfter == 100 - RecoveryEnergyCalculator.workoutCost(
                startedAt: instant, endedAt: instant.addingTimeInterval(Double(day.minutes * 60)), rules: .v3))
            let saved = try JSONEncoder().encode(rook)
            rook = try JSONDecoder().decode(RivalCareer.self, from: saved)
            let retry = try rook.advance(playerXP: 1000, at: instant, equipped: ["ironbound_barbell"])
            #expect(retry == day && rook.lastReceipt == receipt)
            #expect(rook.elapsedDays == index + 1 && rook.season.playerXP == index + 1)
        }
    }

    @Test("The plan pays only completed workouts, independently of either player score or weekly target")
    func timeline() throws {
        var quiet = career()
        var busy = career(weeklyXP: 1_500_000)
        let forecast = quiet.forecast(from: date, days: 84)
        var completed = [RivalPlan]()
        for offset in 0..<84 {
            let instant = try #require(SkillWeeklyXP.calendar.date(byAdding: .day, value: offset, to: date))
            let day = try quiet.advance(playerXP: 0, at: instant, equipped: [])
            let other = try busy.advance(playerXP: 9800, at: instant, equipped: [])
            #expect(day == other)
            guard let session = day.workout else {
                #expect(day.minutes == 0 && day.xp == 0)
                continue
            }
            completed.append(.init(date: session.date, title: session.title, activity: session.activity))
            if let activity = session.activity {
                let receipt = try #require(quiet.lastReceipt)
                let seconds = Double(day.minutes * 60)
                let evidence = ActivityEvidence(
                    activity: activity, source: .hevy, activeSeconds: seconds, elapsedSeconds: seconds,
                    distanceMetres: receipt.distanceMetres, averageWatts: receipt.averageWatts,
                    plannedSeconds: receipt.plannedSeconds)
                let player = try ActivityScoring.score(evidence, version: .withOutfits)
                #expect(player.skillShares == receipt.base)
            }
        }
        #expect(completed == forecast)
        #expect(completed.contains { $0.activity == .rowing })
        let levels = quiet.season.levels
        quiet.renew(daysPerWeek: 1, weeklyXP: 0)
        busy.renew(daysPerWeek: 7, weeklyXP: 70_000)
        #expect(quiet.season.levels == levels && quiet.season.rivalXP == 0)
        #expect(quiet.season.previous?.rivalXP == busy.season.previous?.rivalXP)
        #expect(quiet.season.previous?.playerXP != busy.season.previous?.playerXP)
    }

    @Test("Difficulty cannot change a fixed lift's payout or luck. Independent streams can")
    func independentRewards() throws {
        let sets = [bench: Array(repeating: RookLift(kilograms: 40, reps: 8), count: 4)]
        var easy = career()
        easy.difficulty = .easy
        var hard = career()
        hard.difficulty = .hardcore
        let one = try easy.advance(playerXP: 0, at: date, equipped: [], sharedLifts: sets)
        let two = try hard.advance(playerXP: 0, at: date, equipped: [], sharedLifts: sets)
        #expect(one == two && easy.lastReceipt == hard.lastReceipt)
        var other = career(91)
        let three = try other.advance(playerXP: 999, at: date, equipped: [], sharedLifts: sets)
        #expect(one.xp == three.xp)
        #expect(easy.lastReceipt?.rewards.rolls != other.lastReceipt?.rewards.rolls)
        var equipped = career()
        let geared = try equipped.advance(playerXP: 0, at: date, equipped: ["ironbound_barbell"], sharedLifts: sets)
        #expect(geared.xp > one.xp)
        #expect(equipped.lastReceipt?.base == easy.lastReceipt?.base)
        #expect(equipped.lastReceipt?.rewards.gearRolls == easy.lastReceipt?.rewards.gearRolls)
    }
}
