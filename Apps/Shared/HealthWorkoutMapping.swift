import Foundation
import HealthKit
import IronroadCore

/// Turns a workout recorded in Apple Health into the value Ironroad scores.
///
/// The iPhone and the Watch may both read the same outing, and the server
/// compares what the two send, so there is one mapping and both apps use it.
/// It carries no heart-rate reading: only the iPhone reads those, and adds
/// them itself. It is not in `Orchestration`, which the watch-face extension
/// and the package compile without HealthKit.
enum HealthWorkoutMapping {
    /// `includingUnscoredActivities` admits workouts Ironroad never scores
    /// (strength, yoga and the rest) as `.other`, for the maximum-heart-rate
    /// read only; the scoring path never asks for them.
    ///
    /// Stage 3: `activityType(for:)` is also consulted, independent of
    /// `includingUnscoredActivities`, so a workout of one of the five types
    /// (yoga, Pilates, golf, tennis, badminton) the legacy table maps to
    /// nothing is still admitted here — as legacy `.other`, exactly as
    /// `includingUnscoredActivities` already admits an unmapped type — with
    /// its D6 `activityType` carried alongside. `CardioAwardStore` decides,
    /// from its own scoring version, whether a `.other` workout is even kept
    /// once read: nothing changes while `ScoringVersion.current.activity`
    /// is nil.
    ///
    /// What Ironroad put into Health itself is left out, whatever it is: a
    /// lift logged here or a run recorded here is paid when it is saved, and
    /// its copy in Health is neither paid nor asked about. Only the
    /// maximum-heart-rate read takes it, because a maximum is a maximum.
    /// `sourceBundle` stands in for the workout's own in a test.
    static func workout(
        from workout: HKWorkout,
        includingUnscoredActivities: Bool = false,
        sourceBundle: String? = nil
    ) -> RecordedCardioWorkout? {
        guard includingUnscoredActivities
            || !isIronroads(sourceBundle ?? workout.sourceRevision.source.bundleIdentifier) else { return nil }
        let mappedActivityType = activityType(for: workout.workoutActivityType)
        guard let activity = activity(for: workout.workoutActivityType)
            ?? ((includingUnscoredActivities || mappedActivityType != nil) ? CardioActivity.other : nil)
        else { return nil }
        let energy = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?
            .sumQuantity()?
            .doubleValue(for: .kilocalorie())
        let averageWatts = mappedActivityType == .cycling
            ? workout.statistics(for: HKQuantityType(.cyclingPower))?
                .averageQuantity()?
                .doubleValue(for: .watt())
            : nil
        let productType = workout.sourceRevision.productType ?? ""
        let isFromWatch = productType.localizedCaseInsensitiveContains("watch")
            || workout.sourceRevision.source.name.localizedCaseInsensitiveContains("watch")
        return RecordedCardioWorkout(
            id: workout.uuid.uuidString.lowercased(),
            activity: activity,
            start: workout.startDate,
            end: workout.endDate,
            heartRateSamples: [],
            activeEnergyKilocalories: energy,
            distanceMetres: workout.metres,
            activityType: mappedActivityType,
            activeSeconds: workout.duration,
            averageWatts: averageWatts,
            isIndoor: workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool ?? false,
            isFromWatch: isFromWatch
        )
    }

    /// The iPhone and iPad app, or the Watch's, whose name begins with it.
    static func isIronroads(_ bundle: String) -> Bool {
        let own = "uk.co.ollie.ironroad"
        return bundle == own || bundle.hasPrefix(own + ".")
    }

    // MARK: - The activity table

    /// The one place HealthKit's activity vocabulary meets the app's.
    ///
    /// Nil means "not a cardio workout for Ironroad": strength work is
    /// Hevy's (scoring it here would pay the same session twice), yoga,
    /// mobility and cool-downs are `pr-flex-prayer`'s, and anything
    /// unlisted scores nothing rather than being folded somewhere on a
    /// hunch — widen this table, with a test, rather than add a default.
    static func activity(for type: HKWorkoutActivityType) -> CardioActivity? {
        switch type {
        case .walking: .walking
        case .hiking: .hiking
        case .running, .trackAndField: .running
        case .cycling, .handCycling: .cycling
        case .swimming, .waterFitness: .swimming
        case .rowing: .rowing
        case .elliptical: .elliptical
        case .stairClimbing, .stairs, .stepTraining: .stairClimbing
        case .highIntensityIntervalTraining: .intervalTraining
        case .crossTraining: .crossTraining
        case .mixedCardio, .cardioDance, .swimBikeRun, .crossCountrySkiing,
             .paddleSports, .skatingSports, .soccer, .basketball, .tennis,
             .badminton, .squash, .boxing, .kickboxing, .martialArts, .climbing:
            .mixedCardio
        case .jumpRope: .jumpRope
        default: nil
        }
    }

    /// Stage 3, Task 6: the same HealthKit vocabulary, mapped into D6's
    /// richer `ActivityType` instead of `CardioActivity`. Unlike `activity`
    /// above, this keeps tennis, badminton, golf, yoga and Pilates apart
    /// (today's folding into `.mixedCardio`, or into nothing at all, is
    /// `activity(for:)`'s own reduction — `ActivityScoring`'s registry has a
    /// rule for each of these five on its own). Everything else nil: widen
    /// this table, with a test, rather than add a default.
    static func activityType(for type: HKWorkoutActivityType) -> ActivityType? {
        switch type {
        case .walking: .walking
        case .hiking: .hiking
        case .running, .trackAndField: .running
        case .cycling, .handCycling: .cycling
        case .swimming, .waterFitness: .swimming
        case .rowing: .rowing
        case .elliptical: .elliptical
        case .stairClimbing, .stairs, .stepTraining: .stairClimbing
        case .highIntensityIntervalTraining: .intervals
        case .crossTraining: .crossTraining
        case .mixedCardio, .cardioDance, .swimBikeRun, .crossCountrySkiing,
             .paddleSports, .skatingSports, .soccer, .basketball, .squash,
             .boxing, .kickboxing, .martialArts, .climbing:
            .mixedCardio
        case .jumpRope: .jumpRope
        case .tennis: .tennis
        case .badminton: .badminton
        case .golf: .golf
        case .yoga: .yoga
        case .pilates: .pilates
        default: nil
        }
    }
}

extension HKWorkout {
    /// How far it went. A row's distance may be in its samples and not in Health's own total.
    var metres: Double? {
        let sum = totalDistance ?? (workoutActivityType == .rowing ? statistics(for: HKQuantityType(.distanceRowing))?.sumQuantity() : nil)
        return sum?.doubleValue(for: .meter())
    }
}
