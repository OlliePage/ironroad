import Foundation
import Testing

@testable import IronroadCore

/// Early S2 probe of the actual fold. The growth trajectory is disclosed in
/// the S2 work order: e1RM/body mass 0.4 → 1.5 geometrically over two years.
/// No constant, intensity, frequency or tolerance is fitted to the result.
@Suite("S2 strength calibration against the original milestone claims")
struct StrengthCalibrationTests {
    @Test("The real generalist fold reports every milestone before release")
    func generalistMilestones() throws {
        let years = try milestones(hitsPerWeek: 1.4, years: 6)
        print("S2 generalist years 80=\(years[80]!), 90=\(years[90]!), 95=\(years[95]!), 99=\(years[99]!)")
        #expect(abs(try #require(years[80]) - 1.1) <= 0.15)
        #expect(abs(try #require(years[90]) - 2.5) <= 0.3)
        #expect(abs(try #require(years[99]) - 5.0) <= 0.5)
    }

    @Test("The real specialist fold reports its level-99 date")
    func specialistMilestone() throws {
        let years = try milestones(hitsPerWeek: 3, years: 3)
        print("S2 specialist years 99=\(years[99]!)")
        #expect(abs(try #require(years[99]) - 2.3) <= 0.3)
    }

    private func milestones(hitsPerWeek: Double, years: Double) throws -> [Int: Double] {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let mass = 80.0
        let intensity = 0.84
        let reps = 30 * (1 / intensity - 1)
        let v2 = ScoringVersion.v2
        // Enables the already-implemented shared S seam for this early probe
        // even before the registry switch; there is no duplicate formula.
        let strengthVersion = ScoringVersion(id: v2.id, lifting: v2.lifting,
            levelMultiplierCoefficient: v2.levelMultiplierCoefficient, strengthExponent: 0.5,
            skillsTakingLevelMultiplier: v2.skillsTakingLevelMultiplier,
            muscleMemory: v2.muscleMemory, decay: v2.decay, cardio: v2.cardio)
        var stream: [ProjectionEntry] = []
        let interval = 7 / hitsPerWeek
        var day = 0.0
        var index = 0
        while day <= years * 365 {
            let best = mass * 0.4 * pow(1.5 / 0.4, min(day / (2 * 365), 1))
            let exercise = LiftingXP.Exercise(id: "tracked", sets: Array(repeating: .init(
                weightKilograms: best * intensity, repetitions: reps, kind: .normal
            ), count: 5), attribution: [.init(skill: .chest, share: 1)])
            stream.append(.workout(.init(id: "hit-\(index)", occurredAt: start.addingTimeInterval(day * 86_400),
                scoringVersion: v2.id, exercises: [exercise], energyMultiplier: 1,
                bodyMassKilograms: mass, deleted: false)))
            day += interval
            index += 1
        }
        let state = try Projection.replay(stream: stream, versions: [v2.id: strengthVersion],
            evaluateDecayThrough: start.addingTimeInterval(years * 365 * 86_400))
        var reached: [Int: Double] = [:]
        var total = 0.0
        for event in state.xpEvents.filter({ $0.skill == .chest }).sorted(by: { $0.occurredAt < $1.occurredAt }) {
            total += event.xp
            for target in [80, 90, 95, 99] where reached[target] == nil && total >= Double(LevelCurve.xp(forLevel: target)) {
                reached[target] = event.occurredAt.timeIntervalSince(start) / (365 * 86_400)
            }
        }
        return reached
    }
}
