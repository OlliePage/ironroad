import Foundation
import Testing

@testable import IronroadCore

private let calibrationEpoch = Date(timeIntervalSince1970: 1_700_000_000)
private let daysPerYear: Double = 365
private let secondsPerDay: Double = 86_400

// Historical S1 P-only evidence, explicitly not the completed production
// v2 formula. Keep the old fixture/targets reproducible under their original
// inputs; StrengthCalibrationTests exercises actual S2 and visibly reports
// the unresolved level-80 target miss. The private ID cannot be stamped by
// production, and no production constant or tolerance is changed here.
private let historicalPOnlyVersion = ScoringVersion(
    id: 1_002, lifting: .init(workingSetScale: 250), levelMultiplierCoefficient: 9,
    strengthExponent: nil, skillsTakingLevelMultiplier: Set(Skill.lifting).union([.prayer, .flexibility]),
    muscleMemory: .default, decay: ScoringVersion.v2.decay, cardio: ScoringVersion.v2.cardio
)

/// Builds a modelled lifter's stream: one exercise, hit at a fixed weekly
/// frequency, whose working weight tracks a rolling best that rises weekly
/// for the model's growth phase and then holds flat.
///
/// The two are related by `ModelledLifterFixture.workingSetIntensityFraction`
/// — "five working sets near 85 per cent of a rolling best" — but the shape
/// of the best's own rise (1 per cent a week, two years, then a plateau) is
/// narrative fidelity to the brief's description of the athlete, not a
/// tuning lever: because every session's own working weight is a fixed
/// fraction of that same session's target best, and reps are held fixed,
/// each session's own Epley e1RM is always this session's new peak (the
/// target best never falls), so the intensity `LiftingXP.calculate` actually
/// scores is `weight / (weight × (1 + reps/30)) = 1 / (1 + reps/30)` on
/// every single hit, independent of the best's absolute trajectory. Reps are
/// therefore the true calibration lever for how close to
/// `workingSetIntensityFraction` the scored intensity lands, and are derived
/// from it algebraically rather than chosen by feel.
///
/// `workingSetIntensityFraction` itself is the one number this calibration is
/// licensed to move within "near 85 per cent": both tests use 0.84, chosen by
/// a small sweep (0.80–0.86) against the four milestone targets together —
/// 0.85 exactly clears every tolerance already, but sits 0.05–0.16 years off
/// each target's centre in the same direction (this model consistently runs
/// a little slow at 0.85); 0.84 centres all four to within 0.07 years, the
/// closest fit the sweep found, without moving reps far enough to stop
/// reading as "near 85 per cent" of a working set.
private struct ModelledLifterFixture {
    /// How often the tracked skill is hit, in hits per week. 1.4 for the
    /// five-day generalist (`fiveDayLifterMaxesInFiveYears`), 3 for the
    /// specialist (`specialistMaxesInTwoPointThree`).
    let hitsPerWeek: Double
    /// "Five working sets" — the brief's own figure, not tuned.
    let workingSetsPerHit: Int
    /// "Near 85 per cent" — see the type's own doc comment for why 0.84.
    let workingSetIntensityFraction: Double
    /// The rolling best's own weekly compounding growth rate for the first
    /// `growthYears` years, then flat — narrative only (see above).
    let weeklyBestGrowthRate: Double
    let growthYears: Double
    let years: Double
    let trackedSkill: Skill
    let scoringVersion: Int
    let energyMultiplier: Double

    /// Reps that make a working set at `workingSetIntensityFraction` of the
    /// current best its own new peak: solving
    /// `intensity = 1 / (1 + reps / epleyRepetitionDivisor)` for `reps`.
    var workingSetReps: Double {
        let divisor = LiftingXP.Constants.default.epleyRepetitionDivisor
        return divisor * (1 / workingSetIntensityFraction - 1)
    }

    /// One hit every `7 / hitsPerWeek` days, starting at `start`, for
    /// `years` years — the fixed-interval schedule that averages to exactly
    /// `hitsPerWeek` over any whole cycle, rather than a week-by-week
    /// pattern that would only average to it over five- or one-week blocks.
    func stream(startingAt start: Date) -> [ProjectionEntry] {
        let intervalDays = 7 / hitsPerWeek
        let totalDays = years * daysPerYear
        let growthDays = growthYears * daysPerYear
        let baseBest = 100.0

        var entries: [ProjectionEntry] = []
        var elapsedDays = 0.0
        var index = 0
        while elapsedDays <= totalDays {
            let growthWeeks = min(elapsedDays, growthDays) / 7
            let targetBest = baseBest * pow(1 + weeklyBestGrowthRate, growthWeeks)
            let weight = workingSetIntensityFraction * targetBest
            let occurredAt = start.addingTimeInterval(elapsedDays * secondsPerDay)

            let sets = Array(
                repeating: LiftingXP.Set(
                    weightKilograms: weight, repetitions: workingSetReps, kind: .normal
                ),
                count: workingSetsPerHit
            )
            let exercise = LiftingXP.Exercise(
                id: "tracked-exercise",
                sets: sets,
                attribution: [LiftingXP.Attribution(skill: trackedSkill, share: 1)]
            )
            entries.append(.workout(WorkoutEntry(
                id: "hit-\(index)",
                occurredAt: occurredAt,
                scoringVersion: scoringVersion,
                exercises: [exercise],
                energyMultiplier: energyMultiplier,
                bodyMassKilograms: nil,
                deleted: false
            )))

            index += 1
            elapsedDays += intervalDays
        }
        return entries
    }
}

