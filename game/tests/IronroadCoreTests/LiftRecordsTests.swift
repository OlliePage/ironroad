import Foundation
import Testing
@testable import IronroadCore

private let t0 = Date(timeIntervalSince1970: 1_646_611_200) // 7 Mar 2022
private func day(_ n: Int) -> Date { t0.addingTimeInterval(Double(n) * 86_400) }

private let templates: [LiftTemplate] = [
    LiftTemplate(id: "BB", title: "Bench Press (Barbell)", type: "weight_reps", skill: .chest),
    LiftTemplate(id: "DB", title: "Bench Press (Dumbbell)", type: "weight_reps", skill: .chest),
    LiftTemplate(id: "FLY", title: "Chest Fly (Dumbbell)", type: "weight_reps", skill: .chest),
    LiftTemplate(id: "DIP", title: "Chest Dip (Assisted)", type: "bodyweight_assisted_reps", skill: .chest),
    LiftTemplate(id: "RUN", title: "Running", type: "distance_duration", skill: nil),
    LiftTemplate(id: "ROW", title: "Bent Over Row (Barbell)", type: "weight_reps", skill: .back),
]

private func set(_ workout: String, _ d: Int, _ template: String?, _ exercise: Int, _ index: Int,
                 _ type: String = "normal", kg: Double? = 100, reps: Double? = 5) -> LiftObservation {
    LiftObservation(workoutID: workout, endedAt: day(d), exerciseIndex: exercise, setIndex: index,
                    templateID: template, exerciseTitle: "x", setType: type,
                    weightKilograms: kg, repetitions: reps)
}

private let noHistory = LiftHistoryStatusPayload(state: .complete, workoutsCounted: 0, countedFrom: nil)

