import Foundation
import IronroadCore

/// Transient observations in alphabetical Skill.rawValue order. These are
/// discarded after population aggregation and never enlarge raw career JSON.
public struct CalibrationCurvePoint: Sendable {
    public let day: Double
    public let xp: [Double]
    public let levels: [Int]
    public let gearFactor: Double
    public let kinetics: Int
}

public struct CalibrationCurveBand: Codable, Sendable {
    public let p10: [Double]
    public let p50: [Double]
    public let p90: [Double]
}

/// Pointwise nearest-rank bands across the whole population, not individual
/// example careers. Day zero is before the first workout; later observations
/// include every workout at or before that instant and read decay on a copy.
public struct CalibrationCurves: Codable, Sendable {
    public let days: [Double]
    public let metrics: [String: CalibrationCurveBand]

    static let skillNames = Skill.allCases.map(\.rawValue).sorted()

    static func observationDays(manifest: CalibrationManifest) -> [Double] {
        let horizon = manifest.horizonDays
        var cadence: Set<Double> = [0, horizon]
        cadence.formUnion(stride(from: 7.0, through: min(84, horizon), by: 7))
        // A month and quarter use the same 365-day year as the experiment.
        cadence.formUnion((3...12).map { Double($0) * 365 / 12 }.filter { $0 <= horizon })
        if horizon >= 365 * 1.25 {
            cadence.formUnion((5...Int(floor(horizon * 4 / 365))).map { Double($0) * 365 / 4 })
        }
        cadence.formUnion([manifest.sensitivities.absenceStartDay, manifest.sensitivities.absenceEndDay]
            .filter { $0 >= 0 && $0 <= horizon })
        let extra = Set(manifest.checkpointDays).subtracting(cadence).sorted()
        let remaining = 512 - cadence.count
        if extra.count <= remaining { cadence.formUnion(extra) }
        else if remaining > 0 {
            // Preserve accepted dense audit manifests: only visual extras are
            // thinned deterministically. Their original checkpoints stay whole.
            for index in 0..<remaining {
                cadence.insert(extra[index * extra.count / remaining])
            }
        }
        return cadence.sorted()
    }

    static func summarize(_ careers: [CalibrationCareer]) throws -> Self? {
        guard careers.contains(where: { !$0.curvePoints.isEmpty }) else { return nil }
        guard let first = careers.first, !first.curvePoints.isEmpty else {
            throw CalibrationError.invalid("Missing population curve observations")
        }
        let days = first.curvePoints.map(\.day)
        guard days.first == 0, days.last == first.horizonDays,
              days.count <= 512, Set(days).count == days.count, days == days.sorted(),
              days.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= first.horizonDays }),
              careers.allSatisfy({ career in
                  career.horizonDays == first.horizonDays && career.curvePoints.map(\.day) == days
                      && career.curvePoints.allSatisfy { point in
                          point.xp.count == skillNames.count && point.levels.count == skillNames.count
                              && point.xp.allSatisfy { $0.isFinite && $0 >= 0 }
                              && point.levels.allSatisfy { $0 >= 1 && $0 <= 99 }
                              && point.gearFactor.isFinite && point.gearFactor >= 1 && point.kinetics >= 0
                      }
              }) else { throw CalibrationError.invalid("Mismatched or invalid population curve observations") }
        var metrics: [String: CalibrationCurveBand] = [:]
        func band(_ value: (CalibrationCurvePoint) -> Double) -> CalibrationCurveBand {
            var p10: [Double] = [], p50: [Double] = [], p90: [Double] = []
            let ranks = [0.10, 0.50, 0.90].map { max(0, Int(ceil($0 * Double(careers.count))) - 1) }
            for index in days.indices {
                let values = careers.map { value($0.curvePoints[index]) }.sorted()
                p10.append(values[ranks[0]])
                p50.append(values[ranks[1]])
                p90.append(values[ranks[2]])
            }
            return CalibrationCurveBand(p10: p10, p50: p50, p90: p90)
        }
        for (index, name) in skillNames.enumerated() {
            metrics[name + ".xp"] = band { $0.xp[index] }
            metrics[name + ".level"] = band { Double($0.levels[index]) }
        }
        metrics["gearFactor"] = band { $0.gearFactor }
        metrics["kinetics"] = band { Double($0.kinetics) }
        return Self(days: days, metrics: metrics)
    }
}