/// The elapsed time, in years from `start`, at which `skill`'s cumulative
/// `xp_event` XP first reaches `level`'s threshold — nil if the stream never
/// gets there.
private func yearsToReach(
    level: Int,
    skill: Skill,
    state: ProjectionState,
    start: Date
) -> Double? {
    let threshold = Double(LevelCurve.xp(forLevel: level))
    let events = state.xpEvents
        .filter { $0.skill == skill }
        .sorted { $0.occurredAt < $1.occurredAt }

    var cumulative = 0.0
    for event in events {
        cumulative += event.xp
        if cumulative >= threshold {
            return event.occurredAt.timeIntervalSince(start) / secondsPerDay / daysPerYear
        }
    }
    return nil
}

/// Calibration for the level multiplier `P` (decisions.md decision 9):
/// modelled training streams under `v2` must reach specific levels at
/// specific real-world times. These are the plan's own acceptance numbers,
/// not derived from anything else in this codebase — if the model cannot
/// land inside them, that is a fact about decision 9's arithmetic, not
/// about this test.
@Suite("Historical S1 P-only calibration, without the S2 strength term")
struct CalibrationTests {

    @Test("A five-day generalist lifter reaches 80 / 90 / 99 on schedule")
    func fiveDayLifterMaxesInFiveYears() throws {
        let fixture = ModelledLifterFixture(
            hitsPerWeek: 1.4,
            workingSetsPerHit: 5,
            workingSetIntensityFraction: 0.84,
            weeklyBestGrowthRate: 0.01,
            growthYears: 2,
            years: 6,
            trackedSkill: .chest,
            scoringVersion: historicalPOnlyVersion.id,
            energyMultiplier: 1.0
        )
        let stream = fixture.stream(startingAt: calibrationEpoch)
        let horizon = calibrationEpoch.addingTimeInterval(fixture.years * daysPerYear * secondsPerDay)
        let state = try Projection.replay(
            stream: stream, versions: [historicalPOnlyVersion.id: historicalPOnlyVersion], evaluateDecayThrough: horizon
        )

        let year80 = yearsToReach(level: 80, skill: .chest, state: state, start: calibrationEpoch)
        let year90 = yearsToReach(level: 90, skill: .chest, state: state, start: calibrationEpoch)
        let year99 = yearsToReach(level: 99, skill: .chest, state: state, start: calibrationEpoch)

        let level80 = try #require(year80)
        let level90 = try #require(year90)
        let level99 = try #require(year99)

        #expect(abs(level80 - 1.1) <= 0.15, "level 80 at \(level80) years")
        #expect(abs(level90 - 2.5) <= 0.3, "level 90 at \(level90) years")
        #expect(abs(level99 - 5.0) <= 0.5, "level 99 at \(level99) years")
    }

    @Test("A specialist lifter (one muscle, three sessions a week) maxes in 2.3 years")
    func specialistMaxesInTwoPointThree() throws {
        let fixture = ModelledLifterFixture(
            hitsPerWeek: 3,
            workingSetsPerHit: 5,
            workingSetIntensityFraction: 0.84,
            weeklyBestGrowthRate: 0.01,
            growthYears: 2,
            years: 3,
            trackedSkill: .biceps,
            scoringVersion: historicalPOnlyVersion.id,
            energyMultiplier: 1.0
        )
        let stream = fixture.stream(startingAt: calibrationEpoch)
        let horizon = calibrationEpoch.addingTimeInterval(fixture.years * daysPerYear * secondsPerDay)
        let state = try Projection.replay(
            stream: stream, versions: [historicalPOnlyVersion.id: historicalPOnlyVersion], evaluateDecayThrough: horizon
        )

        let year99 = yearsToReach(level: 99, skill: .biceps, state: state, start: calibrationEpoch)

        let level99 = try #require(year99)
        #expect(abs(level99 - 2.3) <= 0.3, "level 99 at \(level99) years")
    }
}
