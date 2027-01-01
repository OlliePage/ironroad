import Foundation
import HevyKit
import IronroadCore
import Logging

/// Puts on the Log how each workout stands beside the last one, worse as plainly as better. Worked out as it is read
/// and never stored, so it moves when an earlier workout is deleted. No reply waits or fails for want of it.
struct ComparisonReplies: Sendable {
    let train: TrainService?
    let tracks: (any ActivityTrackStore)?
    let logger: Logger

    func add(to page: inout WorkoutHistoryPage, for caller: Caller) async {
        // With nothing to compare by, no preserved original is read for it.
        guard train != nil || tracks != nil else { return }
        do {
            // One shown as it was before a later edit has sets that nobody can see now.
            let frozen = try await page.frozenWorkoutIDs(among: page.workouts.map(\.id))
            let shown = page.workouts.filter { !frozen.contains($0.id) }
            let totals = Dictionary(page.workouts.map { ($0.id, $0.totalXPIncludingMuscleMemory) }, uniquingKeysWith: { first, _ in first })
            let found = try await comparisons(among: shown.filter(\.detailsAvailable).map(\.id), entries: shown.map(\.id),
                                              totals: totals, previousTotals: page.previousTotals, for: caller.user)
            for index in page.workouts.indices { page.workouts[index].comparison = found[page.workouts[index].id]?.counts }
        } catch { report(error) }
    }

    func add(to workout: inout WorkoutDetailPayload, for caller: Caller) async {
        let id = workout.id
        do {
            workout.comparison = try await comparisons(among: workout.detailsAvailable ? [id] : [], entries: [id],
                                                       totals: [id: workout.totalXPIncludingMuscleMemory], for: caller.user)[id]
        } catch { report(error) }
    }

    private func report(_ error: any Error) {
        logger.error("Could not compare workouts", metadata: ["error": .string(String(describing: error))])
    }

    private func comparisons(among lifts: [String], entries: [String], totals: [String: Double],
                             previousTotals: WorkoutHistoryPage.PreviousTotals? = nil, for user: UserID) async throws
        -> [String: WorkoutComparison] {
        var found: [String: WorkoutComparison] = [:]
        if let train, !lifts.isEmpty {
            found = try await train.comparisons(of: lifts, totals: totals, previousTotals: previousTotals, for: user)
        }
        for (id, stopped) in try await tracks?.stoppedShort(among: entries, for: user) ?? [:] {
            found[id, default: WorkoutComparison()].stopped = stopped
        }
        return found.filter { !$0.value.isEmpty }
    }
}

extension TrainService {
    /// - Parameter totals: what is already known of what workouts paid, by ID.
    func comparisons(of ids: [String], totals: [String: Double], previousTotals: WorkoutHistoryPage.PreviousTotals?,
                     for user: UserID) async throws -> [String: WorkoutComparison] {
        let exercises = try await workouts.againstLastTime(workoutIDs: ids, for: user)
        let templateIDs = Set(exercises.values.joined().filter { !$0.last.isEmpty }.compactMap(\.templateID)).sorted()
        let templates = templateIDs.isEmpty ? [:] : try await templates.knownTemplates(forIDs: templateIDs, for: user)
        let before = try await lastTimes(of: Set(ids), for: user)
        var totals = totals, found: [String: WorkoutComparison] = [:]
        let missing = Set(before.values.map(\.workoutID)).subtracting(totals.keys)
        if !missing.isEmpty {
            let load = previousTotals ?? { try await self.history.previousWorkoutTotals($0, for: user) }
            totals.merge(try await load(missing)) { current, _ in current }
        }
        for id in ids {
            let last = before[id]
            let leftOut = LoggedWorkouts.isLoggedHere(workoutID: id)
                ? try await workouts.stored(workoutID: id, for: user)?.submission.leftOut ?? [] : []
            found[id] = WorkoutComparison(
                exercises: (exercises[id] ?? []).map { lift in
                    .init(index: lift.exerciseIndex, title: lift.title, kind: OfferedSets.kind(lift.templateID.flatMap { templates[$0] }),
                          sets: lift.sets, last: lift.last)
                },
                leftOut: leftOut,
                gain: totals[id].flatMap { WorkoutPourPlan.gainOnLastTime(total: $0, last: last.flatMap { totals[$0.workoutID] }) },
                lastEndedAt: last?.endedAt)
        }
        return found
    }

    /// The workout before each of these that was the same routine, by the rule START gives last time's XP by
    /// (`runs(of:)`): its ID for one logged here, and for one of Hevy's a title that one of the player's routines has or had.
    private func lastTimes(of ids: Set<String>, for user: UserID) async throws -> [String: LiftDone] {
        let done = try await workouts.liftsDone(for: user), all = try await routines(for: user).all
        func routine(_ lift: LiftDone) -> String? {
            guard lift.isLoggedHere else {
                return all.first { $0.names.contains { !$0.title.isEmpty && $0.title == lift.title } }?.routine.id
            }
            guard let id = lift.routineID else { return nil }
            return all.first { $0.names.contains { $0.id == id } }?.routine.id ?? id
        }
        // Newest first, so each is the one before those of its routine still waiting for theirs.
        var waiting: [String: [String]] = [:], found: [String: LiftDone] = [:]
        for lift in done {
            guard let routine = routine(lift) else { continue }
            for id in waiting.removeValue(forKey: routine) ?? [] { found[id] = lift }
            if ids.contains(lift.workoutID) { waiting[routine] = [lift.workoutID] }
        }
        return found
    }
}
