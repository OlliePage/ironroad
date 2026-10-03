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
        }

        let requiredContexts: Set<String> = [
            "species", "prayers", "items", "cards", "outcomeContent", "clueScrolls",
            "gatherTables", "fragmentSets", "strengthStandards", "derivedAwards", "ingest",
            "equipment", "correctionContent", "decayDigestContent", "skillDecayForecast", "randomEvents", "randomEventVisitors",
            "diaries", "diaryNotices", "skillRecords"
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

    @Test("No registered display string uses a developer word")
    func registeredStringsAvoidDeveloperWords() {
        for entry in DisplayCopyRegistry.allDisplayStrings() {
            let words = DisplayCopyPolicy.developerWordViolations(in: entry.text)
            #expect(words.isEmpty, "\(entry.context): \"\(entry.text)\" uses \(words)")
        }
    }

    /// The registry only sees tables that register; most of what the app
    /// says is a literal in `Apps/`. This reads every Swift file there,
    /// keeps the player-facing literals (`AppCopyLiteralScanner`) and
    /// fails on a developer word that is not in the shrinking allowlist,
    /// or on an allowlist entry that no longer occurs.
    @Test("No player-facing literal in Apps/ uses a developer word, beyond a shrinking allowlist")
    func appLiteralsAvoidDeveloperWords() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let appsURL = root.appendingPathComponent("Apps")
        let allowlistURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("app-copy-developer-words-allowlist.txt")
        let allowlist = Set(
            try String(contentsOf: allowlistURL, encoding: .utf8)
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        )

        let enumerator = try #require(FileManager.default.enumerator(at: appsURL, includingPropertiesForKeys: nil))
        var scannedFiles = 0
        var playerFacing = 0
        var hits: Set<String> = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            let components = url.pathComponents
            let appsIndex = try #require(components.lastIndex(of: "Apps"))
            let relative = components[appsIndex...].joined(separator: "/")
            scannedFiles += 1
            for literal in AppCopyLiteralScanner.literals(in: source) where AppCopyLiteralScanner.isPlayerFacing(literal) {
                playerFacing += 1
                let words = DisplayCopyPolicy.developerWordViolations(in: literal.text)
                guard !words.isEmpty else { continue }
                let key = "\(relative) | \(literal.text)"
                hits.insert(key)
                #expect(
                    allowlist.contains(key),
                    "\(relative):\(literal.line) \"\(literal.text)\" uses \(words); say it in player words"
                )
            }
        }
        // The scan is only a guard while it actually reads the app.
        #expect(scannedFiles > 100 && playerFacing > 1_000, "scanned \(scannedFiles) files, \(playerFacing) literals")
        for stale in allowlist.subtracting(hits) {
            Issue.record("Allowlist entry no longer occurs; remove it: \(stale)")
        }
    }

    @Test("The literal scanner skips comments, debug branches and identifiers, and keeps nested copy")
    func appLiteralScannerShape() {
        let source = """
        // Text("a ledger in a comment")
        /* Text("a /* nested */ ledger") */
        Text("XP LEDGER").accessibilityIdentifier("phone.skill.xp-ledger")
        Text("Opens \\(name.uppercased()) and \\(flag ? "a ledger" : "none")")
        #if DEBUG
        Text("DEMO LEDGER")
        #else
        Text("Release copy")
        #endif
        let header = #"Raw "ledger" copy"#
        """
        let literals = AppCopyLiteralScanner.literals(in: source)
        let shown = literals.filter(AppCopyLiteralScanner.isPlayerFacing).map(\.text)
        #expect(shown == [
            "XP LEDGER", "a ledger", "Opens \\(…) and \\(…)", "Release copy", #"Raw "ledger" copy"#,
        ])
        #expect(literals.first { $0.text == "phone.skill.xp-ledger" }?.callee == "accessibilityIdentifier")
        #expect(literals.first { $0.text == "XP LEDGER" }?.line == 3)
        #expect(literals.first { $0.text == "Release copy" }?.line == 8)
        #expect(!literals.contains { $0.text.contains("DEMO") || $0.text.contains("comment") || $0.text.contains("nested") })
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
