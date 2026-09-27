# Content pipeline and live diaries — implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for
> tracking. Ollie chose the method on 23 September 2026: a fresh Sonnet implementer per task, a fresh
> reviewer per task, then a whole-branch review.

**Goal:** Move the diary lists out of Swift into a SQLite file Ollie edits in DataGrip, checked and published
to the server with one command, and make ticks follow the history, with a swipe to strike one out.

**Architecture:** A pure `ContentDocument` (rows) and one `ContentChecker` live in IronroadCore; a new
`IronroadContent` library and `ironroad-content` executable read and write the SQLite file with GRDB and
generate a compiled copy of the list (`BuiltInContent.swift`). The server judges live on every read,
remembers strikes and announced notices, stores published content versions, and swaps the catalogue on
publish. A stdlib Python script is the operator's entry point.

**Tech Stack:** Swift 6.1 package (IronroadCore, IronroadContent, IronroadPersistence on GRDB/SQLite,
IronroadServer on Hummingbird 2), Swift Testing, Python 3 standard library.

**Spec:** `docs/superpowers/specs/2026-09-23-content-pipeline-and-live-diaries-design.md` (approved by Ollie,
23 September 2026). Background: `docs/superpowers/specs/2026-09-22-diaries-design.md`,
`docs/product/2026-09-22-diaries.md`.

## Global Constraints

- Branch `claude/tech-tree-ambitious-task-0d0f3b`; roadmap nodes `it-diaries` and `pl-content-pipeline` are
  claimed on it. Never commit to master. Commits use the repository's local git identity with no
  Co-Authored-By trailer. Workers never push.
- Every SwiftPM command uses the Xcode toolchain and the SSD scratch path, exactly:
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --scratch-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/diaries/spm-xcode-2" --filter <Suite>`
  (and `swift build`/`swift run` with the same flags). A filter that matches nothing exits 0: always check the
  reported test count is non-zero. Never edit a source file while a build runs.
- Stale-build trap: if a test target crashes with SIGSEGV after a Core struct gains or loses stored
  properties, and the fault address decodes as a Double, build into a fresh sibling scratch path
  (`spm-xcode-3`, then `-4`) and say so in the report. Never delete a scratch directory.
- No `ALTER TABLE … ADD COLUMN … CHECK`. The diaries migration keeps its id `v43-diaries` and is rewritten in
  place: it has never run on a deployed database.
- Copy: task text, detail, evidence and progress are judged at the record tier (`DisplayCopyPolicy` context
  `diaries`); diary names, mottoes, notices and reward names at the instruction tier (context
  `diaryNotices`). UK English. No `NumberFormatter` or locale in Core.
- The judge's behaviour stays exactly as it is except for strikes: the 22 kinds of check, outing grouping,
  time order, plausibility, estimates from 2–12 repetitions and sound sets are unchanged.
- Ticks are not stored; claims are kept forever and pay once.
- Code tests never depend on the content file's particular rows: judge, book and store tests build their own
  small catalogues. Only the checker's "built-in content is valid" test and the file-sync test read the real
  list, so Ollie can edit the list without breaking a code test.
- The built-in copy is generated Swift (`Sources/IronroadCore/Content/BuiltInContent.swift`), never a SwiftPM
  resource: the server image ships only the `ironroad-server` binary, and a missing resource bundle would
  crash `Bundle.module` at runtime.
- `CONTENT_PUBLISH_API_KEY` is optional, at least 32 characters with at least 8 distinct, distinct from every
  other credential, compared in constant time, never logged.
- Nothing edits `ScoringWorkoutProcessor`, `SQLiteStores.commitScore`, the replay, `HealthKitWorkoutClient`
  or `CardioAwardStore` internals.

## Review Focus

1. Publishing a list that deletes a task someone has struck, been notified about or whose tier they claimed:
   the read must ignore orphan strike and notice rows and keep the claim, without crashing
   (tested in Task 6, `retiredTaskLeavesOrphansHarmless`).
2. DataGrip typing: an empty cell stored as `''` instead of NULL, stray spaces, a number typed as text
   (`"5 km"`), a decimal in a whole-number column: each read as empty, trimmed, or refused with a plain
   message (tested in Task 3, `dataGripQuirks`).
3. A read arriving while a publish is swapping the list must see the old list or the new one whole, never a
   mixture (tested in Task 6, `readDuringPublishSeesOneWholeList`).
4. A server restart after a publish must keep the published list, not fall back to the built-in one
   (tested in Task 6, `restartKeepsThePublishedList`).
5. A strike whose evidence later disappears (the workout deleted in Hevy) must leave the task correctly
   unticked or re-ticked by other evidence, and restore must still work (tested in Task 6,
   `strikeOnVanishedEvidenceIsHarmless`).

## File map

| File | Task | Responsibility |
|---|---|---|
| `Sources/IronroadCore/Diaries/DiaryModel.swift` | 1 | `DiaryID` becomes a validated string |
| `Sources/IronroadCore/Content/ContentDocument.swift` | 2 | the rows and `ContentList` |
| `Sources/IronroadCore/Content/ContentProblem.swift` | 2 | one plain-English problem |
| `Sources/IronroadCore/Content/DiaryCheckKind.swift` | 2 | the 22 kinds, their columns, row → requirement |
| `Sources/IronroadCore/Content/ContentChecker.swift` | 2 | every refusal and warning |
| `Sources/IronroadCore/Content/DiaryCatalogue.swift` | 2, 4 | the runtime catalogue built from a document |
| `Sources/IronroadCore/Diaries/LegacyDiaryCatalogue.swift` | 2 (rename), 4 (delete) | today's Swift list, until converted |
| `Sources/IronroadContent/ContentFile.swift` | 3 | create, read and write the SQLite file |
| `Sources/IronroadContent/BuiltInContentExport.swift` | 3 | document → generated Swift source |
| `Sources/IronroadContent/LegacyConversion.swift` | 3 (create), 4 (delete) | one-off Swift list → document |
| `Sources/ironroad-content/main.swift` | 3 | `check`, `export-json`, (temporary) `convert-legacy` |
| `content/ironroad-content.sqlite` | 3 | the file Ollie edits |
| `Sources/IronroadCore/Content/BuiltInContent.swift` | 3 (generated) | the compiled copy of the list |
| `Sources/IronroadCore/Diaries/DiaryLiftMatcher.swift` | 4 | the matcher, moved out of `DiaryMovements.swift` |
| `Sources/IronroadCore/Diaries/DiaryJudge.swift` | 5 | strikes |
| `Sources/IronroadCore/Diaries/DiaryBook.swift` | 5 | live book: standings, strikes, notices, claims |
| `Sources/IronroadCore/Diaries/DiaryPayloads.swift` | 5 | icon, strike, publish receipt |
| `Sources/IronroadServer/DiaryCatalogueSource.swift` | 6 | the current list, swapped atomically |
| `Sources/IronroadServer/ContentStore.swift` | 6 | protocol, errors |
| `Sources/IronroadPersistence/SQLiteContentStore.swift` | 6 | published versions |
| `Sources/IronroadPersistence/SQLiteDiaryStore.swift` | 6 | live judging, strikes, notices |
| `Sources/IronroadServer/WebhookRouter.swift`, `AppAuthenticator.swift`, `ServerConfiguration.swift`, `ServerSettings.swift`, `ServerComposition.swift`, both entrypoints, `Sources/IronroadQA/QACredentials.swift`, `QAEnvironmentFile.swift`, `Sources/ironroad-qa/ResetCommand.swift` | 7 | routes and the publishing key |
| `tools/content/content.py`, `tools/content/test_content.py`, `docs/operations/content.md` | 8 | the operator's tool and guide |

