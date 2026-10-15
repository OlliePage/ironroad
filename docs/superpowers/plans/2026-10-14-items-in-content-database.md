# Items in the content database, and the first Armoury weapons Implementation Plan

> **Status 14 Oct 2026:** built and reviewed task by task. `seed-items` (Task 2) was a one-off and has since been deleted; gear rolls use one stream per item (ruling R6) rather than following the clue-scroll roll; wearing bag weapons from the app follows in `it-wear-armour`.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Every game item becomes a row Ollie edits in DataGrip in `content/ironroad-content.sqlite`, compiled into the game; the four rule-free Armoury weapons then drop from workouts with their own saved rolls, and gear is worn by best-ever level.

**Architecture:** The content file gains `item`, `item_move` and `gear_drop` tables. `ironroad-content check` compiles them into `BuiltInContent.swift` beside the diaries, and `ItemCatalog.all` / the new `GearDropTable.builtIn` decode from it. Gear rolls are drawn after every existing roll and saved per item id in a new server table, so no past workout's loot moves.

**Tech Stack:** Swift 6.4 (SwiftPM `IronroadCore`, `IronroadContent`, `ironroad-content`, `IronroadPersistence` on GRDB, `IronroadServer`), Swift Testing, Python 3 stdlib (`tools/content/content.py`), Xcode 27 app targets.

**Spec:** `docs/superpowers/specs/2026-10-14-items-in-content-database-design.md` (read it first). Background brief: `docs/superpowers/specs/2026-10-05-it-catalogue-drops-and-art.md`.

## Global Constraints

- Work only in `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/it-catalogue-drops-and-art`; `cd` there in every shell command. Branch `claude/it-catalogue-drops-and-art`; roadmap node `it-catalogue-drops-and-art` is claimed.
- SwiftPM scratch: `swift test --scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/it-catalogue-drops-and-art/swiftpm --cache-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/swiftpm`. Never the default `.build`.
- Item values come verbatim from `design/items/approved/armoury-v1/balance-draft/catalogue.json` (approved as starting values 14 Oct 2026). Never invent a number.
- Odds: Stack-Pin Dirk 150, Plate Flail 400, Braemar Hammer 1000, Fellrunner's Spear 4000 (`one_in` per full-size workout of 1,250 base XP).
- Never change `SessionDropTable.default`, its nine saved rolls, or the order of any existing `dropRoll()` call.
- No accessibility code (labels, hints, Dynamic Type); keep `.accessibilityIdentifier` only.
- Comments explain why, never what. Match surrounding style. UK English in player-visible text.
- Commit after each task with the git identity already configured (Milo Garth); end messages with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. A workout recorded before this change, with unopened loot, is replayed (Hevy edit or rescore): its loot must be byte-for-byte what it was. Test owned by Task 8.
2. Ollie lowers `one_in` for the Dirk after a workout dropped nothing: replaying that old workout must not suddenly award a Dirk. Task 8.
3. Ollie deletes or renames a `gear_drop` row while an unopened Dirk from it sits in a loot box: the unopened drop must stay (it was justified when drawn). Task 8.
4. A blank or `5.0` cell typed in DataGrip in an integer column: read as nil / 5, a required blank refused with table, row and column named. Task 3.
5. A player whose Forearms level has decayed from 20 to 12 still wears the Plate Flail (best-ever 20 ≥ 15). Task 9.

---

### Task 1: Freeze today's catalogue

**Files:**
- Modify: `Sources/ironroad-content/main.swift` (new `dump-items` command)
- Create: `Tests/IronroadContentTests/Fixtures/item-catalog-2026-10-14.json`
- Create: `Tests/IronroadContentTests/ItemCatalogFixtureTests.swift`

**Interfaces:** Produces the fixture every later task compares against.

- [x] **Step 1:** Add the command. In `main.swift`'s `switch command`, add `case "dump-items": runDumpItems()` and:

```swift
/// Prints `ItemCatalog.all` as sorted-key JSON: the frozen copy the move
/// into the content file is proved against.
func runDumpItems() -> Never {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try! encoder.encode(ItemCatalog.all)
    print(String(decoding: data, as: UTF8.self))
    exit(0)
}
```