@Suite("Lift records")
struct LiftRecordsTests {
    @Test("Barbell and dumbbell variants are one lift; warm-ups count toward nothing")
    func groupingAndWarmups() {
        let observations = [
            set("w1", 1, "BB", 0, 0, "warmup", kg: 60, reps: 10),
            set("w1", 1, "BB", 0, 1), set("w1", 1, "BB", 0, 2),
            set("w2", 2, "DB", 0, 0, kg: 40, reps: 8),
            set("w3", 3, "DB", 0, 0, "warmup", kg: 20, reps: 12), // warm-up only: not a session
        ]
        let payload = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations, history: noHistory)
        let bench = payload.lifts.first { $0.key == "bench press" }
        #expect(bench?.sessions == 2)
        #expect(bench?.workingSets == 3)
        #expect(bench?.repetitions == 18)
        #expect(bench?.variants.map(\.mark) == ["BB", "DB"])
        #expect(bench?.firstLoggedAt == day(1))
        let expectedVolume: Double = 100 * 5 * 2 + 40 * 8
        #expect(bench?.lifetimeVolumeKilograms == expectedVolume)
    }

    @Test("Best e1RM is Epley over loaded working sets only; assisted weight is never a best")
    func bestEstimate() {
        let observations = [
            set("w1", 1, "BB", 0, 0, "warmup", kg: 200, reps: 1),
            set("w1", 1, "BB", 0, 1, kg: 100, reps: 5),
            set("w1", 1, "DIP", 1, 0, kg: 30, reps: 8),
        ]
        let payload = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations,
                                             history: noHistory, epleyRepetitionDivisor: 30)
        let bench = payload.lifts.first { $0.key == "bench press" }
        let expectedBestE1RM: Double = 100 * (1 + 5.0 / 30)
        #expect(bench?.bestEstimatedOneRepMaxKilograms == expectedBestE1RM)
        let dip = payload.lifts.first { $0.key == "chest dip" }
        #expect(dip?.sessions == 1)
        #expect(dip?.bestEstimatedOneRepMaxKilograms == nil)
        #expect(dip?.lifetimeVolumeKilograms == 0)
    }

    @Test("Every version of a movement has the same marks, one never done included, and only a complete history gives any")
    func marks() throws {
        let observations = [set("w1", 1, "BB", 0, 0, kg: 80, reps: 8), set("w1", 1, "BB", 0, 1, kg: 80, reps: 9), set("w1", 1, "BB", 0, 2, kg: 85, reps: 3),
                            set("w1", 1, "BB", 0, 3, "warmup", kg: 200, reps: 5), set("w1", 1, "DIP", 1, 0, kg: 30, reps: 8)]
        func marks(_ state: LiftHistoryState) -> [String: LiftRecordMarks] {
            LiftRecords.marks(templateIDs: ["BB", "DB", "FLY", "DIP", "RUN", "nobody"], templates: templates, observations: observations,
                              history: .init(state: state, workoutsCounted: 0, countedFrom: nil))
        }
        let found = marks(.complete), bench = try #require(found["BB"])
        #expect(Set(found.keys) == ["BB", "DB"] && found["DB"] == bench)
        #expect(bench.oneRepMaxKilograms == 104 && bench.heaviestKilograms == 85 && bench.biggestSetKilograms == 720)
        #expect(marks(.counting).isEmpty && marks(.failed).isEmpty)
    }

    @Test("A workout lists each kind of record once, against what stood before it, and a first time lists none")
    func workoutRecords() throws {
        let before = [set("w1", 1, "BB", 0, 0, kg: 80, reps: 8), set("w1", 1, "BB", 0, 1, kg: 82.5, reps: 5), set("w1", 1, "BB", 0, 2, kg: 75, reps: 7)]
        let after = [set("w2", 2, "DB", 1, 0, kg: 80, reps: 9), set("w2", 2, "DB", 1, 1, kg: 82.5, reps: 6), set("w2", 2, "DB", 1, 2, kg: 85, reps: 3)]
        func records(_ observations: [LiftObservation], _ state: LiftHistoryState = .complete) -> [String: [WorkoutRecordPayload]] {
            LiftRecords.workoutRecords(templates: templates, observations: observations, history: .init(state: state, workoutsCounted: 0, countedFrom: nil))
        }
        let all = records(after.reversed() + before), found = try #require(all["w2"])
        #expect(Set(all.keys) == ["w2"])
        #expect(found.map(\.knownKind) == [.oneRepMax, .heaviestWeight, .mostReps, .biggestSet])
        #expect(found.map(\.figure) == [104, 85, 6, 720] && found.map(\.previousFigure) == [101.3, 82.5, 5, 640])
        #expect(found.map(\.setIndex) == [0, 2, 1, 0] && found.allSatisfy { $0.exerciseIndex == 1 && $0.templateID == "DB" })
        // Two that ended together are not measured against each other.
        #expect(Set(records(before + after + [set("w3", 2, "BB", 0, 0, kg: 81, reps: 9)]).keys) == ["w2", "w3"])
        #expect(records(before + after, .counting).isEmpty)
        // The Log's new bests are the first of the four.
        let best = LiftRecords.newBests(templates: templates, observations: before + after, history: noHistory)["w2"]?.first
        #expect(best?.estimatedOneRepMaxKilograms == found[0].figure && best?.setIndex == found[0].setIndex)
    }

    @Test("A lift's four records carry the day they were reached and what stood before; a first time gives none")
    func standingRecords() throws {
        let first = [set("w1", 1, "BB", 0, 0, kg: 80, reps: 8), set("w1", 1, "BB", 0, 1, kg: 82.5, reps: 5), set("w1", 1, "BB", 0, 2, kg: 75, reps: 7)]
        let better = [set("w2", 2, "DB", 1, 0, kg: 80, reps: 9), set("w2", 2, "DB", 1, 1, kg: 82.5, reps: 6), set("w2", 2, "DB", 1, 2, kg: 85, reps: 3)]
        func bench(_ observations: [LiftObservation], _ state: LiftHistoryState? = .complete) throws -> LiftRecordPayload {
            try #require(LiftRecords.skillLifts(
                skill: .chest, templates: templates, observations: observations, history: noHistory,
                recordHistory: state.map { .init(state: $0, workoutsCounted: 0, countedFrom: nil) }).lifts.first { $0.key == "bench press" })
        }
        let found = try #require(try bench(better.reversed() + first).standingRecords)
        #expect(found.map(\.knownKind) == [.oneRepMax, .heaviestWeight, .mostReps, .biggestSet])
        #expect(found.map(\.figure) == [104, 85, 6, 720] && found.map(\.previousFigure) == [101.3, 82.5, 5, 640])
        #expect(found.map(\.weightKilograms) == [80, 85, 82.5, 80] && found.allSatisfy { $0.reachedAt == day(2) && $0.workoutID == "w2" })
        // A second time that beat nothing leaves the first day's, and no count was ever beaten.
        let idle = try #require(try bench(first + [set("w2", 2, "BB", 0, 0, kg: 60, reps: 5)]).standingRecords)
        #expect(idle.map(\.knownKind) == [.oneRepMax, .heaviestWeight, .biggestSet] && idle.map(\.figure) == [101.3, 82.5, 640])
        #expect(idle.allSatisfy { $0.reachedAt == day(1) && $0.previousFigure == nil })
        // Done once, warm-ups since included.
        #expect(try bench(first).standingRecords == [] && bench(first + [set("w2", 2, "BB", 0, 0, "warmup", kg: 90, reps: 5)]).standingRecords == [])
        // Never done, still being read, or never told.
        #expect(try bench([]).standingRecords == nil && bench(first + better, .counting).standingRecords == nil && bench(first + better, nil).standingRecords == nil)
    }

    @Test("A lift with no weight of its own has no records, and an older server's answer still opens")
    func noStandingRecords() throws {
        let payload = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: [
            set("w1", 1, "DIP", 0, 0, kg: 30, reps: 8), set("w2", 2, "DIP", 0, 0, kg: 40, reps: 8), set("w2", 2, "BB", 1, 0, kg: 80, reps: 8),
        ], history: noHistory, recordHistory: noHistory)
        #expect(payload.lifts.first { $0.key == "chest dip" }?.standingRecords == nil)
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(payload.lifts.first { $0.key == "bench press" })) as? [String: Any])
        #expect(fields.removeValue(forKey: "standingRecords") != nil)
        let older = try JSONDecoder().decode(LiftRecordPayload.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(older.standingRecords == nil && older.sessions == 1)
    }

    @Test("A dip with help has three records of its own once the player has been weighed")
    func recordsBesideTheBody() throws {
        let sets = [set("w1", 1, "DIP", 0, 0, kg: 20, reps: 8), set("w2", 2, "DIP", 0, 0, kg: 17.5, reps: 8), set("w2", 2, "BB", 1, 0, kg: 80, reps: 8)]
        func records(_ body: Double?) -> [WorkoutRecordPayload] {
            LiftRecords.workoutRecords(templates: templates, observations: sets, history: noHistory, bodyKilograms: body)["w2"] ?? []
        }
        let found = records(82)
        // 82 kg less the help, by 38/30, less 82: from 3.5 kg of help once to 0.3 kg.
        #expect(found.map(\.knownKind) == [.oneRepMax, .heaviestWeight] && found.map(\.figure) == [-0.3, -17.5] && found.map(\.previousFigure) == [-3.5, -20])
        #expect(found.allSatisfy { $0.weightKilograms == 17.5 && $0.load == .assisted && $0.templateID == "DIP" } && records(nil).isEmpty)
        let marks = LiftRecords.marks(templateIDs: ["DIP", "BB"], templates: templates, observations: sets, history: noHistory, bodyKilograms: 82)
        #expect(marks["DIP"]?.oneRepMaxKilograms == -0.3 && marks["DIP"]?.bodyKilograms == 82 && marks["BB"]?.bodyKilograms == nil)
        let page = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: sets, history: noHistory, recordHistory: noHistory,
                                          bodyKilograms: 82).lifts.first { $0.key == "chest dip" }
        #expect(page?.standingRecords?.map(\.figure) == [-0.3, -17.5] && page?.standingRecords?.map(\.weightKilograms) == [17.5, 17.5])
    }

    @Test("A single rep's best e1RM is the weight itself, not Epley-adjusted (review fix)")
    func bestEstimateForASingle() {
        let observations = [set("w1", 1, "BB", 0, 0, kg: 100, reps: 1)]
        let payload = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations,
                                             history: noHistory, epleyRepetitionDivisor: 30)
        let bench = payload.lifts.first { $0.key == "bench press" }
        #expect(bench?.bestEstimatedOneRepMaxKilograms == 100)
    }

    @Test("A huge stored repetition total cannot trap the read-side arithmetic (review fix)")
    func hugeStoredRepetitionsDoNotTrap() {
        // Larger than any real total could be, but still a finite Double
        // (e.g. a row an older, unvalidated import store accepted).
        // `Int(cumulativeRepetitions)` traps on a bare, un-clamped
        // conversion once this exceeds what Int can represent.
        let observations = [
            set("w1", 1, "BB", 0, 0, kg: 100, reps: 1),
            set("w2", 2, "BB", 0, 0, kg: 100, reps: 1.0e30),
        ]
        let skillPayload = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations, history: noHistory)
        let bench = skillPayload.lifts.first { $0.key == "bench press" }
        #expect(bench?.sessions == 2)
        #expect((bench?.repetitions ?? 0) > 0)

        let counts = LiftRecords.workoutCounts(workoutID: "w2", templates: templates, observations: observations)
        #expect(counts != nil)
    }

    @Test("Never-tried lifts are listed after tried ones; other skills and unmapped templates are absent")
    func neverTried() {
        let observations = [set("w1", 1, "BB", 0, 0), set("w1", 1, "RUN", 1, 0), set("w1", 1, "ROW", 2, 0)]
        let payload = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations, history: noHistory)
        #expect(payload.lifts.map(\.key) == ["bench press", "chest dip", "chest fly"])
        #expect(payload.tried == 1)
        #expect(payload.total == 3)
        #expect(payload.lifts[1].sessions == 0)
        #expect(payload.lifts[1].nextMilestone == nil)
    }

    @Test("Milestones are stamped with the session that crossed them, newest first")
    func milestoneHistory() {
        // 100 sessions of 10 reps each: 1,000 reps at session 100, 100 sessions at session 100.
        let observations = (1...100).map { set("w\($0)", $0, "BB", 0, 0, kg: 100, reps: 10) }
        let bench = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations, history: noHistory)
            .lifts.first { $0.key == "bench press" }
        #expect(bench?.milestones.map(\.threshold).sorted() == [100, 1_000])
        #expect(bench?.milestones.allSatisfy { $0.workoutID == "w100" && $0.reachedAt == day(100) } == true)
        #expect(bench?.nextMilestone?.unit == .sessions)   // 100/500 = 0.2 beats 1000/10000 = 0.1
        #expect(bench?.nextMilestone?.threshold == 500)
        #expect(bench?.nextMilestone?.remaining == 400)
    }

    @Test("Workout counts are as of that workout, in the workout's exercise order, with its milestones")
    func workoutCounts() {
        var observations = (1...99).map { set("h\($0)", $0, "BB", 0, 0, kg: 100, reps: 10) }
        observations.append(set("w100", 100, "FLY", 0, 0, kg: 20, reps: 12))
        observations.append(set("w100", 100, "BB", 1, 0, kg: 100, reps: 10))
        observations.append(set("w100", 100, "RUN", 2, 0, kg: nil, reps: nil))
        observations.append(set("w101", 101, "BB", 0, 0))   // later: must not count toward w100
        let counts = LiftRecords.workoutCounts(workoutID: "w100", templates: templates, observations: observations)
        #expect(counts?.lines.map(\.key) == ["chest fly", "bench press"])
        #expect(counts?.lines[1].sessions == 100)
        #expect(counts?.lines[1].repetitions == 1_000)
        #expect(counts?.lines[1].milestones.map(\.threshold).sorted() == [100, 1_000])
        #expect(counts?.lines[0].milestones.isEmpty == true)
        #expect(LiftRecords.workoutCounts(workoutID: "nope", templates: templates, observations: observations) == nil)
    }

    @Test("Two workouts ending at the same instant are ordered by ID")
    func tieBreak() {
        let observations = [set("b", 1, "BB", 0, 0), set("a", 1, "BB", 0, 0)]
        #expect(LiftRecords.workoutCounts(workoutID: "a", templates: templates, observations: observations)?.lines.first?.sessions == 1)
        #expect(LiftRecords.workoutCounts(workoutID: "b", templates: templates, observations: observations)?.lines.first?.sessions == 2)
    }

    @Test("Payloads round-trip through JSON")
    func codable() throws {
        let payload = LiftRecords.skillLifts(skill: .chest, templates: templates,
                                             observations: [set("w1", 1, "BB", 0, 0)], history: noHistory)
        let data = try JSONEncoder().encode(payload)
        #expect(try JSONDecoder().decode(SkillLiftsPayload.self, from: data) == payload)
    }

    @Test("A lift's history lists exactly the sessions it counts, newest first, working sets in lifted order")
    func sessionHistory() throws {
        let observations = [
            set("w1", 1, "BB", 0, 0, "warmup", kg: 60, reps: 10),
            set("w1", 1, "BB", 0, 2, kg: 100, reps: 4),
            set("w1", 1, "BB", 0, 1, kg: 100, reps: 5),
            set("w1", 1, "DB", 2, 0, kg: 40, reps: 8),
            set("w2", 3, "DB", 0, 0, kg: 42, reps: 7),
            set("w3", 5, "BB", 0, 0, "warmup", kg: 60, reps: 10), // warm-up only: not a session
            set("w4", 6, "FLY", 0, 0, kg: 15, reps: 12),
        ]
        let history = try #require(LiftRecords.liftSessions(
            skill: .chest, key: "bench press", templates: templates, observations: observations
        ))
        let record = LiftRecords.skillLifts(skill: .chest, templates: templates, observations: observations, history: noHistory)
            .lifts.first { $0.key == "bench press" }

        #expect(history.name == "Bench Press")
        #expect(history.sessions.count == record?.sessions)
        #expect(history.sessions.map(\.workoutID) == ["w2", "w1"])
        #expect(history.sessions.map(\.endedAt) == [day(3), day(1)])
        #expect(history.sessions.last?.sets == [
            LiftSessionSetPayload(mark: "BB", loadKind: .load, weightKilograms: 100, repetitions: 5),
            LiftSessionSetPayload(mark: "BB", loadKind: .load, weightKilograms: 100, repetitions: 4),
            LiftSessionSetPayload(mark: "DB", loadKind: .load, weightKilograms: 40, repetitions: 8),
        ])
        #expect(history.sessions.flatMap(\.sets).count == record?.workingSets)
    }

    @Test("Assisted weight is marked as assistance; an unknown lift or another skill's lift has no history")
    func sessionHistoryEdges() {
        let observations = [set("w1", 1, "DIP", 0, 0, kg: 20, reps: 8)]
        let dip = LiftRecords.liftSessions(skill: .chest, key: "chest dip", templates: templates, observations: observations)
        #expect(dip?.sessions.first?.sets.first?.loadKind == .assisted)
        #expect(LiftRecords.liftSessions(skill: .chest, key: "nonsense", templates: templates, observations: observations) == nil)
        #expect(LiftRecords.liftSessions(skill: .back, key: "chest dip", templates: templates, observations: observations) == nil)
        #expect(LiftLoadKind(templateType: "bodyweight_weighted") == .added)
        #expect(LiftLoadKind(templateType: "bodyweight_assisted") == .assisted)
        #expect(LiftLoadKind(templateType: "weight_reps") == .load)
    }

    @Test("A lift's history marks the entries that raised its best, once the older history is fully counted")
    func sessionHistoryMarksNewBests() throws {
        let observations = [
            set("w1", 1, "BB", 0, 0, kg: 80, reps: 1), set("w2", 2, "BB", 0, 0, kg: 90, reps: 1),
            set("w3", 3, "DB", 0, 0, kg: 85, reps: 1), set("w4", 4, "BB", 0, 0, kg: 90, reps: 5),
        ]
        func entries(_ history: LiftHistoryStatusPayload?, divisor: Double = 30) throws -> [LiftSessionPayload] {
            try #require(LiftRecords.liftSessions(skill: .chest, key: "bench press", templates: templates,
                observations: observations, history: history, epleyRepetitionDivisor: divisor)).sessions
        }
        let counted = try entries(noHistory)
        #expect(counted.map(\.workoutID) == ["w4", "w3", "w2", "w1"])
        #expect(counted.map { $0.newBest?.previousEstimatedOneRepMaxKilograms } == [90, nil, 80, nil])
        #expect(counted.map { $0.newBest?.estimatedOneRepMaxKilograms } == [105, nil, 90, nil])
        #expect(try entries(noHistory, divisor: 10).first?.newBest?.estimatedOneRepMaxKilograms == 135,
                "the caller's divisor, as the workout page uses")
        // The same fact the workout's own page shows.
        let bests = LiftRecords.newBests(templates: templates, observations: observations, history: noHistory)
        #expect(counted.first?.newBest == bests["w4"]?.first)

        #expect(try entries(nil).allSatisfy { $0.newBest == nil })
        for state in [LiftHistoryState.waiting, .counting, .failed, .disabled] {
            let partial = try entries(.init(state: state, workoutsCounted: 4, countedFrom: nil))
            #expect(partial.count == 4 && partial.allSatisfy { $0.newBest == nil }, "\(state)")
        }

        // An older server sends no such key, and an older phone never sees one it cannot read.
        let encoded = try JSONEncoder().encode(#require(counted.first))
        #expect(try JSONDecoder().decode(LiftSessionPayload.self, from: encoded) == counted.first)
        var fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        fields.removeValue(forKey: "newBest")
        let older = try JSONDecoder().decode(LiftSessionPayload.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(older.newBest == nil && older.sets == counted.first?.sets)
    }
}