---

### Task 0: Roadmap and spec amendments (strategist, before any dispatch)

- [ ] Amend the spec: the built-in copy is `Sources/IronroadCore/Content/BuiltInContent.swift`, generated
  Swift holding the JSON (not a SwiftPM resource, because the server image ships only its binary);
  `diary_strike` also stores `evidence_summary TEXT NOT NULL` so a struck task can say what it ignores;
  `ironroad-qa reset` adds `CONTENT_PUBLISH_API_KEY` to an existing `qa.env` that lacks it; drop the
  "wording no longer mentions the number" warning (it would fire on "three quarters of your body mass" and
  teach the reader to ignore warnings).
- [ ] Add roadmap node `pl-content-pipeline` (area platform, size M, depends on `it-catalogue`) with a claim
  on this branch; make `it-diaries` and `it-self-serve-catalogue` depend on it; push the roadmap to master;
  republish the live preview (diff the live copy first: other sessions publish it too).
- [ ] Commit the plan and spec amendments: `Plan: content pipeline and live diaries`.

---

### Task 1: Diary ids become names

**Files:**
- Modify: `Sources/IronroadCore/Diaries/DiaryModel.swift` (the `DiaryID` enum at line 7)
- Modify: every `switch` over `DiaryID` and every `DiaryID.allCases` (today: `DiaryCopy.swift`,
  `DiaryRewards.swift`, `DiaryBook.swift`, `DiaryCatalogueTests.swift`, `DiaryBookTests.swift`)
- Test: `Tests/IronroadCoreTests/DiaryIDTests.swift`

**Interfaces:**
- Produces: `public struct DiaryID: RawRepresentable, Codable, Hashable, Sendable, Comparable,
  ExpressibleByStringLiteral, CustomStringConvertible { public let rawValue: String; public init?(rawValue:) }`
  valid when 1–40 characters of `a-z`, `0-9` and `-`, starting with a letter. Encodes and decodes as a bare
  JSON string; decoding an invalid string throws `DecodingError.dataCorrupted`. `init(stringLiteral:)`
  preconditions validity. Temporary statics for the legacy list, removed in Task 4:
  `static let barbell, dumbbell, calisthenics, road, hills, water, mobility` and
  `static let legacyAll: [DiaryID]` in that order.

- [ ] **Step 1: Write the failing test**

```swift
import Foundation
import Testing
@testable import IronroadCore

@Suite("Diary ids")
struct DiaryIDTests {
    @Test("A diary id is a lowercase name that travels as a plain string")
    func roundTrip() throws {
        let id: DiaryID = "strongman"
        #expect(id.rawValue == "strongman")
        #expect(String(data: try APIJSONCoding.encode(id), encoding: .utf8) == "\"strongman\"")
        #expect(try APIJSONCoding.decode(DiaryID.self, from: Data("\"road\"".utf8)) == .road)
    }

    @Test("Ids that could not be typed into a URL or a file safely are refused")
    func refusesBadShapes() {
        for bad in ["", "Road", "road diary", "9road", "road_1", String(repeating: "a", count: 41), "rôad"] {
            #expect(DiaryID(rawValue: bad) == nil, "\(bad)")
        }
        #expect(throws: DecodingError.self) { try APIJSONCoding.decode(DiaryID.self, from: Data("\"Road\"".utf8)) }
    }

    @Test("The seven legacy diaries keep their order until the list moves into the content file")
    func legacyOrder() {
        #expect(DiaryID.legacyAll.map(\.rawValue) == ["barbell", "dumbbell", "calisthenics", "road", "hills", "water", "mobility"])
    }
}
```

- [ ] **Step 2: Run** `--filter DiaryIDTests` and see it fail to compile.
- [ ] **Step 3: Implement.** Replace the enum with the struct. Replace `switch diary { case .barbell: … }` over
  `DiaryID` with the same `case` patterns plus a `default:` (for `DiaryCopy.name/motto` return
  `rawValue.capitalized` / `""`; for `DiaryRewards.cosmetic(for:)` return `ItemID?` and make `items` use
  `compactMap`); replace `DiaryID.allCases` with `DiaryID.legacyAll`.
- [ ] **Step 4:** Run `--filter IronroadCoreTests`, `--filter SQLiteDiaryStoreTests`, `--filter DiaryRouteTests`;
  all pass with non-zero counts.
- [ ] **Step 5: Commit** `Diaries: diary ids become names`.

---

### Task 2: The content document, the checker and the catalogue builder

**Files:**
- Create: `Sources/IronroadCore/Content/ContentDocument.swift`, `ContentProblem.swift`, `DiaryCheckKind.swift`,
  `ContentChecker.swift`, `DiaryCatalogue.swift`
- Rename: `Sources/IronroadCore/Diaries/DiaryCatalogue.swift` → `LegacyDiaryCatalogue.swift`, and the enum
  `DiaryCatalogue` → `LegacyDiaryCatalogue` everywhere (Core, persistence, tests). Swift refuses two files with
  one name in a module, so the rename comes first.
- Test: `Tests/IronroadCoreTests/ContentCheckerTests.swift`, `Tests/IronroadCoreTests/DiaryCatalogueBuildTests.swift`

**Interfaces:**
- Consumes: `DiaryID` (Task 1), `DiaryRequirement`, `DiaryTask`, `DiaryLiftMatcher`, `DiaryOutingKind`,
  `DiaryTier`, `DisplayCopyPolicy.violations(in:context:)`, `ItemCatalog.all`.
- Produces (exact):

