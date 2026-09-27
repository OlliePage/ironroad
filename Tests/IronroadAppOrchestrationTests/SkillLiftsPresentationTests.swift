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

    @Test("Filter counts and row order match the payload order")
    func filterCountsAndOrder() {
        let payload = SkillLiftsPayload(
            skill: .chest,
            lifts: [
                Self.lift(key: "bench press", name: "Bench Press", sessions: 512),
                Self.lift(key: "chest fly", name: "Chest Fly", sessions: 0),
                Self.lift(key: "chest dip", name: "Chest Dip", sessions: 9),
            ],
            tried: 2, total: 3, history: Self.noHistory
        )
        #expect(SkillLiftsPresentation.rows(payload, filter: .all).map(\.id) == ["bench press", "chest fly", "chest dip"])
        #expect(SkillLiftsPresentation.rows(payload, filter: .logged).map(\.id) == ["bench press", "chest dip"])
        #expect(SkillLiftsPresentation.rows(payload, filter: .never).map(\.id) == ["chest fly"])
        #expect(SkillLiftsPresentation.filterLabel(.all, payload: payload) == "ALL 3")
        #expect(SkillLiftsPresentation.filterLabel(.logged, payload: payload) == "LOGGED 2")
        #expect(SkillLiftsPresentation.filterLabel(.never, payload: payload) == "NEVER 1")
    }

    @Test("A never-tried row has no best text and reads zero")
    func neverTriedRow() {
        let payload = SkillLiftsPayload(
            skill: .chest, lifts: [Self.lift(key: "chest fly", name: "Chest Fly", sessions: 0)],
            tried: 0, total: 1, history: Self.noHistory
        )
        let row = SkillLiftsPresentation.rows(payload, filter: .all).first!
        #expect(row.bestText == nil)
        #expect(row.countText == "0")
        #expect(row.isTried == false)
    }

    @Test("Marks de-duplicate and best text distinguishes loaded from bodyweight")
    func marksAndBestText() {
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
        let rows = SkillLiftsPresentation.rows(payload, filter: .all)
        #expect(rows[0].marks == ["BB", "DB"])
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
