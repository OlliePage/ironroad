import Foundation
import IronroadCore

public enum CalibrationEncoding {
    public static func json<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
}

/// Nearest-rank quantiles over the entire population. Unreached is +infinity.
public struct CalibrationDistribution: Codable, Sendable {
    public let population: Int
    public let unreachedFraction: Double
    public let p10: Double?
    public let p50: Double?
    public let p90: Double?
    public let p99: Double?

    private enum CodingKeys: String, CodingKey { case population, unreachedFraction, p10, p50, p90, p99 }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(population, forKey: .population)
        try values.encode(unreachedFraction, forKey: .unreachedFraction)
        try values.encode(p10, forKey: .p10)
        try values.encode(p50, forKey: .p50)
        try values.encode(p90, forKey: .p90)
        try values.encode(p99, forKey: .p99)
    }

    public static func summarize(_ values: [Double?]) throws -> Self {
        guard !values.isEmpty, values.compactMap({ $0 }).allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw CalibrationError.invalid("Distribution needs a nonempty population of finite nonnegative values or censored observations")
        }
        let reached = values.compactMap { $0 }.sorted()
        func quantile(_ fraction: Double) -> Double? {
            let index = max(0, Int(ceil(fraction * Double(values.count))) - 1)
            return index < reached.count ? reached[index] : nil
        }
        return Self(population: values.count, unreachedFraction: Double(values.count - reached.count) / Double(values.count),
                    p10: quantile(0.10), p50: quantile(0.50), p90: quantile(0.90), p99: quantile(0.99))
    }

    public var markdown: String {
        [p10, p50, p90, p99].map { $0.map { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? "> horizon" }
            .joined(separator: " / ") + String(format: "; %.1f%% unreached", locale: Locale(identifier: "en_US_POSIX"), unreachedFraction * 100)
    }
}

public struct CalibrationGroup: Codable, Sendable {
    public let candidateID: String
    public let scheduleID: String
    public let variant: String
    public let population: Int
    public let failedSeeds: [Int]
    public let milestoneDays: [String: CalibrationDistribution]
    public let milestoneWorkouts: [String: CalibrationDistribution]
    public let checkpointMetrics: [String: CalibrationDistribution]
    public let firstItemDays: CalibrationDistribution
    public let firstUsableUpgradeDays: CalibrationDistribution
    public let longestDryWorkouts: CalibrationDistribution
    public let longestDryDays: CalibrationDistribution
    public let finalMultipliers: CalibrationDistribution
    public let duplicateWins: CalibrationDistribution
    public let tierEligibilityDays: [String: CalibrationDistribution]
    public let exampleQuantiles: [String: CalibrationCareer]
    public let pairedDifferences: [String: CalibrationPairedDifference]
    public var curves: CalibrationCurves? = nil

