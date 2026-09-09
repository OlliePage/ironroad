import Foundation
import Testing

@testable import IronroadCore

/// Regresses the accepted v2 formula, not a promised training timeline.
/// Ollie retained the formula and deferred pacing calibration on September 9;
/// see docs/operations/2026-09-09-xp-calibration-deferred.md. The disclosed
/// e1RM/body-mass trajectory remains 0.4 → 1.5 geometrically over two years.
@Suite("Accepted v2 progression fixture")
struct StrengthCalibrationTests {
    @Test("The registered v2 generalist fold retains its recorded milestone outputs")
    func generalistMilestones() throws {
        let years = try milestones(hitsPerWeek: 1.4, years: 6)
        let level80 = try #require(years[80])
        let level90 = try #require(years[90])
        let level95 = try #require(years[95])
        let level99 = try #require(years[99])
        print("S2 generalist years 80=\(level80), 90=\(level90), 95=\(level95), 99=\(level99)")
        // Exact outputs observed on both macOS and pinned Linux before the
        // decision. These protect the formula; they are not new pacing targets.
        #expect(years == [
            80: 1.4246575342465753,
            90: 2.5342465753424657,
            95: 3.4794520547945207,
            99: 4.561643835616438
        ])
    }

    @Test("The registered v2 specialist fold retains its recorded level-99 output")
    func specialistMilestone() throws {
        let years = try milestones(hitsPerWeek: 3, years: 3)
        let level99 = try #require(years[99])
        print("S2 specialist years 99=\(level99)")
        #expect(level99 == 2.410045662100468)
    }

    private func milestones(hitsPerWeek: Double, years: Double) throws -> [Int: Double] {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let mass = 80.0
        let intensity = 0.84
        let reps = 30 * (1 / intensity - 1)
        let v2 = ScoringVersion.v2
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
        let state = try Projection.replay(stream: stream, versions: ScoringVersion.registry,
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