```swift
public struct ContentDocument: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public var schemaVersion: Int
    public var diaries: [DiaryRow]
    public var movements: [MovementRow]
    public var tasks: [DiaryTaskRow]
    public var rewards: [DiaryRewardRow]
    public init(schemaVersion: Int = ContentDocument.currentSchemaVersion, diaries: [DiaryRow] = [],
                movements: [MovementRow] = [], tasks: [DiaryTaskRow] = [], rewards: [DiaryRewardRow] = [])
}
public struct DiaryRow: Codable, Sendable, Equatable {
    public var id: String; public var position: Int; public var name: String; public var motto: String; public var icon: String
}
public struct MovementRow: Codable, Sendable, Equatable {
    public var id: String; public var note: String?; public var types: String
    public var anyOf: String?; public var allOf: String?; public var noneOf: String?; public var exactTitles: String?
    public var primaryMuscles: String?; public var excludedPrimaryMuscles: String?; public var anyTitle: Bool
}
public struct DiaryTaskRow: Codable, Sendable, Equatable {
    public var id: String; public var diaryID: String; public var tier: String; public var position: Int
    public var text: String; public var detail: String?; public var checkKind: String
    public var movement: String?; public var movements: String?; public var activities: String?
    public var count: Int?; public var repetitions: Int?; public var bodyMassRatio: Double?; public var kilograms: Double?
    public var metres: Double?; public var seconds: Double?; public var minutes: Double?; public var windowHours: Double?
    public var weeks: Int?
}
public struct DiaryRewardRow: Codable, Sendable, Equatable {
    public var diaryID: String; public var tier: String; public var itemID: String; public var quantity: Int
}
public enum ContentList {
    /// "a | b|c " → ["a", "b", "c"]; nil, "" and "   " → [].
    public static func split(_ cell: String?) -> [String]
}

public struct ContentProblem: Sendable, Equatable, Codable, CustomStringConvertible {
    public let table: String     // "diary", "movement", "diary_task", "diary_reward", "document"
    public let row: String       // the row's id; rewards: "<diary>.<tier>.<item>"
    public let message: String
    public var description: String { "\(table) \(row): \(message)" }   // "document: …" when row is ""
}
public struct ContentCheckFailure: Error, Sendable, Equatable { public let problems: [ContentProblem] }

public enum DiaryTaskColumn: String, CaseIterable, Sendable {
    case movement, movements, activities, count, repetitions, bodyMassRatio = "body_mass_ratio", kilograms,
         metres, seconds, minutes, windowHours = "window_hours", weeks
}
public enum DiaryCheckKind: String, CaseIterable, Sendable {
    case logLift = "log_lift", distinctLifts = "distinct_lifts", repsInOneSet = "reps_in_one_set",
         loadForReps = "load_for_reps", addedLoadForReps = "added_load_for_reps", estimatedMax = "estimated_max",
         estimatedTotal = "estimated_total", hold = "hold", volumeInOneSitting = "volume_in_one_sitting",
         totalVolume = "total_volume", totalReps = "total_reps", logActivity = "log_activity",
         logEachActivity = "log_each_activity", activityDistance = "activity_distance",
         activityPace = "activity_pace", activityDuration = "activity_duration", activityClimb = "activity_climb",
         totalDistance = "total_distance", totalDuration = "total_duration", totalClimb = "total_climb",
         climbWithin = "climb_within", weeksInARow = "weeks_in_a_row"
    /// The columns this kind reads, in the order the spec's table names them.
    public var columns: [DiaryTaskColumn]
}

public enum ContentChecker {
    public static let hevyExerciseTypes: Set<String>   // weight_reps, short_distance_weight, reps_only,
        // bodyweight_reps, bodyweight_weighted, bodyweight_assisted, duration, distance_duration,
        // steps_duration, floors_duration (HevyKit's HevyExerciseType raw values)
    public static let diaryIcons: Set<String>          // barbell, dumbbell, rings, road, hills, water, lotus,
        // star, flame, shield, compass, book
    public static let catalogueItemIDs: Set<String>    // ItemCatalog.all ids
    public static func problems(in document: ContentDocument,
                                knownItemIDs: Set<String> = catalogueItemIDs) -> [ContentProblem]
    public static func warnings(in document: ContentDocument) -> [ContentProblem]
    public static func libraryProblems(in document: ContentDocument, library: [HevyLibraryTemplate]) -> [ContentProblem]
    public static func matchingTitles(of movement: MovementRow, in library: [HevyLibraryTemplate]) -> [String]
}
public struct HevyLibraryTemplate: Sendable, Equatable {
    public let title: String; public let type: String?; public let primaryMuscleGroup: String?; public let isCustom: Bool
    public init(title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool)
}

public struct DiaryDefinition: Sendable, Equatable, Identifiable {
    public let id: DiaryID; public let name: String; public let motto: String; public let icon: String
}
public struct DiaryRewardLine: Sendable, Equatable { public let itemID: ItemID; public let quantity: Int }
public struct DiaryCatalogue: Sendable, Equatable {
    public let document: ContentDocument
    public let diaries: [DiaryDefinition]            // by position, then id
    public let tasks: [DiaryTask]                    // by diary position, tier, position, id
    public let movements: [String: DiaryLiftMatcher]
    public init(document: ContentDocument, knownItemIDs: Set<String> = ContentChecker.catalogueItemIDs) throws(ContentCheckFailure)
    public func tasks(in diary: DiaryID, tier: DiaryTier) -> [DiaryTask]
    public func task(_ id: String) -> DiaryTask?
    public func definition(_ diary: DiaryID) -> DiaryDefinition?
    public func rewards(diary: DiaryID, tier: DiaryTier) -> [DiaryRewardLine]
}
```

Row → requirement (`DiaryCheckKind.requirement(for:movements:) -> DiaryRequirement`, used by the
catalogue after the checker passes): `log_lift` → `.logLift(m)`; `distinct_lifts` → `.distinctLifts(m,
count:)`; `reps_in_one_set` → `.repetitionsInSet(m, repetitions: Double(reps))`; `load_for_reps` →
`.loadForRepetitions(m, bodyMassRatio:, repetitions:)`; `added_load_for_reps` →
`.addedLoadForRepetitions(…)`; `estimated_max` → `.estimatedMax(m, bodyMassRatio:)`; `estimated_total` →
`.estimatedTotal(ms, bodyMassRatio:)`; `hold` → `.holdSeconds(m, seconds:)`; `volume_in_one_sitting` →
`.volumeInSitting(m, kilograms:)`; `total_volume` → `.lifetimeVolume(m, kilograms:)`; `total_reps` →
`.lifetimeRepetitions(m, repetitions:)`; `log_activity` → `.logOuting(Set(kinds))`; `log_each_activity` →
`.logEachOuting(kinds.map { [$0] })`; `activity_distance` → `.outingDistance(Set(kinds), metres:)`;
`activity_pace` → `.outingPace(Set(kinds), metres:, seconds: minutes × 60)`; `activity_duration` →
`.outingDuration(Set(kinds), seconds: minutes × 60)`; `activity_climb` → `.outingAscent(Set(kinds),
metres:)`; `total_distance` → `.totalDistance(…, metres:)`; `total_duration` → `.totalDuration(…, seconds:
minutes × 60)`; `total_climb` → `.totalAscent(…, metres:)`; `climb_within` → `.ascentWithin(…, metres:,
windowSeconds: hours × 3600)`; `weeks_in_a_row` → `.weeksInARow(…, weeks:, minimumSecondsPerWeek: minutes ×
60)`. A movement row becomes `DiaryLiftMatcher(id:, anyOf: split(anyOf), allOf:, noneOf:, exactTitles:,
anyTitle:, types: Set(split(types)), primaryMuscleGroups: split(primaryMuscles) empty ? nil : Set(…),
excludedPrimaryMuscleGroups: Set(split(excludedPrimaryMuscles)))`.

