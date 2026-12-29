import Foundation
import IronroadCore
import Testing

struct LoggedWorkoutTests {
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static let id = "3f2504e0-4f89-41d3-9a0c-0305e82c3301"
    private static let set = LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8)

    private static func submission(
        schemaVersion: Int = 1, id: String = id, startedAt: Date = now.addingTimeInterval(-3_600),
        endedAt: Date = now, routineID: String? = nil, title: String = "Upper", exercises: [LoggedWorkoutSubmission.Exercise]? = nil,
        planID: String? = nil
    ) -> LoggedWorkoutSubmission {
        LoggedWorkoutSubmission(
            schemaVersion: schemaVersion, id: id, routineID: routineID, title: title, startedAt: startedAt, endedAt: endedAt,
            keepBoth: false, exercises: exercises ?? [exercise()], planID: planID)
    }

    private static func exercise(id: String = "BENCH", title: String = "Bench", sets: [LoggedSet] = [set])
        -> LoggedWorkoutSubmission.Exercise {
        .init(templateID: id, title: title, supersetID: nil, sets: sets)
    }

    private static func one(_ set: LoggedSet) -> LoggedWorkoutSubmission { submission(exercises: [exercise(sets: [set])]) }

    private static let refused: [(String, String, LoggedWorkoutSubmission)] = [
        ("an ID in capitals", "id", submission(id: id.uppercased())),
        ("an ID that is not a UUID", "id", submission(id: "ironroad-1")),
        ("a later version", "schemaVersion", submission(schemaVersion: 2)),
        ("no exercises", "exercises", submission(exercises: [])),
        ("an exercise with no ID", "templateID", submission(exercises: [exercise(id: "")])),
        ("an exercise with no sets", "sets", submission(exercises: [exercise(sets: [])])),
        ("41 exercises", "exercises", submission(exercises: Array(repeating: exercise(), count: 41))),
        ("31 sets in one exercise", "sets",
         submission(exercises: [exercise(sets: Array(repeating: set, count: 31))])),
        ("501 sets in all", "sets",
         submission(exercises: Array(repeating: exercise(sets: Array(repeating: set, count: 25)), count: 20)
             + [exercise()])),
        ("a weight below nothing", "weightKilograms", one(.init(kind: "normal", weightKilograms: -1, repetitions: 8))),
        ("a weight over 1,000", "weightKilograms", one(.init(kind: "normal", weightKilograms: 1_000.5, repetitions: 8))),
        ("a weight without end", "weightKilograms", one(.init(kind: "normal", weightKilograms: .infinity, repetitions: 8))),
        ("no repetitions", "repetitions", one(.init(kind: "normal", repetitions: 0))),
        ("1,001 repetitions", "repetitions", one(.init(kind: "normal", repetitions: 1_001))),
        ("no seconds", "durationSeconds", one(.init(kind: "normal", durationSeconds: 0))),
        ("a distance without end", "distanceMetres", one(.init(kind: "normal", distanceMetres: .infinity))),
        ("a distance no day holds", "distanceMetres", one(.init(kind: "normal", durationSeconds: 60, distanceMetres: 1_000_001))),
        ("a time too short to count", "durationSeconds", one(.init(kind: "normal", durationSeconds: 5e-324))),
        ("a title SQLite would cut short", "title", submission(title: "\u{0}Upper")),
        ("an exercise title it would", "title", submission(exercises: [exercise(title: "Bench\u{0}")])),
        ("an exercise ID it would", "templateID", submission(exercises: [exercise(id: "BENCH\u{0}")])),
        ("a routine ID it would", "routineID", submission(routineID: "\u{0}")),
        ("a plan ID with nothing in it", "planID", submission(planID: "")),
        ("a plan ID of 65 bytes", "planID", submission(planID: String(repeating: "p", count: 65))),
        ("a plan ID SQLite would cut short", "planID", submission(planID: "p\u{0}")),
        ("an unknown kind", "kind", one(.init(kind: "myo", repetitions: 8))),
        ("a set with nothing done", "sets", one(.init(kind: "normal", weightKilograms: 80))),
        ("an end before its start", "endedAt",
         submission(startedAt: now, endedAt: now.addingTimeInterval(-1))),
        ("a start still to come", "endedAt",
         submission(startedAt: now.addingTimeInterval(30), endedAt: now.addingTimeInterval(60))),
        ("a second over a day long", "endedAt", submission(startedAt: now.addingTimeInterval(-86_401))),
        ("ended a second over 30 days ago", "endedAt",
         submission(startedAt: now.addingTimeInterval(-2_595_601), endedAt: now.addingTimeInterval(-2_592_001))),
        ("ended 121 seconds from now", "endedAt", submission(endedAt: now.addingTimeInterval(121))),
    ]

    @Test("What cannot be a workout is refused by the name of the field", arguments: refused.indices)
    func refuses(_ index: Int) {
        let (what, field, submission) = Self.refused[index]
        #expect(throws: LoggedWorkoutError.invalid(field), "\(what)") {
            try LoggedWorkouts.validate(submission, now: Self.now)
        }
    }

    @Test("The largest workout allowed passes")
    func allowsTheLimits() throws {
        let heavy = LoggedSet(kind: "dropset", weightKilograms: 1_000, repetitions: 1_000, durationSeconds: 86_400,
                              distanceMetres: 42_195)
        let full = Self.submission(startedAt: Self.now.addingTimeInterval(-86_400),
                                   exercises: Array(repeating: Self.exercise(sets: Array(repeating: heavy, count: 25)), count: 20),
                                   planID: String(repeating: "p", count: 64))
        #expect(try LoggedWorkouts.validate(full, now: Self.now) == full)
    }

    @Test("A phone whose clock is a minute fast finishes now")
    func clamps() throws {
        let sent = Self.submission(endedAt: Self.now.addingTimeInterval(60))
        #expect(try LoggedWorkouts.validate(sent, now: Self.now).endedAt == Self.now)
    }

    @Test("An exercise the server has never heard of is not a reason to refuse the workout")
    func keepsUnknownTemplate() throws {
        let sent = Self.submission(exercises: [Self.exercise(id: "own-abc")])
        #expect(try LoggedWorkouts.validate(sent, now: Self.now) == sent)
    }

    @Test("A workout logged here says so in its ID")
    func workoutIDs() {
        #expect(LoggedWorkouts.workoutID(for: Self.id) == "ironroad-" + Self.id)
        #expect(LoggedWorkouts.isLoggedHere(workoutID: "ironroad-" + Self.id))
        #expect(!LoggedWorkouts.isLoggedHere(workoutID: Self.id))
    }

    @Test("Two that share half the shorter one's time are one workout", arguments: [
        (5, 70, true), (30, 90, true), (40, 100, false), (20, 40, true), (60, 120, false), (30, 30, true),
    ])
    func sameWorkout(start: Double, end: Double, same: Bool) {
        // Minutes after 18:00, against a workout from 18:00 to 19:00.
        func at(_ minutes: Double) -> Date { Self.now.addingTimeInterval(minutes * 60) }
        let evening = DateInterval(start: at(0), end: at(60))
        let other = DateInterval(start: at(start), end: at(end))
        #expect(LoggedWorkouts.sameWorkout(evening, other) == same)
        #expect(LoggedWorkouts.sameWorkout(other, evening) == same)
    }
}
