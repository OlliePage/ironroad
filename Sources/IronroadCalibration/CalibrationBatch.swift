import Dispatch
import Foundation

/// Bounded offline seed parallelism. Each worker owns its runner and complete
/// career state; only finished immutable results cross the worker boundary.
public enum CalibrationBatch {
    public static func run(manifest: CalibrationManifest, candidate: CalibrationCandidate,
                           schedule: CalibrationManifest.Schedule, variant: String = "primary",
                           repositoryRoot: URL, workerCount: Int = 4) throws -> [CalibrationCareer] {
        guard (1...8).contains(workerCount) else {
            throw CalibrationError.invalid("Calibration worker count must be within 1...8")
        }
        try manifest.validate()
        let seeds = manifest.seeds.lowerBound..<manifest.seeds.upperBound
        let workers = min(workerCount, seeds.count)
        let results = Results()
        DispatchQueue.concurrentPerform(iterations: workers) { offset in
            // CalibrationRunner intentionally is not shared or marked Sendable.
            let runner = CalibrationRunner(manifest: manifest, repositoryRoot: repositoryRoot)
            for seed in stride(from: seeds.lowerBound + offset, to: seeds.upperBound, by: workers) {
                let outcome: Outcome
                do {
                    outcome = .success(try runner.runCareer(candidate: candidate, schedule: schedule,
                        seed: seed, variant: variant))
                } catch {
                    outcome = .failure(String(describing: error))
                }
                results.store(outcome, seed: seed)
            }
        }
        let completed = results.snapshot()
        // The deterministic seed order also selects the lowest failed seed,
        // regardless of thread scheduling or which failure arrived first.
        return try seeds.map { seed in
            guard let outcome = completed[seed] else {
                throw CalibrationError.invalid("Missing batch outcome for seed \(seed)")
            }
            switch outcome {
            case .success(let career): return career
            case .failure(let reason):
                throw CalibrationError.invalid("Scenario \(candidate.id)/\(schedule.id)/\(variant), seed \(seed) failed: \(reason)")
            }
        }
    }

    private enum Outcome: Sendable {
        case success(CalibrationCareer)
        case failure(String)
    }

    /// The only unchecked Sendable boundary: every access to `bySeed` is
    /// guarded by `lock`, and stored Outcome values themselves are Sendable.
    /// Snapshot returns a value copy after concurrentPerform has joined.
    private final class Results: @unchecked Sendable {
        private let lock = NSLock()
        private var bySeed: [Int: Outcome] = [:]

        func store(_ outcome: Outcome, seed: Int) {
            lock.lock()
            defer { lock.unlock() }
            bySeed[seed] = outcome
        }

        func snapshot() -> [Int: Outcome] {
            lock.lock()
            defer { lock.unlock() }
            return bySeed
        }
    }
}