The checker's messages (exact text; `<…>` is filled in):

| Rule | Message |
|---|---|
| schema | `document: schema version <n> is not supported` |
| diary id | `diary <id>: the id must be lowercase letters, digits and hyphens, starting with a letter, at most 40 characters` |
| task id | `diary_task <id>: the id must be "<diary>.<tier>.<name>" in lowercase letters, digits and hyphens` |
| movement id | `movement <id>: the id must be lowercase letters, digits and hyphens, starting with a letter` |
| duplicate | `<table> <id>: the id is used more than once` |
| id vs row | `diary_task <id>: the id says diary "<x>" but diary_id is "<y>"` / `… the id says tier "<x>" but tier is "<y>"` |
| tier | `diary_task <id>: tier "<t>" must be easy, medium, hard or elite` (rewards likewise) |
| references | `diary_task <id>: diary_id "<y>" is not a diary` · `diary_task <id>: movement "<m>" is not a movement` · `diary_reward <r>: diary_id "<y>" is not a diary` |
| kind | `diary_task <id>: check_kind "<k>" is not a kind of check` |
| activity | `diary_task <id>: activity "<a>" is not an activity kind` |
| Hevy type | `movement <id>: type "<t>" is not a Hevy exercise type` · `movement <id>: types is empty` |
| missing | `diary_task <id>: <kind> needs <column>` |
| extra | `diary_task <id>: <kind> does not use <column>` |
| numbers | `diary_task <id>: <column> must be a positive number` · `diary_task <id>: distinct_lifts needs a count of at least 2` · `diary_task <id>: <kind> needs at least 2 <column>` |
| text | `diary_task <id>: text is empty` · `diary <id>: name is empty` |
| wording | `diary_task <id>: the text uses "<words>", which the app's wording rules do not allow` (detail: `the detail uses …`; diary: `the name uses …`, `the motto uses …`; words from `DisplayCopyPolicy.violations`, joined with ", ") |
| icon | `diary <id>: the icon must be lowercase letters, digits and hyphens` |
| rewards | `diary_reward <r>: item "<i>" is not in the item catalogue` · `diary_reward <r>: the <tier> tier of <diary> has no tasks` · `diary_reward <r>: quantity must be at least 1` |
| empty diary | `diary <id>: the diary has no tasks` |
| library (local) | `movement <id>: matches no Hevy exercise in the captured library` |
| warning | `diary <id>: icon "<i>" is not in the app's icon set, so the phone will show a book` |

- [ ] **Step 1: Write the failing tests.** `ContentCheckerTests`: one `@Test` per table row above, each
  building the smallest document that trips exactly that rule (start from a valid one-diary, one-movement,
  one-task, one-reward document made by a private helper and change one field), asserting
  `problems.map(\.description) == [expected]`; plus: a valid document has no problems; a missing column and an
  extra column on one row give two problems in column order; a built-in-looking task text with "session"
  fails with `the text uses "session"`; warnings list the unknown icon only. `DiaryCatalogueBuildTests`: one
  table-driven test over all 22 kinds (row in, expected `DiaryRequirement` out, including the unit
  conversions 25 minutes → 1,500 s and 24 hours → 86,400 s); ordering by diary position, tier and position;
  `init(document:)` throws `ContentCheckFailure` carrying every problem; `rewards(diary:tier:)` returns
  lines in row order.
- [ ] **Step 2: Run** `--filter ContentCheckerTests` and `--filter DiaryCatalogueBuildTests`; they fail to compile.
- [ ] **Step 3: Implement** the files above, the rename, and `DiaryCheckKind.columns` from the spec's table.
- [ ] **Step 4:** Both suites pass; then `--filter IronroadCoreTests` passes.
- [ ] **Step 5: Commit** `Content: the document, the checker and the catalogue builder`.

---

### Task 3: The content file, the `ironroad-content` tool, and today's list moved into it

**Files:**
- Modify: `Package.swift`: add
  `.target(name: "IronroadContent", dependencies: ["IronroadCore", .product(name: "GRDB", package: "GRDB.swift")])`,
  `.executableTarget(name: "ironroad-content", dependencies: ["IronroadContent"])`,
  `.testTarget(name: "IronroadContentTests", dependencies: ["IronroadContent", "IronroadCore"])`
- Create: `Sources/IronroadContent/ContentFile.swift`, `BuiltInContentExport.swift`, `LegacyConversion.swift`,
  `Sources/ironroad-content/main.swift`
- Create (generated by the tool, committed): `content/ironroad-content.sqlite`,
  `Sources/IronroadCore/Content/BuiltInContent.swift`
- Modify: `Sources/IronroadCore/Content/DiaryCatalogue.swift` (add `builtIn`)
- Test: `Tests/IronroadContentTests/ContentFileTests.swift`, `LegacyConversionTests.swift`, `BuiltInContentTests.swift`

**Interfaces:**
- Consumes: Task 2's types; `LegacyDiaryCatalogue.tasks`, `DiaryCopy.name/motto`, `DiaryRewards.items`, the
  `DiaryMovements` statics (all still present).
- Produces:

```swift
public enum ContentFile {
    public static let defaultPath = "content/ironroad-content.sqlite"
    public static func create(at url: URL) throws            // the spec's four tables, PRAGMA user_version = 1
    public static func read(at url: URL) throws -> ContentReadResult
    public static func write(_ document: ContentDocument, to url: URL) throws   // replaces every row in one transaction
}
public struct ContentReadResult: Sendable { public let document: ContentDocument; public let problems: [ContentProblem] }
public enum BuiltInContentExport {
    public static let path = "Sources/IronroadCore/Content/BuiltInContent.swift"
    public static func swiftSource(for document: ContentDocument) throws -> String
    public static func document(fromSwiftSource source: String) throws -> ContentDocument
}
// IronroadCore:
enum BuiltInContent { static let json: String }            // generated
extension DiaryCatalogue { public static let builtIn: DiaryCatalogue }   // from BuiltInContent.json; a failure is a preconditionFailure naming the first problem
```

