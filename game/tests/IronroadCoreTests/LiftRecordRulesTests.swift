import Foundation
import Testing
@testable import IronroadCore

private func set(_ kilograms: Double?, _ repetitions: Double?, _ type: String = "normal") -> LiftRecordSet {
    LiftRecordSet(type: type, weightKilograms: kilograms, repetitions: repetitions)
}
private let priorSets = [set(80, 8), set(82.5, 5), set(75, 7)]
private let prior = LiftRecordMarks(group: "chest|bench press", sets: priorSets)!

@Suite("Lift record rules")
struct LiftRecordRulesTests {
    @Test("The marks are the best of each kind, and the most at each weight")
    func marks() {
        #expect(prior.oneRepMaxKilograms == 101.3 && prior.heaviestKilograms == 82.5 && prior.biggestSetKilograms == 640)
        #expect(prior.repetitions == [.init(weightKilograms: 82.5, repetitions: 5), .init(weightKilograms: 80, repetitions: 8),
                                      .init(weightKilograms: 75, repetitions: 7)])
        #expect(LiftRecordMarks(group: "g", sets: [set(100, 5, "warmup"), set(nil, 8), set(0, 8), set(80, nil)]) == nil)
    }

    @Test("What a set beats, in order of importance", arguments: [
        (80.0, 9.0, [.oneRepMax, .mostReps, .biggestSet], [104.0, 9, 720], [101.3, 8, 640]),
        // Fewer than at 80, but more than ever at that weight.
        (82.5, 6, [.mostReps], [6], [5]),
        (85, 3, [.heaviestWeight], [85], [82.5]),
        // 80 × 8 was heavier and as long.
        (75, 8, [], [], []),
        (80, 8, [], [], []),
        // A weight never lifted before has no count to beat.
        (77.5, 9, [.biggestSet], [697.5], [640]),
    ] as [(Double, Double, [LiftRecordKind], [Double], [Double])])
    func beats(kilograms: Double, repetitions: Double, kinds: [LiftRecordKind], figures: [Double], previous: [Double]) {
        let hits = LiftRecordRules.hits(set(kilograms, repetitions), against: prior)
        #expect(hits.map(\.kind) == kinds && hits.map(\.figure) == figures && hits.map(\.previous) == previous)
    }

    @Test("A warm-up wins nothing and moves nothing; failure and drop sets count")
    func warmUps() {
        var marks = prior
        for idle in [set(120, 10, "warmup"), set(1e300, 1e300), set(80, .nan), set(-5, 5)] {
            #expect(LiftRecordRules.hits(idle, against: marks).isEmpty)
            marks.take(idle)
        }
        #expect(marks == prior)
        for kind in ["failure", "dropset"] { #expect(LiftRecordRules.hits(set(80, 9, kind), against: prior).count == 3) }
    }

    @Test("One repetition is the weight itself")
    func oneRep() {
        #expect(LiftRecordRules.oneRepMax(weightKilograms: 100, repetitions: 1) == 100)
        #expect(LiftRecordRules.oneRepMax(weightKilograms: 80, repetitions: 9) == 104)
        #expect(LiftRecordRules.oneRepMax(weightKilograms: 0, repetitions: 5) == nil)
    }

    @Test("The rosette moves to fewer repetitions as the weight goes up", arguments: [
        (77.5, 11), (80, 10), (82.5, 8), (85, 7), (104, 2), (105, 1), (40, nil),
    ] as [(Double, Int?)])
    func rosetteMoves(kilograms: Double, expected: Int?) {
        var marks = prior
        marks.take(set(80, 9))
        #expect(LiftRecordRules.rosetteRepetitions(weightKilograms: kilograms, marks: marks, through: 30) == expected)
    }

    @Test("The record in reach is at most two repetitions past the routine's, never under three, and the nearest one")
    func inReach() {
        var marks = prior
        marks.take(set(80, 9))
        func planned(_ id: String, _ kilograms: Double, _ count: Int) -> LiftRecordRules.PlannedSet {
            .init(templateID: id, title: id, weightKilograms: kilograms, repetitions: count, marks: marks)
        }
        func reach(_ sets: LiftRecordRules.PlannedSet...) -> TrainRecordInReach? { LiftRecordRules.inReach(sets) }
        // The mark is 104: 80 kg takes ten.
        #expect(reach(planned("a", 80, 8)) == .init(templateID: "a", title: "a", weightKilograms: 80, repetitions: 10))
        #expect(reach(planned("a", 80, 7)) == nil)
        // One repetition is a day of its own.
        #expect(reach(planned("a", 105, 1)) == nil)
        #expect(reach(planned("a", 80, 8), planned("b", 80, 9))?.templateID == "b")
        #expect(reach(planned("a", 80, 9), planned("b", 80, 9))?.templateID == "a")
        #expect(reach() == nil)
    }
}

