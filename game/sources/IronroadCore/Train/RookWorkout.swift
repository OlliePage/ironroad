import Foundation

/// Rook goes first. Keep his lifts beside the draft, never among the player's sets.
public struct RookLift: Codable, Equatable, Sendable {
    public let kilograms: Double
    public let reps: Int

    public init(kilograms: Double, reps: Int) {
        self.kilograms = kilograms
        self.reps = reps
    }
}

extension LiveWorkout {
    /// Called only when starting a saved routine. Independent random bytes of the
    /// session and row UUIDs choose the visit, the day's form and individual sets.
    public mutating func inviteRook() {
        guard routineID != nil, rookLifts == nil, id.uuid.15 < 64 else { return }
        let form = Int(id.uuid.14) / 4 - 32
        var lifts: [String: RookLift] = [:]
        for block in blocks {
            guard let known = figures.exercises.first(where: { $0.templateID == block.templateID }),
                  known.entryKind == .weighted else { continue }
            let planned = block.rows.map(\.set)
            for (index, row) in block.rows.enumerated() {
                guard row.target?.kind == "normal",
                      let last = LastTime.set(index, of: planned, in: known.lastSets), last.kind == "normal",
                      let kg = last.weightKilograms, kg > 0, kg <= LoggedWorkoutLimits.kilograms,
                      let reps = last.repetitions, (1...50).contains(reps),
                      let today = row.set.weightKilograms, abs(today - kg) <= kg * 0.1 else { continue }
                // Keep last time's load. On a good day he's more likely to get
                // another rep, but even then he can drop one on the last set.
                let roll = Int(row.id.uuid.15) + form
                let adjustment = roll < 64 ? -1 : roll >= 192 ? 1 : 0
                lifts[row.id.uuidString] = RookLift(kilograms: kg, reps: min(50, max(1, reps + adjustment)))
            }
        }
        if !lifts.isEmpty { rookLifts = lifts }
    }

    public mutating func trainSolo() { rookLifts = nil }

    public func rookLift(_ reference: RowReference) -> RookLift? {
        guard let lift = rookLifts?[reference.row.uuidString],
              let row = row(reference), row.set.kind == "normal",
              row.loggedAt != nil || reference == current else { return nil }
        return lift
    }

    /// A different load isn't a win or loss on reps alone.
    public func repsAheadOfRook(_ reference: RowReference) -> Int? {
        guard let lift = rookLift(reference), let row = row(reference), row.loggedAt != nil,
              row.set.weightKilograms == lift.kilograms, let reps = row.set.repetitions else { return nil }
        return reps - lift.reps
    }
}
