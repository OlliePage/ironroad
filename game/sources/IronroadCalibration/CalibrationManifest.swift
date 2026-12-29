import Foundation
import IronroadCore

public enum CalibrationError: Error, CustomStringConvertible {
    case invalid(String)
    public var description: String { switch self { case .invalid(let reason): return reason } }
}

/// Explicit experiment inputs. These values never enter the released registry.
public struct CalibrationManifest: Codable, Sendable {
    public struct Seeds: Codable, Sendable {
        public let lowerBound: Int
        public let upperBound: Int
    }
    public struct Schedule: Codable, Sendable {
        public let id: String
        public let intervalDays: Double
        public let fixtures: [String]
    }
    public struct Trajectory: Codable, Sendable {
        public let mass: Double
        public let intensity: Double
        public let sets: Int
        public let initialStrengthRatio: Double
        public let finalStrengthRatio: Double
        public let growthDays: Double
    }
    public struct Reference: Codable, Sendable {
        public let sets: Int
        public let repetitions: Double
        public let weight: Double
        public let mass: Double
        public let skill: String
    }
    public struct Sensitivities: Codable, Sendable {
        public struct Modality: Codable, Sendable {
            public struct Segment: Codable, Sendable {
                public let minutes: Double
                public let heartRate: Double
            }
            public let id: String
            public let segments: [Segment]
            public let activeKilocalories: Double
            public let attribution: [String: Double]
        }
        public let absenceStartDay: Double
        public let absenceEndDay: Double
        public let pbFractions: [Double]
        public let fixedGearFactors: [Double]
        public let splitGroups: [[Int]]
        public let secondsPerSet: Double
        public let startingLevel: Int
        public let cardioMaximumHeartRate: Double
        public let prayerMinutes: Double
        public let flexibilityMinutes: Double
        public let modalities: [Modality]
    }
    public let schemaVersion: Int
    public let simulationVersion: String
    public let seeds: Seeds
    public let startUnixSeconds: Double
    public let horizonDays: Double
    public let checkpointDays: [Double]
    public let bases: [Double]
    public let residualCoefficients: [Double]
    public let requirementLadders: [[Int]]
    public let dropDensities: [Double]
    public let slotCount: Int
    public let tierFactors: [Double]
    public let tierRates: [Double]
    public let schedules: [Schedule]
    public let trajectory: Trajectory
    public let qualityReference: Reference
    public let sensitivities: Sensitivities
    public let eligibility: String
    public let equipDelayWorkouts: Int
    public let qualityBasis: String
    public let energyMultiplier: Double
    public let kineticsXPPerCoin: Double
    public let omittedSources: [String]
    public let inheritedScoringVersion: Int
    public let fixturePaths: [String]

    public static func load(from url: URL) throws -> Self {
        let manifest = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        try manifest.validate()
        return manifest
    }

