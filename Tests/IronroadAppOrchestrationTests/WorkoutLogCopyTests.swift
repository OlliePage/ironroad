import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Workout log copy")
struct WorkoutLogCopyTests {
    private func sets(_ count: Int, _ kind: String = "normal", kilograms: Double? = nil, repetitions: Int? = nil,
                      seconds: Double? = nil, metres: Double? = nil) -> [LoggedSet] {
        Array(repeating: LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions,
                                   durationSeconds: seconds, distanceMetres: metres), count: count)
    }

    @Test("A routine's row counts its working sets and says what the first asks for")
    func plans() {
        let bench = sets(2, "warmup", kilograms: 40, repetitions: 10) + sets(4, kilograms: 80, repetitions: 8)
        #expect(WorkoutLogCopy.plan(bench, kind: .weighted) == "4 sets, 80 kg × 8")
        #expect(WorkoutLogCopy.plan(sets(3, kilograms: 27.5, repetitions: 12), kind: .weighted) == "3 sets, 27.5 kg × 12")
        #expect(WorkoutLogCopy.plan(sets(3, repetitions: 10), kind: .bodyweight) == "3 sets, 10 reps")
        #expect(WorkoutLogCopy.plan(sets(3, kilograms: 10, repetitions: 5), kind: .weightedBodyweight) == "3 sets, +10 kg × 5")
        #expect(WorkoutLogCopy.plan(sets(3, kilograms: 20, repetitions: 8), kind: .assisted) == "3 sets, −20 kg × 8")
        #expect(WorkoutLogCopy.plan(sets(3, seconds: 45), kind: .timed) == "3 sets, 45 s")
        #expect(WorkoutLogCopy.plan(sets(1, metres: 1_200), kind: .distance) == "1 set, 1200 m")
    }

    @Test("A record at the finish says its kind and its figure, and the one in reach its set")
    func records() {
        let kinds = LiftRecordKind.allCases
        #expect(kinds.map { WorkoutLogCopy.finishRecord($0, weightKilograms: 81.25) }
            == ["Best one-rep max", "Best weight", "Most reps at 81.25 kg", "Biggest set"])
        #expect(kinds.map { WorkoutLogCopy.finishRecordNote($0, weightKilograms: 80) }
            == ["best one-rep max", "best weight", "most reps at 80 kg", "biggest set"])
        #expect(zip(kinds, [104.0, 81.25, 9, 1_440]).map { WorkoutLogCopy.finishRecordFigure($0, $1) } == ["104 kg", "81.25 kg", "9 reps", "1,440 kg"])
        #expect(WorkoutLogCopy.records(4) == "4 records")
        #expect(WorkoutLogCopy.recordInReach(.init(templateID: "a", title: "Bench Press", weightKilograms: 82.5, repetitions: 9)) == "82.5 × 9")
    }

    @Test("Beside the body a record says what was added, or what help was left")
    func recordsBesideTheBody() {
        #expect(WorkoutLogCopy.recordName(.record(.heaviestWeight, figure: 12.5, load: .added)) == "Most added")
        #expect(WorkoutLogCopy.recordFigure(.record(.heaviestWeight, figure: 12.5, load: .added)) == "+12.5 kg")
        #expect(WorkoutLogCopy.recordName(.record(.heaviestWeight, figure: -17.5, load: .assisted)) == "Least help")
        #expect(WorkoutLogCopy.recordFigure(.record(.heaviestWeight, figure: -17.5, load: .assisted)) == "\u{2212}17.5 kg")
        #expect(WorkoutLogCopy.recordFigure(.record(.oneRepMax, figure: 0, load: .assisted)) == "0 kg")
        #expect(WorkoutLogCopy.finishRecord(.mostReps, weightKilograms: 20, load: .assisted) == "Most reps at \u{2212}20 kg")
        #expect(WorkoutLogCopy.recordInReach(.init(templateID: "a", title: "Dip", weightKilograms: 12.5, repetitions: 7, load: .added)) == "+12.5 × 7")
    }

    @Test("A rest says the player's own past in one short sentence, with no exercise's name")
    func ownPast() {
        let set = LoggedSet(kind: "normal", weightKilograms: 62.5, repetitions: 8)
        #expect(WorkoutLogCopy.history(.yearAgo(set, isToday: true)) == "A year ago today your best here was 62.5 kg × 8.")
        #expect(WorkoutLogCopy.history(.yearAgo(set, isToday: false)) == "A year ago this week your best here was 62.5 kg × 8.")
        #expect(WorkoutLogCopy.history(.longGap(days: 43)) == "It is 43 days since you last did this.")
        #expect(WorkoutLogCopy.history(.lastTime(set)) == "Last time your best here was 62.5 kg × 8.")
    }

    @Test("What the routine leaves out is not made up")
    func gaps() {
        #expect(WorkoutLogCopy.plan(sets(4), kind: .weighted) == "4 sets")
        #expect(WorkoutLogCopy.plan(sets(3, repetitions: 8), kind: .weighted) == "3 sets, 8 reps")
        #expect(WorkoutLogCopy.plan(sets(2, "warmup", repetitions: 8), kind: .weighted) == "2 sets, 8 reps")
        #expect(WorkoutLogCopy.size(sets: 1, minutes: nil) == "1 set")
    }

    @Test("Clocks read as minutes and seconds, with the hours once there are any")
    func clocks() {
        #expect(WorkoutLogCopy.clock(0) == "0:00" && WorkoutLogCopy.clock(-3) == "0:00")
        #expect(WorkoutLogCopy.clock(96) == "1:36" && WorkoutLogCopy.clock(1_450.9) == "24:10")
        #expect(WorkoutLogCopy.clock(3_600) == "1:00:00" && WorkoutLogCopy.clock(7_509) == "2:05:09")
    }
}
