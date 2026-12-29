import Foundation

/// The SQL diary_task table's own column order. A missing- or extra-column
/// problem walks `allCases` in this order, so two problems on one row
/// always print in the same, deterministic order.
public enum DiaryTaskColumn: String, CaseIterable, Sendable {
    case movement, movements, activities, count, repetitions, bodyMassRatio = "body_mass_ratio", kilograms,
         metres, seconds, minutes, windowHours = "window_hours", weeks
}

/// One to one with a case of `DiaryRequirement`. `columns` starts from the spec's table
/// (`docs/superpowers/specs/2026-09-23-content-pipeline-and-live-diaries-design.md`,
/// *The 22 kinds of check*), with the bounded-estimate extension below — the
/// columns a row of this kind must fill, and the only ones it may fill.
public enum DiaryCheckKind: String, CaseIterable, Sendable {
    case logLift = "log_lift", distinctLifts = "distinct_lifts", repsInOneSet = "reps_in_one_set",
         loadForReps = "load_for_reps", addedLoadForReps = "added_load_for_reps", estimatedMax = "estimated_max",
         estimatedMaxWithRepLimit = "estimated_max_with_rep_limit", estimatedTotal = "estimated_total", hold = "hold", volumeInOneSitting = "volume_in_one_sitting",
         totalVolume = "total_volume", totalReps = "total_reps", logActivity = "log_activity",
         logEachActivity = "log_each_activity", activityDistance = "activity_distance",
         activityPace = "activity_pace", activityDuration = "activity_duration", activityClimb = "activity_climb",
         totalDistance = "total_distance", totalDuration = "total_duration", totalClimb = "total_climb",
         climbWithin = "climb_within", weeksInARow = "weeks_in_a_row"

    public var columns: [DiaryTaskColumn] {
        switch self {
        case .logLift: [.movement]
        case .distinctLifts: [.movement, .count]
        case .repsInOneSet: [.movement, .repetitions]
        case .loadForReps: [.movement, .bodyMassRatio, .repetitions]
        case .addedLoadForReps: [.movement, .bodyMassRatio, .repetitions]
        case .estimatedMax: [.movement, .bodyMassRatio]
        case .estimatedMaxWithRepLimit: [.movement, .bodyMassRatio, .repetitions]
        case .estimatedTotal: [.movements, .bodyMassRatio]
        case .hold: [.movement, .seconds]
        case .volumeInOneSitting: [.movement, .kilograms]
        case .totalVolume: [.movement, .kilograms]
        case .totalReps: [.movement, .repetitions]
        case .logActivity: [.activities]
        case .logEachActivity: [.activities]
        case .activityDistance: [.activities, .metres]
        case .activityPace: [.activities, .metres, .minutes]
        case .activityDuration: [.activities, .minutes]
        case .activityClimb: [.activities, .metres]
        case .totalDistance: [.activities, .metres]
        case .totalDuration: [.activities, .minutes]
        case .totalClimb: [.activities, .metres]
        case .climbWithin: [.activities, .metres, .windowHours]
        case .weeksInARow: [.activities, .weeks, .minutes]
        }
    }
}

extension DiaryCheckKind {
    /// Builds the requirement this row's kind and numbers describe. Called
    /// only by `DiaryCatalogue.init`, only after `ContentChecker.problems`
    /// has returned empty — every optional this force-unwraps is guaranteed
    /// present, and every movement id is guaranteed to resolve, because the
    /// checker already refused a document where that would not hold. This
    /// function trusts that rather than re-checking it.
    func requirement(for row: DiaryTaskRow, movements: [String: DiaryLiftMatcher]) -> DiaryRequirement {
        func matcher(_ id: String?) -> DiaryLiftMatcher { movements[id!]! }
        func matcherList(_ cell: String?) -> [DiaryLiftMatcher] { ContentList.split(cell).map { movements[$0]! } }
        // Kept as an ordered array, not a `Set`, until each call site below
        // decides whether it needs the order (`logEachOuting`, one entry
        // per activity as written) or not (every other case, `Set(kinds)`).
        let kinds = ContentList.split(row.activities).compactMap { DiaryOutingKind(rawValue: $0) }

        switch self {
        case .logLift: return .logLift(matcher(row.movement))
        case .distinctLifts: return .distinctLifts(matcher(row.movement), count: row.count!)
        case .repsInOneSet: return .repetitionsInSet(matcher(row.movement), repetitions: Double(row.repetitions!))
        case .loadForReps:
            return .loadForRepetitions(matcher(row.movement), bodyMassRatio: row.bodyMassRatio!, repetitions: Double(row.repetitions!))
        case .addedLoadForReps:
            return .addedLoadForRepetitions(matcher(row.movement), bodyMassRatio: row.bodyMassRatio!, repetitions: Double(row.repetitions!))
        case .estimatedMax: return .estimatedMax(matcher(row.movement), bodyMassRatio: row.bodyMassRatio!)
        case .estimatedMaxWithRepLimit:
            return .estimatedMaxWithRepLimit(matcher(row.movement), bodyMassRatio: row.bodyMassRatio!, maximumRepetitions: Double(row.repetitions!))
        case .estimatedTotal: return .estimatedTotal(matcherList(row.movements), bodyMassRatio: row.bodyMassRatio!)
        case .hold: return .holdSeconds(matcher(row.movement), seconds: row.seconds!)
        case .volumeInOneSitting: return .volumeInSitting(matcher(row.movement), kilograms: row.kilograms!)
        case .totalVolume: return .lifetimeVolume(matcher(row.movement), kilograms: row.kilograms!)
        case .totalReps: return .lifetimeRepetitions(matcher(row.movement), repetitions: Double(row.repetitions!))
        case .logActivity: return .logOuting(Set(kinds))
        case .logEachActivity: return .logEachOuting(kinds.map { [$0] })
        case .activityDistance: return .outingDistance(Set(kinds), metres: row.metres!)
        case .activityPace: return .outingPace(Set(kinds), metres: row.metres!, seconds: row.minutes! * 60)
        case .activityDuration: return .outingDuration(Set(kinds), seconds: row.minutes! * 60)
        case .activityClimb: return .outingAscent(Set(kinds), metres: row.metres!)
        case .totalDistance: return .totalDistance(Set(kinds), metres: row.metres!)
        case .totalDuration: return .totalDuration(Set(kinds), seconds: row.minutes! * 60)
        case .totalClimb: return .totalAscent(Set(kinds), metres: row.metres!)
        case .climbWithin: return .ascentWithin(Set(kinds), metres: row.metres!, windowSeconds: row.windowHours! * 3_600)
        case .weeksInARow: return .weeksInARow(Set(kinds), weeks: row.weeks!, minimumSecondsPerWeek: row.minutes! * 60)
        }
    }
}