Update the usage string to `<check|export-json|dump-items>`.

- [x] **Step 2:** Generate the fixture:
`swift run --scratch-path <scratch> ironroad-content dump-items > Tests/IronroadContentTests/Fixtures/item-catalog-2026-10-14.json`
Check `Package.swift` that `IronroadContentTests` declares fixtures as resources; if not, read the file by `#filePath` like other tests in that folder do (`grep -n "#filePath" Tests/IronroadContentTests/*.swift`).

- [x] **Step 3:** Write the guard test:

```swift
import Foundation
import IronroadCore
import Testing

/// Items moved from a Swift literal into the content file on 14 Oct 2026.
/// This proves the move lost nothing: the catalogue equals the frozen copy,
/// apart from items added since, which must be listed here by name.
@Suite("Item catalogue matches its frozen copy")
struct ItemCatalogFixtureTests {
    static let addedSinceFreeze: Set<String> = []

    @Test func catalogueMatchesFrozenCopy() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/item-catalog-2026-10-14.json")
        let frozen = try JSONDecoder().decode([ItemDefinition].self, from: Data(contentsOf: url))
        let current = ItemCatalog.all.filter { !Self.addedSinceFreeze.contains($0.id.rawValue) }
        #expect(current == frozen)
    }
}
```

- [x] **Step 4:** Run `swift test ... --filter ItemCatalogFixtureTests`. Expected: PASS.
- [x] **Step 5:** Commit "Freeze the item catalogue before it moves into the content file".

### Task 2: Item rows in the content document and file

**Files:**
- Modify: `Sources/IronroadCore/Content/ContentDocument.swift`
- Modify: `Sources/IronroadContent/ContentFile.swift`
- Modify: `Sources/ironroad-content/main.swift` (new `seed-items` command)
- Test: `Tests/IronroadContentTests/ContentFileTests.swift`

**Interfaces:**
- Produces in Core:

```swift
public struct ItemRow: Codable, Sendable, Equatable {
    public var id: String
    public var position: Int
    public var name: String
    public var kind: String            // ItemKind raw value
    public var slot: String?           // WornSlot raw value
    public var requirementSkill: String?
    public var requirementLevel: Int?
    public var setID: String?
    public var defence: Int
    public var heals: Int
    public var potion: String?         // PotionEffect raw value
    public var potionPercent: Int
    public var sellPrice: Int
    public var ledgerSide: Bool
    public var twoHanded: Bool
    public var soldInShop: Bool
    public var assetName: String
}
public struct ItemMoveRow: Codable, Sendable, Equatable {
    public var itemID: String
    public var position: Int           // 1 = cheap first attack, 2 = dear second
    public var name: String
    public var power: Int
    public var damageType: String      // DamageType raw value
    public var staminaCost: Int
    public var staggerPercent: Int
}
public struct GearDropRow: Codable, Sendable, Equatable {
    public var itemID: String
    public var oneIn: Double           // 1 in N per full-size (1,250 base XP) workout
}
```

  each with a memberwise `public init`. `ContentDocument` gains `items: [ItemRow]`, `itemMoves: [ItemMoveRow]`, `gearDrops: [GearDropRow]`, decoded with `decodeIfPresent ?? []` (old published documents have none), defaulted `[]` in `init`, and `public var withoutItems: ContentDocument` (clears all three).
- `ContentFile`: `create` makes the three tables and sets `PRAGMA user_version = 2`; new `public static func upgrade(at url: URL) throws` adds them to a version-1 file and sets version 2 (no-op at 2); `read` reads them; `write` deletes and reinserts them (delete `gear_drop`, `item_move` before `item`).

DDL (column names are what Ollie sees in DataGrip; keep them plain):

