import Foundation
import Testing

@testable import IronroadCore

@Suite("How a workout stands beside the last one")
struct WorkoutComparisonTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    private static func set(_ kilograms: Double?, _ repetitions: Int?, _ kind: String = "normal") -> LoggedSet {
        LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions)
    }

    private static func lift(_ index: Int, _ sets: [LoggedSet], last: [LoggedSet], _ kind: LiftEntryKind = .weighted) -> WorkoutComparison.Exercise {
        .init(index: index, title: "lift \(index)", kind: kind, sets: sets, last: last)
    }

    @Test("Each set below last time's is named with both figures, by the number it has in the table")
    func worseSets() {
        let bench = Self.lift(0, [Self.set(40, 5, "warmup"), Self.set(80, 8), Self.set(80, 6), Self.set(80, 6, "dropset"), Self.set(85, 8)],
                              last: [Self.set(40, 8, "warmup"), Self.set(80, 8), Self.set(82.5, 8), Self.set(80, 8), Self.set(80, 8)])
        let comparison = WorkoutComparison(exercises: [bench], gain: -571, lastEndedAt: Self.six)
        // The warm-up fell as well, and nobody is held to it.
        #expect(comparison.worse == [
            .init(exerciseIndex: 0, title: "lift 0", number: 2, kind: .weighted, now: Self.set(80, 6), last: Self.set(82.5, 8)),
            .init(exerciseIndex: 0, title: "lift 0", number: nil, kind: .weighted, now: Self.set(80, 6, "dropset"), last: Self.set(80, 8)),
        ])
        #expect(comparison.setsBeaten == 1 && comparison.setsShort == 2 && comparison.gain == -571 && comparison.lastEndedAt == Self.six)
        #expect(comparison.setsDone == nil && comparison.setsPlanned == nil && comparison.leftOut == nil && !comparison.isEmpty)
        #expect(comparison.counts.worse == nil && comparison.counts.setsShort == 2 && comparison.counts.gain == -571)
    }

    private static let everyKind: [(LiftEntryKind, LoggedSet, LoggedSet, Int)] = [
        (.bodyweight, LoggedSet(kind: "normal", repetitions: 7), LoggedSet(kind: "normal", repetitions: 8), 1),
        (.timed, LoggedSet(kind: "normal", durationSeconds: 40), LoggedSet(kind: "normal", durationSeconds: 45), 1),
        (.assisted, set(25, 8), set(20, 8), 1),
        // More weight for fewer repetitions is neither.
        (.weighted, set(85, 6), set(80, 8), 0),
        (.distance, LoggedSet(kind: "normal", durationSeconds: 95, distanceMetres: 300), LoggedSet(kind: "normal", durationSeconds: 95, distanceMetres: 400), 0),
    ]

    @Test("Every kind of lift falls short in its own way, and a run between lifts in none", arguments: everyKind)
    func kinds(kind: LiftEntryKind, now: LoggedSet, last: LoggedSet, short: Int) {
        let comparison = WorkoutComparison(exercises: [Self.lift(0, [now], last: [last], kind)])
        #expect(comparison.setsShort == short && comparison.setsBeaten == 0 && comparison.isEmpty == (short == 0))
    }

    @Test("With none before it nothing is said, and the day of a last one that paid nothing known is not either")
    func nothingToCompare() {
        let first = WorkoutComparison(exercises: [Self.lift(0, [Self.set(80, 8)], last: [])], lastEndedAt: Self.six)
        #expect(first.isEmpty && first.lastEndedAt == nil && first.worse == nil)
    }

    @Test("What was left out is counted with what was done")
    func leftOut() throws {
        let curl = LeftOutLift(templateID: "curl", title: "Leg Curl", done: 0, planned: 3), all = LeftOutLift(templateID: "a", title: "A", done: 3, planned: 3)
        let bench = Self.lift(0, [Self.set(40, 5, "warmup"), Self.set(80, 8), Self.set(80, 8)], last: [])
        let comparison = WorkoutComparison(exercises: [bench], leftOut: [all, curl])
        #expect(comparison.leftOut == [curl] && comparison.setsDone == 2 && comparison.setsPlanned == 5 && curl.sets == 3)
        let sent = try APIJSONCoding.encode(comparison)
        #expect(try APIJSONCoding.decode(WorkoutComparison.self, from: sent) == comparison)
    }

    // MARK: - At the finish

    private func detail(_ comparison: WorkoutComparison?, records: [WorkoutRecordPayload] = []) -> WorkoutDetailPayload {
        let sets = [WorkoutSetPayload(index: 0, type: "normal", weightKilograms: 90, repetitions: 5, distanceMetres: nil,
                                      durationSeconds: nil, rpe: nil, attributions: [], isScored: true, message: nil)]
        var detail = WorkoutDetailPayload(
            id: "ironroad-1", title: "Push A", startedAt: nil, endedAt: Self.six, attributions: [],
            exercises: ["Bench Press", "Overhead Press"].enumerated().map { .init(index: $0.offset, title: $0.element, templateID: "T\($0.offset)", sets: sets) },
            detailsAvailable: true, detailMessage: nil, activities: nil)
        detail.records = records
        detail.comparison = comparison
        return detail
    }

    @Test("The finish lists what fell short under its lift, and names a lift that was never begun")
    func finishList() {
        let worse = WorkoutComparison.WorseSet(exerciseIndex: 1, title: "Overhead Press", number: 1, kind: .weighted, now: Self.set(40, 6), last: Self.set(40, 8))
        let press = LeftOutLift(templateID: "T1", title: "Overhead Press", done: 1, planned: 3), curl = LeftOutLift(templateID: "curl", title: "Leg Curl", done: 0, planned: 3)
        let record = WorkoutRecordPayload(kind: "mostReps", key: "lift", name: "bench", skill: .chest, templateID: "T0", exerciseIndex: 0, setIndex: 0,
                                          weightKilograms: 90, repetitions: 5, figure: 5, previousFigure: 4)
        let short = [FinishRecordGroup(id: 1, name: "Overhead Press", worse: [worse], leftOut: press), .init(id: 2, name: "Leg Curl", leftOut: curl)]
        // The one record has a tile of its own, and nothing that fell short waits for a second.
        let page = detail(.init(setsShort: 1, worse: [worse], leftOut: [press, curl]), records: [record])
        #expect(FinishRecordGroup.list(page) == short && FinishRecordGroup.shortfalls(page) == short)
        #expect(FinishRecordGroup.shortfalls(detail(nil)).isEmpty && FinishRecordGroup.shortfalls(nil).isEmpty)
    }

    // MARK: - What a workout leaves out

    private func at(_ minutes: Double) -> Date { Self.six.addingTimeInterval(minutes * 60) }

    private func left(_ workout: LiveWorkout) -> [String] { workout.leftOut.map { "\($0.templateID) \($0.done)/\($0.planned)" } }

    @Test("Sets not done, sets taken out and exercises taken out are all left out, and a warm-up is not")
    func leftOutOfAWorkout() throws {
        var workout = TrainSample.workout([.init("bench", sets: 3), .init("press", sets: 2), .init("curl", sets: 2), .init("fly", sets: 1)])
        for minute in 0..<2 { try workout.log(.repetitions(8), at: at(Double(minute))) }
        let bench = workout.blocks[0]
        workout.removeSet(.init(block: bench.id, row: bench.rows[2].id))
        try workout.remove(block: workout.blocks[2].id)
        while workout.current != nil { try workout.log(.repetitions(8), at: at(5)) }
        #expect(left(workout) == ["bench 2/3", "curl 0/2"] && workout.setsDone == 5 && workout.setsPlanned == 8)
        let sent = try #require(workout.submission(finishedAt: at(6), keepBoth: false))
        #expect(sent.leftOut == workout.leftOut)
        let kept = try LoggedWorkouts.validate(sent, now: at(6))
        #expect(kept.leftOut == sent.leftOut)
    }

    @Test("All of it done sends nothing about it, and a set more than planned counts only once it is on the page")
    func allDone() throws {
        var workout = TrainSample.workout([.init("bench", sets: 1)])
        try workout.log(.repetitions(8), at: at(0))
        #expect(workout.leftOut.isEmpty && workout.submission(finishedAt: at(1), keepBoth: false)?.leftOut == nil)
        workout.addSet(to: workout.blocks[0].id, id: UUID())
        #expect(left(workout) == ["bench 1/2"])
        try workout.log(.repetitions(8), at: at(2))
        #expect(workout.leftOut.isEmpty)
    }

    @Test("Another exercise done in its place takes the plan over, whole or in part")
    func swapped() throws {
        let other = TrainExerciseListing(id: "row", title: "row", entryKind: .weighted, mainSkills: [.back], last: nil)
        var whole = TrainSample.workout([.init("bench", sets: 3), .init("curl", sets: 1)])
        _ = try whole.swap(block: whole.blocks[0].id, for: other)
        try whole.log(.repetitions(8), at: at(0))
        #expect(left(whole) == ["row 1/3", "curl 0/1"])
        var part = TrainSample.workout([.init("bench", sets: 3), .init("curl", sets: 1)])
        try part.log(.repetitions(8), at: at(0))
        _ = try part.swap(block: part.blocks[0].id, for: other)
        #expect(left(part) == ["row 0/2", "curl 0/1"])
    }

    @Test("A draft from before this was kept goes by the sets on its page")
    func olderDraft() throws {
        var workout = TrainSample.workout([.init("bench", sets: 2)])
        workout.blocks[0].planned = nil
        try workout.log(.repetitions(8), at: at(0))
        #expect(left(workout) == ["bench 1/2"])
    }

    @Test("A server that does not know what was left out gets the same workout without it")
    func olderServer() throws {
        var workout = TrainSample.workout([.init("bench", sets: 2)])
        try workout.log(.repetitions(8), at: at(0))
        let sent = try #require(workout.submission(finishedAt: at(1), keepBoth: true)), body = try APIJSONCoding.encode(sent)
        let plain = try #require(LoggedWorkoutSubmission.withoutLeftOut(body))
        #expect(!String(decoding: plain, as: UTF8.self).contains("leftOut"))
        let read = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: plain)
        #expect(read.id == sent.id && read.exercises == sent.exercises && read.keepBoth && read.leftOut == nil)
        #expect(LoggedWorkoutSubmission.withoutLeftOut(plain) == nil)
    }

    @Test("What cannot have been left out is refused", arguments: [
        LeftOutLift(templateID: "", title: "Curl", done: 0, planned: 3), .init(templateID: "curl", title: "Curl", done: 3, planned: 3),
        .init(templateID: "curl", title: "Curl", done: -1, planned: 3), .init(templateID: "curl", title: "Curl", done: 0, planned: 1_000_000),
    ])
    func impossible(lift: LeftOutLift) {
        let workout = LoggedWorkoutSubmission(
            schemaVersion: 1, id: "3f2504e0-4f89-41d3-9a0c-0305e82c3301", routineID: nil, title: "Upper", startedAt: at(0), endedAt: at(60), keepBoth: false,
            exercises: [.init(templateID: "BENCH", title: "Bench", supersetID: nil, sets: [Self.set(80, 8)])], leftOut: [lift])
        #expect(throws: (any Error).self) { try LoggedWorkouts.validate(workout, now: at(61)) }
    }

    // MARK: - A run that stopped

    private static let runs: [(ActivityType, WorkoutTarget, Double, Double, Bool)] = [
        (.running, .metres(5_000), 3_204, 1_100, true), (.running, .metres(5_000), 5_001, 1_100, false),
        (.running, .metres(5_000), 4_989, 1_100, true), (.running, .metres(5_000), 4_999.999999, 1_100, false),
        (.rowing, .metres(2_000), 1_999, 500, true), (.running, .seconds(1_800), 9_000, 1_799.4, true),
        (.running, .seconds(1_800), 3_000, 1_800.2, false), (.running, WorkoutTarget.none, 100, 60, false),
    ]

    @Test("A run stopped short is held to the metres the player reads", arguments: runs)
    func stopped(activity: ActivityType, target: WorkoutTarget, metres: Double, seconds: Double, isShort: Bool) {
        #expect((StoppedShort(activity, target: target, metres: metres, activeSeconds: seconds) != nil) == isShort)
    }

    @Test("A target goes beside the track, and what is no target is taken for none")
    func targets() throws {
        for target in [WorkoutTarget.metres(5_000), .metres(21_097.5), .seconds(1_800), WorkoutTarget.none] {
            #expect(ActivityTrackSubmission.target(ActivityTrackSubmission.header(target)) == target)
        }
        for words in ["", "5000", "m", "-5 m", "nan m", "inf s", "5000 km", "5000 m now", "1e300 m"] {
            #expect(ActivityTrackSubmission.target(words) == WorkoutTarget.none, "\(words)")
        }
        var track = ActivityTrackSubmission(
            recordID: "health-a", runID: "a", activity: .running, startedAt: at(0), endedAt: at(30), activeSeconds: 1_800, distanceMetres: 5_000,
            isIndoor: false, distanceSource: .gps, metres: [])
        let plain = try APIJSONCoding.encode(track)
        track.target = .metres(5_000)
        #expect(try APIJSONCoding.encode(track) == plain)
    }
}