@Suite("Canonical lift records")
struct CanonicalLiftRecordsTests {
    @Test("Captured IDs survive renamed titles and combine horizontal press variants once per workout")
    func stableIdentityAndDistinctSessions() throws {
        let library = [
            LiftTemplate(id: "79D0BB3A", title: "Renamed barbell movement", type: "weight_reps", skill: .chest),
            LiftTemplate(id: "7EB3F7C3", title: "Translated machine movement", type: "weight_reps", skill: .chest),
            LiftTemplate(id: "50DFDFAB", title: "Incline Bench Press (Barbell)", type: "weight_reps", skill: .chest)
        ]
        let observations = [set("w1", 1, "79D0BB3A", 0, 0, kg: 100, reps: 5),
                            set("w1", 1, "7EB3F7C3", 1, 0, kg: 60, reps: 10),
                            set("w2", 2, "79D0BB3A", 0, 0, kg: 110, reps: 1)]
        let payload = LiftRecords.skillLifts(skill: .chest, templates: library,
                                             observations: observations, history: noHistory)
        let bench = try #require(payload.lifts.first { $0.key == "bench-press" })
        #expect(bench.name == "Bench Press")
        #expect(bench.sessions == 2)
        #expect(bench.workingSets == 3)
        #expect(bench.repetitions == 16)
        #expect(bench.lifetimeVolumeKilograms == 1210)
        let best: Double = 100 * (1 + 5.0 / 30)
        #expect(bench.bestEstimatedOneRepMaxKilograms == best)
        #expect(Set(bench.variants.compactMap(\.mark)) == ["BB", "MC"])
        #expect(payload.total == 2)
        let counts = LiftRecords.workoutCounts(workoutID: "w1", templates: library, observations: observations)
        #expect(counts?.lines.count == 1)
        #expect(counts?.lines.first?.key == "bench-press")
        #expect(counts?.lines.first?.sessions == 1)
        let oldLink = LiftRecords.liftSessions(skill: .chest, key: "chest press", templates: library, observations: observations)
        #expect(oldLink?.key == "chest press")
        #expect(oldLink?.sessions.count == 2)
    }
}


