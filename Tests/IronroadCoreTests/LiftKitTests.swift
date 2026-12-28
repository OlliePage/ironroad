import Foundation
import Testing

@testable import IronroadCore

struct LiftKitTests {
    private func kit(_ title: String, _ mark: String?, _ kind: LiftEntryKind = .weighted, id: String = "custom") -> LiftKit {
        LiftKit.of(templateID: id, title: title, mark: mark, entryKind: kind)
    }

    @Test("The mark decides, then the player's own words, and a run is stretched for")
    func kits() {
        #expect(kit("Front Squat", "BB", id: "5046D0A9") == .barbell)
        #expect(kit("My BARBELL thing", nil) == .barbell)
        #expect(kit("dumbbell something", nil) == .dumbbells)
        // Bars of another weight, or none that is known.
        for mark in ["EZ", "TB", "SM", "MC", "CB", "KB"] { #expect(kit("Barbell Curl", mark) == .clear) }
        #expect(kit("Plank", nil, .timed) == .clear)
        #expect(kit("Suitcase Carry", "DB", .distance) == .stretching)
    }

    /// An ID typed wrongly in `LiftKit` would be missed here.
    @Test("Of the built-in exercises, six stand on one end of the bar and eighteen may use one dumbbell")
    func theTable() {
        let entries = CanonicalLiftMovements.entries
        func all(_ mark: String) -> [CanonicalLiftMovements.Entry] { entries.filter { $0.movement.mark == mark } }
        let oneEnd = all("BB").filter { kit($0.capturedTitle, "BB", id: $0.templateID) == .clear }.map(\.movement.key)
        #expect(Set(oneEnd) == ["landmine-180", "landmine-row", "landmine-squat-and-press", "meadows-rows", "single-arm-landmine-press", "t-bar-row"])
        #expect(entries.count { kit($0.capturedTitle, $0.movement.mark, id: $0.templateID) == .barbell } == 66)
        #expect(entries.count { kit($0.capturedTitle, $0.movement.mark, id: $0.templateID) == .dumbbells } == 67)
        #expect(all("DB").count { LiftKit.isOneDumbbell(templateID: $0.templateID) } == 18)
    }

    @Test("The advice is against what this exercise last had on the bar")
    func nextAdvice() throws {
        let six = Date(timeIntervalSince1970: 1_798_394_400)
        // The sample's titles are its IDs, which is how a player's own exercise is known.
        var workout = TrainSample.workout([.init("my barbell lift", sets: 3, kilograms: 80), .init("run", sets: 1, kind: .distance)])
        let rows = workout.blocks[0].rows.map { LiveWorkout.RowReference(block: workout.blocks[0].id, row: $0.id) }
        #expect(workout.nextAdvice == .eachSide([20, 10]))
        try workout.log(.repetitions(8), at: six)
        #expect(workout.nextAdvice == nil)
        workout.setWeight(82.5, rows[1])
        #expect(workout.nextAdvice == .add(1.25) && workout.nextPlates == [20, 10, 1.25])
        try workout.log(.repetitions(8), at: six + 60)
        workout.setWeight(60, rows[2])
        #expect(workout.nextAdvice == .takeOff(11.25) && workout.nextPlates == [20])
        try workout.log(.repetitions(8), at: six + 120)
        #expect(workout.nextKit == .stretching && workout.nextAdvice == nil && workout.nextPlates.isEmpty)
    }
}
