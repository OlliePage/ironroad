import Foundation
import Testing
import IronroadCore

@testable import IronroadAppOrchestration

@Suite("Skill lifts presentation")
struct SkillLiftsPresentationTests {
    private static let noHistory = LiftHistoryStatusPayload(state: .complete, workoutsCounted: 0, countedFrom: nil)

    private static func lift(
        key: String,
        name: String,
        sessions: Int,
        best: Double? = nil,
        variants: [LiftVariantPayload] = []
    ) -> LiftRecordPayload {
        LiftRecordPayload(
            key: key, name: name, skill: .chest, variants: variants,
            sessions: sessions, workingSets: sessions, repetitions: sessions * 10,
            bestEstimatedOneRepMaxKilograms: best, lifetimeVolumeKilograms: 0,
            firstLoggedAt: sessions > 0 ? Date(timeIntervalSince1970: 0) : nil,
            milestones: [], nextMilestone: nil
        )
    }

    @Test("Only logged lifts are listed, in payload order")
    func onlyLoggedLifts() {
        let payload = SkillLiftsPayload(
            skill: .chest,
            lifts: [
                Self.lift(key: "bench press", name: "Bench Press", sessions: 512),
                Self.lift(key: "chest fly", name: "Chest Fly", sessions: 0),
                Self.lift(key: "chest dip", name: "Chest Dip", sessions: 9),
            ],
            tried: 2, total: 3, history: Self.noHistory
        )
        #expect(SkillLiftsPresentation.rows(payload).map(\.id) == ["bench press", "chest dip"])
        #expect(SkillLiftsPresentation.loggedLifts(payload).map(\.key) == ["bench press", "chest dip"])
        #expect(LiftRecordCopy.liftsSummary(payload.tried) == "2 LIFTS")
        #expect(LiftRecordCopy.liftsSummary(1) == "1 LIFT")
    }

    @Test("History reads weight × reps per set, in the order lifted, with no equipment marks")
    func historyRows() {
        func set(_ mark: String?, _ kind: LiftLoadKind = .load, kg: Double?, reps: Double?) -> LiftSessionSetPayload {
            LiftSessionSetPayload(mark: mark, loadKind: kind, weightKilograms: kg, repetitions: reps)
        }
        // 14 Sep 2026, 18:00 London.
        let evening = Date(timeIntervalSince1970: 1_789_405_200)
        let mixed = LiftSessionsPayload(skill: .biceps, key: "bicep curl", name: "Bicep Curl", sessions: [
            LiftSessionPayload(workoutID: "w2", endedAt: evening, sets: [
                set("DB", kg: 12.5, reps: 10), set("DB", kg: 12.5, reps: 9), set("BB", kg: 30, reps: 8),
            ]),
            LiftSessionPayload(workoutID: "w1", endedAt: evening.addingTimeInterval(-86_400), sets: [
                set("DB", kg: nil, reps: 12), set("DB", kg: 0, reps: 12), set("DB", kg: 20, reps: nil),
            ]),
        ])
        let rows = SkillLiftsPresentation.historyRows(mixed)
        #expect(rows.map(\.id) == ["w2", "w1"])
        #expect(rows[0].dateText == "14 Sep 2026")
        #expect(rows[0].sets == ["12.5 kg × 10", "12.5 kg × 9", "30 kg × 8"])
        #expect(rows[1].sets == ["12 reps", "12 reps", "20 kg"])

        let single = LiftSessionsPayload(skill: .chest, key: "chest dip", name: "Chest Dip", sessions: [
            LiftSessionPayload(workoutID: "w1", endedAt: evening, sets: [
                set(nil, .assisted, kg: 20, reps: 8), set(nil, .added, kg: 10, reps: 6),
            ]),
        ])
        #expect(SkillLiftsPresentation.historyRows(single).first?.sets == ["\u{2212}20 kg × 8", "+10 kg × 6"])
    }