extension CanonicalLiftRecordsTests {
    @Test("Every captured built-in keeps its authored identity and mark after a title change",
          .enabled(if: ExerciseTemplatesFixture.fixturesDirectoryExists))
    func entireCapturedLibraryIsStable() throws {
        let library = try ExerciseTemplatesFixture.rows().filter { !$0.isCustom }
        func records(renamed: Bool) -> SkillLiftsPayload {
            LiftRecords.skillLifts(skill: .chest, templates: library.map {
                LiftTemplate(id: $0.id, title: renamed ? "Renamed \($0.id)" : $0.title,
                             type: $0.type, skill: .chest)
            }, observations: [], history: noHistory)
        }
        let original = records(renamed: false)
        let renamed = records(renamed: true)
        #expect(original.lifts.map(\.key).sorted() == renamed.lifts.map(\.key).sorted())
        #expect(original.lifts.map(\.name).sorted() == renamed.lifts.map(\.name).sorted())
        #expect(Set(renamed.lifts.flatMap(\.variants).map(\.templateID)) == Set(library.map(\.id)))
        #expect(renamed.lifts.flatMap(\.variants).allSatisfy { $0.mark != nil })
        #expect(Set(renamed.lifts.map(\.key)).count == renamed.total)
    }

    @Test("Incline, close-grip, decline and plain presses keep separate records")
    func distinctPatternsStaySeparate() {
        let ids = ["79D0BB3A", "35B51B87", "50DFDFAB", "DA0F0470"]
        let library = ids.map { LiftTemplate(id: $0, title: "Same label", type: "weight_reps", skill: .chest) }
        let payload = LiftRecords.skillLifts(skill: .chest, templates: library, observations: [], history: noHistory)
        #expect(Set(payload.lifts.map(\.key)) == ["bench-press", "close-grip-bench-press", "incline-bench-press", "decline-bench-press"])
    }