/// Of a dip with a weight on or with help, for a player of 82 kg. Worked out by
/// hand: 10 kg added eight times is (82 + 10) × 38/30 − 82 = 34.5 kg once, and
/// 20 kg of help is (82 − 20) × 38/30 − 82 = 3.5 kg of help once.
@Suite("Lift records beside the body")
struct BodyLiftRecordTests {
    private static func set(_ load: LiftLoadKind, _ kilograms: Double, _ repetitions: Double, _ type: String = "normal") -> LiftRecordSet {
        LiftRecordSet(type: type, weightKilograms: kilograms, repetitions: repetitions, load: load)
    }
    private static let added = LiftRecordMarks(group: "dip", sets: [set(.added, 10, 8)], bodyKilograms: 82)!
    private static let helped = LiftRecordMarks(group: "dip", sets: [set(.assisted, 20, 8)], bodyKilograms: 82)!

    @Test("More added or less help beats what stood, and there is no biggest set", arguments: [
        (.added, 12.5, 7, [.oneRepMax, .heaviestWeight], [34.6, 12.5], [34.5, 10]),
        (.added, 12.5, 6, [.heaviestWeight], [12.5], [10]),
        (.added, 10, 9, [.oneRepMax, .mostReps], [37.6, 9], [34.5, 8]),
        (.added, 10, 8, [], [], []),
        (.assisted, 17.5, 8, [.oneRepMax, .heaviestWeight], [-0.3, -17.5], [-3.5, -20]),
        (.assisted, 17.5, 6, [.heaviestWeight], [-17.5], [-20]),
        (.assisted, 20, 9, [.oneRepMax, .mostReps], [-1.4, 9], [-3.5, 8]),
        // More help than ever, for as many.
        (.assisted, 25, 8, [], [], []),
    ] as [(LiftLoadKind, Double, Double, [LiftRecordKind], [Double], [Double])])
    func beats(load: LiftLoadKind, kilograms: Double, repetitions: Double, kinds: [LiftRecordKind], figures: [Double], previous: [Double]) {
        let hits = LiftRecordRules.hits(Self.set(load, kilograms, repetitions), against: load == .added ? Self.added : Self.helped)
        #expect(hits.map(\.kind) == kinds && hits.map(\.figure) == figures && hits.map(\.previous) == previous)
    }

    @Test("The rosette hangs over seven on both boards, and the record in reach says how the weight is counted")
    func rosette() {
        #expect(LiftRecordRules.rosetteRepetitions(weightKilograms: 12.5, load: .added, marks: Self.added, through: 30) == 7)
        #expect(LiftRecordRules.rosetteRepetitions(weightKilograms: 17.5, load: .assisted, marks: Self.helped, through: 30) == 7)
        #expect(LiftRecordRules.inReach([.init(templateID: "a", title: "a", weightKilograms: 17.5, repetitions: 6, load: .assisted, marks: Self.helped)])
            == .init(templateID: "a", title: "a", weightKilograms: 17.5, repetitions: 7, load: .assisted))
    }

    @Test("A body nobody has weighed has no marks, and marks that were sent are the same marks")
    func marks() throws {
        #expect(LiftRecordMarks(group: "dip", sets: [Self.set(.added, 10, 8)]) == nil)
        #expect(LiftRecordMarks(group: "dip", sets: [Self.set(.load, 10, 8)], bodyKilograms: 82) == nil)
        #expect(Self.helped.oneRepMaxKilograms == -3.5 && Self.helped.heaviestKilograms == -20 && Self.helped.biggestSetKilograms == 0)
        #expect(try JSONDecoder().decode(LiftRecordMarks.self, from: JSONEncoder().encode(Self.helped)) == Self.helped)
    }
}

/// The records of a workout as it goes on: a barbell, then the dumbbells of the
/// same movement, and one lift nobody has marks for.
@Suite("Records while lifting")
struct LiveRecordsTests {
    private let at = Date(timeIntervalSince1970: 1_798_394_400)

