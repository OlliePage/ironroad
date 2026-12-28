import Foundation

/// What lies on the road for the next set: what the exercise is loaded with.
public enum LiftKit: String, Codable, Sendable {
    /// `clear` is an empty road, for machines, cables and body weight.
    /// `stretching` is the same with the figure on its feet, before a run or a row.
    case barbell, dumbbells, clear, stretching

    /// These load one end of the bar and stand the other in a corner, so there
    /// is no "each side", and no bar lying on the road.
    private static let oneEndOnly: Set<String> = ["923874CA", "D7D7FCCE", "983274DD", "C732C341", "1837BA23", "08A2974E"]

    /// One dumbbell, held in one hand or in both, or laid across the hips, and
    /// those done as often with one as with two. Read off each one's picture, or
    /// its name where there is none.
    private static let oneDumbbell: Set<String> = [
        "724CDE60", "F1E57334", "F3717B0E", "3D0C7C75", "67280085", "026FD047", "8347DFD1", "7593855D", "05293BCA",
        "F6948F17", "DA5430FC", "D1CD146F", "72297E8C", "5DA40761", "3765684D", "6127A3AD", "FAB6EB2F", "937292AB",
    ]

    public static func of(templateID: String, title: String, mark: String?, entryKind: LiftEntryKind) -> LiftKit {
        guard entryKind != .distance else { return .stretching }
        // What the player loads their own exercise with is not known, whatever its name.
        guard !oneEndOnly.contains(templateID), !OwnExerciseID.isOwn(templateID) else { return .clear }
        switch mark {
        case "BB": return .barbell
        case "DB": return .dumbbells
        case nil:
            // One the player made in Hevy has only its name to go by.
            if title.range(of: "barbell", options: .caseInsensitive) != nil { return .barbell }
            return title.range(of: "dumbbell", options: .caseInsensitive) != nil ? .dumbbells : .clear
        default: return .clear
        }
    }

    /// Whether "in each hand" would not be true of it.
    public static func isOneDumbbell(templateID: String) -> Bool { oneDumbbell.contains(templateID) }
}

extension LiveWorkout {
    /// What the next set is loaded with. Nil once every set is done.
    public var nextKit: LiftKit? {
        guard let block = (current?.block).flatMap(block) else { return nil }
        let known = figures.exercises.first { $0.templateID == block.templateID }
        return LiftKit.of(templateID: block.templateID, title: block.title, mark: known?.mark, entryKind: known?.entryKind ?? .weighted)
    }

    /// On each side of the bar for the next set, as near its weight as the plates come.
    public var nextPlates: [Double] {
        guard nextKit == .barbell, let weight = current.flatMap(row)?.set.weightKilograms else { return [] }
        return PlateRule.load(weight).eachSide
    }

    /// What to do to the bar for the next set. It holds what this exercise was
    /// last logged with.
    public var nextAdvice: PlateRule.Advice? {
        guard let current, let kit = nextKit, let block = block(current.block) else { return nil }
        let last = block.rows.last { $0.loggedAt != nil }
        return PlateRule.advice(kit: kit, oneDumbbell: LiftKit.isOneDumbbell(templateID: block.templateID),
                                weight: row(current)?.set.weightKilograms, previous: last?.set.weightKilograms)
    }
}