    @Test("A history entry that set a best says so in the same sentence as the exercise row; the others say nothing")
    func historyRowsSayTheNewBest() {
        func best(previous: Double, new: Double) -> WorkoutNewBestPayload {
            WorkoutNewBestPayload(key: "bench press", name: "Bench Press", skill: .chest, templateID: "BB",
                exerciseIndex: 0, setIndex: 0, weightKilograms: 100, repetitions: 5,
                previousEstimatedOneRepMaxKilograms: previous, estimatedOneRepMaxKilograms: new)
        }
        let sets = [LiftSessionSetPayload(mark: "BB", loadKind: .load, weightKilograms: 100, repetitions: 5)]
        let ended = Date(timeIntervalSince1970: 1_789_405_200)
        let payload = LiftSessionsPayload(skill: .chest, key: "bench press", name: "Bench Press", sessions: [
            LiftSessionPayload(workoutID: "w4", endedAt: ended, sets: sets, newBest: best(previous: 116.7, new: 116.7)),
            LiftSessionPayload(workoutID: "w3", endedAt: ended, sets: sets, newBest: best(previous: 999.5, new: 1_016.7)),
            LiftSessionPayload(workoutID: "w2", endedAt: ended, sets: sets, newBest: best(previous: 110, new: 116.7)),
            LiftSessionPayload(workoutID: "w1", endedAt: ended, sets: sets),
        ])
        #expect(SkillLiftsPresentation.historyRows(payload).map(\.newBestText) == [
            nil, "New best · 999.5 → 1,016.7 kg estimated 1RM", "New best · 110 → 116.7 kg estimated 1RM", nil,
        ], "an entry whose figures are not an improvement is not called one")
    }

    @Test("Best text distinguishes loaded from bodyweight")
    func bestText() {
        let payload = SkillLiftsPayload(
            skill: .chest,
            lifts: [
                Self.lift(
                    key: "bench press", name: "Bench Press", sessions: 10, best: 112.5,
                    variants: [
                        LiftVariantPayload(templateID: "BB", title: "Bench Press (Barbell)", mark: "BB", sessions: 8),
                        LiftVariantPayload(templateID: "BB2", title: "Bench Press (Barbell)", mark: "BB", sessions: 1),
                        LiftVariantPayload(templateID: "DB", title: "Bench Press (Dumbbell)", mark: "DB", sessions: 1),
                    ]
                ),
                Self.lift(key: "chest dip", name: "Chest Dip", sessions: 9, best: nil),
            ],
            tried: 2, total: 2, history: Self.noHistory
        )
        let rows = SkillLiftsPresentation.rows(payload)
        #expect(rows[0].bestText == "best 112.5 kg")
        #expect(rows[0].pictureTemplateIDs == ["BB", "BB2", "DB"])
        #expect(rows[1].bestText == "Best: bodyweight")
    }

    @Test("Kilograms: at most one decimal")
    func kilogramsFormatting() {
        #expect(SkillLiftsPresentation.kilograms(112.5) == "112.5 kg")
        #expect(SkillLiftsPresentation.kilograms(100) == "100 kg")
    }

    @Test("Volume steps from kilograms to tonnes")
    func volumeFormatting() {
        #expect(SkillLiftsPresentation.volume(850) == "850 kg")
        #expect(SkillLiftsPresentation.volume(12_500) == "12.5 t")
        #expect(SkillLiftsPresentation.volume(1_479_000) == "1,479 t")
    }

    // Swift Testing runs tests in parallel; a whole-number weight formatted on
    // one thread once turned 112.5 kg into "112 kg" on another (28 September).
    @Test("Formatting is safe from several threads at once")
    func concurrentFormatting() async {
        let results = await withTaskGroup(of: (String, String).self) { group in
            for index in 0..<4_000 {
                group.addTask {
                    index.isMultiple(of: 2)
                        ? ("100 kg", SkillLiftsPresentation.kilograms(100))
                        : ("112.5 kg", SkillLiftsPresentation.kilograms(112.5))
                }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
        #expect(results.filter { $0.0 != $0.1 }.isEmpty)
    }

    @Test("A lift's records keep their order, their set and their day, with the year once it has gone by")
    func records() {
        let third = Date(timeIntervalSince1970: 1_796_324_400), newYear = Date(timeIntervalSince1970: 1_798_800_000)
        func record(_ kind: String, _ figure: Double, _ kilograms: Double, _ repetitions: Double, over previous: Double?) -> LiftStandingRecordPayload {
            .init(kind: kind, figure: figure, weightKilograms: kilograms, repetitions: repetitions, reachedAt: third, workoutID: "w", previousFigure: previous)
        }
        func tiles(_ records: [LiftStandingRecordPayload]?, today: Date = third) -> [LiftRecordTile]? {
            SkillLiftsPresentation.records(LiftRecordPayload(
                key: "k", name: "Bench Press", skill: .chest, variants: [], sessions: 2, workingSets: 2, repetitions: 20, bestEstimatedOneRepMaxKilograms: 104,
                lifetimeVolumeKilograms: 0, firstLoggedAt: nil, milestones: [], nextMilestone: nil, standingRecords: records), today: today)
        }
        let found = tiles([record("oneRepMax", 104, 80, 9, over: 101.3), record("heaviestWeight", 81.25, 81.25, 3, over: 80),
                           record("longestRest", 9, 80, 9, over: 8), record("mostReps", 6, 82.5, 6, over: 5), record("biggestSet", 1_440, 80, 18, over: nil)])
        #expect(found == [
            .init(kind: .oneRepMax, name: "Best one-rep max", figure: "104 kg", source: "An estimate, from 80\u{A0}kg\u{A0}×\u{A0}9", reached: "+2.7 kg on 3 Dec"),
            .init(kind: .heaviestWeight, name: "Best weight", figure: "81.25 kg", source: "81.25\u{A0}kg\u{A0}×\u{A0}3", reached: "+1.25 kg on 3 Dec"),
            .init(kind: .mostReps, name: "Most reps at 82.5\u{A0}kg", figure: "6 reps", source: nil, reached: "+1 rep on 3 Dec"),
            .init(kind: .biggestSet, name: "Biggest set", figure: "1,440 kg", source: "80\u{A0}kg\u{A0}×\u{A0}18", reached: "First set on 3 Dec"),
        ])
        #expect(tiles([record("oneRepMax", 104, 80, 9, over: 101.3)], today: newYear)?.first?.reached == "+2.7 kg on 3 Dec 2026")
        // Less help than last time, and a dip with nothing on or off.
        func help(_ kind: String, _ figure: Double, over previous: Double) -> LiftStandingRecordPayload {
            .init(kind: kind, figure: figure, weightKilograms: 17.5, repetitions: 8, reachedAt: third, workoutID: "w", previousFigure: previous, load: .assisted)
        }
        #expect(tiles([help("oneRepMax", 0, over: -3.5), help("heaviestWeight", -17.5, over: -20)]) == [
            .init(kind: .oneRepMax, name: "Best one-rep max", figure: "0 kg", source: "An estimate, from \u{2212}17.5\u{A0}kg\u{A0}×\u{A0}8", reached: "+3.5 kg on 3 Dec"),
            .init(kind: .heaviestWeight, name: "Least help", figure: "\u{2212}17.5 kg", source: "\u{2212}17.5\u{A0}kg\u{A0}×\u{A0}8", reached: "+2.5 kg on 3 Dec"),
        ])
        // Done once is not the same as never told.
        #expect(tiles([]) == [] && tiles(nil) == nil)
    }

    @Test("Count groups thousands")
    func countFormatting() {
        #expect(SkillLiftsPresentation.count(20_036) == "20,036")
    }

    @Test("Date formats as en_GB, Europe/London")
    func dateFormatting() {
        let date = Date(timeIntervalSince1970: 1_610_625_600) // 14 Jan 2021 12:00 UTC
        #expect(SkillLiftsPresentation.date(date) == "14 Jan 2021")
    }
}