```sql
CREATE TABLE item (
    id                TEXT PRIMARY KEY,
    position          INTEGER NOT NULL,
    name              TEXT NOT NULL,
    kind              TEXT NOT NULL,
    slot              TEXT,
    requirement_skill TEXT,
    requirement_level INTEGER,
    set_id            TEXT,
    defence           INTEGER NOT NULL DEFAULT 0,
    heals             INTEGER NOT NULL DEFAULT 0,
    potion            TEXT,
    potion_percent    INTEGER NOT NULL DEFAULT 0,
    sell_price        INTEGER NOT NULL,
    ledger_side       INTEGER NOT NULL DEFAULT 0,
    two_handed        INTEGER NOT NULL DEFAULT 0,
    sold_in_shop      INTEGER NOT NULL DEFAULT 1,
    asset_name        TEXT NOT NULL
);
CREATE TABLE item_move (
    item_id         TEXT NOT NULL REFERENCES item(id),
    position        INTEGER NOT NULL,
    name            TEXT NOT NULL,
    power           INTEGER NOT NULL,
    damage_type     TEXT NOT NULL,
    stamina_cost    INTEGER NOT NULL,
    stagger_percent INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (item_id, position)
);
CREATE TABLE gear_drop (
    item_id TEXT PRIMARY KEY REFERENCES item(id),
    one_in  REAL NOT NULL
);
```

