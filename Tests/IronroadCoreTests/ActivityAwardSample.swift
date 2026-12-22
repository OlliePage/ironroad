import Foundation
@testable import IronroadCore

/// One activity award as the server stores it: the record scored by the real
/// rules, then each skill's share multiplied at the level held before it.
struct ActivityAwardSample {
    static let endedAt = Date(timeIntervalSince1970: 1_792_068_900)

    var activity: ActivityType
    var source: ActivitySource = .health
    var active: Double?
    var elapsed: Double?
    var metres: Double?
    var watts: Double?
    var heartRateBaseXP: Double?
    var levels: [Skill: Int]
    /// As shown: already after both bonuses and Energy, like `earned`.
    var muscleMemory: [Skill: Double] = [:]
    var weekend = 1.0
    var comeback: Double?
    var energy = 1.0

    /// The ride an October report asked about: 38,459 XP for 15 minutes.
    static let fastRide = ActivityAwardSample(
        activity: .cycling, active: 900, elapsed: 900, metres: 15_315.3,
        levels: [.endurance: 21, .quads: 42, .glutes: 48], muscleMemory: [.endurance: 277])

    /// A quarter of an hour of a Health recording at 25 km/h.
    static let referenceRide = ActivityAwardSample(
        activity: .cycling, active: 900, elapsed: 900, metres: 6_250,
        levels: [.endurance: 21, .quads: 42, .glutes: 48])

    var record: ActivityRecord {
        let isHealth = source == .health
        let start = Self.endedAt.addingTimeInterval(-(elapsed ?? active ?? 900))
        return ActivityRecord(
            recordID: isHealth ? "health-a" : "hevy-w-4", source: source, sourceWorkoutID: isHealth ? "a" : "w",
            activity: activity, windowStart: start, windowEnd: Self.endedAt, windowIsExact: isHealth,
            occurredAt: Self.endedAt, activeSeconds: active, elapsedSeconds: elapsed, distanceMetres: metres,
            averageWatts: watts, heartRateBaseXP: heartRateBaseXP)
    }

    func score(flexibilityMinutesEarlierToday: Double = 0) throws -> ActivityScore {
        try ActivityScoring.score(
            record.evidence(flexibilityMinutesEarlierToday: flexibilityMinutesEarlierToday), version: .v7)
    }

    func earned(from base: [Skill: Double]) -> [Skill: Double] {
        Dictionary(uniqueKeysWithValues: base.map { skill, xp in
            (skill, xp * ScoringVersion.v7.levelMultiplier(forLevel: levels[skill] ?? 1) * weekend * (comeback ?? 1) * energy)
        })
    }

    func basis(flexibilityMinutesEarlierToday: Double = 0) throws -> ActivityXPBasisPayload? {
        let score = try score(flexibilityMinutesEarlierToday: flexibilityMinutesEarlierToday)
        return ActivityXPBasisPayload.workingOut(
            record: record, method: score.method, rules: .v7, grading: .v7, baseXP: score.skillShares,
            earned: earned(from: score.skillShares), muscleMemory: muscleMemory,
            weekendMultiplier: weekend, comebackMultiplier: comeback, energyMultiplier: energy)
    }

    /// The muscle memory as a workout's detail carries it beside its tiles.
    var bonus: [WorkoutXPAttributionPayload] {
        Skill.allCases.compactMap { skill in muscleMemory[skill].map { .init(skill: skill, xp: $0) } }
    }

    func receipt(withBasis: Bool = true, flexibilityMinutesEarlierToday: Double = 0) throws -> ActivityReceiptPayload {
        let score = try score(flexibilityMinutesEarlierToday: flexibilityMinutesEarlierToday)
        let paid = earned(from: score.skillShares)
        return ActivityReceiptPayload(
            activityID: ActivityAwards.activityID(foundingRecordID: record.recordID), activity: activity,
            title: ActivityDisplayCopy.title(for: activity), method: score.method,
            explanation: score.explanation.message, evidenceLabel: ActivityReceipts.evidenceLabel(for: score.method),
            speedFactor: score.speedFactor,
            credited: Skill.allCases.compactMap { skill in paid[skill].map { .init(skill: skill, xp: $0) } },
            sources: [.init(source: source, state: .founding, isPaying: true)],
            sourcesLine: ActivityReceiptCopy.recordedInHealth.message, revisions: [], question: nil,
            settled: true, finds: [],
            measurements: ActivityMeasurementsPayload(
                startedAt: record.windowIsExact ? record.windowStart : nil, endedAt: record.windowEnd,
                activeSeconds: active, elapsedSeconds: elapsed, distanceMetres: metres, averageWatts: watts),
            basis: withBasis ? try basis(flexibilityMinutesEarlierToday: flexibilityMinutesEarlierToday) : nil)
    }
}

/// `first` and `second` agree to a millionth: figures worked by hand or by
/// another order of the same multiplications.
func isClose(_ first: Double?, _ second: Double, within tolerance: Double = 1e-6) -> Bool {
    first.map { abs($0 - second) <= tolerance } ?? false
}