    public func validate() throws {
        let secondsPerDay = 86_400.0
        // Fold's UTC-day bookkeeping increments a signed Int day index. Keep
        // the accepted manifest range comfortably inside that conversion,
        // including the later `day + 1` checkpoint calculation.
        let maximumSafeEpochDay = Double(Int.max / 2)
        func require(_ condition: Bool, _ reason: String) throws {
            guard condition else { throw CalibrationError.invalid(reason) }
        }
        func positive(_ values: [Double]) -> Bool { values.allSatisfy { $0.isFinite && $0 > 0 } }
        func hasSafeUTCDay(_ seconds: Double) -> Bool {
            guard seconds.isFinite else { return false }
            let day = (seconds / secondsPerDay).rounded(.down)
            return day.isFinite && abs(day) <= maximumSafeEpochDay
        }
        try require(schemaVersion == 1 && simulationVersion == "equipment-xp-v1", "Unsupported experiment version")
        try require(seeds.lowerBound >= 0 && seeds.upperBound > seeds.lowerBound && seeds.upperBound <= 10_000,
                    "Seeds must be a nonempty range within 0..<10000")
        let horizonSeconds = horizonDays * secondsPerDay
        let endUnixSeconds = startUnixSeconds + horizonSeconds
        try require(
            positive([horizonDays]) && horizonDays <= 36500
                && horizonSeconds.isFinite && endUnixSeconds.isFinite
                && hasSafeUTCDay(startUnixSeconds) && hasSafeUTCDay(endUnixSeconds),
            "Invalid experiment dates"
        )
        try require(!checkpointDays.isEmpty && checkpointDays.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= horizonDays }, "Invalid checkpoints")
        try require(!bases.isEmpty && positive(bases), "Base scales must be positive and finite")
        try require(!residualCoefficients.isEmpty && residualCoefficients.allSatisfy { $0.isFinite && $0 >= 0 }, "Invalid residual P")
        try require(slotCount == 3 && tierFactors.count == 3 && tierRates.count == 3 && positive(tierFactors), "Three slots and three positive tiers are required")
        try require(!dropDensities.isEmpty && positive(dropDensities) && positive(tierRates), "Invalid drop rates")
        try require(dropDensities.allSatisfy { density in tierRates.allSatisfy { density * $0 < 1 } }, "Every entry probability must stay below certainty")
        try require(!requirementLadders.isEmpty && requirementLadders.allSatisfy {
            $0.count == tierFactors.count && $0 == $0.sorted() && Set($0).count == $0.count && $0.allSatisfy { (1...99).contains($0) }
        }, "Invalid requirement ladders")
        try require(positive([trajectory.mass, trajectory.intensity, trajectory.initialStrengthRatio, trajectory.finalStrengthRatio, trajectory.growthDays])
                    && trajectory.intensity < 1 && trajectory.sets > 0 && trajectory.sets <= 100, "Invalid strength trajectory")
        try require(qualityReference.sets > 0 && qualityReference.sets <= 100 && positive([qualityReference.repetitions, qualityReference.weight, qualityReference.mass])
                    && qualityReference.skill == "chest", "Invalid quality reference")
        try require(!schedules.isEmpty && Set(schedules.map(\.id)).count == schedules.count && schedules.allSatisfy {
            ["generalist", "specialist", "mixed"].contains($0.id) && $0.intervalDays.isFinite && $0.intervalDays >= 1
        }, "Invalid schedules")
        try require(schedules.allSatisfy { $0.id == "mixed" ? $0.fixtures == ["full-body-a", "full-body-b"] : $0.fixtures.isEmpty }, "Invalid schedule fixture sequence")
        try require(eligibility == "current" && equipDelayWorkouts == 0 && qualityBasis == "gear-adjusted-before-energy-mm", "Unsupported primary equipment policy")
        try require(energyMultiplier == 1 && inheritedScoringVersion == 2 && kineticsXPPerCoin == 4000, "E0 preserves v2, neutral Energy and the fixed Kinetics rate")
        try require(Set(omittedSources) == Set(["lamps", "potions", "events", "whetstones", "combat", "personal-record-career-bonuses"]), "Primary reward-source exclusions must be explicit")
        try require(sensitivities.absenceStartDay >= 0 && sensitivities.absenceEndDay > sensitivities.absenceStartDay
                    && sensitivities.absenceEndDay < horizonDays, "Invalid absence window")
        try require(sensitivities.pbFractions.allSatisfy { $0.isFinite && $0 >= 0 && $0 < 1 }
                    && !sensitivities.pbFractions.isEmpty && positive(sensitivities.fixedGearFactors), "Invalid PB or gear sensitivity")
        try require(sensitivities.splitGroups.allSatisfy {
            !$0.isEmpty && $0.count <= 15 && $0.allSatisfy { (1...15).contains($0) }
                && $0.reduce(0, +) == 15
        }
                    && !sensitivities.splitGroups.isEmpty && positive([sensitivities.secondsPerSet, sensitivities.cardioMaximumHeartRate,
                        sensitivities.prayerMinutes, sensitivities.flexibilityMinutes]) && (1...99).contains(sensitivities.startingLevel), "Invalid sensitivity inputs")
        try require(!sensitivities.modalities.isEmpty && sensitivities.modalities.allSatisfy { modality in
            !modality.segments.isEmpty && modality.segments.allSatisfy { positive([$0.minutes, $0.heartRate]) }
                && modality.activeKilocalories.isFinite && modality.activeKilocalories >= 0
                && !modality.attribution.isEmpty && modality.attribution.allSatisfy { Skill(rawValue: $0.key) != nil && $0.value.isFinite && $0.value > 0 }
        }, "Invalid modality sensitivity")
        try require(!fixturePaths.isEmpty && Set(fixturePaths).count == fixturePaths.count && fixturePaths.allSatisfy {
            $0.hasPrefix("tools/qa/") && !$0.split(separator: "/").contains("..")
        }, "Fixture paths must be unique local qa paths")
        try require(Set(fixturePaths) == Set([
            "tools/qa/fixtures/full-body-a.json", "tools/qa/fixtures/full-body-b.json", "tools/qa/fixtures/exercise-templates.json",
            "tools/qa/calibration/fixtures/2026-09-04-verified-workout.json", "tools/qa/calibration/fixtures/2026-09-09-deleted-test-workout.json"
        ]), "Every consumed fixture must be declared and hashed")
        let factor = pow(tierFactors.max() ?? 1, Double(slotCount))
        try require(factor.isFinite, "Nonfinite combined gear factor")
    }

    public func candidates() throws -> [CalibrationCandidate] {
        try validate()
        var result: [CalibrationCandidate] = []
        for base in bases { for coefficient in residualCoefficients { for ladder in requirementLadders { for density in dropDensities {
            let id = "b\(base)-p\(coefficient)-l\(ladder.map(String.init).joined(separator: "_"))-d\(density)"
            let items = (0..<slotCount).flatMap { slot in tierFactors.indices.map { tier in
                CalibrationItem(id: "slot\(slot)-tier\(tier)", slot: slot, tier: tier,
                                factor: tierFactors[tier], requiredLevel: ladder[tier], rate: tierRates[tier])
            } }
            result.append(CalibrationCandidate(id: id, base: base, residualCoefficient: coefficient,
                                               density: density, items: items, control: nil))
        } } } }
        for control in ["registered-v2", "registered-v2-barbell"] {
            result.append(CalibrationCandidate(id: control, base: 250, residualCoefficient: 9,
                                               density: 0, items: [], control: control))
        }
        guard Set(result.map(\.id)).count == result.count else { throw CalibrationError.invalid("Duplicate candidate combinations") }
        return result
    }
}

