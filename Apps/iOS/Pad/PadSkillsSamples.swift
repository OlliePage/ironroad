#if DEBUG
import Foundation
import IronroadCore

/// Made-up training for `--ironroad-open=skills`, so a picture of the page has
/// rows in it. Every read it stands in for is answered here: none is sent.
struct SkillsSamples: Sendable {
    enum Answer: String, Sendable { case filled, loading, failed, empty }

    let answer: Answer

    var ledger: PhoneSkillLedgerRequest {
        { skill in try await reply(Self.ledger(skill, isEmpty: answer == .empty)) }
    }

    var olderLedger: PhoneSkillLedgerPageRequest {
        { skill, _ in try await reply(Self.older(skill)) }
    }

    var lifts: @Sendable (URL, String, Skill) async throws -> SkillLiftsPayload {
        { _, _, skill in try await reply(Self.lifts(skill, isEmpty: answer == .empty)) }
    }

    func history(of lift: LiftRecordPayload, skill: Skill) -> PadLiftHistory.Read {
        { try await rows(lift, skill) }
    }

    private func rows(_ lift: LiftRecordPayload, _ skill: Skill) async throws -> [LiftHistoryRow] {
        SkillLiftsPresentation.historyRows(try await reply(Self.history(lift, skill)))
    }

    func workout(for entry: SkillLedgerEntryPayload, skill: Skill) -> WorkoutDetailPayload? {
        guard answer == .filled, let index = entry.exerciseIndex else { return nil }
        let share = entry.xp / Double(max(1, entry.setCount))
        let sets = (0..<entry.setCount).map { set in
            WorkoutSetPayload(index: set + 1, type: "normal", weightKilograms: 75, repetitions: Double(7 - min(2, set)),
                distanceMetres: nil, durationSeconds: nil, rpe: 9,
                attributions: [.init(skill: skill, xp: share)], isScored: true, message: nil)
        }
        let warmUp = WorkoutSetPayload(index: 0, type: "warmup", weightKilograms: 40, repetitions: 10, distanceMetres: nil,
            durationSeconds: nil, rpe: nil, attributions: [], isScored: true, message: nil)
        let exercise = WorkoutExercisePayload(index: index, title: entry.exerciseTitle ?? "",
                                              templateID: entry.exerciseTemplateID, sets: [warmUp] + sets)
        return WorkoutDetailPayload(id: entry.workoutID, title: entry.workoutTitle, startedAt: nil, endedAt: entry.occurredAt,
            attributions: exercise.attributions, exercises: [exercise], detailsAvailable: true, detailMessage: nil)
    }

    /// The whole workout a run was part of.
    func workout(around entry: SkillLedgerEntryPayload) -> WorkoutDetailPayload? {
        guard let id = entry.parentWorkoutID else { return nil }
        let parts = Self.entries(.chest).prefix(2).compactMap { workout(for: $0, skill: .chest) }
        guard !parts.isEmpty else { return nil }
        return WorkoutDetailPayload(id: id, title: entry.parentWorkoutTitle ?? "", startedAt: nil, endedAt: entry.occurredAt,
            attributions: [.init(skill: .chest, xp: parts.flatMap(\.attributions).reduce(0) { $0 + $1.xp })],
            exercises: parts.flatMap(\.exercises),
            detailsAvailable: true, detailMessage: nil)
    }

    /// What the word opens beside `skill`.
    static func record(_ word: String, for skill: Skill) -> [SkillsRoute]? {
        let entries = ledger(skill, isEmpty: false).entries
        switch word {
        case "history": return SkillsOpen.path(skill, .xpHistory)
        case "lift": return lifts(skill, isEmpty: false).lifts.first.map { SkillsOpen.path(skill, .lift($0)) }
        case "sets", "mindful", "workout":
            // The connection's version is 0 until it is changed, and the demo never changes it.
            guard let route = entries.lazy.compactMap({ SkillsRoute.opened(by: $0, of: skill, version: version) }).first
            else { return nil }
            return SkillsOpen.path(skill, .xpHistory, pushed: [route])
        default: return nil
        }
    }

    // MARK: - The rows

    private static let version = 0

    private func reply<Value: Sendable>(_ value: @autoclosure () -> Value) async throws -> Value {
        switch answer {
        case .filled, .empty: return value()
        case .failed: throw SkillsAPIError.transport
        case .loading:
            try await Task.sleep(for: .seconds(3_600))
            throw CancellationError()
        }
    }

