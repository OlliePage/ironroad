import Foundation
import IronroadCore
import Testing

struct SmithWagerTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func session(_ reps: [Int], id: String = "push", weight: Double = 60,
                         extra: Bool = false) -> LoggedWorkoutSubmission {
        let lifts = reps.enumerated().map { index, total in
            var sets = [LoggedSet(kind: "warmup", weightKilograms: 10, repetitions: 10),
                        LoggedSet(kind: "normal", weightKilograms: weight, repetitions: total / 2),
                        LoggedSet(kind: "normal", weightKilograms: weight, repetitions: total - total / 2)]
            if extra { sets.append(LoggedSet(kind: "normal", weightKilograms: weight, repetitions: 20)) }
            return LoggedWorkoutSubmission.Exercise(templateID: String(index), title: "Lift \(index)", supersetID: nil, sets: sets)
        }
        return .init(schemaVersion: 1, id: UUID().uuidString, routineID: id, title: "Push A",
                     startedAt: start, endedAt: start.addingTimeInterval(3600), keepBoth: false, exercises: lifts)
    }

    @Test func firstWorkingSetsAtTheAgreedWeightDecideTheWager() {
        let ordinary = session([20, 20, 30, 30, 20])
        let targets = SmithRules.targets(history: [ordinary, ordinary, session([24, 24, 32, 32, 24])])
        #expect(targets.map(\.target) == [21, 21, 32, 32, 21])
        #expect(SmithRules.required(for: targets) == 3)
        #expect(SmithRules.matched(targets, in: session([21, 21, 32, 30, 20])) == 3)
        #expect(SmithRules.matched(targets, in: session([21, 21, 31, 30, 20], extra: true)) == 2)
        #expect(SmithRules.matched(targets, in: session([22, 22, 32], weight: 55)) == 0)
    }

    @Test func noOfferWithoutComparableSessionsOrWhenMostSessionsAlreadyWin() {
        let a = session([20, 20, 20, 20, 20])
        #expect(SmithRules.targets(history: [a, a, session([20, 20, 20], id: "other")]).isEmpty)
        #expect(SmithRules.targets(history: [a, a, session([20, 20, 20], weight: 55)]).isEmpty)
        let history = [a, a, session([22, 22, 22, 20, 20]), session([20, 20, 22, 22, 22]), session([22, 22, 20, 22, 20])]
        #expect(SmithRules.targets(history: history).isEmpty)
    }

    @Test func aWeekFromAcceptanceAndNoCountdownAfterSettlement() {
        let offer = SmithWager(id: "forge", routineID: "push", routineTitle: "Push A", offeredAt: start,
                               expiresAt: start.addingTimeInterval(7200), state: .offered, silver: SmithArmour.silver,
                               gold: SmithArmour.gold, targets: [], required: 3)
        let acceptedAt = start.addingTimeInterval(3600)
        let wager = offer.resolved(state: .accepted, at: acceptedAt)
        #expect(wager.expiresAt.timeIntervalSince(acceptedAt) == 604800)
        #expect(wager.countdown(at: acceptedAt) == "7d")
        #expect(wager.countdown(at: wager.expiresAt.addingTimeInterval(-5400)) == "2h")
        #expect(wager.countdown(at: wager.expiresAt.addingTimeInterval(-1)) == "1m")
        #expect(wager.countdown(at: wager.expiresAt) == nil)
        #expect(wager.resolved(state: .lost, at: acceptedAt).countdown(at: acceptedAt) == nil)
    }
}
