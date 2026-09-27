import Foundation

/// A lift as the player thinks of it: one movement however it was loaded.
///
/// The spec's curated movement table (decision 21) does not exist yet, so
/// the grouping is read from Hevy's own titles, which put the equipment in a
/// trailing parenthesis: "Bench Press (Barbell)". Only a known equipment word
/// is stripped, because Hevy also uses parentheses for other things
/// ("Plate Squeeze (Svend Press)"). Plan 2026-09-27, decision D3.
public struct LiftMovement: Sendable, Equatable {
    public let name: String
    public let key: String
    public let mark: String?

    public init(name: String, key: String, mark: String?) {
        self.name = name
        self.key = key
        self.mark = mark
    }

    /// Lowercased Hevy suffix → the two-letter mark shown on the lift row.
    public static let equipmentMarks: [String: String] = [
        "barbell": "BB", "dumbbell": "DB", "machine": "MC", "machine plates": "MC",
        "cable": "CB", "smith machine": "SM", "smith": "SM", "band": "BD",
        "kettlebell": "KB", "weighted": "WT", "bodyweight": "BW", "assisted": "AS",
        "suspension": "SU", "trap bar": "TB", "sandbag": "SB",
    ]

    public static func parse(title: String, templateType: String?) -> LiftMovement {
        let trimmed = collapse(title)
        if trimmed.hasSuffix(")"), let open = trimmed.lastIndex(of: "(") {
            let inner = trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)]
            let base = collapse(String(trimmed[..<open]))
            if let mark = equipmentMarks[inner.lowercased()], !base.isEmpty {
                return LiftMovement(name: base, key: base.lowercased(), mark: mark)
            }
        }
        let bodyweight = templateType?.hasPrefix("bodyweight") == true
        return LiftMovement(name: trimmed, key: trimmed.lowercased(), mark: bodyweight ? "BW" : nil)
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