    /// Monday 5 October 2026, 18:40 in London.
    private static let today = Date(timeIntervalSince1970: 1_791_222_000)
    private static func ago(_ days: Double) -> Date { today.addingTimeInterval(-days * 86_400) }

    private static func exercises(_ skill: Skill) -> [(name: String, title: String, template: String, times: Int, best: Double?)] {
        switch skill {
        case .chest: [("Bench Press", "Bench Press (Barbell)", "79D0BB3A", 512, 92.5),
                      ("Cable Fly Crossovers", "Cable Fly Crossovers", "651F844C", 148, 27.5),
                      ("Incline Bench Press", "Incline Bench Press (Dumbbell)", "07B38369", 84, 37.3)]
        case .core: [("Plank", "Plank", "C6C9B8A0", 41, nil)]
        case .back: [("Pull Up", "Pull Up", "1B2B1E7C", 1_204, nil), ("Deadlift", "Deadlift (Barbell)", "C6272009", 212, 160),
                     ("Lat Pulldown", "Lat Pulldown (Cable)", "6A6C31A5", 148, 72.5),
                     ("Seated Cable Row", "Seated Cable Row - Bar Grip", "F1D60854", 96, 80),
                     ("Bent Over Row", "Bent Over Row (Barbell)", "sample-none", 40, 70),
                     ("T Bar Row", "T Bar Row", "sample-none-2", 12, 65), ("Chin Up", "Chin Up", "sample-none-3", 9, nil)]
        default: [("Overhead Press", "Overhead Press (Barbell)", "7B8D84E8", 96, 55),
                  ("Lateral Raise", "Lateral Raise (Dumbbell)", "422B08F1", 61, 14)]
        }
    }

    private static func ledger(_ skill: Skill, isEmpty: Bool) -> SkillLedgerPayload {
        let weeks = SkillWeeklyXP.weekStarts(containing: today)
        let shape = [2_400.0, 3_600, 4_800, 6_100, 1_900, 9_600, 13_800, 18_600, 24_900, 31_200, 36_900, 39_210]
        let effects = skill == .core ? [
            SkillActiveEffectPayload(id: "neglect", title: "Neglect bonus",
                detail: "Core gains more XP until it catches up with your lifting average",
                sourceKind: "neglect_bonus", effectKind: "xp_multiplier", expiresAt: nil)] : []
        return SkillLedgerPayload(skill: skill.rawValue, displayName: skill.displayName, activeEffects: isEmpty ? [] : effects,
            entries: isEmpty ? [] : entries(skill), hasMore: !isEmpty && skill.isLifting, nextCursor: isEmpty ? nil : "older",
            weeklyXP: zip(weeks, shape).map { WeeklyXPPayload(weekStart: $0, xp: isEmpty ? 0 : $1) }, todayXP: nil)
    }

    private static func older(_ skill: Skill) -> SkillLedgerPayload {
        SkillLedgerPayload(skill: skill.rawValue, displayName: skill.displayName, activeEffects: [], entries: [], hasMore: false)
    }

    private static func entries(_ skill: Skill) -> [SkillLedgerEntryPayload] {
        guard skill.isLifting else { return health(skill) }
        let exercises = exercises(skill)
        var rows = (0..<8).map { index in
            let exercise = exercises[index % exercises.count]
            return SkillLedgerEntryPayload(id: "sample-\(index)", workoutID: "sample-workout-\(index / 2)", workoutTitle: "Push A",
                occurredAt: ago(Double(index / 2) * 7), exerciseIndex: index % 2, exerciseTitle: exercise.title,
                exerciseTemplateID: exercise.template, setCount: index % 2 == 0 ? 5 : 3,
                xp: 21_430 - Double(index) * 1_257, kind: "earned", detailsAvailable: true)
        }
        rows.insert(SkillLedgerEntryPayload(id: "sample-lamp", workoutID: "lamp", workoutTitle: "Lamp", occurredAt: ago(9),
            exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: 2_500, kind: "granted", detailsAvailable: false), at: 5)
        rows.append(SkillLedgerEntryPayload(id: "sample-adjustment", workoutID: "projection:1",
            workoutTitle: "Progression adjustment", occurredAt: ago(30), exerciseIndex: nil, exerciseTitle: nil, setCount: 0,
            xp: 69, kind: SkillLedgerEntryKind.projectionAdjustment, detailsAvailable: false))
        return rows
    }