    public static func summarize(_ careers: [CalibrationCareer], declaredTiers: [String] = [],
                                 pairedWith baseline: [CalibrationCareer]? = nil) throws -> Self {
        guard let first = careers.first,
              careers.allSatisfy({ $0.candidateID == first.candidateID && $0.scheduleID == first.scheduleID && $0.variant == first.variant }),
              Set(careers.map(\.seed)).count == careers.count else {
            throw CalibrationError.invalid("A report group must contain unique seeds for one scenario")
        }
        let failed = careers.filter { $0.failure != nil }.map(\.seed)
        guard failed.isEmpty else { throw CalibrationError.invalid("Failed scenarios: \(first.candidateID)/\(first.scheduleID)/\(first.variant) seeds \(failed)") }
        var days: [String: CalibrationDistribution] = [:]
        var workouts: [String: CalibrationDistribution] = [:]
        for milestone in first.milestones {
            let key = "\(milestone.skill).\(milestone.level)"
            let observations = careers.map { career in career.milestones.first { $0.skill == milestone.skill && $0.level == milestone.level } }
            days[key] = try .summarize(observations.map { $0?.day })
            workouts[key] = try .summarize(observations.map { $0?.workouts.map(Double.init) })
        }
        var checkpointMetrics: [String: CalibrationDistribution] = [:]
        for checkpoint in first.checkpoints {
            let peers = try careers.map { career in
                guard let point = career.checkpoints.first(where: { $0.name == checkpoint.name }) else {
                    throw CalibrationError.invalid("Missing checkpoint \(checkpoint.name), seed \(career.seed)")
                }
                return point
            }
            for skill in checkpoint.skills {
                let points = peers.map { $0.skills.first { $0.skill == skill.skill } }
                let prefix = "\(checkpoint.name).\(skill.skill)"
                checkpointMetrics[prefix + ".xp"] = try .summarize(points.map { $0?.xp })
                checkpointMetrics[prefix + ".level"] = try .summarize(points.map { $0.map { Double($0.level) } })
                checkpointMetrics[prefix + ".peakLevel"] = try .summarize(points.map { $0.map { Double($0.peakLevel) } })
            }
            for (name, values) in [
                "gearFactor": peers.map(\.gearFactor), "ownedItems": peers.map { Double($0.ownedItems) },
                "equippedItems": peers.map { Double($0.equippedItems) }, "earnedXP": peers.map(\.earnedXP),
                "intensityBaseXP": peers.map(\.intensityBaseXP),
                "unmodifiedBaseXP": peers.map(\.unmodifiedBaseXP), "adjustedBaseXP": peers.map(\.adjustedBaseXP),
                "kinetics": peers.map { Double($0.kinetics) }, "kineticsRemainderXP": peers.map(\.kineticsRemainderXP),
                "movePoints": peers.map { Double($0.movePoints) }
            ] {
                checkpointMetrics[checkpoint.name + "." + name] = try .summarize(values.map(Optional.some))
            }
        }
        var tierDays: [String: CalibrationDistribution] = [:]
        for key in Set(declaredTiers + careers.flatMap { $0.tierEligibilityDays.keys }).sorted() {
            tierDays[key] = try .summarize(careers.map { $0.tierEligibilityDays[key] })
        }
        let ranked = careers.sorted { lhs, rhs in
            let a = lhs.milestones.first { $0.skill == "chest" && $0.level == 99 }?.day ?? .infinity
            let b = rhs.milestones.first { $0.skill == "chest" && $0.level == 99 }?.day ?? .infinity
            return a == b ? lhs.seed < rhs.seed : a < b
        }
        var examples: [String: CalibrationCareer] = [:]
        for (label, fraction) in [("p10", 0.10), ("p50", 0.50), ("p90", 0.90), ("p99", 0.99)] {
            examples[label] = ranked[max(0, Int(ceil(fraction * Double(ranked.count))) - 1)]
        }
        return Self(candidateID: first.candidateID, scheduleID: first.scheduleID, variant: first.variant,
                    population: careers.count, failedSeeds: failed, milestoneDays: days, milestoneWorkouts: workouts,
                    checkpointMetrics: checkpointMetrics,
                    firstItemDays: try .summarize(careers.map(\.firstItemDay)),
                    firstUsableUpgradeDays: try .summarize(careers.map(\.firstUsableUpgradeDay)),
                    longestDryWorkouts: try .summarize(careers.map { Double($0.longestDryWorkouts) }),
                    longestDryDays: try .summarize(careers.map { $0.longestDryDays }),
                    finalMultipliers: try .summarize(careers.map { $0.finalGearFactor }),
                    duplicateWins: try .summarize(careers.map { Double($0.duplicateWins) }),
                    tierEligibilityDays: tierDays, exampleQuantiles: examples,
                    pairedDifferences: try paired(careers, baseline: baseline),
                    curves: try CalibrationCurves.summarize(careers))
    }

    private static func paired(_ careers: [CalibrationCareer], baseline: [CalibrationCareer]?) throws -> [String: CalibrationPairedDifference] {
        guard let baseline else { return [:] }
        guard Set(baseline.map(\.seed)).count == baseline.count,
              Set(baseline.map(\.seed)) == Set(careers.map(\.seed)),
              baseline.allSatisfy({ $0.candidateID == careers[0].candidateID && $0.scheduleID == careers[0].scheduleID && $0.variant == "primary" && $0.failure == nil }) else {
            throw CalibrationError.invalid("Paired comparisons require the same complete primary seed population and scenario")
        }
        let bySeed = Dictionary(uniqueKeysWithValues: baseline.map { ($0.seed, $0) })
        func metrics(_ career: CalibrationCareer) -> [String: Double] {
            var values: [String: Double] = ["finalGearFactor": career.finalGearFactor,
                "longestDryDays": career.longestDryDays, "duplicateWins": Double(career.duplicateWins)]
            values["firstItemDay"] = career.firstItemDay
            values["firstUsableUpgradeDay"] = career.firstUsableUpgradeDay
            for milestone in career.milestones {
                let prefix = "milestone.\(milestone.skill).\(milestone.level)"
                values[prefix + ".days"] = milestone.day
                values[prefix + ".workouts"] = milestone.workouts.map(Double.init)
            }
            for checkpoint in career.checkpoints {
                for skill in checkpoint.skills {
                    values["\(checkpoint.name).\(skill.skill).xp"] = skill.xp
                    values["\(checkpoint.name).\(skill.skill).level"] = Double(skill.level)
                }
                values[checkpoint.name + ".earnedXP"] = checkpoint.earnedXP
                values[checkpoint.name + ".gearFactor"] = checkpoint.gearFactor
                values[checkpoint.name + ".kinetics"] = Double(checkpoint.kinetics)
            }
            return values
        }
        let pairs = careers.map { (metrics($0), metrics(bySeed[$0.seed]!)) }
        var keys = Set(pairs.flatMap { Array($0.0.keys) + Array($0.1.keys) })
        // Include milestones with no observed endpoint in either population.
        for milestone in careers[0].milestones {
            keys.insert("milestone.\(milestone.skill).\(milestone.level).days")
            keys.insert("milestone.\(milestone.skill).\(milestone.level).workouts")
        }
        keys.formUnion(["firstItemDay", "firstUsableUpgradeDay"])
        return try Dictionary(uniqueKeysWithValues: keys.sorted().map { key in
            (key, try CalibrationPairedDifference.summarize(pairs.map { pair in
                guard let value = pair.0[key], let reference = pair.1[key] else { return nil }
                return value - reference
            }))
        })
    }
}

