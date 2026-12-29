import Foundation
import Testing

@testable import IronroadCore

// `DisplayCopyRegistry` is the enumeration mechanism behind
// `DisplayCopyPolicy`'s app-wide speech rule: every user-visible string
// table registers itself under a named context, so one test can walk the
// whole lot and assert none of it names a training action, instead of the
// coverage depending on someone remembering to grep for a new literal.
// `Core registers its own tables at first use` (the plan's Decision 3) —
// `registerCoreTables()` covers species, prayers, items, cards (reusing
// `FightSurfaceStyle.allDisplayStrings()` rather than re-enumerating those
// registries), `EnglishWorkoutOutcomeContentV1`'s rendered copy, a sample of
// every clue-scroll template, the gather tables, the fragment sets, every
// strength standard's title and requirement text, every derived-award
// source's title, `IngestCopy`'s messages, and the equipment catalogue's
// item names, lore and a sample of its active-effect detail text.
//
// Not every context is judged at the same strictness: `strengthStandards`
// is a `DisplayCopyPolicy.ContextTier.record` context and `clueScrolls` a
// `.quest` context (coordinator ruling on this task's report,
// `DisplayCopyPolicy.Contexts`), so `everyRegisteredStringPasses` checks
// each entry through `DisplayCopyPolicy.violations(in:context:)` rather
// than the strict-default `violations(in:)`.
@Suite("Display copy registry")
struct DisplayCopyRegistryTests {

    @Test("Every registered display string passes the app-wide speech rule, and every named context is present and non-empty")
    func everyRegisteredStringPasses() {
        let all = DisplayCopyRegistry.allDisplayStrings()
        #expect(!all.isEmpty)

        for entry in all {
            // Context-aware: a record context (`strengthStandards`, and
            // later `collectionLog`/`movementTable`) or a quest context
            // (`clueScrolls`) is judged at its own, narrower tier
            // (`DisplayCopyPolicy.Contexts.tier(for:)`) rather than the
            // strict instruction default every other context still gets.
            let violations = DisplayCopyPolicy.violations(in: entry.text, context: entry.context)
            #expect(
                violations.isEmpty,
                "\(entry.context): \"\(entry.text)\" contains \(violations)"
            )
            let developerWords = DeveloperWords.found(in: entry.text)
            #expect(
                developerWords.isEmpty,
                "\(entry.context): \"\(entry.text)\" uses developer words \(developerWords)"
            )
        }

        let requiredContexts: Set<String> = [
            "species", "prayers", "items", "cards", "outcomeContent", "clueScrolls",
            "gatherTables", "fragmentSets", "strengthStandards", "derivedAwards", "ingest",
            "equipment", "correctionContent", "decayDigestContent", "randomEvents", "randomEventVisitors",
            "diaries", "diaryNotices", "skillRecords", "drinks", "whetstones", "itemDescriptions", "sessionBonuses", "neglectBonus",
            "trainMachines"
        ]
        let registeredContexts = DisplayCopyRegistry.registeredContexts()
        #expect(
            requiredContexts.isSubset(of: registeredContexts),
            "missing contexts: \(requiredContexts.subtracting(registeredContexts))"
        )
        for context in requiredContexts {
            let entriesInContext = all.filter { $0.context == context }
            #expect(!entriesInContext.isEmpty, "\(context) is registered but holds no strings")
        }
    }

    @Test("The developer-word check catches a table that carries one")
    func developerWordsAreCaught() {
        #expect(DeveloperWords.found(in: "XP LEDGER") == ["ledger"])
        #expect(DeveloperWords.found(in: "Payload and snapshot") == ["payload", "snapshot"])
        #expect(DeveloperWords.found(in: "Snapshots evidenced it").isEmpty)
        #expect(DeveloperWords.found(in: "XP HISTORY").isEmpty)
    }

    @Test("Registering the same context twice replaces rather than duplicates")
    func registryIsIdempotent() {
        let context = "displayCopyRegistryTests.idempotency"
        DisplayCopyRegistry.register(context: context) { ["first draft"] }
        DisplayCopyRegistry.register(context: context) { ["second draft"] }

        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == context }
        #expect(entries.map(\.text) == ["second draft"])
        #expect(DisplayCopyRegistry.registeredContexts().filter { $0 == context }.count == 1)

        // `registerCoreTables()` itself is idempotent: calling it again once
        // Core's tables are already registered changes nothing, so a second
        // caller (another test, or another module's own "at first use"
        // call) never doubles Core's contribution to the registry.
        let before = DisplayCopyRegistry.registeredContexts()
        DisplayCopyRegistry.registerCoreTables()
        let after = DisplayCopyRegistry.registeredContexts()
        #expect(before == after)
    }

    @Test("Every IngestCopy case appears in the ingest context")
    func ingestCopyIsEnumerated() {
        let ingestStrings = Set(
            DisplayCopyRegistry.allDisplayStrings()
                .filter { $0.context == "ingest" }
                .map(\.text)
        )
        #expect(!IngestCopy.allCases.isEmpty)
        for copy in IngestCopy.allCases {
            #expect(
                ingestStrings.contains(copy.message),
                "\(copy) (\"\(copy.message)\") is missing from the ingest context"
            )
        }
    }

    @Test("Every ActivityScoreCopy case appears in the ingest context")
    func activityScoreCopyIsEnumerated() {
        let ingestStrings = Set(
            DisplayCopyRegistry.allDisplayStrings()
                .filter { $0.context == "ingest" }
                .map(\.text)
        )
        #expect(!ActivityScoreCopy.allCases.isEmpty)
        for copy in ActivityScoreCopy.allCases {
            #expect(
                ingestStrings.contains(copy.message),
                "\(copy) (\"\(copy.message)\") is missing from the ingest context"
            )
        }
    }
}