The SQLite schema is the spec's section 1 verbatim (tables `diary`, `movement`, `diary_task`, `diary_reward`).
Reading maps snake_case columns to the rows; it trims text, reads `''` and whitespace-only cells as NULL, reads
an INTEGER column holding a whole REAL (`5.0`) as `5`, and turns anything else unreadable into a problem:
`diary_task <id>: <column> must be a number, not "<text>"` or `… must be a whole number, not "<n>"`.

`BuiltInContent.swift` looks exactly like this (the JSON is `JSONEncoder` with `[.prettyPrinted, .sortedKeys,
.withoutEscapingSlashes]`; the raw-string delimiter is `##"""`):

```swift
// Generated from content/ironroad-content.sqlite by the content check
// (python3 tools/content/content.py check). Do not edit by hand.
enum BuiltInContent {
    static let json = ##"""
    { …pretty JSON… }
    """##
}
```

`ironroad-content` commands (run from the repository root):
- `check [--file <path>] [--movements]`: read the file; run `ContentChecker.problems`, the library check against
  `qa/fixtures/exercise-templates.json`, and warnings; on problems print each on its own line and exit 1; else
  write `BuiltInContent.swift` when its document differs, and print `Checked content/ironroad-content.sqlite: 7
  diaries, 125 tasks, 24 movements, 35 rewards.` then `Since the last check: 2 tasks added (<ids>), 1 changed
  (<ids>), 0 removed.` (or `No changes since the last check.`), then any warnings; `--movements` also prints
  each movement's matching titles.
- `export-json [--file <path>]`: check (exit 1 on problems), then print the document as compact
  `APIJSONCoding` JSON to standard output.
- `convert-legacy [--file <path>]` (temporary, deleted in Task 4): build the document from the legacy list and
  write the file. Diaries get positions 1–7 in legacy order, the current names and mottoes, and icons
  barbell→`barbell`, dumbbell→`dumbbell`, calisthenics→`rings`, road→`road`, hills→`hills`,
  water→`water`, mobility→`lotus`. Each distinct matcher becomes a movement row with its id; its exact
  titles are written in the Hevy library's own capitals (look each lowercased title up in the fixture).
  Tasks keep ids, text, detail and order; requirements invert the Task 2 mapping (seconds ÷ 60 → minutes,
  window seconds ÷ 3600 → hours; kinds listed in `DiaryOutingKind.allCases` order; `log_each_activity` keeps
  group order). Rewards: one row per `DiaryRewards.items` entry, quantity 1.

- [ ] **Step 1: Write the failing tests.** `ContentFileTests`: write then read gives back an equal document;
  `dataGripQuirks` (Review Focus 2): a row with `detail = ''`, `movement = '  bench  '`, `metres = '5 km'`,
  `count = 2.0` and `weeks = 2.5` reads as detail nil, movement "bench", count 2, and exactly two problems
  (`metres must be a number, not "5 km"`, `weeks must be a whole number, not "2.5"`); `create` sets
  `user_version` 1. `LegacyConversionTests`: `DiaryCatalogue(document: LegacyConversion.document())` has tasks
  equal to `LegacyDiaryCatalogue.tasks` (id, diary, tier, text, detail, requirement), names and mottoes equal
  to `DiaryCopy`, and rewards equal to `DiaryRewards.items`, for every diary and tier. `BuiltInContentTests`:
  `swiftSource(for:)` then `document(fromSwiftSource:)` round-trips; the committed
  `content/ironroad-content.sqlite` read equals the document in the committed `BuiltInContent.swift` (failure
  message: "content/ironroad-content.sqlite and BuiltInContent.swift differ: run the content check"); the
  built-in document has no problems and no library problems.
- [ ] **Step 2: Run** `--filter IronroadContentTests`; it fails to compile.
- [ ] **Step 3: Implement** the library, the executable and `DiaryCatalogue.builtIn`.
- [ ] **Step 4: Produce the artefacts** from the repository root:
  `DEVELOPER_DIR=… swift run --scratch-path "<spm-xcode-2>" ironroad-content convert-legacy`, then
  `… ironroad-content check`; confirm the printed summary reads 7 diaries and 125 tasks.
- [ ] **Step 5:** `--filter IronroadContentTests` and `--filter IronroadCoreTests` pass.
- [ ] **Step 6: Commit** `Content: the DataGrip file, the check tool and today's list moved into it`
  (including `content/ironroad-content.sqlite` and `BuiltInContent.swift`).

---

### Task 4: The diaries run from the content file; the Swift list goes

**Files:**
- Delete: `Sources/IronroadCore/Diaries/LegacyDiaryCatalogue.swift`, `DiaryRewards.swift`,
  `Sources/IronroadContent/LegacyConversion.swift`, `Tests/IronroadContentTests/LegacyConversionTests.swift`,
  the `convert-legacy` command, the `DiaryID` statics and `legacyAll`
- Move: `DiaryLiftMatcher` out of `DiaryMovements.swift` into `Sources/IronroadCore/Diaries/DiaryLiftMatcher.swift`;
  delete `DiaryMovements.swift`
- Modify: `DiaryJudge.swift` (default `tasks: DiaryCatalogue.builtIn.tasks`), `DiaryCopy.swift`, `DiaryBook.swift`,
  `DiarySamples.swift`, `DisplayCopyRegistry.swift`, `SQLiteDiaryStore.swift` (use `DiaryCatalogue.builtIn`
  until Task 6), `docs/product/2026-09-22-diaries.md`
- Tests: rewrite `DiaryCatalogueTests.swift` → `BuiltInCatalogueTests.swift`; rewrite `DiaryMovementsTests.swift`
  → `DiaryLiftMatcherTests.swift`; update `DiaryJudgeLiftTests`, `DiaryJudgeOutingTests`, `DiaryBookTests`,
  `DiaryOutingsTests`, `DisplayCopyRegistryTests`, `SQLiteDiaryStoreTests`, `DiaryRouteTests`

**Interfaces:**
- `DiaryCopy.title(_ definition: DiaryDefinition) -> String` ("Road Diary"); `taskNotice(_ definition:, _ tier:)`,
  `tierNotice(_ definition:, _ tier:)`; tier names, `collapsedNotice`, `noticeLines` and the chrome stay.
  `noticeStrings()` and `recordStrings()` read `DiaryCatalogue.builtIn`.