/// Variant minus primary for matched seeds. Censored endpoints have unknown
/// signed differences, so quantiles describe complete pairs only, explicitly.
public struct CalibrationPairedDifference: Codable, Sendable {
    public let population: Int
    public let completePairs: Int
    public let unpairedFraction: Double
    public let p10: Double?
    public let p50: Double?
    public let p90: Double?
    public let p99: Double?

    private enum CodingKeys: String, CodingKey { case population, completePairs, unpairedFraction, p10, p50, p90, p99 }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(population, forKey: .population)
        try values.encode(completePairs, forKey: .completePairs)
        try values.encode(unpairedFraction, forKey: .unpairedFraction)
        try values.encode(p10, forKey: .p10)
        try values.encode(p50, forKey: .p50)
        try values.encode(p90, forKey: .p90)
        try values.encode(p99, forKey: .p99)
    }

    public static func summarize(_ values: [Double?]) throws -> Self {
        let observed = values.compactMap { $0 }.sorted()
        guard !values.isEmpty, observed.allSatisfy(\.isFinite) else {
            throw CalibrationError.invalid("Paired differences require finite values or explicitly missing pairs")
        }
        func quantile(_ fraction: Double) -> Double? {
            observed.isEmpty ? nil : observed[max(0, Int(ceil(fraction * Double(observed.count))) - 1)]
        }
        return Self(population: values.count, completePairs: observed.count,
            unpairedFraction: Double(values.count - observed.count) / Double(values.count),
            p10: quantile(0.1), p50: quantile(0.5), p90: quantile(0.9), p99: quantile(0.99))
    }
}

public struct CalibrationReport: Codable, Sendable {
    public let schemaVersion: Int
    public let sourceRevision: String
    public let sourceFilesSHA256: [String: String]
    public let manifestSHA256: String
    public let fixtureSHA256: [String: String]
    public let manifest: CalibrationManifest
    public let candidates: [CalibrationCandidate]
    public let groups: [CalibrationGroup]
    public let sensitivities: [CalibrationSensitivity]
    public let adaptation: [CalibrationAdaptationReport]
    public let notes: [String]

