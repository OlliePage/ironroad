import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// Ollie, 29 December 2026: an app that shows only the wins "hides the fact of losing, which is just a true infraction".
@Suite("What the Log says beside last time")
struct ComparisonLineTests {
    private func says(_ comparison: WorkoutComparison?) -> [String] { ComparisonLine.lines(comparison).map(\.besideWords) }
    private func tones(_ comparison: WorkoutComparison) -> [[ComparisonLine.Tone]] { ComparisonLine.lines(comparison).map { $0.parts.map(\.tone) } }

    @Test("Worse is said in the same words and the same place as better")
    func bothWays() {
        let worse = WorkoutComparison(gain: -571, setsBeaten: 4, setsShort: 2, setsDone: 11, setsPlanned: 16,
                                      stopped: StoppedShort(.running, target: .metres(5_000), metres: 3_204, activeSeconds: 1_100))
        #expect(says(worse) == ["571 XP less than last time", "4 sets beat last time, 2 fell short", "11 of 16 sets done", "Stopped at 3.20 of 5 km"])
        #expect(tones(worse) == [[.worse], [.better, .worse], [.worse], [.worse]])
        #expect(says(.init(gain: 1_879, setsBeaten: 1)) == ["1,879 XP more than last time", "1 set beat last time"])
        #expect(tones(.init(gain: 1_879, setsBeaten: 1)) == [[.better], [.better]])
    }

    @Test("The nought stays where every set fell short, and with none before it nothing is said")
    func noughtAndNothing() {
        #expect(says(.init(gain: 0, setsShort: 6)) == ["As much XP as last time", "0 sets beat last time, 6 fell short"])
        #expect(tones(.init(gain: 0, setsShort: 6)) == [[.same], [.same, .worse]])
        #expect(says(nil).isEmpty && says(WorkoutComparison()).isEmpty)
    }

    @Test("The workout's own page says which day last time was")
    func theDay() throws {
        let now = Date(timeIntervalSince1970: 1_798_394_400)
        let line = try #require(ComparisonLine.lines(.init(gain: -571, lastEndedAt: now.addingTimeInterval(-7 * 86_400)), now: now).first)
        #expect(line.besideWords.hasPrefix("571 XP less than last time, ") && line.besideWords.contains("20"))
    }

    @Test("A set that fell short has both figures, and what was left out its count")
    func figures() {
        func set(_ kilograms: Double?, _ repetitions: Int?, seconds: Double? = nil) -> LoggedSet {
            LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: repetitions, durationSeconds: seconds)
        }
        func was(_ kind: LiftEntryKind, _ now: LoggedSet, _ last: LoggedSet) -> String {
            WorkoutLogCopy.was(.init(exerciseIndex: 0, title: "Bench Press", number: 1, kind: kind, now: now, last: last))
        }
        #expect(was(.weighted, set(80, 6), set(82.5, 8)) == "80 kg × 6, was 82.5 kg × 8")
        #expect(was(.bodyweight, set(nil, 7), set(nil, 9)) == "7 reps, was 9 reps")
        #expect(was(.timed, set(nil, nil, seconds: 40), set(nil, nil, seconds: 45)) == "40 s, was 45 s")
        func left(_ done: Int, _ planned: Int) -> String { WorkoutLogCopy.leftOut(.init(templateID: "a", title: "Leg Curl", done: done, planned: planned)) }
        #expect([left(2, 4), left(0, 3), left(0, 1)] == ["2 of 4 sets", "All 3 sets", "1 set"])
        #expect(WorkoutLogCopy.shortfall(short: 2, left: 1) == "2 sets fell short, 1 set left out")
        #expect(WorkoutLogCopy.shortfall(short: 0, left: 3) == "3 sets left out" && WorkoutLogCopy.shortfall(short: 1, left: 0) == "1 set fell short")
        #expect(WorkoutLogCopy.setName(3) == "Set 3" && WorkoutLogCopy.liftsOnLastTime(-571) == "XP, lifts 571 less than last time")
    }
}