- Test helper `Tests/IronroadCoreTests/DiaryTestCatalogue.swift`: hand-made matchers and tasks for judge tests
  (`TestMovements.bench` etc. as literal `DiaryLiftMatcher` values copied from today's statics), so judge tests
  never read the content file.

- [ ] **Step 1: Write the tests first.** `BuiltInCatalogueTests`: `DiaryCatalogue.builtIn` exists, passes
  `ContentChecker.problems` and has no library problems (the only tests that read the real list).
  `DiaryLiftMatcherTests`: the matcher's own rules with hand-made matchers (exact titles, `anyOf`/`allOf`/`noneOf`,
  types, primary and excluded muscles, `anyTitle`, custom never matches). Replace every `DiaryMovements.x`
  and every catalogue task id in judge tests with the helper's literals or hand-built `DiaryTask`s.
- [ ] **Step 2:** Run `--filter IronroadCoreTests`; it fails to compile until Step 3.
- [ ] **Step 3: Implement** the deletions, the move and the call-site changes. In the product record, delete
  the per-diary task tables and write under each diary heading: "The tasks live in
  `content/ironroad-content.sqlite` (see `docs/operations/content.md`)."
- [ ] **Step 4:** `--filter IronroadCoreTests`, `--filter IronroadContentTests`, `--filter IronroadPersistenceTests`,
  `--filter IronroadServerTests` pass.
- [ ] **Step 5: Commit** `Diaries: run from the content file; the Swift list goes`.

---

### Task 5: Live judging, strikes and notices in the rules

**Files:**
- Modify: `Sources/IronroadCore/Diaries/DiaryJudge.swift`, `DiaryBook.swift`, `DiaryPayloads.swift`, `DiarySamples.swift`
- Test: `Tests/IronroadCoreTests/DiaryStrikeTests.swift`; rewrite `DiaryBookTests.swift`

**Interfaces:**
- `DiaryJudge.evaluate(_ evidence: DiaryEvidence, tasks: [DiaryTask] = DiaryCatalogue.builtIn.tasks,
  strikes: [String: Set<String>] = [:], rules: DiaryRules = .default) -> [DiaryStanding]`. `strikes` maps a task
  id to the evidence refs it ignores. For a struck task the judge builds a context that drops: sets whose
  `workoutID` is struck; raw outings whose `id` is struck; groups (built from all raw outings) with any member
  whose `id` is struck. Contexts are cached per distinct ref set.
- Payloads: `DiaryPayload` gains `icon: String` (id becomes `DiaryID`, the struct); `DiaryTaskPayload` gains
  `strike: DiaryStrikePayload?`; `public struct DiaryStrikePayload: Codable, Sendable, Equatable { public let
  evidence: String; public let struckAt: Date }`; `public struct ContentPublishReceipt: Codable, Sendable,
  Equatable { version: Int; diaries: Int; tasks: Int; added: [String]; changed: [String]; removed: [String] }`.
- Book:

```swift
public enum DiaryBook {
    public struct Strike: Sendable, Equatable { taskID, evidenceRef, evidenceSummary: String; struckAt: Date }
    public struct NoticeState: Sendable, Equatable { taskID, evidenceRef: String; noticedAt: Date; seenAt: Date? }
    public struct StoredClaim: Sendable, Equatable { diary: DiaryID; tier: DiaryTier; claimedAt: Date }
    /// The states to upsert: every ticked task whose evidence differs from the announced one (or has none),
    /// announced now and unseen. Unticked tasks are left as they are.
    public static func noticeUpdates(standings: [DiaryStanding], states: [NoticeState], at date: Date) -> [NoticeState]
    public static func payload(catalogue: DiaryCatalogue, catalogueVersion: Int, standings: [DiaryStanding],
                               strikes: [Strike], noticeStates: [NoticeState], claims: [StoredClaim],
                               evidenceSince: Date?) -> DiariesPayload
    public static func tierIsComplete(_ diary: DiaryID, _ tier: DiaryTier, standings: [DiaryStanding],
                                      catalogue: DiaryCatalogue) -> Bool
    public static func strikeMap(_ strikes: [Strike]) -> [String: Set<String>]
}
```

A notice is pending for a task that is ticked now, whose state's `evidenceRef` equals the tick's and whose
`seenAt` is nil; notices are ordered by completion date, then catalogue order; the tier message rides on the
notice of the tier's latest completion while the tier is complete. A task shows `strike` (its latest strike)
only while it is not ticked. Rows for task ids the catalogue lacks are ignored.

- [ ] **Step 1: Write the failing tests** (hand-built tasks only). `DiaryStrikeTests`: a lift task ticked by
  workout A, struck on A, unticks; a later workout B re-ticks it dated to B; a single-outing task struck on
  its outing unticks; a `totalDistance` task struck on its crossing group drops that group's distance and
  unticks until more activity; a streak struck on its completing group unticks; striking task X on workout A
  leaves task Y ticked by A. `DiaryBookTests`: new evidence → one `noticeUpdates` entry; the same evidence again
  → none; acknowledged (seenAt set) → no notice; a task unticked then re-ticked by new evidence → a new
  notice; tier message on the latest completion; a claim stays claimed (not claimable) after a task unticks;
  `strike` shows only while unticked; orphan strike, notice and claim rows are ignored; the review sample
  (from `DiaryCatalogue.builtIn`) shows a claimable tier, a claimed tier, progress, a struck task and three notices.
- [ ] **Step 2:** Run the two suites; they fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4:** `--filter IronroadCoreTests` passes.
- [ ] **Step 5: Commit** `Diaries: ticks follow the history; strikes and notices`.

---

