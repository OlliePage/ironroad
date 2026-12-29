import Foundation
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
        #expect(WorkoutLogCopy.plan(sets(1, metres: 1_200), kind: .distance) == "1 set, 1,200 m")
    }

    @Test("A finished workout still here is counted, and what deleting the app would do is said")
    func notSentYet() {
        #expect([1, 2].map(WorkoutLogCopy.notSentYet) == ["1 workout not sent yet", "2 workouts not sent yet"])
        #expect(WorkoutLogCopy.notSentYetNote(1) == "1 workout not sent yet. It goes when there is signal.")
        #expect(WorkoutLogCopy.keepIronroad(2) == "They go when there is signal. Deleting Ironroad before then would lose them.")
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
        let now = Date(timeIntervalSince1970: 1_798_394_400) // 27 December 2026
        func says(_ kind: LiftHistoryFact.Kind, daysAgo: Double = 0, _ kilograms: Double? = nil, _ count: Int? = nil) -> String? {
            WorkoutLogCopy.history(LiftHistoryFact(kind, date: now.addingTimeInterval(-daysAgo * 86_400), weightKilograms: kilograms, repetitions: 8, count: count), now: now)
        }
        #expect(says(.timesDone, nil, 50) == "Today is the 50th day you have logged this.")
        #expect(says(.yearAgo, 62.5, 0) == "A year ago today your best here was 62.5 kg × 8.")
        #expect(says(.yearAgo, 62.5, 3) == "A year ago this week your best here was 62.5 kg × 8.")
        #expect(says(.longGap, nil, 43) == "It is 43 days since you last logged this.")
        #expect(says(.risingRun, nil, 4) == "Before today, your best here had gone up 4 times running.")
        #expect(says(.fallingRun, nil, 3) == "Before today, your best here had gone down 3 times running.")
        #expect(says(.lostSinceFirst, 7.5) == "Last time you lifted 7.5 kg less than when you first logged this.")
        #expect(says(.lastTime, 81.25) == "Last time your best here was 81.25 kg × 8.")
        #expect(says(.bestSet, daysAgo: 26, 90) == "Before today, your best here was 90 kg × 8, on 1 December.")
        #expect(says(.addedSinceFirst, 22.5) == "Before today, you had added 22.5 kg since you first logged this.")
        #expect(says(.firstTime, daysAgo: 365, 40) == "You first logged this on 27 December 2025, with 40 kg × 8.")
        // Never more than was lifted.
        #expect(says(.lifetimeWeight, 104_999) == "Before today, you had lifted 104 tonnes here.")
        // A fact without its figure is not made up.
        #expect(says(.bestSet) == nil && says(.longGap) == nil)
        // What two lines of the strip hold.
        let longest = LiftHistoryFact.Kind.allCases.compactMap { kind in
            WorkoutLogCopy.history(LiftHistoryFact(kind, date: now.addingTimeInterval(-460 * 86_400), weightKilograms: 102.25, repetitions: 12, count: 150), now: now)
        }
        #expect(longest.count == LiftHistoryFact.Kind.allCases.count && longest.allSatisfy { $0.count <= 70 })
    }

    @Test("What the routine leaves out is not made up")
    func gaps() {
        #expect(WorkoutLogCopy.plan(sets(4), kind: .weighted) == "4 sets")
        #expect(WorkoutLogCopy.plan(sets(3, repetitions: 8), kind: .weighted) == "3 sets, 8 reps")
        #expect(WorkoutLogCopy.plan(sets(2, "warmup", repetitions: 8), kind: .weighted) == "2 sets, 8 reps")
        #expect(WorkoutLogCopy.size(sets: 1, minutes: nil) == "1 set")
    }

    @Test("What an update brought is counted, and nothing new says so")
    func updates() {
        #expect(WorkoutLogCopy.update(.init(added: ["a", "b"], updated: 1, newer: 0), problem: false) == "2 added, 1 updated")
        #expect(WorkoutLogCopy.update(.init(added: [], updated: 0, newer: 1), problem: false) == "1 newer in Hevy")
        #expect(WorkoutLogCopy.update(.init(added: ["a"], updated: 2, newer: 3), problem: false) == "1 added, 2 updated, 3 newer in Hevy")
        #expect(WorkoutLogCopy.update(.init(added: [], updated: 0, newer: 0), problem: false) == "Nothing new in Hevy")
        #expect(WorkoutLogCopy.update(nil, problem: true) == "Hevy did not answer. Your routines are as they were.")
        // A server from before the library reads Hevy and does not count.
        #expect(WorkoutLogCopy.update(nil, problem: false) == nil)
    }

    @Test("Hevy's version says beside each exercise how the player's own differs, and never for a weight alone")
    func hevysVersion() {
        func routine(_ exercises: [(id: String, sets: [LoggedSet], rest: Int)]) -> RoutineDocument {
            RoutineDocument(id: "push", title: "Push", createdAt: .distantPast, exercises: exercises.map { exercise in
                .init(templateID: exercise.id, title: exercise.id, restSeconds: exercise.rest, sets: exercise.sets.map { .init(set: $0) })
            })
        }
        func marks(_ hevys: RoutineDocument, _ mine: RoutineDocument) -> [String] {
            WorkoutLogCopy.hevysVersion(hevys, mine: mine).map { "\($0.exercise.templateID): \($0.mark ?? "")" }
        }
        let hevys = routine([("squat", sets(4, kilograms: 100, repetitions: 5), 90), ("row", sets(3, kilograms: 60, repetitions: 8), 90),
                             ("curl", sets(3, repetitions: 12), 60)])
        let mine = routine([("squat", sets(1, "warmup", repetitions: 10) + sets(3, kilograms: 100, repetitions: 5), 90),
                            ("row", sets(3, kilograms: 72.5, repetitions: 8), 90), ("plank", sets(3, seconds: 60), 60)])
        #expect(marks(hevys, mine) == ["squat: yours has 3", "row: ", "curl: not in yours", "plank: Only in yours"])
        // As many sets, and something else in them or after them.
        let again = routine([("squat", sets(4, repetitions: 6), 90), ("row", sets(3, repetitions: 8), 120), ("curl", sets(3, repetitions: 12), 60)])
        #expect(marks(hevys, again) == ["squat: changed", "row: changed", "curl: "])
        // One done twice is matched the first with the first.
        let twice = routine([("row", sets(3, repetitions: 8), 90), ("row", sets(2, repetitions: 8), 90)])
        #expect(marks(twice, routine([("row", sets(3, repetitions: 8), 90)])) == ["row: ", "row: not in yours"])
    }

    @Test("Clocks read as minutes and seconds, with the hours once there are any")
    func clocks() {
        #expect(WorkoutLogCopy.clock(0) == "0:00" && WorkoutLogCopy.clock(-3) == "0:00")
        #expect(WorkoutLogCopy.clock(96) == "1:36" && WorkoutLogCopy.clock(1_450.9) == "24:10")
        #expect(WorkoutLogCopy.clock(3_600) == "1:00:00" && WorkoutLogCopy.clock(7_509) == "2:05:09")
    }
}