    @Test("Custom and uncatalogued history survives without claiming a captured ID's identity")
    func customAndUnknownHistory() {
        let library = [
            LiftTemplate(id: "79D0BB3A", title: "My Custom Lift", type: "weight_reps", skill: .chest, isCustom: true),
            LiftTemplate(id: "new-library-id", title: "New Lift (Cable)", type: "weight_reps", skill: .chest)
        ]
        let payload = LiftRecords.skillLifts(skill: .chest, templates: library,
            observations: [set("custom", 1, "79D0BB3A", 0, 0), set("new", 2, "new-library-id", 0, 0)], history: noHistory)
        #expect(Set(payload.lifts.map(\.key)) == ["my custom lift", "new lift"])
        #expect(payload.lifts.allSatisfy { $0.sessions == 1 })
    }

    @Test("A custom same-title variant continues counting beside the built-in without duplicate rows")
    func customSameTitleStillCounts() throws {
        let library = [
            LiftTemplate(id: "79D0BB3A", title: "Bench Press (Barbell)", type: "weight_reps", skill: .chest),
            LiftTemplate(id: "custom", title: "Bench Press (Dumbbell)", type: "weight_reps", skill: .chest, isCustom: true)
        ]
        let payload = LiftRecords.skillLifts(skill: .chest, templates: library,
            observations: [set("w1", 1, "79D0BB3A", 0, 0), set("w1", 1, "custom", 1, 0)], history: noHistory)
        let record = try #require(payload.lifts.first)
        #expect(payload.total == 1)
        #expect(record.key == "bench-press")
        #expect(record.sessions == 1)
        #expect(record.workingSets == 2)
    }