### Task 6: Server storage for live diaries and published lists

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteDiaryStore.swift` (`migrateDiaries` and the store),
  `Sources/IronroadPersistence/SQLiteStoreSet.swift`, `Sources/IronroadServer/DiaryStore.swift`,
  `Sources/IronroadServer/ServerStores.swift`
- Create: `Sources/IronroadServer/DiaryCatalogueSource.swift`, `Sources/IronroadServer/ContentStore.swift`,
  `Sources/IronroadPersistence/SQLiteContentStore.swift`
- Test: rewrite `Tests/IronroadPersistenceTests/SQLiteDiaryStoreTests.swift`; create `SQLiteContentStoreTests.swift`

**Interfaces:**

```swift
// IronroadServer
public final class DiaryCatalogueSource: @unchecked Sendable {   // NSLock-protected, like DisplayCopyRegistry
    public struct Snapshot: Sendable { public let version: Int; public let catalogue: DiaryCatalogue }
    public init(version: Int, catalogue: DiaryCatalogue)
    public var current: Snapshot { get }                          // one locked read: never a mixture
    public func replace(with snapshot: Snapshot)
}
public enum ContentStoreError: Error, Sendable, Equatable { case invalid([ContentProblem]) }
public protocol ContentStore: Sendable {
    func publish(_ document: ContentDocument, at date: Date) async throws -> ContentPublishReceipt
}
// DiaryStore gains:
func strike(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload
func restore(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload
// DiaryStoreError gains: case taskNotDone, taskNotStruck
```

Migration `v43-diaries` becomes (same id, rewritten in place):

```sql
CREATE TABLE diary_outing (… unchanged …);
CREATE TABLE diary_reward_claim (… unchanged …);
CREATE TABLE diary_strike (
    user_id TEXT NOT NULL, task_id TEXT NOT NULL, evidence_ref TEXT NOT NULL,
    evidence_summary TEXT NOT NULL, struck_at REAL NOT NULL,
    PRIMARY KEY (user_id, task_id, evidence_ref));
CREATE TABLE diary_notice (
    user_id TEXT NOT NULL, task_id TEXT NOT NULL, evidence_ref TEXT NOT NULL,
    linked_refs TEXT NOT NULL,  -- JSON array: every recording of the announced activity (ruled 23 Sept)
    noticed_at REAL NOT NULL, seen_at REAL,
    PRIMARY KEY (user_id, task_id));
CREATE TABLE content_version (
    version INTEGER PRIMARY KEY, published_at REAL NOT NULL, sha256 TEXT NOT NULL, body_json TEXT NOT NULL);
```

Behaviour:
- `SQLiteStoreSet` builds one `DiaryCatalogueSource` from the latest `content_version` row (decoded and
  rebuilt with `DiaryCatalogue(document:)`) or `(0, .builtIn)`, and passes it to both stores; `ServerStores`
  gains `content: (any ContentStore)?`.
- Every diary method takes `source.current` once and uses it throughout.
- `diaries`/`recordOutings`/`claimReward`/`strike`/`restore` run in one write transaction: read evidence
  (unchanged), strikes, notice states and claims; judge with `strikeMap`; upsert `noticeUpdates`; build the
  payload from the updated states. `recordOutings.newlyCompleted` = task ids of the states announced by that
  call (`noticedAt` equal to the call's date; a re-point keeps its earlier date), in catalogue order.
- `acknowledge`: `UPDATE diary_notice SET seen_at = ? WHERE user_id = ? AND seen_at IS NULL AND task_id IN (…)`.
- `claimReward`: tier complete under the current strikes, else `.tierIncomplete`; items from
  `catalogue.rewards(diary:tier:)`, each `bagAdjust` by its quantity; duplicate claims as today.
- `strike`: unknown task → `.notFound`; not ticked → `.taskNotDone`; else insert one row per id in
  `completion.linkedRefs`, each `(task, id, completion.summary, date)`. `restore`: unknown → `.notFound`; no
  strike → `.taskNotStruck`; else delete every row of the task's latest `struck_at`. After either, the task's
  resulting tick, if any, is recorded as announced and seen, so a person's own swipe raises no notice
  (rulings of 23 September; see the ledger).
- `SQLiteContentStore.publish`: `DiaryCatalogue(document:)` or throw `.invalid(problems)`; `sha256` =
  `SHA256.hexDigest` of `APIJSONCoding.encode(document)`; identical to the latest → receipt with the latest
  version and empty lists, nothing stored; else insert `version = latest + 1` and `source.replace` after the
  transaction commits; `added`/`changed`/`removed` compare task rows by id with the previous document.
- Amendments ruled on 23 September while building (the ledger has the reasons): a claim for a diary or tier
  with no tasks in the current list answers `.notFound`, checked after the stored-claim lookup; a claim pays
  each reward line's quantity and stores it in `items_json`; if the latest published list no longer builds,
  boot serves `(0, .builtIn)` and both entrypoints log the failed version and its problems at error level
  (never a boot refusal), with a test; the content store is built whether or not diaries are enabled;
  `DiaryRouteTests`' stub gains minimal `strike`/`restore` so the package builds; the store tests use
  hand-built catalogues only; `DiaryBook+PermanentCompletions.swift` is deleted with the old store.

- [ ] **Step 1: Write the failing tests.** `SQLiteDiaryStoreTests` keeps every existing case whose meaning
  survives (outings, claims, body mass, isolation, pauses, limits) and adds: `deletedWorkoutUnticks` (soft-delete
  the ticking workout → the next read shows the task unticked); strike → unticked and `strike` present;
  restore → ticked again; `strikeOnVanishedEvidenceIsHarmless` (Review Focus 5: strike, delete that workout,
  a second workout re-ticks, restore still removes the strike); strike on an unticked task → `.taskNotDone`;
  restore without a strike → `.taskNotStruck`; unknown task → `.notFound`; notices announce once and again only
  for new evidence; `retiredTaskLeavesOrphansHarmless` (Review Focus 1: strike, notice and claim rows for a
  task and tier that a published list deletes are ignored, the claim stays in the claims, nothing crashes);
  `claimSurvivesUntick`. `SQLiteContentStoreTests`: a valid publish → version 1, the source switches and a
  diary read shows the new task; an invalid publish → `.invalid` with the checker's problems and nothing stored;
  an identical publish → same version, empty lists; added/changed/removed; `restartKeepsThePublishedList`
  (Review Focus 4: a new `SQLiteStoreSet` on the same database starts at the published version);
  `readDuringPublishSeesOneWholeList` (Review Focus 3: concurrent reads while publishing only ever see
  catalogue version 0 or 1 whole — assert each payload's task ids equal one of the two lists).
- [ ] **Step 2:** Run `--filter SQLiteDiaryStoreTests` and `--filter SQLiteContentStoreTests`; they fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4:** Both suites, `--filter IronroadPersistenceTests` and `--filter MigrationLedgerTests` pass.
- [ ] **Step 5: Commit** `Diaries server: live ticks, strikes, notices and published lists`.

---

### Task 7: Routes, the publishing key and the test server's key

**Files:**
- Modify: `Sources/IronroadServer/AppAuthenticator.swift` (`case contentPublish`; init gains
  `contentPublishAPIKey: String? = nil`), `ServerConfiguration.swift` (optional `CONTENT_PUBLISH_API_KEY`
  validated like the others and included in the distinct-credentials check), `ServerSettings.swift`,
  `ServerComposition.swift`, `WebhookRouter.swift`, `Sources/ironroad-server/Entrypoint.swift`,
  `Sources/ironroad-qa-server/Entrypoint.swift`, `Sources/IronroadQA/QAServerConfiguration.swift`,
  `QACredentials.swift` (generate the key), `QAEnvironmentFile.swift` (known keys),
  `Sources/ironroad-qa/ResetCommand.swift` (add the key to an existing `qa.env` that lacks it and print
  `Added CONTENT_PUBLISH_API_KEY to qa.env.`), `README.md` (environment table row)
- Test: `Tests/IronroadServerTests/DiaryRouteTests.swift` (additions), `ContentRouteTests.swift` (new),
  `ServerConfigurationTests.swift`, `Tests/IronroadQATests/QAServerConfigurationTests.swift`, the QA credentials
  and reset tests

**Routes** (inside `WebhookRouter.build`, reusing its helpers):
- `POST /diaries/tasks/:taskID/strike` and `/restore`: app-write key; body empty or `{}` up to 64 bytes; 200 with
  the book; 404 `diary_task_not_found`; 409 `diary_task_not_done` / `diary_task_not_struck`; 503
  `diaries_unavailable`; 401 on the wrong scope.
- `POST /content`: content-publish key; body up to 1 MiB, decoded with `decodeFightJSON(ContentDocument.self,
  from:, keys: ["schemaVersion", "diaries", "movements", "tasks", "rewards"])`; 200 with `ContentPublishReceipt`;
  400 `content_invalid` with the problems:
  `{"error": {"code": "content_invalid", "message": "The content has problems.", "problems": ["diary_task x: …"]}}`;
  400 `invalid_request` for a body that is not a content document; 401 on the wrong scope; 413; 503
  `content_publishing_unavailable` when no publishing key is configured or no content store is wired.

- [x] **Step 1: Write the failing tests:** each status above; the read, app-write and notification keys all get
  401 on `/content`; the publishing key gets 401 on the diary write routes; configuration accepts no key, refuses
  a short one or one equal to another key; the QA configuration passes the key through; `QACredentials`
  generates a distinct key; reset adds a missing key and leaves an existing one untouched.
- [x] **Step 2:** Run the suites; they fail.
- [x] **Step 3: Implement.**
- [x] **Step 4:** From the repository root run the full suite once:
  `DEVELOPER_DIR=… ./scripts/test.sh --scratch-path "<spm-xcode-2>"`; record the count. (2,660 tests, 306
  suites, all green.)
- [x] **Step 5: Commit** `Diaries server: strike, restore and publish routes; the publishing key`.

---

### Task 8: The operator's tool and guide

**Files:**
- Create: `tools/content/content.py`, `tools/content/test_content.py`, `docs/operations/content.md`
- Modify: `docs/superpowers/plans/2026-09-22-diaries.md` (Tasks 9–11 note that the phone now receives diary ids
  as names, an `icon` per diary and a `strike` per task, and gains strike and restore calls)

`content.py` (Python 3 standard library only; `subprocess`, `argparse`, `getpass`, `urllib.request`, `ssl`, `json`):
- `check [--movements]`: print the command, then run `swift run --scratch-path <scratch> ironroad-content check`
  from the repository root, with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` when that
  directory exists; pass its output and exit code through. `<scratch>` is `$IRONROAD_CONTENT_SCRATCH`, else
  `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/content-tool` when
  `/Volumes/2TB SSD_Storage/MacOffload` exists, else `<repo>/.build/content-tool`; print which.
- `publish`: run `check` (stop on failure); ask `Publish to (1) the test server or (2) the live server?`; confirm
  the address with `input()` defaulting to `https://localhost:8443` or `https://ironroad.fly.dev`; read
  `CONTENT_PUBLISH_API_KEY` from the environment or ask with `getpass`; for the live server require typing
  `PUBLISH`; run `ironroad-content export-json`; `POST` it to `<address>/content` with the raw key as the
  `Authorization` header (for the test server trust `qa/certs/localhost.crt`); print the receipt
  ("Published version 3: 2 tasks added …") or the problems, and remind: "After a first publish, deploying a
  build does not change the live list; publish again to change it."
- Never take a URL or a key as a command-line argument.

`test_content.py` (`unittest`, standard library): scratch-path choice for each of the three cases; `publish`
stops when `check` fails; the live path refuses without `PUBLISH`; the request carries the key and the JSON
body (patch `subprocess.run`, `input`, `getpass.getpass` and `urllib.request.urlopen`).

`docs/operations/content.md`: for Ollie, in prose — opening the file in DataGrip, the four tables with one
worked example row per kind of check (the spec's table), `check`, commit, `publish`, rollback by publishing an
older copy from git, what needs code (a new kind of check or activity; a new icon picture), and creating
`CONTENT_PUBLISH_API_KEY` on Fly (`fly secrets set` is Ollie's to run).

- [ ] **Step 1:** Write `test_content.py`; run `python3 -m unittest tools/content/test_content.py`; it fails.
- [ ] **Step 2:** Write `content.py`; the tests pass; run `python3 tools/content/content.py check` once for real
  and paste its output into the report.
- [ ] **Step 3:** Write the guide and the plan note.
- [ ] **Step 4: Commit** `Content: the check-and-publish tool and its guide`.

---

### Task 9: Acceptance on the QA server (strategist)

- [x] Build `ironroad-qa-server` and `ironroad-qa`; start the server on a free port with a fresh SSD data
  directory and a hand-written `qa.env` including `CONTENT_PUBLISH_API_KEY` (do not run `reset` while another
  session has a Simulator booted).
- [x] Replay `full-body-a`; `GET /diaries` matches the earlier run (one dumbbell tick).
- [x] In a scratch copy of the content file add a task ("Log a goblet squat.", `log_lift`, a new `goblet-squat`
  movement), point `ironroad-content` at it, and publish it to the QA server with `content.py publish`: the
  receipt names the task as added and the next read shows it ticked by the replayed workout, with a notice.
  (Published via `ironroad-content export-json` + a direct `POST /content`, equivalent to what `content.py
  publish` sends over the wire, since `content.py` and `ironroad-content check` both hardcode the real,
  committed content file and would have rewritten `BuiltInContent.swift` from scratch-only data — see the
  design review record.)
- [x] Strike the dumbbell bench tick, read (struck, not ticked), restore, read (ticked); delete the workout
  through `ironroad-qa revise … --delete`, read (unticked, strike gone from view). (`revise` against the
  fixture name was a confirmed no-op — `send` mints a fresh workout id every replay, so the fixture's own
  id never matches; deleted via the same `POST /dev/projection/revision` route `revise` calls, using the
  actual id `send` produced. See the design review record.)
- [x] Restart the server: the published list is still served.
- [x] Record everything in `design/reviews/2026-09-22-diaries/README.md`; commit `Diaries: QA acceptance of
  published lists, strikes and live unticking`.