    public func markdown() -> String {
        var lines = ["# Equipment progression calibration", "",
                     "Offline experiments; no production numbers are selected by this report.", "",
                     "Source: `\(sourceRevision)`. Manifest SHA-256: `\(manifestSHA256)`. Exact source file hashes are in results.json.",
                     "Seeds: \(manifest.seeds.lowerBound)..<\(manifest.seeds.upperBound). Horizon: \(manifest.horizonDays / 365) years.", "",
                     "Excluded: " + manifest.omittedSources.joined(separator: ", ") + ". Energy is neutral.",
                     "Kinetics stays fixed at 4,000 eligible workout XP per coin, with the production per-workout integer carry.", "",
                     "Quantiles use nearest ranks over every seed, with unreached observations after finishers. A censored median means more than half did not finish.",
                     "All exact values, all fifteen skills, parameter definitions and quantile-selected example trajectories are in results.json. careers.csv contains every seed's full checkpoint/milestone record.", "",
                     "Display rounding: three decimals for days/XP ratios; one decimal for percentages. Canonical files preserve full precision.", "",
                     "## Starting reward and generalist progression", "",
                     "| Candidate | First workout XP (median) | First workout coins | Chest 99 days: p10 / p50 / p90 / p99 |", "|---|---:|---:|---|"]
        for group in groups where group.scheduleID == "generalist" && group.variant == "primary" {
            let xp = group.checkpointMetrics["workout-1.earnedXP"]?.p50
            let coins = group.checkpointMetrics["workout-1.kinetics"]?.p50
            lines.append("| \(group.candidateID) | \(format(xp)) | \(format(coins)) | \(group.milestoneDays["chest.99"]?.markdown ?? "unavailable") |")
        }
        lines += ["", "The single-skill synthetic workout is not an hour-long workout. Use the whole-workout rows below for the 5–10 starting-coins target; archived sessions retain their actual durations.", "",
                  "## Whole-workout starting Kinetics", "", "| Candidate | First workout XP | Coins | 5–10 coins? |", "|---|---:|---:|---|"]
        for group in groups where group.scheduleID == "mixed" && group.variant == "primary" {
            let xp = group.checkpointMetrics["workout-1.earnedXP"]?.p50
            let coins = group.checkpointMetrics["workout-1.kinetics"]?.p50
            lines.append("| \(group.candidateID) | \(format(xp)) | \(format(coins)) | \(coins.map { (5...10).contains($0) ? "within range" : "conflict" } ?? "unavailable") |")
        }
        lines += ["", "## Generalist equipment timing and dry tails", "",
                  "| Candidate | First item days p10 / p50 / p90 / p99 | First usable upgrade days p10 / p50 / p90 / p99 | Longest dry days p50 / p99 | Final gear p50 / p99 |", "|---|---|---|---|---|"]
        for group in groups where group.scheduleID == "generalist" && group.variant == "primary" {
            lines.append("| \(group.candidateID) | \(group.firstItemDays.markdown) | \(group.firstUsableUpgradeDays.markdown) | \(format(group.longestDryDays.p50)) / \(format(group.longestDryDays.p99)) | \(format(group.finalMultipliers.p50)) / \(format(group.finalMultipliers.p99)) |")
        }
        lines += ["", "## Five- and ten-year XP decomposition", "",
                  "Generalist medians: intensity base → after strength → after equipment → earned after level multiplier. These are cumulative awards through the checkpoint; Chest XP is the decayed cumulative balance.", "",
                  "| Candidate | Day | Intensity base | After strength | After gear | Earned | Chest XP | Chest level |", "|---|---:|---:|---:|---:|---:|---:|---:|"]
        for group in groups where group.scheduleID == "generalist" && group.variant == "primary" {
            for day in [1825, 3650] where manifest.checkpointDays.contains(Double(day)) {
                let prefix = "day-\(day)."
                let values = ["intensityBaseXP", "unmodifiedBaseXP", "adjustedBaseXP", "earnedXP", "chest.xp", "chest.level"]
                    .map { format(group.checkpointMetrics[prefix + $0]?.p50) }
                lines.append("| \(group.candidateID) | \(day) | " + values.joined(separator: " | ") + " |")
            }
        }
        lines += ["", "## Paired controls", "",
                  "Differences are variant minus primary for the same seed. Day-3650 XP includes every pair. Chest-99 differences use only pairs where both reached 99; the complete-pair count is explicit and these are not uncensored population estimates.", "",
                  "| Candidate | Variant | Chest 99 days: p10 / p50 / p90 / p99 | Paired median Δ days (complete pairs) | Paired median Δ Chest XP at day 3650 |", "|---|---|---|---|---|"]
        for group in groups where group.variant != "primary" {
            let delta = group.pairedDifferences["milestone.chest.99.days"]
            lines.append("| \(group.candidateID) | \(group.variant) | \(group.milestoneDays["chest.99"]?.markdown ?? "unavailable") | \(format(delta?.p50)) (\(delta?.completePairs ?? 0)/\(group.population)) | \(format(group.pairedDifferences["day-3650.chest.xp"]?.p50)) |")
        }
        lines += ["", "## Fixed-input sensitivities", "",
                  "Full-precision panels in results.json cover bundling, work versus idle duration, cardio/recovery inputs and a synthetic personal record bonus. Personal-record detection and historical backfill are not implemented.", "",
                  "| Candidate | Panel | Scenario | Values (rounded for display) |", "|---|---|---|---|"]
        for panel in sensitivities {
            let values = panel.values.keys.sorted().map { "\($0)=\(format(panel.values[$0]))" }.joined(separator: "; ")
            lines.append("| \(panel.candidateID) | \(panel.panel) | \(panel.scenario) | \(values) |")
        }
        lines += ["", "## Interpretation limits", ""]
        lines += notes.map { "- " + $0 }
        return lines.joined(separator: "\n") + "\n"
    }

    private func format(_ value: Double?) -> String {
        value.map { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? "unavailable"
    }
}