    @Test("Strength standards use captured identity despite title changes and retain strict variants")
    func standardsUseCanonicalIdentity() throws {
        let bench = try #require(StrengthStandardsRegistry.standards.first { $0.id == "bench-press" })
        let rows: [(String, String, String?, String?, Bool)] = [
            ("79D0BB3A", "Renamed", "weight_reps", "chest", false),
            ("7EB3F7C3", "Bench Press (Barbell)", "weight_reps", "chest", false),
            ("35B51B87", "Bench Press (Barbell)", "weight_reps", "chest", false),
            ("custom", "Bench Press (Barbell)", "weight_reps", "chest", true)
        ]
        #expect(StrengthStandards.templateIDs(for: bench, templates: rows) == ["79D0BB3A"])
    }
}


extension CanonicalLiftRecordsTests {
    @Test("Saved deadlift history keeps trap-bar sets when new canonical groups split the movement")
    func savedDeadliftKeyDoesNotLoseTrapBarHistory() throws {
        let library = [
            LiftTemplate(id: "C6272009", title: "Deadlift (Barbell)", type: "weight_reps", skill: .glutes),
            LiftTemplate(id: "B923B230", title: "Deadlift (Trap bar)", type: "weight_reps", skill: .glutes)
        ]
        let observations = [
            set("shared", 1, "C6272009", 0, 0, kg: 100, reps: 5),
            set("shared", 1, "B923B230", 1, 0, kg: 120, reps: 6),
            set("trap-only", 2, "B923B230", 0, 0, kg: 130, reps: 4),
            set("bar-only", 3, "C6272009", 0, 0, kg: 110, reps: 5)
        ]
        let oldLink = try #require(LiftRecords.liftSessions(
            skill: .glutes, key: "deadlift", templates: library, observations: observations))
        #expect(oldLink.key == "deadlift")
        #expect(oldLink.sessions.map(\.workoutID) == ["bar-only", "trap-only", "shared"])
        #expect(oldLink.sessions.flatMap(\.sets).count == 4)
        #expect(oldLink.sessions.last?.sets.map(\.mark) == ["BB", "TB"])
        let renamed = library.map {
            LiftTemplate(id: $0.id, title: "Renamed \($0.id)", type: $0.type, skill: $0.skill)
        }
        let renamedLegacy = LiftRecords.liftSessions(skill: .glutes, key: "deadlift",
                                                     templates: renamed, observations: observations)
        #expect(renamedLegacy?.sessions == oldLink.sessions)
        let fresh = LiftRecords.skillLifts(skill: .glutes, templates: library,
                                           observations: observations, history: noHistory)
        let conventional = try #require(fresh.lifts.first { $0.variants.contains { $0.templateID == "C6272009" } })
        #expect(conventional.key != "deadlift")
        #expect(conventional.sessions == 2)
        let freshLink = try #require(LiftRecords.liftSessions(
            skill: .glutes, key: conventional.key, templates: library, observations: observations))
        #expect(freshLink.sessions.map(\.workoutID) == ["bar-only", "shared"])
        #expect(freshLink.sessions.flatMap(\.sets).count == 2)

        // The old link holds two lifts with a record each, so it marks no best; the lift's own link does.
        let markedLink = LiftRecords.liftSessions(skill: .glutes, key: conventional.key, templates: library,
                                                  observations: observations, history: noHistory)
        #expect(markedLink?.sessions.map { $0.newBest?.weightKilograms } == [110, nil])
        let markedOldLink = LiftRecords.liftSessions(skill: .glutes, key: "deadlift", templates: library,
                                                     observations: observations, history: noHistory)
        #expect(markedOldLink == oldLink)
    }
}


