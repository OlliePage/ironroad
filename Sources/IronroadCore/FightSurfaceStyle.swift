import Foundation

/// The world contract §9.4's banned vocabulary, applied to everything the
/// fight shows. Structural identifiers (`ItemID`, `SpeciesID`, asset names,
/// JSON keys) are never scanned; display strings always are.
///
/// This is the fight's own, stricter style rule — narrower in scope than
/// `DisplayCopyPolicy` (which governs the rest of the app) but harder-line
/// within that scope: it also bans every muscle and modality word and every
/// skill name outright, with one named exception (`violations(lockLabel:)`
/// below). It never widens to the rest of the app.
///
/// Named `FightSurfaceStyle`; `FightCopyPolicy` is a temporary alias kept so
/// every call site written against the old name still compiles (removed
/// once every call site is migrated).
public enum FightSurfaceStyle {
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
    ///
    /// Implemented on the shared `CopyTokeniser` (also used by
    /// `DisplayCopyPolicy`): lowercase, apostrophe normalisation, split on
    /// non-letters, whole-token and phrase matching, no stemming.
    ///
    /// Fixer pass M1 attempted to also match a token whose trailing "s",
    /// "es", "ed" or "ing" stripped form is banned (so "sets" would match
    /// banned "set" the way "set" itself already does) but reverted it: it
    /// broke `FightCopyTests.vocabulary` — `FightCopy.swift`'s Chi-drain
    /// line "Your Chi runs dry. Every seal goes out." stems "runs" to "run",
    /// which is banned exactly, and that registry string is not this fixer
    /// pass's to rewrite. See `FightSurfaceStyleTests` for the full note.
    public static func violations(in text: String) -> [String] {
        CopyTokeniser.violations(in: text, bannedWords: bannedWords)
    }

    /// `violations(in:)`, except that every skill name is allowed — the one
    /// place the fight surface may say one: a lock label naming the skill
    /// and level a locked prayer or a locked Flee needs ("PRAYER 35",
    /// "ENDURANCE 30" — `research/art/ironroad-art-brief.md` §3 and §4). A
    /// distinct entry point rather than a parameter on `violations(in:)`, so
    /// the exemption cannot be reached by accident from a call site that
    /// means the ordinary, stricter rule; every other banned word (muscle,
    /// modality, schedule and the rest) is still caught here exactly as it
    /// is under `violations(in:)`.
    public static func violations(lockLabel text: String) -> [String] {
        let skillNames = Set(Skill.allCases.map(\.rawValue))
        return CopyTokeniser.violations(in: text, bannedWords: bannedWords.subtracting(skillNames))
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
        // Every card the hand can hold: naked, then each weapon, over a bag
        // of every consumable, so names, kinds and effect lines are scanned.
        let consumables = ItemCatalog.all
            .filter { $0.kind == .food || $0.kind == .potion }
            .map { ItemStack(itemID: $0.id, quantity: 1) }
        let weapons: [ItemID?] = [nil] + ItemCatalog.all.filter { $0.kind == .weapon }.map { $0.id }
        for weapon in weapons {
            let input = FightInput(
                character: CombatStatistics.project(levelsBySkill: [:]), weapon: weapon, armourDefence: 0,
                prayersUnlocked: [], bag: consumables, speciesID: SpeciesRegistry.all[0].id,
                seed: 0, rulesVersion: CombatRules.default.schemaVersion
            )
            for card in FightHand.cards(input: input, bag: consumables) {
                let context = "card \(card.name) with \(weapon?.rawValue ?? "no weapon")"
                strings.append(("\(context) name", card.name))
                strings.append(("\(context) kind", card.kind.displayName))
                strings.append(("\(context) effect", card.effect))
            }
        }
        return strings
    }
}

/// Temporary compatibility name for every call site written before the
/// rename to `FightSurfaceStyle`. Deleted once those call sites are
/// migrated (a later task); do not add new uses of this name.
public typealias FightCopyPolicy = FightSurfaceStyle
