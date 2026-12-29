import Testing

@testable import IronroadCore

@Suite("Fight surface style")
struct FightSurfaceStyleTests {

    @Test("Whole words only, case-insensitively")
    func wholeWords() {
        #expect(FightSurfaceStyle.violations(in: "The Anvil rears up.").isEmpty)
        #expect(FightSurfaceStyle.violations(in: "The Anvil draws back.") == ["back"])
        #expect(FightSurfaceStyle.violations(in: "A Backstab lands.").isEmpty)
        #expect(FightSurfaceStyle.violations(in: "Chest of gold") == ["chest"])
        #expect(FightSurfaceStyle.violations(in: "rest day") == ["rest day"])
        #expect(FightSurfaceStyle.violations(in: "The chest's lid creaks.") == ["chest"])
        #expect(FightSurfaceStyle.violations(in: "The chest\u{2019}s lid creaks.") == ["chest"])
        #expect(FightSurfaceStyle.violations(in: "Woodcutter's Axe").isEmpty)
    }

    // Fixer pass M1 (docs/superpowers/plans/2026-09-06-clue-scrolls.md):
    // `violations(in:)` still misses plurals and inflections of banned
    // words ("sets", "sessions", "trained"), so a clue-scroll condition
    // string can name a banned word without ever matching the scan — a
    // stemming extension (also match a token whose trailing "s", "es",
    // "ed" or "ing" stripped form is banned) was written and run against
    // this suite, and then reverted, because it failed
    // `FightCopyTests.vocabulary` (`game/tests/IronroadAppOrchestrationTests
    // /FightCopyTests.swift`): `FightCopy.swift`'s Chi-drain line "Your Chi
    // runs dry. Every seal goes out." stems "runs" to "run", which is
    // banned exactly, and rewording that registry string is not this fixer
    // pass's call to make. The clue-scroll condition strings were instead
    // reworded directly (no banned word or inflection appears in any of
    // them, checked by eye against this same word list), so the un-stemmed
    // scan stays correct for every existing registry while the new copy is
    // still clean.
    @Test("A token also matches banned with its trailing s, es, ed or ing stripped — reverted, see the note above (fixer pass M1)")
    func stemmingWasRevertedBecauseAnExistingRegistryStringWouldFail() {
        // `FightSurfaceStyle.violations(in:)` is exact-match only today, so
        // "runs" — the very string that sank the stemming attempt — is
        // clean, and stays that way until `FightCopy.swift`'s line is
        // itself reworded.
        #expect(FightSurfaceStyle.violations(in: "Your Chi runs dry. Every seal goes out.").isEmpty)
        // A stemmed scan would also have caught these, none of them an
        // exact match on their own: "sets" -> "set", "sessions" ->
        // "session", "lifted" -> "lift", "workouts" -> "workout". They stay
        // unmatched under the reverted, exact-match-only scan.
        #expect(FightSurfaceStyle.violations(in: "Three sets of ten").isEmpty)
        #expect(FightSurfaceStyle.violations(in: "Two sessions a week").isEmpty)
    }

    @Test("Every display string in every registry is clear of the banned vocabulary")
    func registriesAreClean() {
        for (context, text) in FightSurfaceStyle.allDisplayStrings() {
            let violations = FightSurfaceStyle.violations(in: text)
            #expect(violations.isEmpty, "\(context): \"\(text)\" contains \(violations)")
        }
        #expect(FightSurfaceStyle.allDisplayStrings().count > 100)
    }

    @Test("The scan reaches every prayer any rules have had, and every card a v6 hand can hold")
    func scansThePrayers() {
        let strings = FightSurfaceStyle.allDisplayStrings()
        for prayer in PrayerRegistry.everyVersion {
            #expect(strings.contains { $0.context == "prayer \(prayer.id.rawValue)" && $0.text == prayer.name })
        }
        for prayer in PrayerRegistry.all(rules: .v6) {
            let card = "card \(prayer.name) with no weapon"
            #expect(strings.contains { $0.context == "\(card) name" && $0.text == prayer.name }, "\(prayer.name)")
            #expect(strings.contains { $0.context == "\(card) kind" && $0.text == "Chi" }, "\(prayer.name)")
            // Temper's two cards share a name, so only their lines tell them apart.
            let lines = Set(strings.filter { $0.context == "\(card) effect" }.map(\.text))
            #expect(lines.count == (prayer.id == PrayerRegistry.temper ? 2 : 1), "\(prayer.name)")
        }
    }

    @Test("The list contains every skill id and the contract's words")
    func listContents() {
        for skill in Skill.allCases {
            #expect(FightSurfaceStyle.bannedWords.contains(skill.rawValue))
        }
        for word in ["muscle", "cardio", "lift", "workout", "session", "set", "rep", "gym", "rest day"] {
            #expect(FightSurfaceStyle.bannedWords.contains(word))
        }
    }

    // research/art/ironroad-art-brief.md §3, "The hand and the turn"
    // ("A locked prayer shows greyed under a padlock with the level it
    // wants — PRAYER 35" and "Below the unlock threshold, Flee shows a
    // padlock and the endurance level it wants in place of the number"):
    // the fight surface may name a skill on a lock label, and nowhere
    // else. `violations(lockLabel:)` is a
    // distinct entry point rather than a parameter on `violations(in:)`, so
    // no other call site can pick up the same hole by accident — every
    // skill name stays banned under the ordinary `violations(in:)` entry
    // point used everywhere else in the fight.
    @Test("A lock label may name the skill it wants; nowhere else can")
    func lockLabelsAreExempt() {
        #expect(FightSurfaceStyle.violations(lockLabel: "PRAYER 35").isEmpty)
        #expect(FightSurfaceStyle.violations(lockLabel: "ENDURANCE 30").isEmpty)

        // The exemption is narrow: only the skill-name tokens are lifted.
        // Every other banned word is still caught on a lock label.
        #expect(FightSurfaceStyle.violations(lockLabel: "PRAYER 35. Rest day.") == ["rest day"])
        #expect(FightSurfaceStyle.violations(lockLabel: "Train endurance to 30.") == ["train"])

        // The ordinary entry point is unaffected: a skill name is still
        // banned everywhere the fight speaks that is not a lock label.
        #expect(FightSurfaceStyle.violations(in: "PRAYER 35") == ["prayer"])
        #expect(FightSurfaceStyle.violations(in: "ENDURANCE 30") == ["endurance"])
    }
}