extension CanonicalLiftRecordsTests {
    @Test("Ambiguous custom deadlifts cannot change a canonical row's key or open another group's history",
          arguments: ["000-custom", "zzz-custom"])
    func customSplitAliasHasItsOwnIdentity(customID: String) throws {
        let library = [
            LiftTemplate(id: "C6272009", title: "Deadlift (Barbell)", type: "weight_reps", skill: .glutes),
            LiftTemplate(id: "B923B230", title: "Deadlift (Trap bar)", type: "weight_reps", skill: .glutes),
            LiftTemplate(id: customID, title: "Deadlift (Dumbbell)", type: "weight_reps", skill: .glutes, isCustom: true)
        ]
        let observations = [
            set("bar-only", 1, "C6272009", 0, 0),
            set("trap-only", 2, "B923B230", 0, 0),
            set("custom-only", 3, customID, 0, 0)
        ]
        for templates in [library, Array(library.reversed())] {
            let fresh = LiftRecords.skillLifts(skill: .glutes, templates: templates,
                                               observations: observations, history: noHistory)
            #expect(fresh.total == 3)
            #expect(Set(fresh.lifts.map(\.key)).count == 3)
            #expect(!fresh.lifts.contains { $0.key == "deadlift" })
            let expectedOrder = ["fallback:deadlift", "movement:deadlift", "trap-bar-deadlift"]
            #expect(fresh.lifts.map(\.key) == expectedOrder)
            let neverTried = LiftRecords.skillLifts(skill: .glutes, templates: templates,
                                                    observations: [], history: noHistory)
            #expect(neverTried.lifts.map(\.key) == expectedOrder)
            for (id, expectedWorkout) in [("C6272009", "bar-only"), ("B923B230", "trap-only"), (customID, "custom-only")] {
                let record = try #require(fresh.lifts.first { $0.variants.contains { $0.templateID == id } })
                #expect(record.sessions == 1)
                #expect(record.variants.count == 1)
                if id == "C6272009" { #expect(record.key == "movement:deadlift") }
                let detail = try #require(LiftRecords.liftSessions(
                    skill: .glutes, key: record.key, templates: templates, observations: observations))
                #expect(detail.key == record.key)
                #expect(detail.sessions.count == record.sessions)
                #expect(detail.sessions.map(\.workoutID) == [expectedWorkout])
            }
            let old = try #require(LiftRecords.liftSessions(
                skill: .glutes, key: "deadlift", templates: templates, observations: observations))
            #expect(old.sessions.map(\.workoutID) == ["custom-only", "trap-only", "bar-only"])
        }
    }
}