Read cells exactly as the existing tables do (blank → nil, DataGrip's `5.0` in an integer column → 5, problems named by table/row/column); copy the helpers the `diary_task` reader already uses.

- [x] **Step 1: failing tests** in `ContentFileTests.swift`: (a) a document with one `ItemRow`, two `ItemMoveRow`s and one `GearDropRow` round-trips through `create` + `write` + `read` unchanged; (b) a file made by the old schema (copy the current repo file to a temp path) passes through `upgrade` and then reads with empty item arrays and `user_version` 2; (c) an `item` row with a blank `sell_price` is reported as a problem naming `item`, the row id and `sell_price`.
- [x] **Step 2:** Run; expect FAIL (types missing).
- [x] **Step 3:** Implement the rows, document fields, DDL, `upgrade`, `read`, `write`.
- [x] **Step 4:** Add `seed-items` to `main.swift`: reads the file (upgrading it first), replaces `items`/`itemMoves` with rows built from `ItemCatalog.all` in its order (`position` = index × 10, so Ollie can insert between rows; moves position 1 and 2; `soldInShop = true` for every existing item, because the shop's own kind and ledger-side filter stays in place and this column only ever removes an item from the rotation), leaves `gearDrops` empty, writes the file. Run it once on `content/ironroad-content.sqlite`. Open the file with `sqlite3 content/ironroad-content.sqlite "select count(*) from item; select count(*) from item_move"`; expect the counts of `ItemCatalog.all` and of its weapons × 2.
- [x] **Step 5:** Tests PASS; `python3 tools/content/content.py check` still passes (items are not compiled yet). Commit "Items as rows in the content file".

### Task 3: Checks Ollie's item edits must pass

**Files:**
- Modify: `Sources/IronroadCore/Content/ContentChecker.swift`
- Test: `Tests/IronroadContentTests/ContentCheckerTests.swift`

**Interfaces:** `ContentChecker.problems(in:knownItemIDs:)` keeps its signature. When `document.items` is non-empty, diary rewards are checked against `Set(document.items.map(\.id))` instead of `knownItemIDs`. New private walkers `itemProblems`, `itemMoveProblems`, `gearDropProblems` run after `rewardProblems` (keep the fixed order).

Rules (message wording plain English, as the existing messages are):
- `item`: id unique, non-empty, matches `^[a-z][a-z0-9_]*$`; `kind` ∈ `ItemKind.allCases`; `slot` nil or a `WornSlot` raw value, and required for `weapon`/`armour`; `requirement_skill` and `requirement_level` both present or both blank, skill a `Skill` raw value, level 1…99; `defence`, `heals`, `potion_percent`, `sell_price` ≥ 0; `potion` nil or a `PotionEffect`; `asset_name` non-empty; `position` unique.
- `item_move`: `item_id` names an `item` row of kind `weapon`; position 1 or 2; `damage_type` a `DamageType`; power 1…99; stamina 1…2; stagger 0…100. Every weapon has exactly positions 1 and 2.
- `gear_drop`: `item_id` names an item of kind `weapon` or `armour` with `ledger_side` false; `one_in` finite and ≥ 1.

- [x] **Step 1:** One failing test per rule (each builds a minimal valid document, breaks one cell, expects exactly one problem naming table, row and the cell), plus one test that a fully valid document from `seed-items`' builder has no problems, plus a reward naming an item absent from `document.items` is refused.
- [x] **Step 2:** Run; FAIL. **Step 3:** implement. **Step 4:** PASS, including the whole `ContentCheckerTests` suite. **Step 5:** commit "Check item rows the way diary rows are checked".

### Task 4: The game reads its items from the compiled content

**Files:**
- Modify: `Sources/IronroadCore/ItemCatalog.swift`
- Modify: `Sources/IronroadContent/BuiltInContentExport.swift` (only if items need ordering in the export)
- Modify: `Sources/ironroad-content/main.swift` (`export-json` prints `document.withoutAttribution.withoutItems`)
- Regenerated: `Sources/IronroadCore/Content/BuiltInContent.swift`
- Test: `Tests/IronroadContentTests/ItemCatalogFixtureTests.swift`, `ItemCatalogTests.swift` (unchanged, must pass)

**Interfaces:**
- `public static func definitions(items: [ItemRow], moves: [ItemMoveRow]) -> [ItemDefinition]` on `ItemCatalog`: sorted by `position`, moves by position, `WeaponMove(name:power:type:staminaCost:staggerPercent:)`, `EquipRequirement` when both requirement cells are set. Add `soldInShop: Bool` to `ItemDefinition` (default `true` in `init`; give `ItemDefinition` a hand-written `init(from:)` that decodes it with `decodeIfPresent ?? true`, so the Task 1 fixture, written before the field existed, still decodes and still compares equal).
- `public static let all: [ItemDefinition]` decodes `BuiltInContent.json` once, the same way `DiaryCatalogue.builtIn` does. It must NOT call `ContentChecker`: `ContentChecker.catalogueItemIDs` reads `ItemCatalog.all`, so checking inside this initialiser would recurse into a static that is still initialising and crash at launch. `definitions(items:moves:)` instead hits `preconditionFailure` naming the row on an unknown kind, slot, skill, potion or damage type; full checking stays in `content.py check` and the sync test. Delete the literal list and its private helper builders; keep `coins`, the move-cost constants, `item(_:)`, `isTwoHanded`, `unarmedMoves`, `canEquip` and their doc comments where still true.
- `Shop.stock`'s rotating-gear filter becomes `!$0.ledgerSide && $0.soldInShop && ($0.kind == .weapon || $0.kind == .armour)` (staples unchanged).

- [x] **Step 1:** Run `python3 tools/content/content.py check`; it compiles the item tables into `BuiltInContent.swift` once `ContentDocument` encodes them (Task 2). Confirm the diff adds `items`, `itemMoves`, `gearDrops` arrays only.
- [x] **Step 2:** Switch `ItemCatalog.all` as above.
- [x] **Step 3:** Run the full Core and Content suites: `swift test ... --filter "IronroadContentTests|IronroadCoreTests"`. Expected: PASS, including `ItemCatalogFixtureTests` (proves the move lossless) and `ShopTests` (same seeded stock).
- [x] **Step 4:** Check the `ironroad-content` tool's `content.py check` reports no changes on a second run (the compiled copy is stable).
- [x] **Step 5:** Commit "Read the item catalogue from the content file".

### Task 5: Picture guards

**Files:**
- Create from closed PR #286 (`git show origin/claude/eloquent-mccarthy-pzms2x:<path>`), then adapt: `Tests/IronroadCoreTests/CatalogueArtTests.swift`, `Tests/IronroadCoreTests/ApprovedArmouryRegisterTests.swift`, `Tests/Allowlists/catalogue-art-gaps.txt`, `Tests/Allowlists/armoury-v1-deferred.txt`. Do not port `ItemArt.swift`: the `asset_name` column is now the one table.

**Interfaces:** `CatalogueArtTests` checks every `ItemCatalog.all` entry's `assetName` names an `.imageset` folder under `Apps/Shared/SkillAssets.xcassets/Items` or `Apps/iOS/RoadwardenAssets.xcassets` on disk, except ids in `catalogue-art-gaps.txt` (one id per line, `#` comments). It fails if a listed id now has art, so the list only shrinks. `ApprovedArmouryRegisterTests` checks each `asset_id` in `design/items/approved/armoury-v1/catalogue.csv` is either an `ItemCatalog` id or listed in `armoury-v1-deferred.txt` as `<asset_id> <roadmap-node-id>` with a node that exists in `docs/roadmap/tech-tree.json`.

- [x] **Step 1:** Port and adapt; fill `catalogue-art-gaps.txt` with today's gaps (the 37 ids in `AppsTests/iOS/ItemLogArtTests.swift`'s `noArtYet` plus `coins`, after checking each against disk) and `armoury-v1-deferred.txt` with all 48 Armoury ids against `it-catalogue-drops-and-art` (Task 6 removes four).
- [x] **Step 2:** Run both; PASS. Remove one gap line by hand, run, see FAIL naming it, restore.
- [x] **Step 3:** Commit "Guard every item's picture and every approved Armoury picture".

### Task 6: The four Armoury weapons

**Files:**
- Modify: `content/ironroad-content.sqlite` (rows), regenerated `BuiltInContent.swift`
- Copy (do not move): `design/items/approved/armoury-runtime-v1/imagesets/Item_{braemar_hammer,fellrunners_spear,plate_flail,stack_pin_dirk}.imageset` → `Apps/Shared/SkillAssets.xcassets/Items/`, so `swift tools/design/export_reward_art.swift armoury-runtime-v1 --check` keeps passing unchanged. Set those four assets' `game_item_id` in `armoury-runtime-v1/manifest.json` and add one README line saying registered sets are copied into the shipped catalogue. `ApprovedArmouryRegisterTests` gains a check that every registered Armoury item's shipped imageset files are byte-identical to the runtime store's.
- Modify: `Sources/IronroadCore/ItemLog.swift` (`workoutSlots` gains the four ids)
- Modify: `Tests/IronroadContentTests/ItemCatalogFixtureTests.swift` (`addedSinceFreeze`), `Tests/Allowlists/armoury-v1-deferred.txt` (remove four)
- Test: `Tests/IronroadContentTests/ItemCatalogTests.swift`, `ShopTests.swift`

Rows (from `balance-draft/catalogue.json`; position after the last weapon, e.g. 125–128 if weapons end at 120):

| id | name | slot | requirement | sell | moves (name power stamina stagger, type) |
|---|---|---|---|---|---|
| stack_pin_dirk | Stack-Pin Dirk | weapon | forearms 5 | 10 | Stab 8 1 0; Pin 10 2 0; pierce |
| plate_flail | Plate Flail | weapon | forearms 15 | 45 | Whirl 11 1 0; Flail 13 2 20; crush |
| braemar_hammer | Braemar Hammer | weapon | triceps 30 | 180 | Spin 15 1 0; Release 19 2 20; crush |
| fellrunners_spear | Fellrunner's Spear | weapon | calves 70 | 800 | Long Stride 29 1 0; Downhill Charge 34 2 0; pierce |

All: kind `weapon`, `ledger_side` 0, `two_handed` 0, `sold_in_shop` 0, `asset_name` `Item_<id>`. Sell prices are the item concepts document's (`docs/product/2026-09-23-item-concepts-and-drop-table.md` lines 268, 276, 303, 339). Before inserting, re-read each entry in `catalogue.json` and stop if any number differs from this table.

- [x] **Step 1: failing tests:** `ItemCatalogTests` gains a test that the four exist with exactly the table's values and are not sold in the shop; `ShopTests` gains a test that over 365 seeded days the shop never stocks any of them; the existing weapon-requirement spread test (`maximumWeaponRequirementSharePercent`) must still pass, and if it fails, stop and report rather than change the rule.
- [x] **Step 2:** Insert the rows with `sqlite3` (the same as a DataGrip edit), run `content.py check`, move the imagesets, update `ItemLog`.
- [x] **Step 3:** Full Core/Content suites PASS (`CatalogueArtTests` sees the four pictures; `ApprovedArmouryRegisterTests` sees them registered).
- [x] **Step 4:** Commit "Add the four Armoury weapons that need no new rules".

### Task 7: The gear drop table and its draws

**Files:**
- Create: `Sources/IronroadCore/GearDrops.swift`
- Modify: `Sources/IronroadCore/SessionRewardDraws.swift`
- Modify: `content/ironroad-content.sqlite` (`gear_drop` rows), regenerated `BuiltInContent.swift`
- Test: `Tests/IronroadContentTests/GearDropsTests.swift`, `SessionRewardDrawsTests.swift`

**Interfaces:**

```swift
public struct GearDropEntry: Sendable, Equatable {
    public let itemID: ItemID
    public let oneIn: Double
}
public struct GearDropRoll: Sendable, Equatable {
    public let itemID: ItemID
    public let roll: Double
    public let oneIn: Double
    public let chance: Double
    public var won: Bool { roll < chance }
}
public struct GearDropTable: Sendable, Equatable {
    /// A full-size workout: the cap every workout table shares (item concepts doc, line 81).
    public static let fullSizeBaseXP = 1_250.0
    public let entries: [GearDropEntry]          // sorted by itemID.rawValue
    public static let builtIn: GearDropTable     // decoded from BuiltInContent.json
    public static func chance(oneIn: Double, baseWorkoutXP: Double) -> Double
        // 0 for non-finite or ≤ 0 base; min(1, base / fullSizeBaseXP) / oneIn
    public func roll(baseWorkoutXP: Double, unitRolls: [Double]) -> [GearDropRoll]
        // unitRolls.count == entries.count, else []; returns every roll, won or not
}
```

`SessionRewardDraws` gains `public let gearRolls: [GearDropRoll]`, drawn after the clue-scroll roll: `let gearUnitRolls = (0..<GearDropTable.builtIn.entries.count).map { _ in dropRoll() }`. Nothing before it moves.

Content rows: `gear_drop` = (stack_pin_dirk, 150), (plate_flail, 400), (braemar_hammer, 1000), (fellrunners_spear, 4000).

- [x] **Step 1: failing tests:** chance at 1,250 base XP is exactly `1/oneIn`; at 625 it is half; at 5,000 it is still `1/oneIn` (capped); at 0, NaN and −1 it is 0; a wrong-length `unitRolls` returns []; entries come out in item-id order whatever the row order; and in `SessionRewardDrawsTests`, for a fixed seeded `dropRoll`, every field that existed before (`equipmentDrops`, `petRolls`, `unitRolls`, `sessionDrops`, `clueScrollRoll`) is identical to the value computed with the gear table empty. Add a statistical test: 200,000 full-size draws of the Dirk win within ±10% of 1/150.
- [x] **Step 2–4:** implement, insert the rows, `content.py check`, PASS.
- [x] **Step 5:** commit "Workouts roll the gear drop table after every existing roll".

### Task 8: Saving gear rolls and keeping them through replays

This task touches the reward replay's hidden invariants; dispatch it to the strategist tier and say so in the brief.

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (migration `v75-gear-drop-roll`)
- Modify: `Sources/IronroadServer/ScoringWorkoutProcessor.swift` (pass `gearRolls` to `commit`), the store protocol and `SQLiteStores.swift` commit path (≈ lines 595 and 1544)
- Modify: `Sources/IronroadPersistence/SQLiteProjectedSessionDrops.swift` (reconcile)
- Test: `Tests/IronroadPersistenceTests/` (new `GearDropPersistenceTests.swift`), `Tests/IronroadServerTests/` for the processor

**Interfaces:**

```sql
CREATE TABLE gear_drop_roll (
    user_id    TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    item_id    TEXT NOT NULL,
    roll       DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
    one_in     DOUBLE NOT NULL CHECK (one_in >= 1),
    PRIMARY KEY (user_id, workout_id, item_id)
);
```

- `commit(..., gearRolls: [GearDropRoll])`: inserts one `gear_drop_roll` per roll (won or not) and, for each won roll, one unopened `session_drop` row (`item_id`, quantity 1, `roll`, `chance`, `occurred_at`) exactly as session-table wins are written. Validate rolls like `validate(sessionDrops:)`.
- `reconcileUnopenedSessionDrops`: after computing `desired` from the session table, add gear wins judged from stored `gear_drop_roll` rows: `GearDropTable.chance(oneIn: stored one_in, baseWorkoutXP:)`, `won` if `roll < chance`. A `session_drop` row for an item with a stored gear roll is kept if that judgement still wins and removed only if it now loses (base XP fell). An item with no stored gear roll draws nothing. Keep the existing "one opened item freezes the bundle" rule.

- [x] **Step 1: failing tests** (Review Focus 1–3): (a) a workout committed with the nine legacy rolls and no gear rolls replays to identical `session_drop` rows; (b) a committed gear win survives a replay at the same base XP; (c) after changing the compiled odds (inject a different `GearDropTable` into the judge) the stored `one_in` still decides; (d) a gear row removed from the table after the workout keeps its unopened drop; (e) halving base XP on replay can remove an unopened gear win whose roll no longer beats the chance, matching the session table's behaviour; (f) an opened bundle is never re-judged.
- [x] **Step 2–4:** implement; run `swift test ... --filter "IronroadPersistenceTests|IronroadServerTests"`; PASS.
- [x] **Step 5:** commit "Save gear rolls per item and keep them through replays".

### Task 9: Wear gear by best-ever level

**Files:**
- Modify: `Sources/IronroadServer/WebhookRouter.swift` (new `wearLevels(for:)` beside `levels(for:)` ≈ line 1964, using `SkillTotals.peakLevel`; use it where `levelsBySkill` is passed to `bagWear` and the equipment-discovery action)
- Test: `Tests/IronroadServerTests/` bag-wear route test

- [x] **Step 1: failing test:** a user whose Forearms peak is 20 and current level is 12 can wear `plate_flail` (needs 15); a user whose peak is 14 cannot, with the existing refusal. Existing wear tests still pass.
- [x] **Step 2–4:** implement, PASS.
- [x] **Step 5:** commit "Wear gear by best-ever skill level".

### Task 10: The app, the release line and the proof

**Files:**
- Modify: `Apps/Shared/releases.json` (today's entry: "Four new Armoury weapons can now drop from your workouts.")
- Test: `AppsTests/Shared/FragmentArtTests.swift` (add the four weapons resolving to `Item_<id>`), `AppsTests/iOS/ItemLogArtTests.swift` (unchanged list must still pass)

- [x] **Step 1:** Add the app test; run `xcodebuild test` on a private cloned simulator with `-derivedDataPath` and `-clonedSourcePackagesDirPath` under `Scratch/ironroad/it-catalogue-drops-and-art/`, `-only-testing:IronroadTests/FragmentArtTests -only-testing:IronroadTests/ItemLogArtTests`. PASS.
- [x] **Step 2:** Run `./scripts/test.sh` once on the finished branch head (the release gate does not run app tests, and this branch changes Core, Persistence and Server). PASS.
- [x] **Step 3:** On the private simulator against a local server, grant a Plate Flail with `scripts/grant_item.py`, screenshot the bag and item detail, and check the picture shows. Save the screenshot under `design/reviews/2026-10-03-app-audit/after/PC10/`.
- [x] **Step 4:** Commit "Release line and proof for the first Armoury weapons"; delete the simulator.

## After the tasks

Release the roadmap node to `branch` with this plan and the screenshot as evidence, mark #322 ready, merge, then `make update < /dev/null` (it builds master) and record the receipt on the PR. Live publishing and the DataGrip Publish button follow as `it-self-serve-catalogue`.