    private func workout(bodyMass: Double? = 90, marks: LiftRecordMarks? = prior, kind: LiftEntryKind = .weighted) -> LiveWorkout {
        func exercise(_ id: String, _ marks: LiftRecordMarks?) -> TrainExerciseFigures {
            .init(templateID: id, title: id, entryKind: kind, shares: [], marks: marks.map { TrainRecordMarks(standing: $0) })
        }
        let targets = Array(repeating: LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8), count: 4)
        return LiveWorkout(.init(
            schemaVersion: 1, routineID: "a", title: "A",
            exercises: ["bar", "hand", "new"].map { .init(templateID: $0, title: $0, notes: nil, supersetID: nil, restSeconds: nil, targets: targets) },
            figures: .init(player: .init(schemaVersion: 1, scoringVersion: 9, instant: at, bodyMassKilograms: bodyMass, energyMultiplier: 1,
                                         trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []),
                           exercises: [exercise("bar", marks), exercise("hand", marks), exercise("new", nil)]), lastXP: nil), id: UUID(), at: at)
    }

    /// Logs the set in hand and says what the pill would.
    private func log(_ kilograms: Double, _ count: Int, in workout: inout LiveWorkout) throws -> RecordLine? {
        let row = try #require(workout.current)
        workout.setWeight(kilograms, row)
        try workout.log(.repetitions(count), at: at)
        return workout.announceRecord(row)
    }

    @Test("One line for a set that beats three, and the next is judged against it")
    func oneLinePerSet() throws {
        var workout = workout()
        let first = try #require(workout.current)
        #expect(LiveRecords.rosette(workout, through: 30) == 9)
        #expect(try log(80, 9, in: &workout) == .record(.oneRepMax, figure: 104))
        #expect(LiveRecords(workout).hits(for: first.row).count == 3)
        #expect(LiveRecords.rosette(workout, through: 30) == 10 && LiveRecords.rosette(workout, through: 9) == nil)
        #expect(try log(80, 9, in: &workout) == nil)
        #expect(try log(80, 5, in: &workout) == nil)
    }

    @Test("Taken back and logged again it is not said twice, unless it is better")
    func undoAndAgain() throws {
        var workout = workout()
        let row = try #require(workout.current)
        _ = try log(80, 9, in: &workout)
        workout.undoLast(in: row.block)
        #expect(LiveRecords.rosette(workout, through: 30) == 9)
        // The app may have been closed since.
        workout = try JSONDecoder().decode(LiveWorkout.self, from: JSONEncoder().encode(workout))
        #expect(try log(80, 9, in: &workout) == nil)
        #expect(!LiveRecords(workout).hits(for: row.row).isEmpty)
        workout.undoLast(in: row.block)
        #expect(try log(80, 10, in: &workout) == .record(.oneRepMax, figure: 106.7))
    }

    @Test("Made a warm-up, a set gives its record back, and a warm-up in hand has no rosette")
    func editedDown() throws {
        var workout = workout()
        let row = try #require(workout.current)
        _ = try log(80, 9, in: &workout)
        workout.setKind("warmup", row)
        #expect(LiveRecords(workout).hits(for: row.row).isEmpty)
        #expect(LiveRecords(workout).marks(for: row.block) == prior)
        #expect(try log(80, 9, in: &workout) == .record(.oneRepMax, figure: 104))
        workout.setKind("warmup", try #require(workout.current))
        #expect(LiveRecords.rosette(workout, through: 30) == nil)
    }

    @Test("Two versions of one movement in a workout share their records")
    func sharedMovement() throws {
        var workout = workout()
        _ = try log(80, 9, in: &workout)
        workout.bringForward(workout.blocks[1].id)
        #expect(LiveRecords.rosette(workout, through: 30) == 10)
        #expect(try log(80, 9, in: &workout) == nil)
    }

    @Test("Passing the player's own weight is said once, before the record it is")
    func passesBodyWeight() throws {
        let marks = LiftRecordMarks(group: "g", sets: [set(80, 8)])
        var heavy = workout(bodyMass: 82, marks: marks)
        #expect(try log(82.5, 1, in: &heavy) == .moreThanYouWeigh(kilograms: 82.5))
        #expect(try log(85, 1, in: &heavy) == .record(.heaviestWeight, figure: 85))
        var unknown = workout(bodyMass: nil, marks: marks)
        #expect(try log(82.5, 1, in: &unknown) == .record(.heaviestWeight, figure: 82.5))
    }

    @Test("Less help is said with its help, and a weight added is never against the player's own")
    func besideTheBody() throws {
        func marks(_ kilograms: Double, _ load: LiftLoadKind) -> LiftRecordMarks? {
            LiftRecordMarks(group: "dip", sets: [LiftRecordSet(type: "normal", weightKilograms: kilograms, repetitions: 8, load: load)], bodyKilograms: 82)
        }
        var helped = workout(bodyMass: 82, marks: marks(20, .assisted), kind: .assisted)
        helped.setWeight(17.5, try #require(helped.current))
        #expect(LiveRecords.rosette(helped, through: 30) == 7)
        #expect(try log(17.5, 6, in: &helped) == .record(.heaviestWeight, figure: -17.5, load: .assisted))
        #expect(try log(17.5, 8, in: &helped) == .record(.oneRepMax, figure: -0.3, load: .assisted))
        var added = workout(bodyMass: 82, marks: marks(80, .added), kind: .weightedBodyweight)
        #expect(try log(82.5, 1, in: &added) == .record(.heaviestWeight, figure: 82.5, load: .added))
    }

    @Test("A lift with no marks has no rosette and says nothing")
    func firstTime() throws {
        var workout = workout()
        workout.bringForward(workout.blocks[2].id)
        #expect(LiveRecords.rosette(workout, through: 30) == nil)
        #expect(try log(200, 10, in: &workout) == nil)
    }
}