extension CanonicalLiftRecordsTests {
    @Test("A custom title equal to a canonical slug retains its own saved link")
    func fallbackTitleEqualToCanonicalPublicKey() throws {
        let library = [
            LiftTemplate(id: "79D0BB3A", title: "Bench Press (Barbell)", type: "weight_reps", skill: .chest),
            LiftTemplate(id: "000-custom", title: "bench-press", type: "weight_reps", skill: .chest, isCustom: true)
        ]
        let observations = [set("bar", 1, "79D0BB3A", 0, 0), set("custom", 2, "000-custom", 0, 0)]
        let fresh = LiftRecords.skillLifts(skill: .chest, templates: library, observations: observations, history: noHistory)
        #expect(fresh.total == 2)
        #expect(Set(fresh.lifts.map(\.key)).count == 2)
        for (id, expected) in [("79D0BB3A", "bar"), ("000-custom", "custom")] {
            let record = try #require(fresh.lifts.first { $0.variants.contains { $0.templateID == id } })
            let detail = try #require(LiftRecords.liftSessions(skill: .chest, key: record.key,
                templates: library, observations: observations))
            #expect(detail.sessions.map(\.workoutID) == [expected])
            #expect(detail.sessions.count == record.sessions)
        }
        let oldCustomLink = LiftRecords.liftSessions(skill: .chest, key: "bench-press", templates: library, observations: observations)
        #expect(oldCustomLink?.sessions.map(\.workoutID) == ["custom"])
    }

    @Test("A custom title using the fallback prefix cannot collide with a disambiguated deadlift")
    func fallbackPrefixIsAlsoDisambiguated() throws {
        let library = [
            LiftTemplate(id: "C6272009", title: "Deadlift (Barbell)", type: "weight_reps", skill: .glutes),
            LiftTemplate(id: "B923B230", title: "Deadlift (Trap bar)", type: "weight_reps", skill: .glutes),
            LiftTemplate(id: "custom", title: "Deadlift (Dumbbell)", type: "weight_reps", skill: .glutes, isCustom: true),
            LiftTemplate(id: "prefix", title: "fallback:deadlift", type: "weight_reps", skill: .glutes, isCustom: true)
        ]
        let observations = [set("custom", 1, "custom", 0, 0), set("prefix", 2, "prefix", 0, 0)]
        let fresh = LiftRecords.skillLifts(skill: .glutes, templates: library, observations: observations, history: noHistory)
        #expect(fresh.total == 4)
        #expect(Set(fresh.lifts.map(\.key)).count == 4)
        for id in ["custom", "prefix"] {
            let record = try #require(fresh.lifts.first { $0.variants.contains { $0.templateID == id } })
            let detail = try #require(LiftRecords.liftSessions(skill: .glutes, key: record.key,
                templates: library, observations: observations))
            #expect(detail.sessions.map(\.workoutID) == [id])
        }
    }
}