public struct CalibrationItem: Codable, Sendable, Equatable {
    public let id: String
    public let slot: Int
    public let tier: Int
    public let factor: Double
    public let requiredLevel: Int
    public let rate: Double
}

public struct CalibrationCandidate: Codable, Sendable, Equatable {
    public let id: String
    public let base: Double
    public let residualCoefficient: Double
    public let density: Double
    public let items: [CalibrationItem]
    public let control: String?

    public var version: ScoringVersion {
        if control != nil { return .v2 }
        var lifting = ScoringVersion.v2.lifting
        lifting.workingSetScale = base
        return ScoringVersion(id: 1000, lifting: lifting, levelMultiplierCoefficient: residualCoefficient,
                             strengthExponent: ScoringVersion.v2.strengthExponent,
                             skillsTakingLevelMultiplier: ScoringVersion.v2.skillsTakingLevelMultiplier,
                             muscleMemory: ScoringVersion.v2.muscleMemory, decay: ScoringVersion.v2.decay,
                             cardio: ScoringVersion.v2.cardio)
    }
}

extension CalibrationCandidate {
    private enum CodingKeys: String, CodingKey {
        case id, base, residualCoefficient, density, items, control, resolvedRules
    }

    public var resolvedRules: CalibrationResolvedRules { CalibrationResolvedRules(version: version) }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(base, forKey: .base)
        try values.encode(residualCoefficient, forKey: .residualCoefficient)
        try values.encode(density, forKey: .density)
        try values.encode(items, forKey: .items)
        try values.encodeIfPresent(control, forKey: .control)
        try values.encode(resolvedRules, forKey: .resolvedRules)
    }

    /// Resolved rules are output provenance, never an alternative input path
    /// capable of overriding the version selected by the candidate parameters.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(String.self, forKey: .id),
            base: try values.decode(Double.self, forKey: .base),
            residualCoefficient: try values.decode(Double.self, forKey: .residualCoefficient),
            density: try values.decode(Double.self, forKey: .density),
            items: try values.decode([CalibrationItem].self, forKey: .items),
            control: try values.decodeIfPresent(String.self, forKey: .control))
    }
}
