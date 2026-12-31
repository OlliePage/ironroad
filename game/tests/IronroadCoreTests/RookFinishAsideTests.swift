import Foundation
import Testing
@testable import IronroadCore

struct RookFinishAsideTests {
    private let end = Date(timeIntervalSince1970: 1_798_394_400)

    private func bench(paid: Bool = false, count: Int = 8) throws -> LiveWorkout {
        let sets = Array(repeating: LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 8), count: 2)
        let bench = TrainExerciseFigures(templateID: "79D0BB3A", title: "Bench press", entryKind: .weighted,
            shares: [.init(skill: Skill.chest.rawValue, share: 1)],
            rollingBest: .init(exerciseID: "79D0BB3A", peak: 80, referenceValue: 80, lastObservation: end - 86_400),
            lastSets: sets)
        let player = TrainPlayerFigures(schemaVersion: 1, scoringVersion: 9, instant: end, bodyMassKilograms: 80,
            energyMultiplier: 1, trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: [])
        let start = TrainStartPayload(schemaVersion: 1, routineID: "a", title: "A",
            exercises: [.init(templateID: bench.templateID, title: bench.title, notes: nil, supersetID: nil,
                              restSeconds: 90, targets: sets)],
            figures: .init(player: player, exercises: [bench]), lastXP: nil)
        var id = UUID().uuid
        id.15 = 0
        var draft = LiveWorkout(start, id: UUID(uuid: id), at: end - 180)
        draft.offerRookMatch()
        if paid {
            let wager = RookWager(id: "b", workoutID: draft.id.uuidString.lowercased(), routineID: "a",
                state: .accepted, winChance: 40, yourStake: 4, rookStake: 9, expiresAt: end + 60,
                sets: [0, 1].map { .init(templateID: bench.templateID, index: $0, lift: nil) },
                receipt: nil, terms: .init(baseline: 100, chance: 40))
            let accepted = draft.bindRookWager(wager)
            #expect(accepted)
        } else {
            draft.acceptRookMatch()
        }
        try draft.log(.repetitions(count), at: end - 30)
        draft.finishedAt = end
        return draft
    }

    @Test func oneRealSetAndFreshWallet() throws {
        let draft = try bench()
        let scorer = try #require(LiveWorkoutScorer(draft.figures))
        let before = try scorer.read(draft, at: end, isFinishing: true).total
        var next = draft
        next.finishedAt = nil
        try next.log(.repetitions(8), at: end)
        let after = try scorer.read(next, at: end, isFinishing: true).total
        let wallet = KineticsWallet(balance: 1, remainderUnits: Kinetics.unitsPerCoin - (try Kinetics.units(forXP: after)))
        let expected = RookFinishAside.possibleXP(Int((after - before).rounded(.toNearestOrEven)))
        #expect(RookFinishAside.review(draft, figures: draft.figures, now: end, wallet: wallet, observedAt: end) == .possibleCoin)
        #expect(RookFinishAside.review(draft, figures: draft.figures, now: end, wallet: wallet, observedAt: end - 130) == expected)
        #expect(RookFinishAside.review(draft, figures: draft.figures, now: end + 180) == nil)
        #expect(draft.setsDone == 1)
        #expect(RookFinishAside.crossesCoin(before: 3_800, after: 4_000, remainder: 0))
        #expect(!RookFinishAside.crossesCoin(before: 4_000, after: 4_300, remainder: 0))
        #expect(!RookFinishAside.crossesCoin(before: 3_800, after: 3_999.999, remainder: 0))
    }

    @Test func neverPredictAnUnsettledWager() throws {
        let paid = try bench(paid: true)
        #expect(paid.rookScore() == nil)
        let remark = try #require(RookFinishAside.review(paid, figures: paid.figures, now: end))
        #expect(remark == .stake(4, until: end + 60))
        #expect(remark.line(at: end + 59) != nil)
        #expect(remark.line(at: end + 60) == nil)
        #expect(RookFinishAside.review(paid, figures: paid.figures, now: end + 61) == nil)
        let missed = try bench(paid: true, count: 6)
        #expect(RookFinishAside.review(missed, figures: missed.figures, now: end) == nil)
    }

    @Test func anotherFinishStaysQuietEvenAfterRestart() throws {
        var voice = RookVoice()
        let id = UUID()
        let first = voice.claimFinishAside(for: id)
        #expect(first)
        var restored = try JSONDecoder().decode(RookVoice.self, from: JSONEncoder().encode(voice))
        let repeated = restored.claimFinishAside(for: id)
        #expect(!repeated)
    }
}
