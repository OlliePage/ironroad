import Foundation
import IronroadCore

/// Owns an explicit local output directory. No network or application stores.
public enum CalibrationExecution {
    public static func run(manifestURL: URL, outputURL: URL, repositoryRoot: URL,
                           sourceRevision: String, progress: (String) -> Void = { _ in }) throws {
        let fm = FileManager.default
        let output = outputURL.standardizedFileURL
        guard !fm.fileExists(atPath: output.path) else {
            throw CalibrationError.invalid("Output already exists; choose a new directory: \(output.path)")
        }
        let manifest = try CalibrationManifest.load(from: manifestURL)
        let candidates = try manifest.candidates()
        let fixtureHashes = try Dictionary(uniqueKeysWithValues: manifest.fixturePaths.map { relative in
            (relative, SHA256.hexDigest(Array(try Data(contentsOf: repositoryRoot.appendingPathComponent(relative)))))
        })
        let adaptation = try ["full-body-a", "oli-and-chris", "2026-09-04-verified-workout", "2026-09-09-deleted-test-workout"].map {
            try CalibrationFixtures.load(named: $0, repositoryRoot: repositoryRoot).report
        }
        let parent = output.deletingLastPathComponent()
        var directory: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &directory), directory.boolValue else {
            throw CalibrationError.invalid("Output parent directory must already exist: \(parent.path)")
        }
        let staging = parent.appendingPathComponent(".\(output.lastPathComponent)-staging-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        var published = false
        defer { if !published { try? fm.removeItem(at: staging) } }
        let csvURL = staging.appendingPathComponent("careers.csv")
        guard fm.createFile(atPath: csvURL.path, contents: nil) else { throw CalibrationError.invalid("Cannot create career output") }
        let csv = try FileHandle(forWritingTo: csvURL)
        defer { try? csv.close() }
        try csv.write(contentsOf: Data("candidate,schedule,variant,seed,horizon_days,chest99_day,first_item_day,first_usable_upgrade_day,final_gear_factor,duplicate_wins,career_json\n".utf8))
        let runner = CalibrationRunner(manifest: manifest, repositoryRoot: repositoryRoot)
        var groups: [CalibrationGroup] = []
        var panels: [CalibrationSensitivity] = []
        for (index, candidate) in candidates.enumerated() {
            progress("Candidate \(index + 1)/\(candidates.count): \(candidate.id)")
            var scenarios: [(CalibrationManifest.Schedule, String)] = manifest.schedules.map { ($0, "primary") }
            if candidate.control == nil, let generalist = manifest.schedules.first(where: { $0.id == "generalist" }) {
                scenarios += ["pre-gear-quality", "never-equip", "delayed-equip", "absence-current", "absence-peak"].map { (generalist, $0) }
            }
            var primaryGeneralist: [CalibrationCareer]?
            for (schedule, variant) in scenarios {
                var careers: [CalibrationCareer] = []
                for seed in manifest.seeds.lowerBound..<manifest.seeds.upperBound {
                    let career: CalibrationCareer
                    do {
                        career = try runner.runCareer(candidate: candidate, schedule: schedule, seed: seed, variant: variant)
                    } catch {
                        throw CalibrationError.invalid("Scenario \(candidate.id)/\(schedule.id)/\(variant), seed \(seed) failed: \(error)")
                    }
                    let record = try String(decoding: CalibrationEncoding.json(career), as: UTF8.self)
                    let level99 = career.milestones.first { $0.skill == "chest" && $0.level == 99 }?.day
                    let finished = level99.map { String($0) } ?? ""
                    let firstItem = career.firstItemDay.map { String($0) } ?? ""
                    let firstUpgrade = career.firstUsableUpgradeDay.map { String($0) } ?? ""
                    let columns: [String] = [career.candidateID, career.scheduleID, career.variant,
                        String(career.seed), String(career.horizonDays), finished, firstItem, firstUpgrade,
                        String(career.finalGearFactor), String(career.duplicateWins), record]
                    let row = columns.map(csvEscape).joined(separator: ",") + "\n"
                    try csv.write(contentsOf: Data(row.utf8))
                    careers.append(career)
                }
                if schedule.id == "generalist" && variant == "primary" { primaryGeneralist = careers }
                groups.append(try CalibrationGroup.summarize(careers,
                    declaredTiers: Set(candidate.items.map { "tier-\($0.tier)" }).sorted(),
                    pairedWith: variant == "primary" ? nil : primaryGeneralist))
            }
            panels += try CalibrationSensitivities.run(manifest: manifest, candidate: candidate, repositoryRoot: repositoryRoot)
        }
        let report = CalibrationReport(schemaVersion: 1, sourceRevision: sourceRevision,
            sourceFilesSHA256: try sourceHashes(root: repositoryRoot),
            manifestSHA256: SHA256.hexDigest(Array(try Data(contentsOf: manifestURL))), fixtureSHA256: fixtureHashes,
            manifest: manifest, candidates: candidates, groups: groups, sensitivities: panels, adaptation: adaptation,
            notes: [
                "The nine anonymous items are an illustrative economy with Chest requirements and effects on all attributed lifting skills; they are not approved equipment content.",
                "Primary careers are workout-only. No lamps, potions, events, Whetstones, combat or assumed personal-record frequency contributes.",
                "Random draws share career seed, simulation version, source ordinal and item ID across paired candidates. No pity, forced upgrade, duplicate reroll or guaranteed pet is present.",
                "Synthetic strength starts at e1RM/body mass0.4 and reaches1.5 geometrically over730days. The mixed schedule holds raw loads fixed and uses synthetic80kg; neither is a population forecast.",
                "Synthetic tracked lifting is labeled barbell only for the registered Barbell comparison; actual mixed workouts use the retained Hevy matching metadata.",
                "Kinetics uses the released per-workout fixed-point conversion, including muscle-memory XP where the current finalizer includes it. Loot quality excludes muscle memory.",
                "Cardio muscle shares are explicitly authored experimental inputs from the app spec, because this pinned master has no runtime modality map. Reconcile against pr-cardio before choosing cross-modality production rates.",
                "Flexibility uses the registered code's25XP/minute as a baseline; the product rate remains unselected.",
                "Example trajectories are nearest-rank p10/p50/p90/p99 of Chest99 time with censored careers last and seed as tie break.",
                "Paired differences are variant minus primary for identical seeds. Signed-difference quantiles use complete pairs only; unpairedFraction records either endpoint censored, not a population median or confidence interval. A reviewed shortlist may expand the seed range to10000.",
                "This tool does not detect personal records, ingest history, alter runtime rules or deploy anything."
            ])
        try CalibrationEncoding.json(report).write(to: staging.appendingPathComponent("results.json"))
        try Data(report.markdown().utf8).write(to: staging.appendingPathComponent("report.md"))
        try csv.synchronize()
        // Refuse races with an existing destination; never replace another run.
        guard !fm.fileExists(atPath: output.path) else { throw CalibrationError.invalid("Output appeared during the run") }
        try fm.moveItem(at: staging, to: output)
        published = true
        progress("Wrote \(groups.count) scenario groups to \(output.path)")
    }

    private static func csvEscape(_ value: String) -> String { "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

    private static func sourceHashes(root: URL) throws -> [String: String] {
        var paths = ["Package.swift"]
        for directory in ["Sources/IronroadCore", "Sources/HevyKit", "Sources/IronroadCalibration", "Sources/ironroad-calibrate"] {
            let url = root.appendingPathComponent(directory)
            guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey]) else {
                throw CalibrationError.invalid("Missing source directory \(directory)")
            }
            for case let file as URL in files where file.pathExtension == "swift" {
                paths.append(String(file.path.dropFirst(root.path.count + 1)))
            }
        }
        return try Dictionary(uniqueKeysWithValues: paths.sorted().map {
            ($0, SHA256.hexDigest(Array(try Data(contentsOf: root.appendingPathComponent($0)))))
        })
    }
}
