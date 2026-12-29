import Foundation
import Testing

@testable import IronroadCore

/// Decision 39 qualification through the real workout scorer and projection.
/// These fixed schedules start at zero XP, repeat without absences or rewards,
/// and use max 190/rest 50. The E0 calibration experiment remains pinned to v2.
@Suite("Cardio v4 progression qualification")
struct CardioV4ProgressionTests {
    @Test(arguments: [false, true])
    func fiveHoursPerWeek(walking: Bool) throws {
        let result = try career(
            minutes: 60, bpm: walking ? 120 : 140,
            activity: walking ? .walking : .cycling,
            weekdays: [0, 1, 2, 3, 4], version: .v4, maximumYears: 3
        )
        #expect(result.skill == (walking ? .endurance : .conditioning))
        #expect(abs(result.baseXP - (walking ? 4_200 : 6_300)) < 0.000_001)
        #expect(result.sessions == (walking ? 396 : 265))
        #expect(result.years < (walking ? 2 : 1.5))
    }

    @Test(arguments: [ScoringVersion.v2, .v4])
    func twoTenMinuteRidesPerWeek(version: ScoringVersion) throws {
        let result = try career(
            minutes: 10, bpm: 140, activity: .cycling,
            weekdays: [0, 3], version: version, maximumYears: 90
        )
        #expect(result.skill == .conditioning)
        #expect(result.baseXP == (version.id == 4 ? 1_050 : 1_500))
        #expect(result.sessions == (version.id == 4 ? 1_580 : 8_690))
        #expect(result.years < (version.id == 4 ? 17 : 85))
        #expect(result.years > (version.id == 4 ? 14 : 80))
    }

    @Test func threeThirtyMinuteMixedRidesPerWeek() throws {
        // Explicit qualification fixture: 20 min in band two, four in band
        // four, five in band one, one below the floor. Ninety effort points;
        // the median is band two, so this credits Conditioning.
        let result = try career(
            minutes: 30, bpm: 140, activity: .cycling,
            profile: [(20, 140), (4, 168), (5, 120), (1, 80)],
            weekdays: [0, 2, 4], version: .v4, maximumYears: 5
        )
        #expect(result.skill == .conditioning)
        #expect(abs(result.baseXP - 3_150) < 0.000_001)
        #expect(result.years > 3 && result.years < 3.6)
    }

    private func career(
        minutes: Double, bpm: Double, activity: CardioActivity,
        profile: [(minutes: Double, bpm: Double)]? = nil,
        weekdays: [Int], version: ScoringVersion, maximumYears: Int
    ) throws -> (skill: Skill, baseXP: Double, years: Double, sessions: Int) {
        let epoch = Date(timeIntervalSince1970: 1_789_344_000)
        let duration = minutes * 60
        var samples: [HeartRateSample] = []
        var offset = 0.0
        for part in profile ?? [(minutes, bpm)] {
            samples += stride(from: 0.0, to: part.minutes * 60, by: 5).map {
                HeartRateSample(at: epoch.addingTimeInterval(offset + $0), beatsPerMinute: part.bpm)
            }
            offset += part.minutes * 60
        }
        #expect(offset == duration)
        let workout = RecordedCardioWorkout(
            id: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", activity: activity, start: epoch,
            end: epoch.addingTimeInterval(duration),
            heartRateSamples: samples, activeEnergyKilocalories: nil
        )
        let score = try CardioWorkoutScoring.score(
            workout, bodyMassKilograms: 80, maximumHeartRate: 190,
            restingHeartRate: 50, version: version
        )
        var projection = Projection.Accumulator(versions: ScoringVersion.registry)
        var sessions = 0
        for day in 0..<(maximumYears * 365) where weekdays.contains(day % 7) {
            sessions += 1
            let instant = epoch.addingTimeInterval(Double(day) * 86_400 + duration)
            try projection.append(.derivedAward(.init(
                id: "career-\(day)", occurredAt: instant, scoringVersion: version.id,
                xpBySkill: [score.skill: score.award.xp], source: score.source.id
            )))
            let totals = try #require(projection.currentTotals[score.skill])
            if totals.level == 99 {
                let years = (Double(day) + minutes / 1_440) / 365
                #expect(totals.decayed == 0)
                #expect(totals.granted == 0)
                #expect(totals.muscleMemory == 0)
                #expect(projection.currentTotals.values.filter { $0.total > 0 }.count == 1)
                print("Cardio career v\(version.id): \(activity) \(minutes)min at \(bpm)bpm, days \(weekdays): \(score.skill) 99 after \(sessions) sessions, \(years) years, \(score.award.xp) base XP/session")
                return (score.skill, score.award.xp, years, sessions)
            }
        }
        throw QualificationError.level99NotReached
    }

    private enum QualificationError: Error { case level99NotReached }
}
