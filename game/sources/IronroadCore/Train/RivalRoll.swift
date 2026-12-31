import Foundation

public struct RookLift: Codable, Equatable, Sendable {
    public let kilograms: Double
    public let reps: Int

    public init(kilograms: Double, reps: Int) {
        self.kilograms = kilograms
        self.reps = reps
    }
}

/// Order the die by the same rounded match XP shown in the result. A heavy
/// single that pays less than a moderate set can never outrank that set.
enum RivalRoll {
    struct Face: Equatable {
        let lift: RookLift
        let xp: Int
    }

    static func faces(last: RookLift, maximum: Double, score: (RookLift) -> Int?) -> [Face] {
        let kg = last.kilograms, reps = last.reps
        guard kg.isFinite, kg >= 0.5, kg <= maximum, (1...50).contains(reps),
              let base = score(last), base > 0 else { return [] }
        let increment = kg >= 50 ? 2.5 : kg >= 10 ? 0.5 : 0.25
        // Use Ironroad's estimated-strength curve as a ceiling, never as
        // the score. Leave room for a good day without combining two peaks.
        let ceiling = kg * (30 + Double(reps)) * 1.08
        var lifts = [base: last]
        var loads: Set<Double> = [kg]
        for step in 0...20 {
            let weight = (kg * Double(30 + step) / 40 / increment).rounded() * increment
            if weight >= kg * 0.75, weight <= min(maximum, kg * 1.25) { loads.insert(weight) }
        }
        for load in loads.sorted() {
            let lower = max(1, reps - max(3, reps / 3))
            let upper = min(50, reps + max(3, reps / 3), Int((ceiling / load - 30 + 0.000001).rounded(.down)))
            guard lower <= upper else { continue }
            for count in lower...upper {
                let set = RookLift(kilograms: load, reps: count)
                guard let xp = score(set), xp * 4 >= base * 3, xp * 4 <= base * 5, lifts[xp] == nil else { continue }
                lifts[xp] = set
            }
        }
        let all = lifts.map { Face(lift: $0.value, xp: $0.key) }.sorted { $0.xp < $1.xp }
        guard all.count > 1 else { return [] }
        // Keep the widest available spread. Fewer distinct legal scores mean
        // fewer faces, never fake precision or two rolls paying the same XP.
        guard all.count > 20 else { return all }
        var next = 0
        return (0..<20).map { index in
            let target = Double(base) * (0.75 + Double(index) / 38)
            let lastIndex = all.count - (20 - index)
            while next < lastIndex && abs(Double(all[next+1].xp) - target) < abs(Double(all[next].xp) - target) {
                next += 1
            }
            defer { next += 1 }
            return all[next]
        }
    }
}
