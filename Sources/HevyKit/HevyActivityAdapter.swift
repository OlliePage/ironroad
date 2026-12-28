import Foundation
import IronroadCore

/// One mapped exercise entry and the record it became.
public struct HevyActivityRow: Sendable, Equatable {
    public let sourceExerciseIndex: Int
    public let record: ActivityRecord
}

/// Turns Hevy's cardio exercises into activity records for the shared
/// scorer. Lifting never sees these; `WorkoutAdapter` still skips them.
public enum HevyActivityAdapter {

    /// Standard templates only, by id (see the stage-2 plan's table for
    /// titles). The trailing group is the 14 templates the stage-2 plan
    /// originally left unmapped; the owner's 27 September 2026 answer to
    /// question 3 changed that: they score as `.mixedCardio` ("general
    /// cardio"), which carries no reference speed or power in
    /// `ActivityScoring.Rules.v6`, so the scorer always takes the flat
    /// duration-estimate path for them regardless of whether the Hevy
    /// template itself is `distance_duration` or `duration` typed.
    public static let activityByTemplateID: [String: ActivityType] = [
        "0222DB42": .rowing,
        "AC1BB830": .running, "243710DE": .running, "9283BABA": .running,
        "33EDD7DB": .walking,
        "1C34A172": .hiking,
        "B60A678F": .swimming,
        "D8F7F851": .cycling, "7FD2EC3E": .cycling, "213AB238": .cycling,
        "3303376C": .elliptical,
        "4377A52B": .stairClimbing, "4377A52C": .stairClimbing,
        "023947AB": .intervals,
        "040BA2E3": .jumpRope,
        "8C9D2928": .yoga,
        "EC2510CD": .pilates,
        // Q3 (owner, 27 Sep 2026): previously unmapped, now general cardio.
        "43573BB8": .mixedCardio, // Air Bike
        "5D99A2FA": .mixedCardio, // Ski Erg
        "084A67CA": .mixedCardio, // Battle Ropes
        "5E0DDACE": .mixedCardio, // Aerobics
        "A0D8FA1B": .mixedCardio, // Boxing
        "E23F1F2B": .mixedCardio, // Climbing
        "24A809EF": .mixedCardio, // Skating
        "84325755": .mixedCardio, // Skiing
        "911A58D3": .mixedCardio, // Snowboarding
        "7757171F": .mixedCardio, // Sled Push
        "B3B1D947": .mixedCardio, // Bear Crawl
        "115CC72C": .mixedCardio, // Burpee Broad Jumps
        "527DA061": .mixedCardio, // Stretching
        "79EF4E4F": .mixedCardio, // Warm Up
    ]

    /// Hevy's bikes that are only ever indoors. Its plain "Cycling" may be a
    /// road ride, so it keeps its distance.
    static let indoorBikeTemplateIDs: Set<String> = ["7FD2EC3E", "213AB238"]

    public static func isIndoorBike(_ templateID: String) -> Bool { indoorBikeTemplateIDs.contains(templateID) }

    /// The distance a mapped template's row is scored with (decision D1).
    public static func scoredDistance(_ metres: Double?, templateID: String) -> Double? {
        ActivityScoring.scoredDistance(
            metres, activity: activityByTemplateID[templateID], isIndoor: indoorBikeTemplateIDs.contains(templateID)
        )
    }

    /// The run, row or ride a template stands for, and whether its distance is
    /// part of what it is paid for. Nil for a lift and for anything a player made.
    public static func activity(of template: HevyExerciseTemplate) -> (type: ActivityType, countsDistance: Bool)? {
        guard template.isCustom == false, let id = template.id, let type = activityByTemplateID[id] else { return nil }
        return (type, measuresDistance(template) && !indoorBikeTemplateIDs.contains(id))
    }

    /// Steps and floors templates record no distance in metres.
    private static func measuresDistance(_ template: HevyExerciseTemplate) -> Bool { template.type == "distance_duration" }

    public static func rows(
        workout: HevyWorkout, workoutID: String, occurredAt: Date,
        templates: [String: HevyExerciseTemplate]
    ) -> [HevyActivityRow] {
        let windowStart = workout.startDate ?? occurredAt
        return (workout.exercises ?? []).enumerated().compactMap { index, exercise in
            guard let templateID = exercise.exerciseTemplateID,
                  let template = templates[templateID], template.isCustom == false,
                  let activity = activityByTemplateID[templateID] else { return nil }
            let counted = (exercise.sets ?? []).filter { set in
                switch set.type {
                case .normal?, .failure?, .dropset?: true
                default: false
                }
            }
            guard !counted.isEmpty else { return nil }
            return HevyActivityRow(sourceExerciseIndex: index, record: ActivityRecord(
                recordID: ActivityAwards.hevyRecordID(workoutID: workoutID, exerciseIndex: index),
                source: .hevy, sourceWorkoutID: workoutID, activity: activity,
                windowStart: windowStart, windowEnd: occurredAt, windowIsExact: false, occurredAt: occurredAt,
                activeSeconds: total(counted.map(\.durationSeconds)),
                elapsedSeconds: nil,
                distanceMetres: measuresDistance(template)
                    ? scoredDistance(total(counted.map(\.distanceMeters)), templateID: templateID) : nil,
                averageWatts: nil
            ))
        }
    }

    /// Nil if any counted set lacks the figure; NaN if any is unreadable,
    /// so the scorer rejects the row rather than summing it smaller.
    private static func total(_ values: [Double?]) -> Double? {
        var sum = 0.0
        for value in values {
            guard let value else { return nil }
            guard value.isFinite, value >= 0 else { return .nan }
            sum += value
        }
        return sum
    }
}
