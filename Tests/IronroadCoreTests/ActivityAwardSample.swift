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
    /// What the gear worn that day multiplied each skill's base by.
    var gear: [Skill: Double] = [:]
    /// The version that graded it. Version 7's rules price its base in each.
    var version = ScoringVersion.v7

    /// The ride an October report asked about: 38,459 XP for 15 minutes.
    static let fastRide = ActivityAwardSample(
        activity: .cycling, active: 900, elapsed: 900, metres: 15_315.3,
        levels: [.endurance: 21, .quads: 42, .glutes: 48], muscleMemory: [.endurance: 277])

    /// A quarter of an hour of a Health recording at 25 km/h.
    static let referenceRide = ActivityAwardSample(
        activity: .cycling, active: 900, elapsed: 900, metres: 6_250,
        levels: [.endurance: 21, .quads: 42, .glutes: 48])

    /// The fast ride by someone whose quads are far behind: every other lifting
    /// skill at 50 makes a lifting average of 47.
    static func behind(quads: Int = 17, version: ScoringVersion) -> ActivityAwardSample {
        var ride = fastRide
        ride.version = version
        ride.levels = Skill.lifting.reduce(into: [.endurance: 21]) { $0[$1] = $1 == .quads ? quads : 50 }
        return ride
    }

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

    private var bonuses: Double { weekend * (comeback ?? 1) * energy }

    private func graded(_ base: [Skill: Double]) throws -> WorkoutScoring.GradedAward {
        let totals = levels.reduce(into: [Skill: SkillTotals]()) { totals, held in
            totals[held.key] = SkillTotals(skill: held.key, earned: Double(LevelCurve.xp(forLevel: held.value)), granted: 0)
        }
        return try WorkoutScoring.grade(
            baseXPBySkill: base, version: version, totalsBefore: totals, creditedMultiplier: bonuses, gear: gear)
    }

    func earned(from base: [Skill: Double]) throws -> [Skill: Double] {
        try graded(base).progressionBeforeEnergy.mapValues { $0 * bonuses }
    }

    /// Kept with an award from version 8 on. An earlier one has to have its
    /// levels read back out of its XP.
    func gradedLevels(from base: [Skill: Double]) throws -> [Skill: GradedLevel]? {
        version.neglect == nil ? nil : try graded(base).levels
    }

    func basis(flexibilityMinutesEarlierToday: Double = 0) throws -> ActivityXPBasisPayload? {
        let score = try score(flexibilityMinutesEarlierToday: flexibilityMinutesEarlierToday)
        return try ActivityXPBasisPayload.workingOut(
            record: record, method: score.method, rules: .v7, grading: version, baseXP: score.skillShares,
            earned: earned(from: score.skillShares), muscleMemory: muscleMemory,
            weekendMultiplier: weekend, comebackMultiplier: comeback, energyMultiplier: energy,
            gradedLevels: gradedLevels(from: score.skillShares))
    }

    /// The muscle memory as a workout's detail carries it beside its tiles.
    var bonus: [WorkoutXPAttributionPayload] {
        Skill.allCases.compactMap { skill in muscleMemory[skill].map { .init(skill: skill, xp: $0) } }
    }

    func receipt(withBasis: Bool = true, flexibilityMinutesEarlierToday: Double = 0) throws -> ActivityReceiptPayload {
        let score = try score(flexibilityMinutesEarlierToday: flexibilityMinutesEarlierToday)
        let paid = try earned(from: score.skillShares)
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
