import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

@Suite("Calibration observation curves")
struct CalibrationCurveTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    private func manifest(horizon: Double = 410, checkpoints: [Double] = [7, 28, 84, 410]) throws -> CalibrationManifest {
        let data = try Data(contentsOf: root.appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json"))
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["horizonDays"] = horizon
        object["checkpointDays"] = checkpoints
        return try JSONDecoder().decode(CalibrationManifest.self, from: JSONSerialization.data(withJSONObject: object))
    }
    private var candidate: CalibrationCandidate {
        .init(id: "curve", base: 250, residualCoefficient: 0, density: 1,
              items: [.init(id: "rare", slot: 0, tier: 2, factor: 8, requiredLevel: 1, rate: 0.01)], control: nil)
    }
    @Test func freshReportIncludesPopulationObservationCurves() throws {
        let m = try manifest()
        let career = try CalibrationRunner(manifest: m, repositoryRoot: root)
            .runCareer(candidate: candidate, schedule: m.schedules[0], seed: 0)
        let group = try CalibrationGroup.summarize([career])
        let object = try #require(JSONSerialization.jsonObject(with: CalibrationEncoding.json(group)) as? [String: Any])
        #expect(object["curves"] != nil)
    }

    @Test func cadenceIsDenseEarlyIncludesBoundariesAndStaysBounded() throws {
        let m = try manifest(horizon: 3650, checkpoints: [7, 28, 84, 1825, 3650])
        let days = CalibrationCurves.observationDays(manifest: m)
        #expect(days.first == 0)
        #expect(days.last == 3650)
        #expect(days.count <= 70)
        #expect(Set(days).count == days.count)
        #expect(days == days.sorted())
        for day in stride(from: 7.0, through: 84.0, by: 7) { #expect(days.contains(day)) }
        for day in m.checkpointDays + [m.sensitivities.absenceStartDay, m.sensitivities.absenceEndDay] {
            #expect(days.contains(day))
        }
        let century = try manifest(horizon: 36500, checkpoints: Array(stride(from: 0.0, through: 36500, by: 1)))
        try century.validate()
        let bounded = CalibrationCurves.observationDays(manifest: century)
        #expect(bounded.count <= 512)
        #expect(bounded.first == 0)
        #expect(bounded.last == 36500)
        #expect(bounded.contains(century.sensitivities.absenceStartDay))
        #expect(bounded.contains(century.sensitivities.absenceEndDay))
        #expect(bounded == CalibrationCurves.observationDays(manifest: century))
    }

    @Test func observationsPreserveEveryRawCareerByteAndSampleBeforeFirstWorkout() throws {
        let m = try manifest(checkpoints: [0, 5, 7, 28, 84, 410])
        let runner = CalibrationRunner(manifest: m, repositoryRoot: root)
        for variant in ["primary", "absence-current", "absence-peak", "never-equip"] {
            let captured = try runner.runCareer(candidate: candidate, schedule: m.schedules[0], seed: 7, variant: variant)
            let plain = try runner.runCareer(candidate: candidate, schedule: m.schedules[0], seed: 7, variant: variant, captureCurves: false)
            #expect(try CalibrationEncoding.json(captured) == CalibrationEncoding.json(plain))
            #expect(plain.curvePoints.isEmpty)
            #expect(captured.curvePoints.map(\.day) == CalibrationCurves.observationDays(manifest: m))
            let initial = try #require(captured.curvePoints.first)
            #expect(initial.day == 0)
            #expect(initial.xp.allSatisfy { $0 == 0 })
            #expect(initial.levels.allSatisfy { $0 == 1 })
            #expect(initial.gearFactor == 1)
            #expect(initial.kinetics == 0)
            for point in captured.curvePoints where point.day > 0 {
                if let audit = captured.checkpoints.first(where: { $0.day == point.day }) {
                    #expect(point.xp == audit.skills.map(\.xp))
                    #expect(point.levels == audit.skills.map(\.level))
                    #expect(point.gearFactor == audit.gearFactor)
                    #expect(point.kinetics == audit.kinetics)
                }
            }
            let decoded = try JSONDecoder().decode(CalibrationCareer.self, from: CalibrationEncoding.json(captured))
            #expect(decoded.curvePoints.isEmpty)
        }
    }

    @Test func populationBandsUseEverySeedAtEachDayAndRejectMissingOrMismatchedSamples() throws {
        let m = try manifest()
        let runner = CalibrationRunner(manifest: m, repositoryRoot: root)
        var careers = try (0..<4).map { try runner.runCareer(candidate: candidate, schedule: m.schedules[0], seed: $0, captureCurves: false) }
        #expect(try CalibrationGroup.summarize(careers).curves == nil)
        // All milestones are irrelevant to these bands: the four trajectories
        // cross ranks, so quantile-selected example careers cannot yield them.
        let values = [[4.0, 10], [1, 40], [3, 20], [2, 30]]
        for index in careers.indices {
            careers[index].curvePoints = [0.0, 410].enumerated().map { point, day in
                .init(day: day, xp: Array(repeating: values[index][point], count: 15),
                      levels: Array(repeating: Int(values[index][point]), count: 15),
                      gearFactor: values[index][point], kinetics: Int(values[index][point]))
            }
        }
        let group = try CalibrationGroup.summarize(careers)
        let curves = try #require(group.curves)
        #expect(curves.days == [0, 410])
        #expect(curves.metrics.count == 32)
        for key in ["chest.xp", "chest.level", "gearFactor", "kinetics"] {
            let band = try #require(curves.metrics[key])
            #expect(band.p10 == [1, 10])
            #expect(band.p50 == [2, 20])
            #expect(band.p90 == [4, 40])
        }
        #expect(try CalibrationEncoding.json(group) == CalibrationEncoding.json(CalibrationGroup.summarize(careers)))
        var missing = careers
        missing[0].curvePoints = []
        #expect(throws: (any Error).self) { try CalibrationGroup.summarize(missing) }
        var mismatched = careers
        mismatched[0].curvePoints.removeLast()
        #expect(throws: (any Error).self) { try CalibrationGroup.summarize(mismatched) }
        var invalid = careers
        invalid[0].curvePoints[0] = .init(day: 0, xp: Array(repeating: .nan, count: 15),
                                         levels: Array(repeating: 1, count: 15), gearFactor: 1, kinetics: 0)
        #expect(throws: (any Error).self) { try CalibrationGroup.summarize(invalid) }
        invalid[0].curvePoints[0] = .init(day: 0, xp: [0], levels: [1], gearFactor: 1, kinetics: 0)
        #expect(throws: (any Error).self) { try CalibrationGroup.summarize(invalid) }
    }

    @Test func absenceObservationsExposeDecayWithoutInventingMilestoneArrivals() throws {
        let m = try manifest()
        let career = try CalibrationRunner(manifest: m, repositoryRoot: root)
            .runCareer(candidate: candidate, schedule: m.schedules[0], seed: 0, variant: "absence-current")
        let before = try #require(career.curvePoints.first { $0.day == m.sensitivities.absenceStartDay })
        let after = try #require(career.curvePoints.first { $0.day == m.sensitivities.absenceEndDay })
        let chest = try #require(CalibrationCurves.skillNames.firstIndex(of: "chest"))
        #expect(after.xp[chest] < before.xp[chest])
        #expect(career.milestones.contains { $0.day == nil })
        let group = try CalibrationGroup.summarize([career])
        #expect(group.milestoneDays.values.contains { $0.p50 == nil && $0.unreachedFraction == 1 })
        #expect(group.curves?.days.last == m.horizonDays)
    }
}
