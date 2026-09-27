import Foundation
import Testing
import IronroadCore

@testable import IronroadAppOrchestration

@Suite("Log tab lifts presentation")
struct LogLiftsPresentationTests {
    private static func status(_ state: LiftHistoryState) -> LiftHistoryStatusPayload {
        LiftHistoryStatusPayload(state: state, workoutsCounted: 0, countedFrom: nil)
    }

    private static func lift(
        key: String,
        name: String,
        skill: Skill,
        sessions: Int,
        repetitions: Int = 0
    ) -> LiftRecordPayload {
        LiftRecordPayload(
            key: key, name: name, skill: skill, variants: [],
            sessions: sessions, workingSets: sessions, repetitions: repetitions,
            bestEstimatedOneRepMaxKilograms: nil, lifetimeVolumeKilograms: 0,
            firstLoggedAt: sessions > 0 ? Date(timeIntervalSince1970: 0) : nil,
            milestones: [], nextMilestone: nil
        )
    }

    private static func payload(_ skill: Skill, _ lifts: [LiftRecordPayload], history: LiftHistoryState = .complete) -> SkillLiftsPayload {
        SkillLiftsPayload(
            skill: skill, lifts: lifts,
            tried: lifts.filter { $0.sessions > 0 }.count, total: lifts.count,
            history: status(history)
        )
    }

    @Test("Merge drops never-tried lifts and de-dupes by key, keeping the higher session count")
    func mergeDedupesByKey() {
        let payloads = [
            Self.payload(.chest, [
                Self.lift(key: "bench press", name: "Bench Press", skill: .chest, sessions: 40),
                Self.lift(key: "chest fly", name: "Chest Fly", skill: .chest, sessions: 0),
            ]),
            Self.payload(.shoulders, [
                // Same key as chest's bench press, but fewer sessions — the
                // chest entry must win.
                Self.lift(key: "bench press", name: "Bench Press", skill: .shoulders, sessions: 12),
                Self.lift(key: "overhead press", name: "Overhead Press", skill: .shoulders, sessions: 5),
            ]),
        ]
        let merged = LogLiftsPresentation.merge(payloads)
        #expect(merged.map(\.key).sorted() == ["bench press", "overhead press"])
        let bench = merged.first { $0.key == "bench press" }
        #expect(bench?.sessions == 40)
        #expect(bench?.skill == .chest)
    }

    @Test("Merge keeps the later payload's entry when it has strictly more sessions")
    func mergePrefersHigherSessionsRegardlessOfOrder() {
        let payloads = [
            Self.payload(.chest, [Self.lift(key: "bench press", name: "Bench Press", skill: .chest, sessions: 5)]),
            Self.payload(.shoulders, [Self.lift(key: "bench press", name: "Bench Press", skill: .shoulders, sessions: 30)]),
        ]
        let merged = LogLiftsPresentation.merge(payloads)
        #expect(merged.count == 1)
        #expect(merged[0].sessions == 30)
        #expect(merged[0].skill == .shoulders)
    }

    @Test("Sort is most-done first: sessions desc, then repetitions desc, then name")
    func sortOrder() {
        let lifts = [
            Self.lift(key: "a", name: "Zercher Squat", skill: .quads, sessions: 10, repetitions: 100),
            Self.lift(key: "b", name: "Bench Press", skill: .chest, sessions: 40, repetitions: 400),
            Self.lift(key: "c", name: "Chest Dip", skill: .chest, sessions: 10, repetitions: 200),
            Self.lift(key: "d", name: "Ab Wheel", skill: .core, sessions: 10, repetitions: 100),
        ]
        let sorted = LogLiftsPresentation.sorted(lifts).map(\.name)
        // Bench Press: 40 sessions wins outright.
        // Chest Dip: 10 sessions, 200 reps beats the two 10/100 ties.
        // Ab Wheel vs Zercher Squat: same sessions and reps, name breaks the tie.
        #expect(sorted == ["Bench Press", "Chest Dip", "Ab Wheel", "Zercher Squat"])
    }

    @Test("Search is case- and diacritic-insensitive, and an empty query matches everything")
    func searchIsCaseAndDiacriticInsensitive() {
        let lifts = [
            Self.lift(key: "a", name: "Café Press", skill: .chest, sessions: 1),
            Self.lift(key: "b", name: "Chest Dip", skill: .chest, sessions: 1),
        ]
        #expect(LogLiftsPresentation.search(lifts, query: "cafe press").map(\.key) == ["a"])
        #expect(LogLiftsPresentation.search(lifts, query: "CAFÉ").map(\.key) == ["a"])
        #expect(LogLiftsPresentation.search(lifts, query: "  ").map(\.key) == ["a", "b"])
        #expect(LogLiftsPresentation.search(lifts, query: "").map(\.key) == ["a", "b"])
        #expect(LogLiftsPresentation.search(lifts, query: "nonexistent").isEmpty)
    }

    @Test("rows(_:query:) filters, sorts and carries the lift through for navigation")
    func rowsCombinesSearchAndSort() {
        let lifts = [
            Self.lift(key: "bench press", name: "Bench Press", skill: .chest, sessions: 5, repetitions: 50),
            Self.lift(key: "chest dip", name: "Chest Dip", skill: .chest, sessions: 20, repetitions: 200),
        ]
        let rows = LogLiftsPresentation.rows(lifts, query: "")
        #expect(rows.map(\.id) == ["chest dip", "bench press"])
        #expect(rows[0].skill == .chest)
        #expect(rows[0].lift.key == "chest dip")

        let narrowed = LogLiftsPresentation.rows(lifts, query: "bench")
        #expect(narrowed.map(\.id) == ["bench press"])
    }

    @Test("History status picks the most severe state across every loaded skill")
    func historyStatusSeverity() {
        let allSettled = [
            Self.payload(.chest, [], history: .complete),
            Self.payload(.back, [], history: .disabled),
        ]
        let settledState = LogLiftsPresentation.historyStatus(allSettled)?.state
        #expect(settledState == .complete || settledState == .disabled)

        let oneCounting = [
            Self.payload(.chest, [], history: .complete),
            Self.payload(.back, [], history: .counting),
        ]
        #expect(LogLiftsPresentation.historyStatus(oneCounting)?.state == .counting)

        let oneFailed = [
            Self.payload(.chest, [], history: .counting),
            Self.payload(.back, [], history: .failed),
        ]
        #expect(LogLiftsPresentation.historyStatus(oneFailed)?.state == .failed)

        #expect(LogLiftsPresentation.historyStatus([]) == nil)
    }
}
