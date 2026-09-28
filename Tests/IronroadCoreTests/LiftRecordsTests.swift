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
}
