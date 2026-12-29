/// The round numbers a lift's count is celebrated at (Ollie, 27 Sep 2026):
/// sessions at 100, 500 and every 1,000; repetitions at 1,000 and every
/// 10,000. Sets are shown but never celebrated, so they have no unit here.
public enum LiftMilestoneUnit: String, Codable, Sendable, CaseIterable {
    case sessions
    case repetitions
}

public enum LiftMilestones {
    private static func rule(_ unit: LiftMilestoneUnit) -> (early: [Int], step: Int) {
        switch unit {
        case .sessions: ([100, 500], 1_000)
        case .repetitions: ([1_000], 10_000)
        }
    }

    public static func crossed(_ unit: LiftMilestoneUnit, from before: Int, to after: Int) -> [Int] {
        guard after > before else { return [] }
        var result: [Int] = []
        var threshold = next(unit, after: before)
        while threshold <= after {
            result.append(threshold)
            threshold = next(unit, after: threshold)
        }
        return result
    }

    public static func next(_ unit: LiftMilestoneUnit, after total: Int) -> Int {
        let (early, step) = rule(unit)
        if let first = early.first(where: { $0 > total }) { return first }
        return (max(total, 0) / step + 1) * step
    }
}
