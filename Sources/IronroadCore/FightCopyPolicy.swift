import Foundation

/// The world contract §9.4's banned vocabulary, applied to everything the
/// fight shows. Structural identifiers (`ItemID`, `SpeciesID`, asset names,
/// JSON keys) are never scanned; display strings always are.
public enum FightCopyPolicy {
    /// §9.4's own words, the fifteen skill ids, and Appendix D's Hevy
    /// muscle-group names. Multi-word entries are matched as phrases.
    public static let bannedWords: Set<String> = Set(
        Skill.allCases.map(\.rawValue) + [
            "muscle", "cardio", "lift", "lifting", "run", "running", "train", "training",
            "workout", "session", "set", "rep", "reps", "gym", "exercise", "stretch",
            "meditate", "meditation", "rest day",
            // Hevy muscle groups (Appendix D).
            "abdominals", "abductors", "adductors", "full body", "lats", "lower back",
            "neck", "quadriceps", "traps", "upper back", "other"
        ]
    )

    /// The banned words found in `text` as whole words, case-insensitively,
    /// in alphabetical order. Empty when the text is clean.
    public static func violations(in text: String) -> [String] {
        let lowered = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let tokens = lowered
            .split(whereSeparator: { !$0.isLetter && $0 != "'" })
            .map { token -> String in
                var stem = String(token)
                if stem.hasSuffix("'s") { stem.removeLast(2) } else if stem.hasSuffix("'") { stem.removeLast() }
                return stem
            }
        let joined = tokens.joined(separator: " ")
        return bannedWords.sorted().filter { word in
            if word.contains(" ") {
                return (" " + joined + " ").contains(" " + word + " ")
            }
            return tokens.contains(word)
        }
    }

    /// Every user-visible string in the fight's registries, with a context
    /// naming where it came from so a failure points at the entry.
    public static func allDisplayStrings() -> [(context: String, text: String)] {
        var strings: [(String, String)] = []
        for species in SpeciesRegistry.all {
            strings.append(("species \(species.id.rawValue) name", species.name))
            strings.append(("species \(species.id.rawValue) kind", species.kind))
            for move in species.moves {
                strings.append(("species \(species.id.rawValue) move", move.name))
                if let tell = move.tell {
                    strings.append(("species \(species.id.rawValue) tell", tell))
                }
            }
        }
        for prayer in PrayerRegistry.all {
            strings.append(("prayer \(prayer.id.rawValue)", prayer.name))
        }
        for item in ItemCatalog.all {
            strings.append(("item \(item.id.rawValue) name", item.name))
            for move in item.moves {
                strings.append(("item \(item.id.rawValue) move", move.name))
            }
        }
        for move in ItemCatalog.unarmedMoves(rules: .default) {
            strings.append(("unarmed move", move.name))
        }
        return strings
    }
}
