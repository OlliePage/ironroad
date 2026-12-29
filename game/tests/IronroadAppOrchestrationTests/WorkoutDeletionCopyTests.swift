import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// A player loses what these lines say and is told nowhere else, so each is held here.
@Suite("Words for deleting one workout")
struct WorkoutDeletionCopyTests {
    private static let london = TimeZone(identifier: "Europe/London")!
    /// 28 December 2026 at noon.
    private static let then = Date(timeIntervalSince1970: 1_798_459_200)

    private func question(_ answer: WorkoutDeletionPayload, days: Double = 1) -> WorkoutDeletionCopy.Question {
        WorkoutDeletionCopy.question(answer, now: Self.then.addingTimeInterval(days * 86_400), timeZone: Self.london)
    }

    @Test("Every loss is named with its figure, the XP first, and then that it is for good")
    func everything() {
        let said = question(WorkoutDeletionPayload(
            workoutID: "w", title: "Push A", endedAt: Self.then, xpBefore: 100_000, xpAfter: 63_400,
            levels: [.init(skill: "chest", before: 62, after: 61), .init(skill: "triceps", before: 55, after: 54)],
            forgedThousandths: 9_000, balanceThousandths: -4_250,
            items: [.init(itemID: "bread", quantity: 1), .init(itemID: "lamp_lesser", quantity: 2)],
            charges: [.init(itemID: "bread", quantity: 1, thousandths: 250)], pets: ["chest"],
            medals: [.init(medal: .silver, kind: .running, metres: 5_000, nextAt: Self.then.addingTimeInterval(-16 * 86_400)),
                     .init(medal: .gold, kind: .rowing, metres: 2_000, nextAt: nil)],
            records: [.init(title: "Bench Press", kind: .heaviest, kilogramsBefore: 102.5, kilogramsAfter: 100),
                      .init(title: "Squat", kind: .oneRepMax, kilogramsBefore: 120, kilogramsAfter: nil)],
            achievements: 3, rank: .init(before: "Packbearer", after: "Dustfoot"), scrollsLost: 1, scrollsReopened: 2,
            energySpent: 14, copies: [.hevy, .health], stamp: "s"))
        let bread = ItemCatalog.name(of: "bread"), lamp = ItemCatalog.name(of: "lamp_lesser")
        #expect(said.title == "Delete Push A, 28 December?")
        #expect(said.xp == "\u{2212}36,600 XP")
        #expect(said.lines == [
            "Chest falls from 62 to 61. Triceps falls from 55 to 54.",
            "\u{2212}9 Kinetics.",
            "\(bread) is no longer in your bag. Its price goes instead: 0.25 Kinetics.",
            "You will be 4.25 Kinetics short.",
            "Out of your bag: \(bread), 2 × \(lamp).",
            "Your Chest pet leaves.",
            "Silver over 5 km goes to your run of 12 December.",
            "Gold over 2,000 m goes, and nobody holds it.",
            "Your heaviest Bench Press falls from 102.5 kg to 100 kg.",
            "Your one-rep max for Squat, 120 kg, goes.",
            "You lose 3 achievements, and fall back to Dustfoot.",
            "You lose 1 clue scroll.",
            "2 clue scrolls it solved are open again.",
            "The 14 Energy it cost stays spent.",
            "Hevy keeps its own copy. Delete it there too.",
            "Apple Health keeps its own copy. Delete it there too.",
            "It can't be undone.",
        ])
    }

    @Test("One that gave nothing says so, and names the year when it was another")
    func nothing() {
        let said = question(WorkoutDeletionPayload(workoutID: "w", title: "Stretch", endedAt: Self.then, xpBefore: 100, xpAfter: 100.2,
                                                   balanceThousandths: -3_000, stamp: "s"), days: 10)
        #expect(said.title == "Delete Stretch, 28 December 2026?" && said.xp == "No XP goes with it.")
        #expect(said.lines == ["It can't be undone."], "a purse that was short before is no loss of this one")
    }

    @Test("A rank can fall by itself, to no rank as well, and a level that rises says so")
    func ranks() {
        func lines(_ achievements: Int, _ rank: WorkoutDeletionPayload.Rank?, levels: [PlayerDataDeletionPayload.Level] = []) -> [String] {
            Array(question(WorkoutDeletionPayload(workoutID: "w", title: "Run", endedAt: Self.then, xpBefore: 2, xpAfter: 1, levels: levels,
                                                  achievements: achievements, rank: rank, stamp: "s")).lines.dropLast())
        }
        #expect(lines(1, nil) == ["You lose 1 achievement."])
        #expect(lines(2, .init(before: "Dustfoot", after: nil)) == ["You lose 2 achievements, and fall back to no rank."])
        #expect(lines(0, .init(before: "Packbearer", after: "Dustfoot")) == ["You fall back to Dustfoot."])
        #expect(lines(0, nil, levels: [.init(skill: "chest", before: 3, after: 4)]) == ["Chest rises from 3 to 4."])
    }

    @Test("Those the Log only hid are counted, dated and named as already lost")
    func hidden() {
        let many = HiddenWorkoutsPayload(count: 3, firstAt: Self.then.addingTimeInterval(-86_400), lastAt: Self.then, stamp: "s")
        let one = HiddenWorkoutsPayload(count: 1, firstAt: Self.then, lastAt: Self.then, stamp: "s")
        #expect(WorkoutDeletionCopy.hidden(many, timeZone: Self.london)
            == "3 workouts you deleted are still kept, from 27 December 2026 to 28 December 2026.")
        #expect(WorkoutDeletionCopy.hidden(one, timeZone: Self.london) == "1 workout you deleted is still kept, of 28 December 2026.")
        #expect(WorkoutDeletionCopy.openHidden(many) == "Delete 3 workouts for good" && WorkoutDeletionCopy.confirmHidden(one) == "Delete 1 workout")
        #expect(WorkoutDeletionCopy.keepHidden(many) == "Keep them" && WorkoutDeletionCopy.keepHidden(one) == "Keep it")
        #expect(WorkoutDeletionCopy.questionHidden(many, timeZone: Self.london).last == WorkoutDeletionCopy.forGood)
        #expect(WorkoutDeletionCopy.doneHidden(many) == "Deleted 3 workouts.")
    }
}