    private static func health(_ skill: Skill) -> [SkillLedgerEntryPayload] {
        (0..<6).map { index in
            let isMindful = skill == .prayer
            let award = "derived-0b2f6c1e-5a7d-4f3b-9c8e-1d2a3b4c5d6\(index)"
            return SkillLedgerEntryPayload(id: "sample-\(index)",
                workoutID: isMindful || skill == .flexibility ? award : "activity-health-\(index)",
                workoutTitle: isMindful ? "Mindful minutes" : skill == .flexibility ? "Mobility" : "Running",
                occurredAt: ago(Double(index) * 2.6 + 2), exerciseIndex: nil, exerciseTitle: nil, setCount: 0,
                xp: 1_840 - Double(index) * 131, kind: "earned", detailsAvailable: false,
                parentWorkoutID: skill == .endurance && index == 1 ? "sample-workout-0" : nil,
                parentWorkoutTitle: skill == .endurance && index == 1 ? "Push A" : nil)
        }
    }

    private static func lifts(_ skill: Skill, isEmpty: Bool) -> SkillLiftsPayload {
        let lifts: [LiftRecordPayload] = isEmpty ? [] : exercises(skill).map { exercise in
            let next = [100, 500, 1_000, 2_500].first { $0 > exercise.times } ?? 5_000
            let repetitions = exercise.times * 20 - 42
            return LiftRecordPayload(key: exercise.name.lowercased(), name: exercise.name, skill: skill,
                variants: [LiftVariantPayload(templateID: exercise.template, title: exercise.title, mark: nil, sessions: exercise.times)],
                sessions: exercise.times, workingSets: exercise.times * 4 + 13, repetitions: repetitions,
                bestEstimatedOneRepMaxKilograms: exercise.best, lifetimeVolumeKilograms: Double(exercise.times) * 1_195.6,
                firstLoggedAt: Date(timeIntervalSince1970: 1_610_623_800),
                milestones: [LiftMilestonePayload(unit: .repetitions, threshold: 10_000, reachedAt: ago(63), workoutID: "sample"),
                             LiftMilestonePayload(unit: .sessions, threshold: 500, reachedAt: ago(91), workoutID: "sample"),
                             LiftMilestonePayload(unit: .sessions, threshold: 100, reachedAt: ago(1_698), workoutID: "sample"),
                             LiftMilestonePayload(unit: .repetitions, threshold: 1_000, reachedAt: ago(1_915), workoutID: "sample")]
                    .filter { $0.threshold <= ($0.unit == .sessions ? exercise.times : repetitions) },
                nextMilestone: LiftNextMilestonePayload(unit: .sessions, threshold: next, remaining: next - exercise.times,
                                                        progress: Double(exercise.times) / Double(next)))
        }
        return SkillLiftsPayload(skill: skill, lifts: lifts, tried: lifts.count, total: lifts.count,
                                 history: LiftHistoryStatusPayload(state: .complete, workoutsCounted: 0, countedFrom: nil))
    }

    private static func history(_ lift: LiftRecordPayload, _ skill: Skill) -> LiftSessionsPayload {
        let sessions = (0..<9).map { (week: Int) -> LiftSessionPayload in
            let sets = [7.0, 6, 6, 5].map {
                LiftSessionSetPayload(mark: nil, loadKind: .load, weightKilograms: week < 3 ? 75 : 72.5, repetitions: $0)
            }
            let best = WorkoutNewBestPayload(key: lift.key, name: lift.name, skill: skill,
                templateID: lift.variants.first?.templateID ?? "", exerciseIndex: 0, setIndex: 0, weightKilograms: 75,
                repetitions: 7, previousEstimatedOneRepMaxKilograms: 90 - Double(week),
                estimatedOneRepMaxKilograms: 92.5 - Double(week))
            return LiftSessionPayload(workoutID: "sample-\(week)", endedAt: ago(Double(week) * 7), sets: sets,
                                      newBest: week % 2 == 0 ? best : nil)
        }
        return LiftSessionsPayload(skill: skill, key: lift.key, name: lift.name, sessions: sessions)
    }
}
#endif
