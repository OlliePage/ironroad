# Fights, Monsters and Loot — Implementation Plan (engine, content, server)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Date:** 2026-09-04

**Goal:** Build the fight engine, the species and item content, the server routes that open, verify and record fights, the bag and pile, the compendium read-model, the QA replay affordance, and the den node kind — everything beneath the fight screen — so that a fight can be opened, played by a client, replayed by the server and paid out, all proven by `swift test`.

**Architecture:** One pure, deterministic fight engine in `IronroadCore` (`FightState` stepping one choice at a time; `FightEngine.run` folding a choice list into a `FightLog`), fed by a `CombatStatistics` projection over skill levels, a `SpeciesRegistry`, an `ItemCatalog` with per-skill equip requirements, and a `SeededStream` built on the world contract's SplitMix64 and FNV‑1a so a later Swift port of the world generator shares one generator. The server issues a seed and snapshots the fight's inputs at open, the phone plays, the server replays the submitted choices through the same engine and records the outcome, drops, consumption and any death pile in one transaction. A `/dev/fights/replay` route in the existing `IronroadQA` library is this mechanic's dev affordance. The app gains only the `den` node kind and typed client methods; every screen is a separate plan.

**Tech Stack:** Swift 6.1 tools, strict concurrency, Hummingbird 2, GRDB 7 over SQLite, swift-testing, `HummingbirdTesting`. No new package dependency.

**Spec:** `docs/product/2026-09-03-fights-monsters-and-loot.md` (commit `550b58e`) is authoritative. Where it leaves a constant open, this plan chooses a default and names it in `CombatRules` so it can move without touching the mechanism; every such default is calibration, not decision. The product authority remains `ironroad-app-spec.md`. Nothing here grants XP.

**Repository baseline:** `5460215` on `master`, branch `worktree-fights-and-loot` at `550b58e` (three design commits, no code). Migrations run to `v10-workout-outcomes-and-push`. `ServerStores`, `ServerComposition`, `SQLiteStoreSet` and the `IronroadQA` library with `QADevRoutes.mount` are on master; the `ironroad-qa` CLI and `ironroad-qa-server` executables are **not** (they live on branch `qa-rig`). `WorldMapNode.Kind` has six cases. There is no PRNG, no item catalogue beyond the Ironbound Barbell, no bag store, no combat code and no spend log anywhere in `Sources` or `Apps`. `./scripts/test.sh` passes **797 tests across 109 suites**. All verified on 2026-09-04 while writing this plan.

## Scope

This plan implements the spec's sections *The two loops*, *The fight*, *Monsters* (registry, dens, the wild-encounter roll), *Loot and gear*, *Death* (resolution and the pile), *Architecture*, *Testing* and the compendium read-model. It stops at the boundary where SwiftUI begins.

**Deferred to the app plan that follows this one** (it needs the card layout from the bestiary design and the rendering decision): the fight screen, the four-way menu, the in-fight bag overlay, the spoils overlay, the species card, the den marker's art beyond a glyph, the death and respawn flow, and the shop. **Deferred to the world contract branch**: den placement in generation, the per-biome encounter rate table, and `boss_camp_gap_min`; this plan builds the pure encounter roll those will call and lists what the contract must take. **Not built by anyone yet, and assumed absent**: the Move Point spend log. Where the spec says the walk back is priced in Move Points, this plan records the pile and the respawn point and leaves the walk to the spend-log work.

## Global Constraints

- **UK English in all user-facing copy and documentation.** Species names, move names, tells, prayer names, item names, error messages and every document use British spelling. Existing identifiers keep theirs (`finalizeExpired`, the `Authorization` header).
- **Every constant is configurable, never inlined.** Every number the fight uses is a named field of `CombatRules` with a `.v1` frozen value and a `.default` alias, exactly as `RecoveryEnergyRules` does it. Drop rates, hit points and move powers are content in the registries, not literals in the engine. A reviewer should be able to find every number by name.
- **`IronroadCore` has no dependencies and must compile and pass on Linux.** Only `Foundation`. No `CryptoKit`, no `Darwin`, no `CoreGraphics`. Randomness is a `SeededStream` inside the core; the *seed* is generated at the boundary (the router), following the `dropRoll` seam in `ScoringWorkoutProcessor`.
- **The engine reads no session, day or Energy.** `FightInput` carries no `Date`, no Energy balance and no workout. That is spec invariant 22 and Task 11 pins it with a test.
- **Fighting never writes XP.** No task touches `xp_event`, `xp_award`, the scorer or any `SkillXPStore` write path. Tasks read `SkillXPStore.totals(for:)` only.
- **No fight drop is ledger-side.** Every item a species can drop has `ledgerSide == false`. Task 11 tests it over the whole registry.
- **Migrations are append-only and the next one is `v11`.** Check `master` for the highest identifier before Task 15; if `master` has moved past `v10`, renumber. `v1` through `v10` are never edited. No `ALTER TABLE … ADD COLUMN … CHECK`; `MigrationPortabilityTests` fails the build on it. Every constraint here lives in a `CREATE TABLE`. Run `scripts/rehearse-sqlite-migrations.sh` after Task 15.
- **`Apps/Shared/Orchestration` is compiled twice** (SPM target `IronroadAppOrchestration` and both app targets) and may import only `Foundation` and `IronroadCore`. Task 22 edits it and `Apps/iOS/WorldMap/WorldMapNodeMarker.swift`; Task 23 edits `Apps/Shared/SkillsAPIClient.swift`. No other task touches `Apps/`, and no task touches `project.yml`, so `xcodegen generate` is never run. If it is run anyway, revert `Ironroad.xcodeproj/project.pbxproj` unless target membership genuinely changed.
- **Production behaviour must not change.** New router parameters default to `nil`; a router built without the fight stores serves those routes as `503`. No existing test's expectations change. Existing test files are modified only where a task says so, and then only by appending.
- **The production artefact must not contain the rig.** `swift build --product ironroad-server` must not link `IronroadQA`. `ProductionRouterDevRoutesTests` must be green at every commit and gains one path in Task 21.
- **Filtered test runs use the type name and you read the count.** `./scripts/test.sh --filter SeededRandomTests`, never the `@Suite` display string. A filtered run that reports zero tests proved nothing. Prove every new guard by breaking it once.
- **Do not deploy.** Everything lands in the repository only.
- **Work only inside the assigned worktree, with absolute paths.** Never `git stash`. Never edit the shared checkout. Commit after every task.

## Explicit non-goals

Do not build any of these. Each is either rejected by the spec or belongs to another plan:

- any SwiftUI view: no fight screen, spoils overlay, card, bag overlay or den art;
- the shop, selling, buying, stock rotation or reforging;
- the Move Point spend log, avatar movement, the walk back to the pile, or the pause toggle's effect on rot;
- a `grant-item`, `kill`, `set-bag` or `POST /dev/state` route of any kind. The only dev route is replay;
- lamps, XP potions, pets, clue scrolls or the Barbell's XP boost in any fight drop table;
- Energy, the session, the date or the workout as an engine input;
- an intent icon or a damage preview. Tells are text and animation only, and the hit splash is hidden until it resolves;
- pity timers, bad-luck protection, drop-rate smoothing or a round limit;
- fleeing that costs an item, or a den that depletes;
- a second PRNG. `SplitMix64` and `FNV1a64` are the only generator and hash, so the world port can share them;
- editing `docs/world/world-contract.md` or `tools/world` (they live on another branch; the amendments they must take are listed in the spec).

## Known-good preconditions

Verified on 2026-09-04; a task may rely on them:

- `./scripts/test.sh` passes at baseline from this worktree, and `swift build --product ironroad-server` compiles.
- Swift Testing is the test framework everywhere under `Tests/`; `import Testing`, `@Suite("…")`, `@Test("…")`, `#expect`, `try #require`.
- `HeadlineNumbers.fitnessLevel(levelsBySkill:)`, `Skill.lifting`, `Skill.cardio`, `LevelCurve.minimumLevel` and `APIJSONCoding.encode/decode` exist with the signatures Task 2 and Task 10 use.
- `WebhookRouter.build` ends `…, devicePushRegistrations: (any DevicePushRegistrationStore)? = nil, now: @escaping @Sendable () -> Date = Date.init, logger: Logger = …`. The private helpers `collectAppMutationBody`, `decodeExactJSON(_:from:keys:)`, `apiJSONResponse(_:_:)`, `apiError(_:code:message:)` and `StrictJSONError` are file-private in `WebhookRouter.swift` and are reused by Tasks 18–19 because the routes are added to that file.
- `IronroadDatabase.inMemory()` runs every migration; `SQLiteEquipmentStore(database:)` and `SQLiteWorkoutScoreStore.commit(…)` exist as used in `SQLiteEquipmentStoreTests`.
- `QADevRoutes.mount(on:clock:stash:ingestLedger:energyXPTimeouts:sweepBatchLimit:authenticator:constants:logger:)` exists in `Sources/IronroadQA/QADevRoutes.swift` and `QADevClockRouteTests` shows how to build a router with it.
- SF Symbol `pawprint.fill` exists on iOS 18.

## Verification commands

```sh
./scripts/test.sh                                   # whole package; count must never fall below 797 / 109
./scripts/test.sh --filter IronroadCoreTests
./scripts/test.sh --filter IronroadPersistenceTests
./scripts/test.sh --filter IronroadServerTests
./scripts/test.sh --filter IronroadQATests
./scripts/test.sh --filter IronroadAppOrchestrationTests
swift build --product ironroad-server               # production artefact builds without the rig
git diff --check
```

Every task's full run must report at least 797 tests plus the tests the tasks so far have added. If the number `./scripts/test.sh` prints before Task 1 differs from 797, master has moved: stop and re-verify the baseline facts above before continuing.

Mechanical checks that hold from the named task onwards:

```sh
# Task 1 onwards: one generator, one hash.
grep -rnE "SplitMix64\(|FNV1a64\." Sources | grep -v "Sources/IronroadCore/SeededRandom.swift"   # only SeededStream and FightLog.fingerprint
# Task 8 onwards: the engine never touches the clock or Energy.
grep -nE "Date|RecoveryEnergy|Energy" Sources/IronroadCore/FightState.swift Sources/IronroadCore/FightEngine.swift Sources/IronroadCore/FightLog.swift   # no output
# Task 15 onwards: the banned migration construct is absent (the test enforces it; this is the quick look).
./scripts/test.sh --filter MigrationPortabilityTests   # 1 test, passes
# Task 21 onwards: production has no dev routes.
./scripts/test.sh --filter ProductionRouterDevRoutesTests   # 7 tests, pass
```

The two generic app build gates run once, in Task 23, from the checked-in project without regenerating it:

```sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## File Structure

**Create:**

| File | Responsibility |
|---|---|
| `Sources/IronroadCore/SeededRandom.swift` | `SplitMix64`, `FNV1a64`, `SeededStream` — the world contract's §8.1 generator and stream seeding, in Swift. |
| `Sources/IronroadCore/CombatRules.swift` | Every fight constant, frozen as `.v1`. |
| `Sources/IronroadCore/CombatStatistics.swift` | Max hit, accuracy, defence, hit points, escape, prayer and pool, projected from levels. |
| `Sources/IronroadCore/DamageType.swift` | `DamageType`, `TypeChart`, `WornSlot`. |
| `Sources/IronroadCore/Item.swift` | `ItemID`, `ItemKind`, `EquipRequirement`, `WeaponMove`, `PotionEffect`, `ItemDefinition`, `ItemStack`. |
| `Sources/IronroadCore/ItemCatalog.swift` | The item content and `canEquip`. |
| `Sources/IronroadCore/Prayer.swift` | `PrayerID`, `PrayerEffect`, `Prayer`, `PrayerRegistry`. |
| `Sources/IronroadCore/Species.swift` | `SpeciesID`, `Lean`, `EnemyMove`, `EnemyPattern`, `DropEntry`, `DropTable`, `Species`. |
| `Sources/IronroadCore/SpeciesRegistry.swift` | Nine bosses and nine lesser species. |
| `Sources/IronroadCore/FightCopyPolicy.swift` | The banned vocabulary and the scan. |
| `Sources/IronroadCore/FightLog.swift` | `FightInput`, `FightChoice`, `FightActor`, `FightEvent`, `FightOutcome`, `FightLog`, `FightError`. |
| `Sources/IronroadCore/FightState.swift` | The state machine: one choice in, events out. |
| `Sources/IronroadCore/FightEngine.swift` | `FightEngine.run` and `DropRoll`. |
| `Sources/IronroadCore/Loadout.swift` | Best equippable loadout for a level against a species. |
| `Sources/IronroadCore/DeathResolution.swift` | Kept and dropped items; pile rot. |
| `Sources/IronroadCore/WildEncounter.swift` | The per-leg encounter roll. |
| `Sources/IronroadCore/FightPayloads.swift` | Wire types for fights, bag, pile and compendium; `Compendium.build`. |
| `Sources/IronroadServer/FightStores.swift` | `FightStore`, `BagStore` protocols and their value types. |
| `Sources/IronroadPersistence/SQLiteFightStore.swift` | One type conforming to both protocols, sharing transactions. |
| `Tests/IronroadCoreTests/SeededRandomTests.swift` | Task 1. |
| `Tests/IronroadCoreTests/CombatStatisticsTests.swift` | Task 2. |
| `Tests/IronroadCoreTests/TypeChartTests.swift` | Task 3. |
| `Tests/IronroadCoreTests/ItemCatalogTests.swift` | Task 4. |
| `Tests/IronroadCoreTests/PrayerRegistryTests.swift` | Task 5. |
| `Tests/IronroadCoreTests/SpeciesRegistryTests.swift` | Task 6. |
| `Tests/IronroadCoreTests/FightCopyPolicyTests.swift` | Task 7. |
| `Tests/IronroadCoreTests/FightStateTests.swift` | Tasks 8–9. |
| `Tests/IronroadCoreTests/FightEngineTests.swift` | Task 10. |
| `Tests/IronroadCoreTests/FightPropertyTests.swift` | Task 11. |
| `Tests/IronroadCoreTests/DeathResolutionTests.swift` | Task 12. |
| `Tests/IronroadCoreTests/WildEncounterTests.swift` | Task 13. |
| `Tests/IronroadCoreTests/FightPayloadsTests.swift` | Task 14. |
| `Tests/IronroadPersistenceTests/FightMigrationTests.swift` | Task 15. |
| `Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift` | Tasks 16–17. |
| `Tests/IronroadServerTests/FightRouteTests.swift` | Task 18. |
| `Tests/IronroadServerTests/BagRouteTests.swift` | Task 19. |
| `Tests/IronroadQATests/QADevFightReplayTests.swift` | Task 21. |

**Modify:**

| File | Change |
|---|---|
| `Sources/IronroadServer/WebhookRouter.swift` | `build` gains `fights: (any FightStore)? = nil`, `bag: (any BagStore)? = nil`, `seedGenerator: @escaping @Sendable () -> UInt64 = { UInt64.random(in: .min ... .max) }` before `now:`; eight routes added (Tasks 18–19). |
| `Sources/IronroadServer/ServerStores.swift` | Two optional stores (Task 20). |
| `Sources/IronroadPersistence/SQLiteStoreSet.swift` | Constructs `SQLiteFightStore`, exposes it in both slots (Task 20). |
| `Sources/IronroadServer/ServerComposition.swift` | Passes the two stores and nothing else (Task 20). |
| `Sources/IronroadPersistence/Database.swift` | Migration `v11-fights` (Task 15). |
| `Sources/IronroadQA/QADevRoutes.swift` | `POST /dev/fights/replay` (Task 21). |
| `Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift` | One appended argument (Task 21). |
| `Tests/IronroadServerTests/ServerCompositionTests.swift` | One appended test (Task 20). |
| `Apps/Shared/Orchestration/WorldMapRegion.swift` | `Kind.den`, `speciesID`, validation, lowlands (Task 22). |
| `Tests/IronroadAppOrchestrationTests/WorldMapRegionTests.swift` | Appended tests (Task 22). |
| `Apps/iOS/WorldMap/WorldMapNodeMarker.swift` | Glyph for `.den` (Task 22). |
| `Apps/Shared/SkillsAPIClient.swift` | Seven typed methods (Task 23). |
| `README.md`, `HANDOVER.md` | A "Fights" section each (Task 24). |

---

### Task 1: `SplitMix64`, `FNV1a64` and `SeededStream`

**Parallelism:** independent; everything from Task 8 depends on it.

**Files:**
- Create: `Sources/IronroadCore/SeededRandom.swift`
- Test: `Tests/IronroadCoreTests/SeededRandomTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces: `SplitMix64(state:)` with `mutating next() -> UInt64`; `FNV1a64.hash(_:) -> UInt64` over any `Sequence<UInt8>`; `SeededStream(seed:name:ordinals:)` with `mutating next() -> UInt64`, `mutating draw(_ lo: Int, _ hi: Int) -> Int`, `mutating passes(percent:) -> Bool`, `mutating passes(perMille:) -> Bool`.

**Why:** the world contract §8.1 fixes SplitMix64 and FNV‑1a 64 with reference values so a Swift port reproduces Python golden files. The fight uses the same two functions so there is one generator in the codebase, and so a wild-encounter roll keyed to a spend-log entry is the same draw the world generator would make.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/SeededRandomTests.swift`:

```swift
import Foundation
import Testing

@testable import IronroadCore

@Suite("Seeded random")
struct SeededRandomTests {

    @Test("SplitMix64 from state 0 yields the contract's reference values")
    func splitMixReferenceValues() {
        var generator = SplitMix64(state: 0)
        #expect(generator.next() == 0xE220_A839_7B1D_CDAF)
        #expect(generator.next() == 0x6E78_9E6A_A1B9_65F4)
    }

    @Test("FNV-1a 64 of the empty string is the offset basis")
    func fnvEmpty() {
        #expect(FNV1a64.hash([]) == 0xCBF2_9CE4_8422_2325)
    }

    @Test("FNV-1a 64 of \"a\" matches the published vector")
    func fnvSingleByte() {
        #expect(FNV1a64.hash(Array("a".utf8)) == 0xAF63_DC4C_8601_EC8C)
    }

    @Test("A stream is a function of seed, name and ordinals")
    func streamIsDeterministic() {
        var a = SeededStream(seed: 42, name: "fight")
        var b = SeededStream(seed: 42, name: "fight")
        var c = SeededStream(seed: 43, name: "fight")
        var d = SeededStream(seed: 42, name: "fight", ordinals: [1])
        let first = a.next()
        #expect(first == b.next())
        #expect(first != c.next())
        #expect(first != d.next())
    }

    @Test("draw stays inside its bounds and covers them")
    func drawBounds() {
        var stream = SeededStream(seed: 7, name: "bounds")
        var seen = Set<Int>()
        for _ in 0..<2_000 {
            let value = stream.draw(3, 6)
            #expect((3...6).contains(value))
            seen.insert(value)
        }
        #expect(seen == [3, 4, 5, 6])
    }

    @Test("passes(percent:) is exact at the extremes")
    func passesExtremes() {
        var stream = SeededStream(seed: 9, name: "percent")
        for _ in 0..<200 {
            #expect(stream.passes(percent: 100))
            #expect(!stream.passes(percent: 0))
        }
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter SeededRandomTests`
Expected: compile FAIL — `cannot find 'SplitMix64' in scope`.

- [ ] **Step 3: Implement**

Create `Sources/IronroadCore/SeededRandom.swift`:

```swift
import Foundation

/// SplitMix64 exactly as the world contract §8.1 writes it. The fight uses it
/// so that a later Swift port of the world generator shares one generator
/// with the engine, and so both reproduce the same golden files.
public struct SplitMix64: Sendable, Equatable {
    public private(set) var state: UInt64

    public init(state: UInt64) {
        self.state = state
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// FNV-1a 64, the contract's stream-seeding hash.
public enum FNV1a64 {
    public static let offsetBasis: UInt64 = 0xCBF2_9CE4_8422_2325
    public static let prime: UInt64 = 0x0000_0100_0000_01B3

    public static func hash<Bytes: Sequence>(_ bytes: Bytes) -> UInt64
    where Bytes.Element == UInt8 {
        var hash = offsetBasis
        for byte in bytes {
            hash = (hash ^ UInt64(byte)) &* prime
        }
        return hash
    }
}

/// A named stream: its initial state is `fnv1a64(seed ‖ name ‖ ordinals)`
/// with the seed and every ordinal as eight big-endian bytes, and seeding
/// consumes no draw. `draw` is `lo + next() mod (hi − lo + 1)`; modulo bias is
/// accepted, as the contract accepts it.
public struct SeededStream: Sendable, Equatable {
    private var generator: SplitMix64

    public init(seed: UInt64, name: String, ordinals: [Int64] = []) {
        var bytes: [UInt8] = []
        bytes.append(contentsOf: Self.bigEndian(seed))
        bytes.append(contentsOf: Array(name.utf8))
        for ordinal in ordinals {
            bytes.append(contentsOf: Self.bigEndian(UInt64(bitPattern: ordinal)))
        }
        generator = SplitMix64(state: FNV1a64.hash(bytes))
    }

    public mutating func next() -> UInt64 {
        generator.next()
    }

    public mutating func draw(_ lo: Int, _ hi: Int) -> Int {
        precondition(lo <= hi, "draw requires lo <= hi")
        let span = UInt64(hi - lo) + 1
        return lo + Int(next() % span)
    }

    /// True with probability `percent` in a hundred. Out-of-range values clamp.
    public mutating func passes(percent: Int) -> Bool {
        draw(1, 100) <= max(0, min(100, percent))
    }

    /// True with probability `perMille` in a thousand. Out-of-range values clamp.
    public mutating func passes(perMille: Int) -> Bool {
        draw(1, 1_000) <= max(0, min(1_000, perMille))
    }

    private static func bigEndian(_ value: UInt64) -> [UInt8] {
        (0..<8).map { UInt8(truncatingIfNeeded: value >> (56 - 8 * UInt64($0))) }
    }
}
```

- [ ] **Step 4: Run the test and see it pass**

Run: `./scripts/test.sh --filter SeededRandomTests`
Expected: PASS, 6 tests.

- [ ] **Step 5: Full suite and commit**

Run: `./scripts/test.sh` and confirm it reports 803 tests.

```bash
git add Sources/IronroadCore/SeededRandom.swift Tests/IronroadCoreTests/SeededRandomTests.swift
git commit -m "Add the contract's SplitMix64 and FNV-1a stream to the core"
```

---

### Task 2: `CombatRules` and `CombatStatistics`

**Parallelism:** independent of Task 1; Tasks 8–11 depend on it.

**Files:**
- Create: `Sources/IronroadCore/CombatRules.swift`, `Sources/IronroadCore/CombatStatistics.swift`
- Test: `Tests/IronroadCoreTests/CombatStatisticsTests.swift`

**Interfaces:**
- Consumes: `Skill`, `Skill.lifting`, `LevelCurve.minimumLevel`, `LevelCurve.maximumLevel`, `HeadlineNumbers.fitnessLevel(levelsBySkill:)`.
- Produces: `CombatRules` (fields listed below, `init` with defaults and preconditions, `static let v1`, `static let default`, `static func supported(schemaVersion:) -> CombatRules?`); `CombatStatistics` (`maxHit`, `accuracy`, `defence`, `hitPoints`, `escape`, `prayer`, `prayerPool`; `Codable`) with `static func project(levelsBySkill: [Skill: Int], rules: CombatRules = .default) -> CombatStatistics`.

**Why:** the spec's statistics table, made a pure projection so the server, the engine and the property tests all read one function. Every number is a rule so calibration never touches the engine.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/CombatStatisticsTests.swift`:

```swift
import Testing

@testable import IronroadCore

@Suite("Combat statistics")
struct CombatStatisticsTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    @Test("Uniform levels project to that level everywhere", arguments: [1, 30, 60, 99])
    func uniformProjection(level: Int) {
        let stats = CombatStatistics.project(levelsBySkill: Self.uniform(level))
        let rules = CombatRules.default
        #expect(stats.maxHit == level)
        #expect(stats.accuracy == level)
        #expect(stats.defence == level)
        #expect(stats.escape == level)
        #expect(stats.prayer == level)
        // Through the spec's own composite rather than assuming it equals the
        // level: 0.5 + 0.4 + 0.1 is not exactly 1 in floating point.
        let fitness = HeadlineNumbers.fitnessLevel(levelsBySkill: Self.uniform(level))
        #expect(stats.hitPoints == rules.baseHitPoints + rules.hitPointsPerFitnessLevel * fitness)
        #expect(stats.prayerPool == rules.prayerPoolBase
            + level * rules.prayerPoolPerLevelNumerator / rules.prayerPoolPerLevelDenominator)
    }

    @Test("Each statistic reads only its source skills")
    func sources() {
        var levels = Self.uniform(10)
        levels[.core] = 40
        levels[.forearms] = 40
        levels[.conditioning] = 40
        let stats = CombatStatistics.project(levelsBySkill: levels)
        #expect(stats.accuracy == 40)
        #expect(stats.defence == 10)   // endurance 10, flexibility 10; conditioning is not a defence source
        #expect(stats.escape == 25)    // endurance 10, conditioning 40
        #expect(stats.maxHit == (10 * 9 + 40 * 2) / 11)
    }

    @Test("Missing skills count as level one, as headline numbers do")
    func missingSkills() {
        let stats = CombatStatistics.project(levelsBySkill: [:])
        #expect(stats.maxHit == 1)
        #expect(stats.prayer == 1)
        #expect(stats.hitPoints == CombatRules.default.baseHitPoints + CombatRules.default.hitPointsPerFitnessLevel)
    }

    @Test("Raising a lifting level never lowers max hit")
    func monotoneMaxHit() {
        var previous = 0
        for level in 1...99 {
            var levels = Self.uniform(10)
            levels[.back] = level
            let maxHit = CombatStatistics.project(levelsBySkill: levels).maxHit
            #expect(maxHit >= previous)
            previous = maxHit
        }
    }

    @Test("The frozen v1 rules are the default and are looked up by version")
    func frozenRules() {
        #expect(CombatRules.default == CombatRules.v1)
        #expect(CombatRules.supported(schemaVersion: 1) == CombatRules.v1)
        #expect(CombatRules.supported(schemaVersion: 2) == nil)
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter CombatStatisticsTests`
Expected: compile FAIL — `cannot find 'CombatStatistics' in scope`.

- [ ] **Step 3: Implement the rules**

Create `Sources/IronroadCore/CombatRules.swift`:

```swift
import Foundation

/// Every constant the fight uses. Frozen as `v1`; a fight opened under v1
/// replays under v1 forever, exactly as `RecoveryEnergyRules` promises for the
/// Energy ledger. All of these are calibration, none is a mechanic.
public struct CombatRules: Sendable, Equatable {
    public let schemaVersion: Int

    // Hit points and prayer.
    public let baseHitPoints: Int
    public let hitPointsPerFitnessLevel: Int
    public let prayerPoolBase: Int
    public let prayerPoolPerLevelNumerator: Int
    public let prayerPoolPerLevelDenominator: Int

    // Hitting.
    public let baseHitChancePercent: Int
    public let hitChancePerPointPercent: Int
    public let minimumHitChancePercent: Int
    public let maximumHitChancePercent: Int
    public let critBasePercent: Int
    public let critPerAccuracyPointNumerator: Int
    public let critPerAccuracyPointDenominator: Int
    public let maximumCritChancePercent: Int
    public let critMultiplierPercent: Int

    // Damage.
    public let maxHitScalePercent: Int
    public let varianceFloorPercent: Int
    public let superEffectivePercent: Int
    public let notVeryEffectivePercent: Int
    public let unarmedPower: Int

    // Parry.
    public let parryReductionBasePercent: Int
    public let parryReductionPerDefencePointNumerator: Int
    public let parryReductionPerDefencePointDenominator: Int
    public let maximumParryReductionPercent: Int
    public let blockChancePerDefencePointNumerator: Int
    public let blockChancePerDefencePointDenominator: Int
    public let maximumBlockChancePercent: Int

    // Running.
    public let escapeBasePercent: Int
    public let escapePerPointPercent: Int
    public let minimumEscapePercent: Int
    public let maximumEscapePercent: Int

    // Buffs and prayers.
    public let buffDurationRounds: Int
    public let redemptionThresholdPercent: Int
    public let redemptionHealPercent: Int

    // Death.
    public let keptItemsOnDeath: Int
    public let protectItemBonus: Int
    public let pileRotIntervalDays: Int

    // Compendium.
    public let killedRepeatedlyThreshold: Int

    public init(
        schemaVersion: Int = 1,
        baseHitPoints: Int = 20,
        hitPointsPerFitnessLevel: Int = 4,
        prayerPoolBase: Int = 4,
        prayerPoolPerLevelNumerator: Int = 1,
        prayerPoolPerLevelDenominator: Int = 2,
        baseHitChancePercent: Int = 70,
        hitChancePerPointPercent: Int = 1,
        minimumHitChancePercent: Int = 10,
        maximumHitChancePercent: Int = 95,
        critBasePercent: Int = 5,
        critPerAccuracyPointNumerator: Int = 1,
        critPerAccuracyPointDenominator: Int = 5,
        maximumCritChancePercent: Int = 30,
        critMultiplierPercent: Int = 150,
        maxHitScalePercent: Int = 3,
        varianceFloorPercent: Int = 85,
        superEffectivePercent: Int = 150,
        notVeryEffectivePercent: Int = 50,
        unarmedPower: Int = 4,
        parryReductionBasePercent: Int = 30,
        parryReductionPerDefencePointNumerator: Int = 1,
        parryReductionPerDefencePointDenominator: Int = 2,
        maximumParryReductionPercent: Int = 80,
        blockChancePerDefencePointNumerator: Int = 1,
        blockChancePerDefencePointDenominator: Int = 2,
        maximumBlockChancePercent: Int = 50,
        escapeBasePercent: Int = 50,
        escapePerPointPercent: Int = 2,
        minimumEscapePercent: Int = 10,
        maximumEscapePercent: Int = 95,
        buffDurationRounds: Int = 3,
        redemptionThresholdPercent: Int = 25,
        redemptionHealPercent: Int = 50,
        keptItemsOnDeath: Int = 3,
        protectItemBonus: Int = 1,
        pileRotIntervalDays: Int = 3,
        killedRepeatedlyThreshold: Int = 5
    ) {
        precondition(schemaVersion > 0)
        precondition(baseHitPoints > 0 && hitPointsPerFitnessLevel > 0)
        precondition(prayerPoolBase >= 0 && prayerPoolPerLevelNumerator >= 0 && prayerPoolPerLevelDenominator > 0)
        precondition(0 <= minimumHitChancePercent && minimumHitChancePercent <= baseHitChancePercent)
        precondition(baseHitChancePercent <= maximumHitChancePercent && maximumHitChancePercent <= 100)
        precondition(hitChancePerPointPercent >= 0)
        precondition(critBasePercent >= 0 && critPerAccuracyPointDenominator > 0 && maximumCritChancePercent <= 100)
        precondition(critMultiplierPercent >= 100)
        precondition(maxHitScalePercent >= 0)
        precondition(1 <= varianceFloorPercent && varianceFloorPercent <= 100)
        precondition(superEffectivePercent >= 100 && notVeryEffectivePercent <= 100 && notVeryEffectivePercent > 0)
        precondition(unarmedPower > 0)
        precondition(parryReductionBasePercent >= 0 && parryReductionPerDefencePointDenominator > 0)
        precondition(maximumParryReductionPercent <= 100 && maximumBlockChancePercent <= 100)
        precondition(blockChancePerDefencePointDenominator > 0)
        precondition(0 <= minimumEscapePercent && minimumEscapePercent <= escapeBasePercent)
        precondition(escapeBasePercent <= maximumEscapePercent && maximumEscapePercent <= 100)
        precondition(escapePerPointPercent >= 0)
        precondition(buffDurationRounds > 0)
        precondition(0 < redemptionThresholdPercent && redemptionThresholdPercent < 100)
        precondition(0 < redemptionHealPercent && redemptionHealPercent <= 100)
        precondition(keptItemsOnDeath >= 0 && protectItemBonus >= 0 && pileRotIntervalDays > 0)
        precondition(killedRepeatedlyThreshold >= 1)

        self.schemaVersion = schemaVersion
        self.baseHitPoints = baseHitPoints
        self.hitPointsPerFitnessLevel = hitPointsPerFitnessLevel
        self.prayerPoolBase = prayerPoolBase
        self.prayerPoolPerLevelNumerator = prayerPoolPerLevelNumerator
        self.prayerPoolPerLevelDenominator = prayerPoolPerLevelDenominator
        self.baseHitChancePercent = baseHitChancePercent
        self.hitChancePerPointPercent = hitChancePerPointPercent
        self.minimumHitChancePercent = minimumHitChancePercent
        self.maximumHitChancePercent = maximumHitChancePercent
        self.critBasePercent = critBasePercent
        self.critPerAccuracyPointNumerator = critPerAccuracyPointNumerator
        self.critPerAccuracyPointDenominator = critPerAccuracyPointDenominator
        self.maximumCritChancePercent = maximumCritChancePercent
        self.critMultiplierPercent = critMultiplierPercent
        self.maxHitScalePercent = maxHitScalePercent
        self.varianceFloorPercent = varianceFloorPercent
        self.superEffectivePercent = superEffectivePercent
        self.notVeryEffectivePercent = notVeryEffectivePercent
        self.unarmedPower = unarmedPower
        self.parryReductionBasePercent = parryReductionBasePercent
        self.parryReductionPerDefencePointNumerator = parryReductionPerDefencePointNumerator
        self.parryReductionPerDefencePointDenominator = parryReductionPerDefencePointDenominator
        self.maximumParryReductionPercent = maximumParryReductionPercent
        self.blockChancePerDefencePointNumerator = blockChancePerDefencePointNumerator
        self.blockChancePerDefencePointDenominator = blockChancePerDefencePointDenominator
        self.maximumBlockChancePercent = maximumBlockChancePercent
        self.escapeBasePercent = escapeBasePercent
        self.escapePerPointPercent = escapePerPointPercent
        self.minimumEscapePercent = minimumEscapePercent
        self.maximumEscapePercent = maximumEscapePercent
        self.buffDurationRounds = buffDurationRounds
        self.redemptionThresholdPercent = redemptionThresholdPercent
        self.redemptionHealPercent = redemptionHealPercent
        self.keptItemsOnDeath = keptItemsOnDeath
        self.protectItemBonus = protectItemBonus
        self.pileRotIntervalDays = pileRotIntervalDays
        self.killedRepeatedlyThreshold = killedRepeatedlyThreshold
    }

    /// Frozen. A fight opened under v1 replays under v1 after any later
    /// default changes.
    public static let v1 = CombatRules(schemaVersion: 1)
    public static let `default` = v1

    public static func supported(schemaVersion: Int) -> CombatRules? {
        switch schemaVersion {
        case v1.schemaVersion: v1
        default: nil
        }
    }
}
```

- [ ] **Step 4: Implement the projection**

Create `Sources/IronroadCore/CombatStatistics.swift`:

```swift
import Foundation

/// The six numbers a character brings to a fight, read from levels and
/// nothing else. Never trained directly; never stored.
public struct CombatStatistics: Codable, Sendable, Equatable {
    public let maxHit: Int
    public let accuracy: Int
    public let defence: Int
    public let hitPoints: Int
    public let escape: Int
    public let prayer: Int
    public let prayerPool: Int

    public init(
        maxHit: Int, accuracy: Int, defence: Int, hitPoints: Int,
        escape: Int, prayer: Int, prayerPool: Int
    ) {
        self.maxHit = maxHit
        self.accuracy = accuracy
        self.defence = defence
        self.hitPoints = hitPoints
        self.escape = escape
        self.prayer = prayer
        self.prayerPool = prayerPool
    }

    public static func project(
        levelsBySkill: [Skill: Int],
        rules: CombatRules = .default
    ) -> CombatStatistics {
        func level(_ skill: Skill) -> Int {
            max(LevelCurve.minimumLevel,
                min(LevelCurve.maximumLevel, levelsBySkill[skill] ?? LevelCurve.minimumLevel))
        }
        func mean(_ skills: [Skill]) -> Int {
            skills.reduce(0) { $0 + level($1) } / skills.count
        }

        let prayer = level(.prayer)
        let clampedLevels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level($0)) })
        let fitness = HeadlineNumbers.fitnessLevel(levelsBySkill: clampedLevels)

        return CombatStatistics(
            maxHit: mean(Skill.lifting),
            accuracy: mean([.core, .forearms, .conditioning]),
            defence: mean([.endurance, .flexibility]),
            hitPoints: rules.baseHitPoints + rules.hitPointsPerFitnessLevel * fitness,
            escape: mean([.endurance, .conditioning]),
            prayer: prayer,
            prayerPool: rules.prayerPoolBase
                + prayer * rules.prayerPoolPerLevelNumerator / rules.prayerPoolPerLevelDenominator
        )
    }
}
```

- [ ] **Step 5: Run the test and see it pass**

Run: `./scripts/test.sh --filter CombatStatisticsTests`
Expected: PASS, 8 tests (the parameterised test counts four).

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadCore/CombatRules.swift Sources/IronroadCore/CombatStatistics.swift Tests/IronroadCoreTests/CombatStatisticsTests.swift
git commit -m "Project combat statistics from levels under frozen v1 rules"
```

---

### Task 3: `DamageType`, `TypeChart` and `WornSlot`

**Parallelism:** independent; Tasks 4, 6, 8 depend on it.

**Files:**
- Create: `Sources/IronroadCore/DamageType.swift`
- Test: `Tests/IronroadCoreTests/TypeChartTests.swift`

**Interfaces:**
- Consumes: `CombatRules`.
- Produces: `DamageType` (`crush`, `pierce`, `slash`, `fire`); `TypeChart.Effectiveness` (`superEffective`, `neutral`, `notVeryEffective`); `TypeChart.effectiveness(of:weakness:resistances:)`; `TypeChart.multiplierPercent(_:rules:)`; `WornSlot` — the eleven slots in the character contract's order.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/TypeChartTests.swift`:

```swift
import Testing

@testable import IronroadCore

@Suite("Type chart")
struct TypeChartTests {

    @Test("The weakness is super effective, a resistance is not very effective, the rest neutral",
          arguments: DamageType.allCases)
    func table(attack: DamageType) {
        let effectiveness = TypeChart.effectiveness(
            of: attack, weakness: .crush, resistances: [.slash, .pierce]
        )
        switch attack {
        case .crush: #expect(effectiveness == .superEffective)
        case .slash, .pierce: #expect(effectiveness == .notVeryEffective)
        case .fire: #expect(effectiveness == .neutral)
        }
    }

    @Test("Multipliers come from the rules")
    func multipliers() {
        let rules = CombatRules.default
        #expect(TypeChart.multiplierPercent(.superEffective, rules: rules) == rules.superEffectivePercent)
        #expect(TypeChart.multiplierPercent(.neutral, rules: rules) == 100)
        #expect(TypeChart.multiplierPercent(.notVeryEffective, rules: rules) == rules.notVeryEffectivePercent)
    }

    @Test("Eleven worn slots in the character contract's order")
    func wornSlots() {
        #expect(WornSlot.allCases.map(\.rawValue) == [
            "head", "cape", "neck", "ammunition", "weapon", "body",
            "shield", "legs", "hands", "feet", "ring"
        ])
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter TypeChartTests`
Expected: compile FAIL — `cannot find 'DamageType' in scope`.

- [ ] **Step 3: Implement**

Create `Sources/IronroadCore/DamageType.swift`:

```swift
import Foundation

public enum DamageType: String, Codable, CaseIterable, Sendable, Hashable {
    case crush
    case pierce
    case slash
    case fire
}

/// The living world document's weakness table, made a type chart.
public enum TypeChart {
    public enum Effectiveness: String, Codable, Sendable, Equatable {
        case superEffective
        case neutral
        case notVeryEffective
    }

    public static func effectiveness(
        of attack: DamageType,
        weakness: DamageType,
        resistances: Set<DamageType>
    ) -> Effectiveness {
        if attack == weakness { return .superEffective }
        if resistances.contains(attack) { return .notVeryEffective }
        return .neutral
    }

    public static func multiplierPercent(
        _ effectiveness: Effectiveness,
        rules: CombatRules
    ) -> Int {
        switch effectiveness {
        case .superEffective: rules.superEffectivePercent
        case .neutral: 100
        case .notVeryEffective: rules.notVeryEffectivePercent
        }
    }
}

/// The eleven equipment slots. Order is owned by the character contract §2.8
/// and mirrored here; `PhoneWornSlot` in the app must match it.
public enum WornSlot: String, Codable, CaseIterable, Sendable, Hashable {
    case head
    case cape
    case neck
    case ammunition
    case weapon
    case body
    case shield
    case legs
    case hands
    case feet
    case ring
}
```

- [ ] **Step 4: Run the test and see it pass**

Run: `./scripts/test.sh --filter TypeChartTests`
Expected: PASS, 6 tests.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/DamageType.swift Tests/IronroadCoreTests/TypeChartTests.swift
git commit -m "Add damage types, the type chart and the eleven worn slots"
```

---

### Task 4: The item model and catalogue

**Parallelism:** depends on Task 3. Tasks 6, 8, 11, 12 depend on it.

**Files:**
- Create: `Sources/IronroadCore/Item.swift`, `Sources/IronroadCore/ItemCatalog.swift`
- Test: `Tests/IronroadCoreTests/ItemCatalogTests.swift`

**Interfaces:**
- Consumes: `Skill`, `DamageType`, `WornSlot`, `CombatRules`.
- Produces: `ItemID` (a `String` raw-value struct, string-literal expressible, `Codable`, `Hashable`); `ItemKind` (`weapon`, `armour`, `food`, `potion`, `coin`, `cosmetic`); `EquipRequirement(skill:level:)`; `WeaponMove(name:power:type:)`; `PotionEffect` (`strength`, `accuracy`, `defence`); `ItemDefinition` (fields below); `ItemStack(itemID:quantity:)`; `ItemCatalog.all`, `ItemCatalog.item(_:)`, `ItemCatalog.coins`, `ItemCatalog.unarmedMoves(rules:)`, `ItemCatalog.canEquip(_:levelsBySkill:)`, `ItemCatalog.maximumWeaponRequirementSharePercent`.

**Why:** the spec's four separable gear stats, the per-skill equip requirement, the mapping rule (a weapon names a lifting skill; armour names endurance or flexibility) and the spread rule, all as data with tests over the whole catalogue. The Ironbound Barbell is bridged in as an item so it can be wielded; its XP boost stays on the existing `EquipmentCatalog` path and it is the one `ledgerSide` item.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/ItemCatalogTests.swift`:

```swift
import Testing

@testable import IronroadCore

@Suite("Item catalogue")
struct ItemCatalogTests {

    static let weapons = ItemCatalog.all.filter { $0.kind == .weapon }
    static let armour = ItemCatalog.all.filter { $0.kind == .armour }

    @Test("Every id is unique and every lookup round-trips")
    func uniqueIDs() {
        let ids = ItemCatalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        for item in ItemCatalog.all {
            #expect(ItemCatalog.item(item.id) == item)
        }
        #expect(ItemCatalog.item("no_such_item") == nil)
    }

    @Test("Every weapon carries exactly two moves of one type and names a lifting skill")
    func weaponsAreWellFormed() {
        for weapon in Self.weapons {
            #expect(weapon.moves.count == 2, "\(weapon.id.rawValue)")
            #expect(Set(weapon.moves.map(\.type)).count == 1, "\(weapon.id.rawValue)")
            #expect(weapon.slot == .weapon)
            #expect(weapon.requirement?.skill.isLifting == true, "\(weapon.id.rawValue)")
        }
    }

    @Test("Every armour piece names endurance or flexibility and has defence")
    func armourIsWellFormed() {
        for piece in Self.armour {
            #expect(piece.defence > 0, "\(piece.id.rawValue)")
            #expect([Skill.endurance, .flexibility].contains(piece.requirement?.skill), "\(piece.id.rawValue)")
            #expect(piece.slot != nil && piece.slot != .weapon)
        }
    }

    @Test("Weapon requirements spread across skills")
    func weaponSpread() {
        var counts: [Skill: Int] = [:]
        for weapon in Self.weapons {
            counts[weapon.requirement!.skill, default: 0] += 1
        }
        let share = ItemCatalog.maximumWeaponRequirementSharePercent
        for (skill, count) in counts {
            #expect(count * 100 <= Self.weapons.count * share, "\(skill.rawValue) carries \(count) of \(Self.weapons.count)")
        }
    }

    @Test("No armour set asks one skill for every piece")
    func setsSpread() {
        let sets = Dictionary(grouping: Self.armour.filter { $0.setID != nil }, by: { $0.setID! })
        #expect(!sets.isEmpty)
        for (setID, pieces) in sets {
            let skills = Set(pieces.compactMap { $0.requirement?.skill })
            #expect(skills.count >= 2, "set \(setID) names only \(skills)")
        }
    }

    @Test("A requirement gates equipping and nothing else")
    func canEquip() {
        let maul = ItemCatalog.item("iron_maul")!
        var levels: [Skill: Int] = [.back: 24]
        #expect(!ItemCatalog.canEquip(maul, levelsBySkill: levels))
        levels[.back] = 25
        #expect(ItemCatalog.canEquip(maul, levelsBySkill: levels))
        let bread = ItemCatalog.item("bread")!
        #expect(ItemCatalog.canEquip(bread, levelsBySkill: [:]))
    }

    @Test("The Barbell is the only ledger-side item and is wieldable at level one")
    func barbellBridge() {
        let ledgerSide = ItemCatalog.all.filter(\.ledgerSide)
        #expect(ledgerSide.map(\.id) == ["ironbound_barbell"])
        #expect(ledgerSide[0].requirement == EquipRequirement(skill: .chest, level: 1))
    }

    @Test("Unarmed moves come from the rules")
    func unarmed() {
        let moves = ItemCatalog.unarmedMoves(rules: .default)
        #expect(moves.count == 2)
        #expect(moves.allSatisfy { $0.power == CombatRules.default.unarmedPower && $0.type == .crush })
    }

    @Test("Food heals, potions buff, coins are coins")
    func consumables() {
        for item in ItemCatalog.all {
            switch item.kind {
            case .food: #expect(item.heals > 0 && item.potion == nil)
            case .potion: #expect(item.potion != nil && item.potionPercent > 0 && item.heals == 0)
            case .coin: #expect(item.id == ItemCatalog.coins && item.sellPrice == 1)
            case .weapon, .armour, .cosmetic: #expect(item.heals == 0 && item.potion == nil)
            }
        }
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter ItemCatalogTests`
Expected: compile FAIL — `cannot find 'ItemCatalog' in scope`.

- [ ] **Step 3: Implement the model**

Create `Sources/IronroadCore/Item.swift`:

```swift
import Foundation

/// A catalogue item id. A struct rather than an enum because the catalogue is
/// content that grows by the dozen; the registry test proves every id resolves.
public struct ItemID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
}

public enum ItemKind: String, Codable, Sendable, CaseIterable {
    case weapon
    case armour
    case food
    case potion
    case coin
    case cosmetic
}

/// One skill and a level. Below it the item can be held, sold and admired,
/// and not worn.
public struct EquipRequirement: Codable, Sendable, Equatable {
    public let skill: Skill
    public let level: Int

    public init(skill: Skill, level: Int) {
        self.skill = skill
        self.level = level
    }
}

public struct WeaponMove: Codable, Sendable, Equatable {
    public let name: String
    public let power: Int
    public let type: DamageType

    public init(name: String, power: Int, type: DamageType) {
        self.name = name
        self.power = power
        self.type = type
    }
}

/// What a fight-side potion, or a prayer, does for a few rounds.
public enum PotionEffect: String, Codable, Sendable, Equatable {
    case strength
    case accuracy
    case defence
}

public struct ItemDefinition: Codable, Sendable, Equatable, Identifiable {
    public let id: ItemID
    public let name: String
    public let kind: ItemKind
    public let slot: WornSlot?
    public let requirement: EquipRequirement?
    public let setID: String?
    public let moves: [WeaponMove]
    public let defence: Int
    public let heals: Int
    public let potion: PotionEffect?
    public let potionPercent: Int
    public let sellPrice: Int
    /// True for an item that touches the XP ledger. Such an item never appears
    /// in a fight drop table; Task 11 proves it.
    public let ledgerSide: Bool
    public let assetName: String

    public init(
        id: ItemID, name: String, kind: ItemKind, slot: WornSlot? = nil,
        requirement: EquipRequirement? = nil, setID: String? = nil,
        moves: [WeaponMove] = [], defence: Int = 0, heals: Int = 0,
        potion: PotionEffect? = nil, potionPercent: Int = 0,
        sellPrice: Int, ledgerSide: Bool = false, assetName: String
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.slot = slot
        self.requirement = requirement
        self.setID = setID
        self.moves = moves
        self.defence = defence
        self.heals = heals
        self.potion = potion
        self.potionPercent = potionPercent
        self.sellPrice = sellPrice
        self.ledgerSide = ledgerSide
        self.assetName = assetName
    }
}

public struct ItemStack: Codable, Sendable, Equatable, Hashable {
    public let itemID: ItemID
    public let quantity: Int

    public init(itemID: ItemID, quantity: Int) {
        self.itemID = itemID
        self.quantity = quantity
    }
}
```

- [ ] **Step 4: Implement the catalogue**

Create `Sources/IronroadCore/ItemCatalog.swift`:

```swift
import Foundation

/// The item content. Weapons name a lifting skill because they feed max hit;
/// armour names endurance or flexibility because it feeds defence. That is
/// RuneScape's own mapping, and `ItemCatalogTests` holds both it and the
/// spread rule.
public enum ItemCatalog {
    public static let coins: ItemID = "coins"
    public static let maximumWeaponRequirementSharePercent = 25

    private static func weapon(
        _ id: ItemID, _ name: String, _ skill: Skill, _ level: Int,
        _ type: DamageType, _ first: (String, Int), _ second: (String, Int),
        sell: Int, ledgerSide: Bool = false
    ) -> ItemDefinition {
        ItemDefinition(
            id: id, name: name, kind: .weapon, slot: .weapon,
            requirement: EquipRequirement(skill: skill, level: level),
            moves: [
                WeaponMove(name: first.0, power: first.1, type: type),
                WeaponMove(name: second.0, power: second.1, type: type)
            ],
            sellPrice: sell, ledgerSide: ledgerSide, assetName: "Item_\(id.rawValue)"
        )
    }

    private static func armour(
        _ id: ItemID, _ name: String, _ slot: WornSlot, _ set: String,
        _ skill: Skill, _ level: Int, defence: Int, sell: Int
    ) -> ItemDefinition {
        ItemDefinition(
            id: id, name: name, kind: .armour, slot: slot,
            requirement: EquipRequirement(skill: skill, level: level), setID: set,
            defence: defence, sellPrice: sell, assetName: "Item_\(id.rawValue)"
        )
    }

    private static func food(_ id: ItemID, _ name: String, heals: Int, sell: Int) -> ItemDefinition {
        ItemDefinition(id: id, name: name, kind: .food, heals: heals, sellPrice: sell,
                       assetName: "Item_\(id.rawValue)")
    }

    private static func potion(
        _ id: ItemID, _ name: String, _ effect: PotionEffect, percent: Int, sell: Int
    ) -> ItemDefinition {
        ItemDefinition(id: id, name: name, kind: .potion, potion: effect,
                       potionPercent: percent, sellPrice: sell, assetName: "Item_\(id.rawValue)")
    }

    public static let all: [ItemDefinition] = [
        // Weapons, tier one.
        weapon("moor_cudgel", "Moor Cudgel", .back, 1, .crush, ("Clout", 8), ("Heavy Clout", 10), sell: 12),
        weapon("rusted_dirk", "Rusted Dirk", .forearms, 1, .pierce, ("Stab", 7), ("Lunge", 9), sell: 10),
        weapon("wood_axe", "Woodcutter's Axe", .shoulders, 5, .slash, ("Chop", 9), ("Cleave", 11), sell: 14),
        weapon("pitch_torch", "Pitch Torch", .triceps, 5, .fire, ("Scorch", 7), ("Flare", 9), sell: 10),
        // Weapons, tier two.
        weapon("iron_maul", "Iron Maul", .back, 25, .crush, ("Heavy Blow", 16), ("Stagger", 12), sell: 60),
        weapon("ash_spear", "Ash Spear", .chest, 20, .pierce, ("Thrust", 14), ("Lunge", 17), sell: 55),
        weapon("quarry_blade", "Quarry Blade", .biceps, 25, .slash, ("Slash", 15), ("Riposte", 13), sell: 60),
        weapon("ember_brand", "Ember Brand", .shoulders, 30, .fire, ("Sear", 15), ("Blaze", 18), sell: 65),
        // Weapons, tier three.
        weapon("reeve_hammer", "Reeve's Hammer", .quads, 55, .crush, ("Crush", 24), ("Earthshaker", 28), sell: 220),
        weapon("hart_spear", "Hart Spear", .glutes, 50, .pierce, ("Pierce", 22), ("Impale", 26), sell: 210),
        weapon("abbot_blade", "Abbot's Blade", .hamstrings, 55, .slash, ("Rend", 23), ("Sunder", 27), sell: 220),
        weapon("ash_king_brand", "Ash King's Brand", .calves, 60, .fire, ("Immolate", 24), ("Conflagration", 28), sell: 240),
        // The first vertical slice's weapon, bridged. Its XP boost lives on
        // `EquipmentCatalog`; here it is a crush weapon anyone can wield.
        weapon("ironbound_barbell", "Ironbound Barbell", .chest, 1, .crush, ("Press", 9), ("Slam", 11), sell: 40, ledgerSide: true),
        // Armour: leather, chain, plate.
        armour("leather_jerkin", "Leather Jerkin", .body, "leather", .endurance, 1, defence: 6, sell: 8),
        armour("leather_hood", "Leather Hood", .head, "leather", .flexibility, 1, defence: 3, sell: 5),
        armour("leather_leggings", "Leather Leggings", .legs, "leather", .flexibility, 5, defence: 4, sell: 6),
        armour("chain_hauberk", "Chain Hauberk", .body, "chain", .endurance, 25, defence: 14, sell: 50),
        armour("chain_coif", "Chain Coif", .head, "chain", .flexibility, 20, defence: 7, sell: 30),
        armour("chain_leggings", "Chain Leggings", .legs, "chain", .flexibility, 30, defence: 10, sell: 40),
        armour("plate_cuirass", "Plate Cuirass", .body, "plate", .endurance, 55, defence: 24, sell: 200),
        armour("plate_helm", "Plate Helm", .head, "plate", .flexibility, 50, defence: 12, sell: 120),
        armour("plate_greaves", "Plate Greaves", .legs, "plate", .flexibility, 60, defence: 18, sell: 160),
        // Food.
        food("bread", "Bread", heals: 12, sell: 2),
        food("stew", "Stew", heals: 30, sell: 6),
        food("pie", "Pie", heals: 60, sell: 15),
        // Potions, fight-side only. The spec's Bonus XP and Preservation
        // potions are ledger-side and are not items here.
        potion("strength_draught", "Strength Draught", .strength, percent: 20, sell: 8),
        potion("hawkeye_tonic", "Hawkeye Tonic", .accuracy, percent: 15, sell: 8),
        potion("stoneskin_draught", "Stoneskin Draught", .defence, percent: 20, sell: 8),
        // Coins and one cosmetic.
        ItemDefinition(id: coins, name: "Coins", kind: .coin, sellPrice: 1, assetName: "Item_coins"),
        ItemDefinition(id: "tattered_cape", name: "Tattered Cape", kind: .cosmetic, slot: .cape,
                       sellPrice: 3, assetName: "Item_tattered_cape")
    ]

    private static let byID: [ItemID: ItemDefinition] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func item(_ id: ItemID) -> ItemDefinition? {
        byID[id]
    }

    public static func unarmedMoves(rules: CombatRules) -> [WeaponMove] {
        [
            WeaponMove(name: "Punch", power: rules.unarmedPower, type: .crush),
            WeaponMove(name: "Kick", power: rules.unarmedPower, type: .crush)
        ]
    }

    /// True when the item has no requirement or the named skill is at least
    /// the named level. A missing skill counts as level one.
    public static func canEquip(_ item: ItemDefinition, levelsBySkill: [Skill: Int]) -> Bool {
        guard let requirement = item.requirement else { return true }
        return (levelsBySkill[requirement.skill] ?? LevelCurve.minimumLevel) >= requirement.level
    }
}
```

- [ ] **Step 5: Run the test and see it pass**

Run: `./scripts/test.sh --filter ItemCatalogTests`
Expected: PASS, 9 tests.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadCore/Item.swift Sources/IronroadCore/ItemCatalog.swift Tests/IronroadCoreTests/ItemCatalogTests.swift
git commit -m "Add the item catalogue with per-skill equip requirements"
```

---

### Task 5: Prayers

**Parallelism:** depends on Task 4 (for `PotionEffect`). Task 9 depends on it.

**Files:**
- Create: `Sources/IronroadCore/Prayer.swift`
- Test: `Tests/IronroadCoreTests/PrayerRegistryTests.swift`

**Interfaces:**
- Produces: `PrayerID` (string raw-value struct like `ItemID`); `PrayerEffect` (`protectItem`, `buff(PotionEffect, percent: Int)`, `redemption`); `Prayer(id:name:unlockLevel:cost:effect:)`; `PrayerRegistry.all`, `PrayerRegistry.prayer(_:)`, `PrayerRegistry.unlocked(atLevel:) -> [Prayer]`.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/PrayerRegistryTests.swift`:

```swift
import Testing

@testable import IronroadCore

@Suite("Prayer registry")
struct PrayerRegistryTests {

    @Test("Five prayers, ascending unlock levels, every id unique")
    func shape() {
        let all = PrayerRegistry.all
        #expect(all.count == 5)
        #expect(all.map(\.unlockLevel) == all.map(\.unlockLevel).sorted())
        #expect(Set(all.map(\.id)).count == 5)
        #expect(all.allSatisfy { $0.cost > 0 })
    }

    @Test("Protect Item is the first prayer and Redemption the last")
    func order() {
        #expect(PrayerRegistry.all.first?.effect == .protectItem)
        #expect(PrayerRegistry.all.last?.effect == .redemption)
    }

    @Test("Unlocked prayers are those at or below the level")
    func unlocked() {
        let first = PrayerRegistry.all[0]
        #expect(PrayerRegistry.unlocked(atLevel: first.unlockLevel - 1).isEmpty)
        #expect(PrayerRegistry.unlocked(atLevel: first.unlockLevel).map(\.id) == [first.id])
        #expect(PrayerRegistry.unlocked(atLevel: 99).count == 5)
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter PrayerRegistryTests`
Expected: compile FAIL — `cannot find 'PrayerRegistry' in scope`.

- [ ] **Step 3: Implement**

Create `Sources/IronroadCore/Prayer.swift`:

```swift
import Foundation

public struct PrayerID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
}

public enum PrayerEffect: Codable, Sendable, Equatable {
    /// Keep a fourth item on death. Lasts the fight.
    case protectItem
    /// Ward, Strength and Eagle Eye: a buff for `CombatRules.buffDurationRounds`.
    case buff(PotionEffect, percent: Int)
    /// Restore hit points once when they fall below the rules' threshold.
    case redemption
}

public struct Prayer: Codable, Sendable, Equatable, Identifiable {
    public let id: PrayerID
    public let name: String
    public let unlockLevel: Int
    public let cost: Int
    public let effect: PrayerEffect

    public init(id: PrayerID, name: String, unlockLevel: Int, cost: Int, effect: PrayerEffect) {
        self.id = id
        self.name = name
        self.unlockLevel = unlockLevel
        self.cost = cost
        self.effect = effect
    }
}

/// RuneScape's drain and Pokémon's PP in one pool: each cast costs points
/// from a pool sized by the prayer level and full at every fight's start.
public enum PrayerRegistry {
    public static let all: [Prayer] = [
        Prayer(id: "protect_item", name: "Protect Item", unlockLevel: 10, cost: 5, effect: .protectItem),
        Prayer(id: "ward", name: "Ward", unlockLevel: 20, cost: 6, effect: .buff(.defence, percent: 30)),
        Prayer(id: "strength", name: "Strength", unlockLevel: 35, cost: 8, effect: .buff(.strength, percent: 25)),
        Prayer(id: "eagle_eye", name: "Eagle Eye", unlockLevel: 50, cost: 8, effect: .buff(.accuracy, percent: 15)),
        Prayer(id: "redemption", name: "Redemption", unlockLevel: 70, cost: 12, effect: .redemption)
    ]

    private static let byID: [PrayerID: Prayer] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func prayer(_ id: PrayerID) -> Prayer? {
        byID[id]
    }

    public static func unlocked(atLevel level: Int) -> [Prayer] {
        all.filter { $0.unlockLevel <= level }
    }
}
```

- [ ] **Step 4: Run the test and see it pass**

Run: `./scripts/test.sh --filter PrayerRegistryTests`
Expected: PASS, 3 tests.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/Prayer.swift Tests/IronroadCoreTests/PrayerRegistryTests.swift
git commit -m "Add the five prayers and their pool"
```

---

### Task 6: Species and the registry

**Parallelism:** depends on Tasks 3 and 4. Tasks 7, 8, 11, 13 depend on it.

**Files:**
- Create: `Sources/IronroadCore/Species.swift`, `Sources/IronroadCore/SpeciesRegistry.swift`
- Test: `Tests/IronroadCoreTests/SpeciesRegistryTests.swift`

**Interfaces:**
- Consumes: `DamageType`, `ItemID`, `ItemCatalog`.
- Produces: `SpeciesID` (string raw-value struct); `Lean` (`maxHit` = `"max_hit"`, `accuracy`, `defence`); `EnemyMove(name:power:tell:)`; `EnemyPattern` (`uniform`, `cycle`, `heaviestEvery(rounds:)`); `DropEntry(itemID:minimum:maximum:perMille:)`; `DropTable(coinsMinimum:coinsMaximum:entries:)`; `Species` (fields below); `SpeciesRegistry.all`, `.bosses`, `.lesser`, `.species(_:)`, `.eligible(biome:maximumTier:)`.

**Why:** the world contract's nine bosses keep their ids, tiers, leans and weaknesses; nine lesser species join them in the same shape with biome eligibility, moves, a pattern and tells. Every boss's heaviest move has a tell; a species' lean is its highest statistic, so "a max-hit species hits hard and rarely" is a property of the data the test can hold.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/SpeciesRegistryTests.swift`:

```swift
import Testing

@testable import IronroadCore

@Suite("Species registry")
struct SpeciesRegistryTests {

    @Test("Nine bosses keep the world contract's ids, tiers, leans and weaknesses")
    func bossesMatchTheContract() {
        let expected: [(String, Int, Lean, DamageType)] = [
            ("anvil", 1, .maxHit, .crush), ("warden", 1, .defence, .pierce),
            ("ash_king", 2, .accuracy, .fire), ("cairn_wight", 2, .defence, .crush),
            ("reeve", 3, .maxHit, .slash), ("pale_hart", 3, .accuracy, .pierce),
            ("moss_witch", 1, .accuracy, .fire), ("quarry_king", 2, .maxHit, .slash),
            ("drowned_abbot", 3, .defence, .crush)
        ]
        let bosses = SpeciesRegistry.bosses
        #expect(bosses.count == 9)
        for (index, row) in expected.enumerated() {
            #expect(bosses[index].id.rawValue == row.0)
            #expect(bosses[index].tier == row.1)
            #expect(bosses[index].lean == row.2)
            #expect(bosses[index].weakness == row.3)
            #expect(bosses[index].isBoss)
        }
    }

    @Test("Every tier's bosses cover all three leans")
    func tiersCoverLeans() {
        for tier in 1...3 {
            let leans = Set(SpeciesRegistry.bosses.filter { $0.tier == tier }.map(\.lean))
            #expect(leans == Set(Lean.allCases), "tier \(tier)")
        }
    }

    @Test("A species leans on its highest statistic and never resists its weakness",
          arguments: SpeciesRegistry.all)
    func leanIsHighest(species: Species) {
        let highest: Lean
        if species.maxHit >= species.accuracy && species.maxHit >= species.defence {
            highest = .maxHit
        } else if species.accuracy >= species.defence {
            highest = .accuracy
        } else {
            highest = .defence
        }
        #expect(species.lean == highest)
        #expect(!species.resistances.contains(species.weakness))
        #expect(species.hitPoints > 0 && (2...3).contains(species.moves.count))
        #expect(species.escapeThreshold >= 0)
    }

    @Test("Every boss's heaviest move carries a tell, and no tell contains a digit",
          arguments: SpeciesRegistry.all)
    func tells(species: Species) {
        let heaviest = species.moves.max { $0.power < $1.power }!
        if species.isBoss {
            #expect(heaviest.tell != nil, species.id.rawValue)
        }
        for move in species.moves {
            if let tell = move.tell {
                #expect(!tell.contains(where: \.isNumber), tell)
                #expect(tell.hasSuffix("."), tell)
            }
        }
    }

    @Test("Lesser species name biomes; bosses name none; every biome has something to meet")
    func biomes() {
        for species in SpeciesRegistry.lesser {
            #expect(!species.biomes.isEmpty, species.id.rawValue)
        }
        for boss in SpeciesRegistry.bosses {
            #expect(boss.biomes.isEmpty, boss.id.rawValue)
        }
        for biome in ["lowland_moor", "basalt_quarry", "pine_scarp", "flooded_causeway",
                      "shingle_coast", "still_grove", "forge_road", "high_fell"] {
            #expect(!SpeciesRegistry.eligible(biome: biome, maximumTier: 3).isEmpty, biome)
        }
        #expect(SpeciesRegistry.eligible(biome: "lowland_moor", maximumTier: 1).allSatisfy { $0.tier == 1 })
    }

    @Test("Every drop names a catalogue item and every id is unique")
    func drops() {
        let ids = SpeciesRegistry.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        for species in SpeciesRegistry.all {
            #expect(species.drops.coinsMinimum <= species.drops.coinsMaximum)
            for entry in species.drops.entries {
                #expect(ItemCatalog.item(entry.itemID) != nil, "\(species.id.rawValue) drops \(entry.itemID.rawValue)")
                #expect(entry.minimum >= 1 && entry.minimum <= entry.maximum)
                #expect((1...1_000).contains(entry.perMille))
            }
        }
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter SpeciesRegistryTests`
Expected: compile FAIL — `cannot find 'SpeciesRegistry' in scope`.

- [ ] **Step 3: Implement the model**

Create `Sources/IronroadCore/Species.swift`:

```swift
import Foundation

public struct SpeciesID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
}

/// Which statistic a species' attacks test. Raw values match the world
/// contract's `lean` column.
public enum Lean: String, Codable, Sendable, CaseIterable, Hashable {
    case maxHit = "max_hit"
    case accuracy
    case defence
}

public struct EnemyMove: Codable, Sendable, Equatable {
    public let name: String
    public let power: Int
    /// One line of flavour shown the round before this move lands, or nil for
    /// a move with no tell. Never a number.
    public let tell: String?

    public init(name: String, power: Int, tell: String? = nil) {
        self.name = name
        self.power = power
        self.tell = tell
    }
}

/// How a species chooses its next move.
public enum EnemyPattern: Codable, Sendable, Equatable {
    case uniform
    case cycle
    /// The heaviest move on every `rounds`-th round, a uniform draw among the
    /// rest otherwise.
    case heaviestEvery(rounds: Int)
}

public struct DropEntry: Codable, Sendable, Equatable {
    public let itemID: ItemID
    public let minimum: Int
    public let maximum: Int
    public let perMille: Int

    public init(itemID: ItemID, minimum: Int = 1, maximum: Int = 1, perMille: Int) {
        self.itemID = itemID
        self.minimum = minimum
        self.maximum = maximum
        self.perMille = perMille
    }
}

public struct DropTable: Codable, Sendable, Equatable {
    public let coinsMinimum: Int
    public let coinsMaximum: Int
    public let entries: [DropEntry]

    public init(coinsMinimum: Int, coinsMaximum: Int, entries: [DropEntry]) {
        self.coinsMinimum = coinsMinimum
        self.coinsMaximum = coinsMaximum
        self.entries = entries
    }
}

/// One entry in the registry. The card, the fight and the compendium all
/// render from it; there is no second copy to drift.
public struct Species: Codable, Sendable, Equatable, Identifiable {
    public let id: SpeciesID
    public let name: String
    public let kind: String
    public let tier: Int
    public let biomes: [String]
    public let lean: Lean
    public let weakness: DamageType
    public let resistances: [DamageType]
    public let maxHit: Int
    public let accuracy: Int
    public let defence: Int
    public let hitPoints: Int
    public let moves: [EnemyMove]
    public let pattern: EnemyPattern
    public let escapeThreshold: Int
    public let art: String
    public let drops: DropTable
    public let isBoss: Bool

    public init(
        id: SpeciesID, name: String, kind: String, tier: Int, biomes: [String],
        lean: Lean, weakness: DamageType, resistances: [DamageType],
        maxHit: Int, accuracy: Int, defence: Int, hitPoints: Int,
        moves: [EnemyMove], pattern: EnemyPattern, escapeThreshold: Int,
        art: String, drops: DropTable, isBoss: Bool
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.tier = tier
        self.biomes = biomes
        self.lean = lean
        self.weakness = weakness
        self.resistances = resistances
        self.maxHit = maxHit
        self.accuracy = accuracy
        self.defence = defence
        self.hitPoints = hitPoints
        self.moves = moves
        self.pattern = pattern
        self.escapeThreshold = escapeThreshold
        self.art = art
        self.drops = drops
        self.isBoss = isBoss
    }
}
```

- [ ] **Step 4: Implement the registry**

Create `Sources/IronroadCore/SpeciesRegistry.swift`:

```swift
import Foundation

/// Nine bosses, in the world contract §2.8's order with its ids, tiers,
/// leans and weaknesses, and nine lesser species. Statistics per tier are
/// calibration; the lean is always the highest of the three, and every
/// boss's heaviest move carries a tell.
public enum SpeciesRegistry {
    private static func drop(_ id: ItemID, _ perMille: Int, _ minimum: Int = 1, _ maximum: Int = 1) -> DropEntry {
        DropEntry(itemID: id, minimum: minimum, maximum: maximum, perMille: perMille)
    }

    public static let all: [Species] = [
        // Bosses.
        Species(
            id: "anvil", name: "The Anvil", kind: "Construct", tier: 1, biomes: [],
            lean: .maxHit, weakness: .crush, resistances: [.slash, .pierce],
            maxHit: 34, accuracy: 20, defence: 24, hitPoints: 120,
            moves: [EnemyMove(name: "Chain Lash", power: 9),
                    EnemyMove(name: "Hammerfall", power: 14, tell: "The Anvil rears up.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 30, art: "boss_anvil",
            drops: DropTable(coinsMinimum: 40, coinsMaximum: 90, entries: [
                drop("iron_maul", 250), drop("chain_hauberk", 200), drop("stew", 600, 1, 3),
                drop("strength_draught", 300), drop("tattered_cape", 100)
            ]),
            isBoss: true
        ),
        Species(
            id: "warden", name: "The Drowned Warden", kind: "Revenant", tier: 1, biomes: [],
            lean: .defence, weakness: .pierce, resistances: [.crush, .fire],
            maxHit: 20, accuracy: 22, defence: 36, hitPoints: 140,
            moves: [EnemyMove(name: "Drowned Grip", power: 9),
                    EnemyMove(name: "Tidal Slam", power: 13, tell: "The Warden rises from the water.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 30, art: "boss_warden",
            drops: DropTable(coinsMinimum: 40, coinsMaximum: 90, entries: [
                drop("ash_spear", 250), drop("chain_coif", 200), drop("stew", 600, 1, 3),
                drop("stoneskin_draught", 300)
            ]),
            isBoss: true
        ),
        Species(
            id: "ash_king", name: "The Ash King", kind: "Sovereign", tier: 2, biomes: [],
            lean: .accuracy, weakness: .fire, resistances: [.crush],
            maxHit: 36, accuracy: 52, defence: 38, hitPoints: 220,
            moves: [EnemyMove(name: "Cinder", power: 14),
                    EnemyMove(name: "Ashfall", power: 20, tell: "The Ash King spreads his cloak.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 50, art: "boss_ash_king",
            drops: DropTable(coinsMinimum: 90, coinsMaximum: 180, entries: [
                drop("ash_king_brand", 120), drop("ember_brand", 250), drop("chain_leggings", 250),
                drop("pie", 500, 1, 2), drop("hawkeye_tonic", 300)
            ]),
            isBoss: true
        ),
        Species(
            id: "cairn_wight", name: "The Cairn Wight", kind: "Wight", tier: 2, biomes: [],
            lean: .defence, weakness: .crush, resistances: [.pierce, .slash],
            maxHit: 38, accuracy: 34, defence: 54, hitPoints: 240,
            moves: [EnemyMove(name: "Chill", power: 13),
                    EnemyMove(name: "Cairn Crush", power: 19, tell: "The Cairn Wight gathers the cold.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 50, art: "boss_cairn_wight",
            drops: DropTable(coinsMinimum: 90, coinsMaximum: 180, entries: [
                drop("iron_maul", 250), drop("chain_hauberk", 250), drop("pie", 500, 1, 2),
                drop("stoneskin_draught", 300)
            ]),
            isBoss: true
        ),
        Species(
            id: "reeve", name: "The Iron Reeve", kind: "Knight", tier: 3, biomes: [],
            lean: .maxHit, weakness: .slash, resistances: [.pierce, .fire],
            maxHit: 70, accuracy: 50, defence: 56, hitPoints: 360,
            moves: [EnemyMove(name: "Iron Stroke", power: 20),
                    EnemyMove(name: "Judgement", power: 30, tell: "The Reeve raises the great blade.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 70, art: "boss_reeve",
            drops: DropTable(coinsMinimum: 200, coinsMaximum: 400, entries: [
                drop("reeve_hammer", 120), drop("plate_cuirass", 150), drop("abbot_blade", 60),
                drop("pie", 700, 2, 4), drop("strength_draught", 400, 1, 2)
            ]),
            isBoss: true
        ),
        Species(
            id: "pale_hart", name: "The Pale Hart", kind: "Beast", tier: 3, biomes: [],
            lean: .accuracy, weakness: .pierce, resistances: [.slash],
            maxHit: 52, accuracy: 72, defence: 50, hitPoints: 330,
            moves: [EnemyMove(name: "Antler", power: 19),
                    EnemyMove(name: "Pale Charge", power: 28, tell: "The Hart lowers its crown.")],
            pattern: .heaviestEvery(rounds: 2), escapeThreshold: 70, art: "boss_pale_hart",
            drops: DropTable(coinsMinimum: 200, coinsMaximum: 400, entries: [
                drop("hart_spear", 120), drop("plate_helm", 150), drop("pie", 700, 2, 4),
                drop("hawkeye_tonic", 400, 1, 2)
            ]),
            isBoss: true
        ),
        Species(
            id: "moss_witch", name: "The Moss Witch", kind: "Witch", tier: 1, biomes: [],
            lean: .accuracy, weakness: .fire, resistances: [.pierce],
            maxHit: 18, accuracy: 34, defence: 20, hitPoints: 110,
            moves: [EnemyMove(name: "Thorn", power: 8),
                    EnemyMove(name: "Blight", power: 12, tell: "The Witch's eyes go white.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 30, art: "boss_moss_witch",
            drops: DropTable(coinsMinimum: 40, coinsMaximum: 90, entries: [
                drop("pitch_torch", 300), drop("leather_hood", 250), drop("stew", 600, 1, 3),
                drop("hawkeye_tonic", 300)
            ]),
            isBoss: true
        ),
        Species(
            id: "quarry_king", name: "The Quarry King", kind: "Giant", tier: 2, biomes: [],
            lean: .maxHit, weakness: .slash, resistances: [.crush],
            maxHit: 54, accuracy: 36, defence: 40, hitPoints: 230,
            moves: [EnemyMove(name: "Hew", power: 15),
                    EnemyMove(name: "Quarry Fall", power: 22, tell: "The Quarry King hoists a boulder.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 50, art: "boss_quarry_king",
            drops: DropTable(coinsMinimum: 90, coinsMaximum: 180, entries: [
                drop("quarry_blade", 250), drop("chain_hauberk", 250), drop("pie", 500, 1, 2),
                drop("strength_draught", 300)
            ]),
            isBoss: true
        ),
        Species(
            id: "drowned_abbot", name: "The Drowned Abbot", kind: "Revenant", tier: 3, biomes: [],
            lean: .defence, weakness: .crush, resistances: [.pierce, .fire],
            maxHit: 50, accuracy: 54, defence: 74, hitPoints: 380,
            moves: [EnemyMove(name: "Litany", power: 18),
                    EnemyMove(name: "Drowning Bell", power: 27, tell: "The Abbot tolls the bell.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 70, art: "boss_drowned_abbot",
            drops: DropTable(coinsMinimum: 200, coinsMaximum: 400, entries: [
                drop("reeve_hammer", 100), drop("plate_greaves", 150), drop("pie", 700, 2, 4),
                drop("stoneskin_draught", 400, 1, 2)
            ]),
            isBoss: true
        ),
        // Lesser species, tier one.
        Species(
            id: "moor_bandit", name: "Moor Bandit", kind: "Bandit", tier: 1,
            biomes: ["lowland_moor", "shingle_coast"],
            lean: .accuracy, weakness: .crush, resistances: [.slash],
            maxHit: 8, accuracy: 14, defence: 8, hitPoints: 30,
            moves: [EnemyMove(name: "Cut", power: 6),
                    EnemyMove(name: "Lunge", power: 9, tell: "The bandit crouches low.")],
            pattern: .uniform, escapeThreshold: 5, art: "species_moor_bandit",
            drops: DropTable(coinsMinimum: 2, coinsMaximum: 8, entries: [
                drop("bread", 350, 1, 2), drop("rusted_dirk", 60), drop("moor_cudgel", 60),
                drop("leather_jerkin", 40), drop("strength_draught", 30)
            ]),
            isBoss: false
        ),
        Species(
            id: "bog_zombie", name: "Bog Zombie", kind: "Zombie", tier: 1,
            biomes: ["flooded_causeway", "shingle_coast"],
            lean: .maxHit, weakness: .fire, resistances: [.pierce],
            maxHit: 14, accuracy: 6, defence: 8, hitPoints: 36,
            moves: [EnemyMove(name: "Grasp", power: 7),
                    EnemyMove(name: "Slam", power: 11, tell: "The zombie lurches forward.")],
            pattern: .cycle, escapeThreshold: 5, art: "species_bog_zombie",
            drops: DropTable(coinsMinimum: 1, coinsMaximum: 6, entries: [
                drop("bread", 300, 1, 2), drop("pitch_torch", 60), drop("leather_leggings", 40),
                drop("stoneskin_draught", 30)
            ]),
            isBoss: false
        ),
        Species(
            id: "grove_sprite", name: "Grove Sprite", kind: "Sprite", tier: 1,
            biomes: ["still_grove", "pine_scarp"],
            lean: .defence, weakness: .slash, resistances: [.crush],
            maxHit: 6, accuracy: 9, defence: 14, hitPoints: 28,
            moves: [EnemyMove(name: "Prick", power: 5),
                    EnemyMove(name: "Hex", power: 8, tell: "The sprite's light flares.")],
            pattern: .uniform, escapeThreshold: 8, art: "species_grove_sprite",
            drops: DropTable(coinsMinimum: 2, coinsMaximum: 9, entries: [
                drop("bread", 300, 1, 2), drop("wood_axe", 60), drop("leather_hood", 40),
                drop("hawkeye_tonic", 30)
            ]),
            isBoss: false
        ),
        // Lesser species, tier two.
        Species(
            id: "quarry_ghoul", name: "Quarry Ghoul", kind: "Ghoul", tier: 2,
            biomes: ["basalt_quarry", "pine_scarp"],
            lean: .maxHit, weakness: .pierce, resistances: [.crush],
            maxHit: 24, accuracy: 14, defence: 16, hitPoints: 70,
            moves: [EnemyMove(name: "Claw", power: 12),
                    EnemyMove(name: "Maul", power: 18, tell: "The ghoul's jaw unhinges.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 20, art: "species_quarry_ghoul",
            drops: DropTable(coinsMinimum: 8, coinsMaximum: 24, entries: [
                drop("stew", 300, 1, 2), drop("ash_spear", 40), drop("chain_coif", 30),
                drop("strength_draught", 60)
            ]),
            isBoss: false
        ),
        Species(
            id: "dark_wizard", name: "Dark Wizard", kind: "Wizard", tier: 2,
            biomes: ["forge_road", "high_fell", "still_grove"],
            lean: .accuracy, weakness: .pierce, resistances: [.fire],
            maxHit: 14, accuracy: 26, defence: 12, hitPoints: 60,
            moves: [EnemyMove(name: "Bolt", power: 11),
                    EnemyMove(name: "Curse", power: 16, tell: "The wizard raises a hand.")],
            pattern: .uniform, escapeThreshold: 22, art: "species_dark_wizard",
            drops: DropTable(coinsMinimum: 10, coinsMaximum: 30, entries: [
                drop("stew", 300, 1, 2), drop("ember_brand", 40), drop("chain_leggings", 30),
                drop("hawkeye_tonic", 60)
            ]),
            isBoss: false
        ),
        Species(
            id: "fell_wolf", name: "Fell Wolf", kind: "Wolf", tier: 2,
            biomes: ["pine_scarp", "high_fell", "lowland_moor"],
            lean: .accuracy, weakness: .fire, resistances: [.slash],
            maxHit: 18, accuracy: 22, defence: 14, hitPoints: 64,
            moves: [EnemyMove(name: "Bite", power: 12),
                    EnemyMove(name: "Pounce", power: 17, tell: "The wolf drops its haunches.")],
            pattern: .cycle, escapeThreshold: 25, art: "species_fell_wolf",
            drops: DropTable(coinsMinimum: 6, coinsMaximum: 20, entries: [
                drop("stew", 300, 1, 2), drop("quarry_blade", 40), drop("chain_hauberk", 30),
                drop("stoneskin_draught", 60)
            ]),
            isBoss: false
        ),
        // Lesser species, tier three.
        Species(
            id: "iron_golem", name: "Iron Golem", kind: "Golem", tier: 3,
            biomes: ["forge_road", "basalt_quarry"],
            lean: .defence, weakness: .fire, resistances: [.slash, .pierce],
            maxHit: 30, accuracy: 20, defence: 40, hitPoints: 120,
            moves: [EnemyMove(name: "Pound", power: 18),
                    EnemyMove(name: "Quake", power: 26, tell: "The golem winds up.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 40, art: "species_iron_golem",
            drops: DropTable(coinsMinimum: 20, coinsMaximum: 60, entries: [
                drop("pie", 300), drop("ash_king_brand", 20), drop("plate_helm", 25),
                drop("strength_draught", 100)
            ]),
            isBoss: false
        ),
        Species(
            id: "drowned_knight", name: "Drowned Knight", kind: "Knight", tier: 3,
            biomes: ["flooded_causeway", "shingle_coast"],
            lean: .defence, weakness: .crush, resistances: [.slash],
            maxHit: 32, accuracy: 26, defence: 36, hitPoints: 110,
            moves: [EnemyMove(name: "Thrust", power: 17),
                    EnemyMove(name: "Overhead", power: 25, tell: "The knight raises its blade.")],
            pattern: .heaviestEvery(rounds: 2), escapeThreshold: 42, art: "species_drowned_knight",
            drops: DropTable(coinsMinimum: 20, coinsMaximum: 60, entries: [
                drop("pie", 300), drop("reeve_hammer", 20), drop("plate_greaves", 25),
                drop("stoneskin_draught", 100)
            ]),
            isBoss: false
        ),
        Species(
            id: "hart_stalker", name: "Hart Stalker", kind: "Stalker", tier: 3,
            biomes: ["still_grove", "high_fell"],
            lean: .accuracy, weakness: .slash, resistances: [.pierce],
            maxHit: 28, accuracy: 38, defence: 22, hitPoints: 100,
            moves: [EnemyMove(name: "Gore", power: 16),
                    EnemyMove(name: "Charge", power: 24, tell: "The stalker lowers its antlers.")],
            pattern: .uniform, escapeThreshold: 40, art: "species_hart_stalker",
            drops: DropTable(coinsMinimum: 20, coinsMaximum: 60, entries: [
                drop("pie", 300), drop("hart_spear", 20), drop("plate_cuirass", 25),
                drop("hawkeye_tonic", 100)
            ]),
            isBoss: false
        )
    ]

    public static let bosses: [Species] = all.filter(\.isBoss)
    public static let lesser: [Species] = all.filter { !$0.isBoss }

    private static let byID: [SpeciesID: Species] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func species(_ id: SpeciesID) -> Species? {
        byID[id]
    }

    /// Lesser species that live in `biome` at or below `maximumTier`, in
    /// registry order.
    public static func eligible(biome: String, maximumTier: Int) -> [Species] {
        lesser.filter { $0.biomes.contains(biome) && $0.tier <= maximumTier }
    }
}
```

- [ ] **Step 5: Run the test and see it pass**

Run: `./scripts/test.sh --filter SpeciesRegistryTests`
Expected: PASS, 40 tests (two parameterised tests over eighteen species, plus four).

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadCore/Species.swift Sources/IronroadCore/SpeciesRegistry.swift Tests/IronroadCoreTests/SpeciesRegistryTests.swift
git commit -m "Add the species registry: nine bosses and nine lesser species"
```

---

### Task 7: The copy policy

**Parallelism:** depends on Tasks 4, 5, 6.

**Files:**
- Create: `Sources/IronroadCore/FightCopyPolicy.swift`
- Test: `Tests/IronroadCoreTests/FightCopyPolicyTests.swift`

**Interfaces:**
- Produces: `FightCopyPolicy.bannedWords: Set<String>`; `FightCopyPolicy.violations(in text: String) -> [String]`; `FightCopyPolicy.allDisplayStrings() -> [(context: String, text: String)]` over species names, kinds, moves, tells, prayer names, item names and move names.

**Why:** spec invariant 32 and the world contract §9.4 are one rule about display strings. The list is copied from the contract (its §9.4 words, the fifteen skill ids, and Appendix D's Hevy muscle-group names) so the fight's copy is held to the same line the world's is.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/FightCopyPolicyTests.swift`:

```swift
import Testing

@testable import IronroadCore

@Suite("Fight copy policy")
struct FightCopyPolicyTests {

    @Test("Whole words only, case-insensitively")
    func wholeWords() {
        #expect(FightCopyPolicy.violations(in: "The Anvil rears up.").isEmpty)
        #expect(FightCopyPolicy.violations(in: "The Anvil draws back.") == ["back"])
        #expect(FightCopyPolicy.violations(in: "A Backstab lands.").isEmpty)
        #expect(FightCopyPolicy.violations(in: "Chest of gold") == ["chest"])
        #expect(FightCopyPolicy.violations(in: "rest day") == ["rest day"])
    }

    @Test("Every display string in every registry is clear of the banned vocabulary")
    func registriesAreClean() {
        for (context, text) in FightCopyPolicy.allDisplayStrings() {
            let violations = FightCopyPolicy.violations(in: text)
            #expect(violations.isEmpty, "\(context): \"\(text)\" contains \(violations)")
        }
        #expect(FightCopyPolicy.allDisplayStrings().count > 100)
    }

    @Test("The list contains every skill id and the contract's words")
    func listContents() {
        for skill in Skill.allCases {
            #expect(FightCopyPolicy.bannedWords.contains(skill.rawValue))
        }
        for word in ["muscle", "cardio", "lift", "workout", "session", "set", "rep", "gym", "rest day"] {
            #expect(FightCopyPolicy.bannedWords.contains(word))
        }
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter FightCopyPolicyTests`
Expected: compile FAIL — `cannot find 'FightCopyPolicy' in scope`.

- [ ] **Step 3: Implement**

Create `Sources/IronroadCore/FightCopyPolicy.swift`:

```swift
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
    /// in the order they appear in the list. Empty when the text is clean.
    public static func violations(in text: String) -> [String] {
        let lowered = text.lowercased()
        let tokens = lowered.split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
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
```

- [ ] **Step 4: Run the test and see it pass**

Run: `./scripts/test.sh --filter FightCopyPolicyTests`
Expected: PASS, 3 tests. If `registriesAreClean` fails, the failing entry is named in the message: change the *content* in Task 4, 5 or 6, never the list.

- [ ] **Step 5: Prove the guard by breaking it**

Temporarily change the Anvil's tell in `SpeciesRegistry.swift` to `"The Anvil draws back."`, run the filter again, confirm `registriesAreClean` fails naming `species anvil tell`, then restore it.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadCore/FightCopyPolicy.swift Tests/IronroadCoreTests/FightCopyPolicyTests.swift
git commit -m "Hold every fight display string to the world's banned vocabulary"
```

---

### Task 8: The fight state machine — rounds, attacks, tells, the enemy's turn

**Parallelism:** depends on Tasks 1–4 and 6. Tasks 9–11, 16, 21 depend on it.

**Files:**
- Create: `Sources/IronroadCore/FightLog.swift`, `Sources/IronroadCore/DropRoll.swift`, `Sources/IronroadCore/FightState.swift`
- Test: `Tests/IronroadCoreTests/FightStateTests.swift`

**Interfaces:**
- Consumes: `SeededStream`, `CombatRules`, `CombatStatistics`, `TypeChart`, `ItemCatalog`, `SpeciesRegistry`, `DropTable`.
- Produces: `FightInput` (fields below; **no `Date`, no Energy**); `FightChoice` (`attack(move:)`, `parry` — Task 9 adds four more); `FightActor`; `FightEvent` (cases below; Task 9 adds six more); `FightOutcome` (`won(drops:)`, `knockedOut`, `fled`); `FightError`; `DropRoll.roll(table:stream:) -> [ItemStack]`; `FightState(input:rules:) throws` with `round`, `characterHitPoints`, `enemyHitPoints`, `intent`, `pendingTell`, `outcome`, `isOver`, `events`, `choices`, `weaponMoves`, `parryReductionPercent`, `blockChancePercent`, and `mutating apply(_:) throws -> [FightEvent]`.

**Why:** the spec's fight, as a value that steps one choice at a time so a screen can drive it and a server can fold it. The enemy's move is chosen at the start of every round, before the player acts, and its tell is emitted then; damage is rolled on the enemy's turn and only then. The draw order inside `resolve` is fixed and Task 10's fingerprint pins it.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/FightStateTests.swift`:

```swift
import Testing

@testable import IronroadCore

@Suite("Fight state")
struct FightStateTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static func input(
        level: Int, weapon: ItemID? = nil, armourDefence: Int = 0,
        species: SpeciesID, seed: UInt64 = 1, bag: [ItemStack] = [],
        prayers: [PrayerID] = []
    ) -> FightInput {
        FightInput(
            character: CombatStatistics.project(levelsBySkill: uniform(level)),
            weapon: weapon, armourDefence: armourDefence, prayersUnlocked: prayers,
            bag: bag, speciesID: species, seed: seed, rulesVersion: CombatRules.default.schemaVersion
        )
    }

    static func attackUntilOver(_ state: inout FightState, limit: Int = 500) throws {
        var guardCount = 0
        while !state.isOver {
            try state.apply(.attack(move: 0))
            guardCount += 1
            try #require(guardCount < limit, "the fight did not end")
        }
    }

    @Test("A fight opens on round one with the enemy's intent chosen")
    func opens() throws {
        let state = try FightState(input: Self.input(level: 30, species: "moor_bandit"))
        #expect(state.round == 1)
        #expect(state.events.first == .roundStarted(round: 1))
        #expect(state.characterHitPoints == state.input.character.hitPoints)
        #expect(state.enemyHitPoints == SpeciesRegistry.species("moor_bandit")!.hitPoints)
        #expect((0..<2).contains(state.intent))
        #expect(!state.isOver)
    }

    @Test("Unknown species, unknown weapons and foreign rules are refused")
    func refusals() {
        #expect(throws: FightError.unknownSpecies("nobody")) {
            try FightState(input: Self.input(level: 1, species: "nobody"))
        }
        #expect(throws: FightError.unknownWeapon("bread")) {
            try FightState(input: Self.input(level: 1, weapon: "bread", species: "moor_bandit"))
        }
        let foreign = FightInput(
            character: CombatStatistics.project(levelsBySkill: Self.uniform(1)),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 1, rulesVersion: 99
        )
        #expect(throws: FightError.unsupportedRules(99)) { try FightState(input: foreign) }
    }

    @Test("Same input, same events")
    func deterministic() throws {
        var a = try FightState(input: Self.input(level: 20, species: "moor_bandit", seed: 77))
        var b = try FightState(input: Self.input(level: 20, species: "moor_bandit", seed: 77))
        try Self.attackUntilOver(&a)
        try Self.attackUntilOver(&b)
        #expect(a.events == b.events)
        #expect(a.outcome == b.outcome)
    }

    @Test("A fight ends in a win or a knock-out and refuses further choices")
    func ends() throws {
        var state = try FightState(input: Self.input(level: 20, species: "moor_bandit", seed: 3))
        try Self.attackUntilOver(&state)
        let ended = state.events.last
        switch state.outcome {
        case .won: #expect(ended == .ended(state.outcome!))
        case .knockedOut: #expect(state.characterHitPoints == 0)
        default: Issue.record("unexpected outcome \(String(describing: state.outcome))")
        }
        #expect(throws: FightError.fightIsOver) { try state.apply(.attack(move: 0)) }
    }

    @Test("An out-of-range move is refused and not recorded")
    func invalidMove() throws {
        var state = try FightState(input: Self.input(level: 20, species: "moor_bandit"))
        #expect(throws: FightError.invalidMove(2)) { try state.apply(.attack(move: 2)) }
        #expect(state.choices.isEmpty)
        #expect(state.round == 1)
    }

    @Test("A maxed character beats a bandit and a level-one character loses to the Reeve")
    func extremes() throws {
        var strong = try FightState(input: Self.input(level: 99, species: "moor_bandit", seed: 5))
        try Self.attackUntilOver(&strong)
        if case .won = strong.outcome {} else { Issue.record("expected a win") }

        var weak = try FightState(input: Self.input(level: 1, species: "reeve", seed: 5))
        try Self.attackUntilOver(&weak)
        #expect(weak.outcome == .knockedOut)
    }

    @Test("A cycling species alternates its moves, so its tell lands on even rounds")
    func cyclePattern() throws {
        var state = try FightState(input: Self.input(level: 60, species: "bog_zombie", seed: 11))
        var tellRounds: [Int] = []
        var current = 0
        for event in state.events {
            if case .roundStarted(let round) = event { current = round }
            if case .tell = event { tellRounds.append(current) }
        }
        #expect(tellRounds.isEmpty)   // round 1 is the first move, which has no tell
        try state.apply(.parry)
        for event in state.events {
            if case .roundStarted(let round) = event { current = round }
            if case .tell = event, current == 2 { tellRounds.append(2) }
        }
        #expect(tellRounds == [2])
    }

    @Test("A boss winds up on every third round and the tell precedes the heavy move")
    func heaviestEvery() throws {
        var state = try FightState(input: Self.input(level: 60, species: "anvil", seed: 2))
        var tellRounds: [Int] = []
        var heavyRounds: [Int] = []
        // Attack rather than parry: a block would stagger the Anvil and
        // swallow the very Hammerfall this test is counting.
        while state.round < 7 && !state.isOver {
            try state.apply(.attack(move: 0))
        }
        var current = 0
        for event in state.events {
            switch event {
            case .roundStarted(let round): current = round
            case .tell: tellRounds.append(current)
            case .attacked(actor: .enemy, move: "Hammerfall", _, _, _, _): heavyRounds.append(current)
            default: break
            }
        }
        #expect(tellRounds.filter { $0 <= 6 } == [3, 6])
        #expect(heavyRounds.filter { $0 <= 6 } == [3, 6])
    }

    @Test("Parry reduces the enemy's next hit and can block and stagger")
    func parry() throws {
        let state = try FightState(input: Self.input(level: 40, species: "moor_bandit"))
        let rules = CombatRules.default
        #expect(state.parryReductionPercent == min(rules.maximumParryReductionPercent,
            rules.parryReductionBasePercent + 40 / 2))
        #expect(state.blockChancePercent == min(rules.maximumBlockChancePercent, 40 / 2))

        var blocked = false
        var seed: UInt64 = 1
        while !blocked && seed < 200 {
            var trial = try FightState(input: Self.input(level: 99, species: "moor_bandit", seed: seed))
            let events = try trial.apply(.parry)
            #expect(events.first == .parried(reductionPercent: trial.parryReductionPercent))
            if events.contains(.blocked) {
                blocked = true
                let afterBlock = try trial.apply(.parry)
                #expect(afterBlock.contains(.staggered))
                #expect(!afterBlock.contains { if case .attacked(actor: .enemy, _, _, _, _, _) = $0 { true } else { false } })
            }
            seed += 1
        }
        #expect(blocked, "a level-99 character never blocked in 200 seeds")
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter FightStateTests`
Expected: compile FAIL — `cannot find 'FightState' in scope`.

- [ ] **Step 3: Implement the log types**

Create `Sources/IronroadCore/FightLog.swift`:

```swift
import Foundation

/// Everything a fight reads. There is no date, no Energy balance and no
/// workout here by design: spec invariant 22, held by this type's shape.
public struct FightInput: Codable, Sendable, Equatable {
    public let character: CombatStatistics
    /// Nil fights unarmed.
    public let weapon: ItemID?
    /// The sum of worn armour's defence.
    public let armourDefence: Int
    public let prayersUnlocked: [PrayerID]
    /// Food and potions available to the fight.
    public let bag: [ItemStack]
    public let speciesID: SpeciesID
    public let seed: UInt64
    public let rulesVersion: Int

    public init(
        character: CombatStatistics, weapon: ItemID?, armourDefence: Int,
        prayersUnlocked: [PrayerID], bag: [ItemStack], speciesID: SpeciesID,
        seed: UInt64, rulesVersion: Int
    ) {
        self.character = character
        self.weapon = weapon
        self.armourDefence = armourDefence
        self.prayersUnlocked = prayersUnlocked
        self.bag = bag
        self.speciesID = speciesID
        self.seed = seed
        self.rulesVersion = rulesVersion
    }
}

public enum FightChoice: Codable, Sendable, Equatable {
    case attack(move: Int)
    case parry
}

public enum FightActor: String, Codable, Sendable, Equatable {
    case character
    case enemy
}

public enum FightOutcome: Codable, Sendable, Equatable {
    case won(drops: [ItemStack])
    case knockedOut
    case fled
}

public enum FightEvent: Codable, Sendable, Equatable {
    case roundStarted(round: Int)
    /// Shown the round before the move lands. Never a number.
    case tell(text: String)
    case attacked(
        actor: FightActor, move: String, hit: Bool, damage: Int,
        critical: Bool, effectiveness: TypeChart.Effectiveness?
    )
    case parried(reductionPercent: Int)
    case blocked
    case staggered
    case ended(FightOutcome)
}

public enum FightError: Error, Equatable, Sendable {
    case unknownSpecies(SpeciesID)
    case unknownWeapon(ItemID)
    case unsupportedRules(Int)
    case fightIsOver
    case invalidMove(Int)
}
```

- [ ] **Step 4: Implement the drop roll**

Create `Sources/IronroadCore/DropRoll.swift`:

```swift
import Foundation

/// RuneScape-style: every entry rolls independently at its rate, coins
/// first. No pity, no smoothing — spec invariant 31.
public enum DropRoll {
    public static func roll(table: DropTable, stream: inout SeededStream) -> [ItemStack] {
        var drops: [ItemStack] = []
        if table.coinsMaximum > 0 {
            let coins = stream.draw(table.coinsMinimum, table.coinsMaximum)
            if coins > 0 {
                drops.append(ItemStack(itemID: ItemCatalog.coins, quantity: coins))
            }
        }
        for entry in table.entries where stream.passes(perMille: entry.perMille) {
            let quantity = stream.draw(entry.minimum, entry.maximum)
            drops.append(ItemStack(itemID: entry.itemID, quantity: quantity))
        }
        return drops
    }
}
```

- [ ] **Step 5: Implement the state machine**

Create `Sources/IronroadCore/FightState.swift`:

```swift
import Foundation

/// One fight, stepped one choice at a time. The character always leads a
/// round; the enemy's move for the round is chosen before the character
/// acts and its tell is emitted then; the hit splash is rolled on the
/// enemy's turn and only then.
public struct FightState: Sendable, Equatable {
    public let input: FightInput
    public let species: Species
    public let rules: CombatRules
    public let weaponMoves: [WeaponMove]

    public private(set) var round = 0
    public private(set) var characterHitPoints: Int
    public private(set) var enemyHitPoints: Int
    /// Index into `species.moves` of the enemy's move this round.
    public private(set) var intent = 0
    public private(set) var outcome: FightOutcome?
    public private(set) var events: [FightEvent] = []
    public private(set) var choices: [FightChoice] = []

    private var stream: SeededStream
    private var parryArmed = false
    private var enemyStaggered = false
    private var cycleIndex = 0

    public init(input: FightInput, rules: CombatRules = .default) throws {
        guard let species = SpeciesRegistry.species(input.speciesID) else {
            throw FightError.unknownSpecies(input.speciesID)
        }
        guard input.rulesVersion == rules.schemaVersion else {
            throw FightError.unsupportedRules(input.rulesVersion)
        }
        if let weaponID = input.weapon {
            guard let weapon = ItemCatalog.item(weaponID), weapon.kind == .weapon,
                  weapon.moves.count == 2 else {
                throw FightError.unknownWeapon(weaponID)
            }
            weaponMoves = weapon.moves
        } else {
            weaponMoves = ItemCatalog.unarmedMoves(rules: rules)
        }
        self.input = input
        self.species = species
        self.rules = rules
        characterHitPoints = input.character.hitPoints
        enemyHitPoints = species.hitPoints
        stream = SeededStream(seed: input.seed, name: "fight")
        beginRound()
    }

    public var isOver: Bool { outcome != nil }

    public var pendingTell: String? { species.moves[intent].tell }

    public var parryReductionPercent: Int {
        min(
            rules.maximumParryReductionPercent,
            rules.parryReductionBasePercent
                + input.character.defence * rules.parryReductionPerDefencePointNumerator
                / rules.parryReductionPerDefencePointDenominator
        )
    }

    public var blockChancePercent: Int {
        min(
            rules.maximumBlockChancePercent,
            input.character.defence * rules.blockChancePerDefencePointNumerator
                / rules.blockChancePerDefencePointDenominator
        )
    }

    /// Applies one choice: the character's action, then the enemy's turn,
    /// then the next round begins. Returns the events this choice produced.
    @discardableResult
    public mutating func apply(_ choice: FightChoice) throws -> [FightEvent] {
        guard !isOver else { throw FightError.fightIsOver }
        let start = events.count
        switch choice {
        case .attack(let move):
            try characterAttacks(move)
        case .parry:
            parryArmed = true
            events.append(.parried(reductionPercent: parryReductionPercent))
        }
        choices.append(choice)
        if outcome == nil { enemyActs() }
        if outcome == nil { beginRound() }
        return Array(events[start...])
    }

    // MARK: Rounds

    private mutating func beginRound() {
        round += 1
        intent = chooseIntent()
        events.append(.roundStarted(round: round))
        if let tell = species.moves[intent].tell {
            events.append(.tell(text: tell))
        }
    }

    private mutating func chooseIntent() -> Int {
        let count = species.moves.count
        switch species.pattern {
        case .uniform:
            return stream.draw(0, count - 1)
        case .cycle:
            defer { cycleIndex += 1 }
            return cycleIndex % count
        case .heaviestEvery(let rounds):
            let heaviest = heaviestMoveIndex
            if round % rounds == 0 { return heaviest }
            let others = species.moves.indices.filter { $0 != heaviest }
            guard !others.isEmpty else { return heaviest }
            return others[stream.draw(0, others.count - 1)]
        }
    }

    /// The first move with the greatest power.
    private var heaviestMoveIndex: Int {
        var best = 0
        for index in species.moves.indices where species.moves[index].power > species.moves[best].power {
            best = index
        }
        return best
    }

    // MARK: Attacks

    private mutating func characterAttacks(_ move: Int) throws {
        guard weaponMoves.indices.contains(move) else { throw FightError.invalidMove(move) }
        let weaponMove = weaponMoves[move]
        let effectiveness = TypeChart.effectiveness(
            of: weaponMove.type, weakness: species.weakness, resistances: Set(species.resistances)
        )
        let result = resolve(
            power: weaponMove.power,
            attackerMaxHit: input.character.maxHit,
            attackerAccuracy: input.character.accuracy,
            defenderDefence: species.defence,
            defenderRating: species.defence,
            multipliersPercent: [TypeChart.multiplierPercent(effectiveness, rules: rules)]
        )
        events.append(.attacked(
            actor: .character, move: weaponMove.name, hit: result.hit,
            damage: result.damage, critical: result.critical,
            effectiveness: result.hit ? effectiveness : nil
        ))
        enemyHitPoints = max(0, enemyHitPoints - result.damage)
        if enemyHitPoints == 0 {
            let drops = DropRoll.roll(table: species.drops, stream: &stream)
            end(.won(drops: drops))
        }
    }

    private mutating func enemyActs() {
        defer { parryArmed = false }
        if enemyStaggered {
            enemyStaggered = false
            events.append(.staggered)
            return
        }
        let move = species.moves[intent]
        let result = resolve(
            power: move.power,
            attackerMaxHit: species.maxHit,
            attackerAccuracy: species.accuracy,
            defenderDefence: input.character.defence,
            defenderRating: input.character.defence + input.armourDefence,
            multipliersPercent: []
        )
        var damage = result.damage
        var blocked = false
        if result.hit, parryArmed {
            if stream.passes(percent: blockChancePercent) {
                damage = 0
                blocked = true
                enemyStaggered = true
            } else {
                damage = damage * (100 - parryReductionPercent) / 100
            }
        }
        events.append(.attacked(
            actor: .enemy, move: move.name, hit: result.hit, damage: damage,
            critical: result.critical, effectiveness: nil
        ))
        if blocked { events.append(.blocked) }
        characterHitPoints = max(0, characterHitPoints - damage)
        if characterHitPoints == 0 {
            end(.knockedOut)
        }
    }

    private struct AttackResult {
        let hit: Bool
        let damage: Int
        let critical: Bool
    }

    /// Draw order is contract: hit roll, then on a hit the variance draw,
    /// then the crit roll. `FightEngineTests` pins it with a fingerprint.
    private mutating func resolve(
        power: Int, attackerMaxHit: Int, attackerAccuracy: Int,
        defenderDefence: Int, defenderRating: Int, multipliersPercent: [Int]
    ) -> AttackResult {
        let hitChance = clamp(
            rules.baseHitChancePercent
                + (attackerAccuracy - defenderDefence) * rules.hitChancePerPointPercent,
            rules.minimumHitChancePercent, rules.maximumHitChancePercent
        )
        guard stream.passes(percent: hitChance) else {
            return AttackResult(hit: false, damage: 0, critical: false)
        }
        var damage = power * (100 + attackerMaxHit * rules.maxHitScalePercent) / 100
        for multiplier in multipliersPercent {
            damage = damage * multiplier / 100
        }
        damage = damage * stream.draw(rules.varianceFloorPercent, 100) / 100
        let critChance = min(
            rules.maximumCritChancePercent,
            rules.critBasePercent
                + attackerAccuracy * rules.critPerAccuracyPointNumerator
                / rules.critPerAccuracyPointDenominator
        )
        let critical = stream.passes(percent: critChance)
        if critical {
            damage = damage * rules.critMultiplierPercent / 100
        }
        damage = damage * 100 / (100 + defenderRating)
        return AttackResult(hit: true, damage: max(1, damage), critical: critical)
    }

    private mutating func end(_ outcome: FightOutcome) {
        self.outcome = outcome
        events.append(.ended(outcome))
    }

    private func clamp(_ value: Int, _ lo: Int, _ hi: Int) -> Int {
        max(lo, min(hi, value))
    }
}
```

- [ ] **Step 6: Run the test and see it pass**

Run: `./scripts/test.sh --filter FightStateTests`
Expected: PASS, 9 tests. If `extremes` fails on the strong side, the bandit's numbers are wrong, not the engine; if `heaviestEvery` fails because the fight ended before round 6, raise the test's level, not the Anvil's hit points.

- [ ] **Step 7: Commit**

```bash
git add Sources/IronroadCore/FightLog.swift Sources/IronroadCore/DropRoll.swift Sources/IronroadCore/FightState.swift Tests/IronroadCoreTests/FightStateTests.swift
git commit -m "Add the fight state machine: rounds, attacks, tells and the enemy's turn"
```

---

### Task 9: Bag, Pray and Run

**Parallelism:** depends on Tasks 5 and 8.

**Files:**
- Modify: `Sources/IronroadCore/FightLog.swift`, `Sources/IronroadCore/FightState.swift`
- Modify (append): `Tests/IronroadCoreTests/FightStateTests.swift`

**Interfaces:**
- Produces: `FightChoice` gains `eat(ItemID)`, `drink(ItemID)`, `pray(PrayerID)`, `run`; `FightEvent` gains `ate(item:healed:)`, `drank(item:effect:percent:rounds:)`, `prayed(prayer:cost:)`, `redeemed(healed:)`, `ranAway(success:chancePercent:)`, `buffExpired(effect:)`; `FightError` gains `itemNotInBag`, `itemNotEdible`, `itemNotDrinkable`, `prayerLocked`, `prayerUnaffordable`, `runLocked`; `FightState` gains `bag`, `prayerPool`, `protectItemActive`, `runLocked`, `escapeChancePercent`, `activeBuffPercent(_:)`.

- [ ] **Step 1: Append the failing tests**

Append inside the `FightStateTests` suite:

```swift
    @Test("Food heals up to the maximum and is consumed")
    func eat() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4, bag: [ItemStack(itemID: "stew", quantity: 2)]
        ))
        while state.characterHitPoints == state.input.character.hitPoints {
            try state.apply(.parry)
        }
        let events = try state.apply(.eat("stew"))
        guard case .ate(item: "stew", healed: let healed)? = events.first else {
            Issue.record("expected an ate event"); return
        }
        #expect(healed > 0 && healed <= 30)
        #expect(state.bag == [ItemStack(itemID: "stew", quantity: 1)])
        #expect(throws: FightError.itemNotInBag("pie")) { try state.apply(.eat("pie")) }
        #expect(throws: FightError.itemNotEdible("strength_draught")) {
            var other = try FightState(input: Self.input(
                level: 30, species: "moor_bandit", bag: [ItemStack(itemID: "strength_draught", quantity: 1)]
            ))
            try other.apply(.eat("strength_draught"))
        }
    }

    @Test("A potion buffs for the rules' duration and then expires")
    func drink() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4,
            bag: [ItemStack(itemID: "strength_draught", quantity: 1)]
        ))
        let events = try state.apply(.drink("strength_draught"))
        #expect(events.first == .drank(item: "strength_draught", effect: .strength, percent: 20,
                                        rounds: CombatRules.default.buffDurationRounds))
        #expect(state.activeBuffPercent(.strength) == 20)
        #expect(state.bag.isEmpty)
        var expired = false
        for _ in 0..<CombatRules.default.buffDurationRounds where !state.isOver {
            let roundEvents = try state.apply(.parry)
            if roundEvents.contains(.buffExpired(effect: .strength)) { expired = true }
        }
        #expect(expired)
        #expect(state.activeBuffPercent(.strength) == 0)
    }

    @Test("Prayers need the unlock and the pool, and Protect Item lasts the fight")
    func pray() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4, prayers: ["protect_item", "ward"]
        ))
        let pool = state.prayerPool
        #expect(throws: FightError.prayerLocked("strength")) { try state.apply(.pray("strength")) }
        let events = try state.apply(.pray("protect_item"))
        #expect(events.first == .prayed(prayer: "protect_item", cost: 5))
        #expect(state.prayerPool == pool - 5)
        #expect(state.protectItemActive)
        while state.prayerPool >= 6 && !state.isOver {
            try state.apply(.pray("ward"))
        }
        if !state.isOver {
            #expect(throws: FightError.prayerUnaffordable("ward")) { try state.apply(.pray("ward")) }
        }
    }

    @Test("Run is locked below the threshold, rolls above it, and never gains ground")
    func run() throws {
        var locked = try FightState(input: Self.input(level: 1, species: "anvil"))
        #expect(locked.runLocked)
        #expect(throws: FightError.runLocked) { try locked.apply(.run) }

        var fled = false
        var seed: UInt64 = 1
        while !fled && seed < 100 {
            var state = try FightState(input: Self.input(level: 60, species: "moor_bandit", seed: seed))
            #expect(!state.runLocked)
            let events = try state.apply(.run)
            if state.outcome == .fled {
                fled = true
                #expect(events.contains(.ranAway(success: true, chancePercent: state.escapeChancePercent)))
                #expect(events.last == .ended(.fled))
            } else {
                #expect(events.first == .ranAway(success: false, chancePercent: state.escapeChancePercent))
            }
            seed += 1
        }
        #expect(fled)
    }

    @Test("Escape chance rises with the escape statistic")
    func escapeMonotone() throws {
        var previous = 0
        for level in 1...99 {
            let state = try FightState(input: Self.input(level: level, species: "moor_bandit"))
            #expect(state.escapeChancePercent >= previous)
            previous = state.escapeChancePercent
        }
    }
```

- [ ] **Step 2: Run the tests and see them fail for the right reason**

Run: `./scripts/test.sh --filter FightStateTests`
Expected: compile FAIL — `type 'FightChoice' has no member 'eat'`.

- [ ] **Step 3: Extend the log types**

In `Sources/IronroadCore/FightLog.swift`, replace the three enums:

```swift
public enum FightChoice: Codable, Sendable, Equatable {
    case attack(move: Int)
    case parry
    case eat(ItemID)
    case drink(ItemID)
    case pray(PrayerID)
    case run
}

public enum FightEvent: Codable, Sendable, Equatable {
    case roundStarted(round: Int)
    case tell(text: String)
    case attacked(
        actor: FightActor, move: String, hit: Bool, damage: Int,
        critical: Bool, effectiveness: TypeChart.Effectiveness?
    )
    case parried(reductionPercent: Int)
    case blocked
    case staggered
    case ate(item: ItemID, healed: Int)
    case drank(item: ItemID, effect: PotionEffect, percent: Int, rounds: Int)
    case prayed(prayer: PrayerID, cost: Int)
    case redeemed(healed: Int)
    case ranAway(success: Bool, chancePercent: Int)
    case buffExpired(effect: PotionEffect)
    case ended(FightOutcome)
}

public enum FightError: Error, Equatable, Sendable {
    case unknownSpecies(SpeciesID)
    case unknownWeapon(ItemID)
    case unsupportedRules(Int)
    case fightIsOver
    case invalidMove(Int)
    case itemNotInBag(ItemID)
    case itemNotEdible(ItemID)
    case itemNotDrinkable(ItemID)
    case prayerLocked(PrayerID)
    case prayerUnaffordable(PrayerID)
    case runLocked
}
```

- [ ] **Step 4: Extend the state machine**

In `Sources/IronroadCore/FightState.swift`:

Add stored state after `public private(set) var choices: [FightChoice] = []`:

```swift
    public private(set) var bag: [ItemStack]
    public private(set) var prayerPool: Int
    public private(set) var protectItemActive = false

    private struct Buff: Sendable, Equatable {
        let effect: PotionEffect
        let percent: Int
        var roundsLeft: Int
    }
    private var buffs: [Buff] = []
    private var redemptionArmed = false
```

In `init`, after `enemyHitPoints = species.hitPoints`:

```swift
        bag = input.bag.filter { $0.quantity > 0 }
        prayerPool = input.character.prayerPool
```

Add computed properties after `blockChancePercent`:

```swift
    public var runLocked: Bool {
        input.character.escape < species.escapeThreshold
    }

    public var escapeChancePercent: Int {
        clamp(
            rules.escapeBasePercent
                + (input.character.escape - species.escapeThreshold) * rules.escapePerPointPercent,
            rules.minimumEscapePercent, rules.maximumEscapePercent
        )
    }

    /// The summed percent of every active buff of one effect.
    public func activeBuffPercent(_ effect: PotionEffect) -> Int {
        buffs.filter { $0.effect == effect }.reduce(0) { $0 + $1.percent }
    }
```

Replace `apply` with:

```swift
    @discardableResult
    public mutating func apply(_ choice: FightChoice) throws -> [FightEvent] {
        guard !isOver else { throw FightError.fightIsOver }
        let start = events.count
        switch choice {
        case .attack(let move):
            try characterAttacks(move)
        case .parry:
            parryArmed = true
            events.append(.parried(reductionPercent: parryReductionPercent))
        case .eat(let itemID):
            try eat(itemID)
        case .drink(let itemID):
            try drink(itemID)
        case .pray(let prayerID):
            try pray(prayerID)
        case .run:
            try run()
        }
        choices.append(choice)
        if outcome == nil { enemyActs() }
        if outcome == nil { tickBuffs() }
        if outcome == nil { beginRound() }
        return Array(events[start...])
    }
```

Add the four handlers and the buff tick after `apply`:

```swift
    // MARK: Bag, Pray, Run

    private mutating func takeFromBag(_ itemID: ItemID) throws -> ItemDefinition {
        guard let index = bag.firstIndex(where: { $0.itemID == itemID }), bag[index].quantity > 0,
              let item = ItemCatalog.item(itemID) else {
            throw FightError.itemNotInBag(itemID)
        }
        let remaining = bag[index].quantity - 1
        if remaining == 0 {
            bag.remove(at: index)
        } else {
            bag[index] = ItemStack(itemID: itemID, quantity: remaining)
        }
        return item
    }

    private mutating func eat(_ itemID: ItemID) throws {
        guard let item = ItemCatalog.item(itemID), item.kind == .food else {
            throw bag.contains(where: { $0.itemID == itemID })
                ? FightError.itemNotEdible(itemID) : FightError.itemNotInBag(itemID)
        }
        _ = try takeFromBag(itemID)
        let healed = min(item.heals, input.character.hitPoints - characterHitPoints)
        characterHitPoints += healed
        events.append(.ate(item: itemID, healed: healed))
    }

    private mutating func drink(_ itemID: ItemID) throws {
        guard let item = ItemCatalog.item(itemID), item.kind == .potion, let effect = item.potion else {
            throw bag.contains(where: { $0.itemID == itemID })
                ? FightError.itemNotDrinkable(itemID) : FightError.itemNotInBag(itemID)
        }
        _ = try takeFromBag(itemID)
        buffs.append(Buff(effect: effect, percent: item.potionPercent, roundsLeft: rules.buffDurationRounds))
        events.append(.drank(item: itemID, effect: effect, percent: item.potionPercent,
                             rounds: rules.buffDurationRounds))
    }

    private mutating func pray(_ prayerID: PrayerID) throws {
        guard input.prayersUnlocked.contains(prayerID), let prayer = PrayerRegistry.prayer(prayerID) else {
            throw FightError.prayerLocked(prayerID)
        }
        guard prayerPool >= prayer.cost else { throw FightError.prayerUnaffordable(prayerID) }
        prayerPool -= prayer.cost
        switch prayer.effect {
        case .protectItem:
            protectItemActive = true
        case .buff(let effect, let percent):
            buffs.append(Buff(effect: effect, percent: percent, roundsLeft: rules.buffDurationRounds))
        case .redemption:
            redemptionArmed = true
        }
        events.append(.prayed(prayer: prayerID, cost: prayer.cost))
    }

    private mutating func run() throws {
        guard !runLocked else { throw FightError.runLocked }
        let chance = escapeChancePercent
        let success = stream.passes(percent: chance)
        events.append(.ranAway(success: success, chancePercent: chance))
        if success { end(.fled) }
    }

    private mutating func tickBuffs() {
        var remaining: [Buff] = []
        for var buff in buffs {
            buff.roundsLeft -= 1
            if buff.roundsLeft > 0 {
                remaining.append(buff)
            } else {
                events.append(.buffExpired(effect: buff.effect))
            }
        }
        buffs = remaining
    }
```

Replace `characterAttacks` so buffs apply (accuracy adds to the hit roll, strength multiplies damage):

```swift
    private mutating func characterAttacks(_ move: Int) throws {
        guard weaponMoves.indices.contains(move) else { throw FightError.invalidMove(move) }
        let weaponMove = weaponMoves[move]
        let effectiveness = TypeChart.effectiveness(
            of: weaponMove.type, weakness: species.weakness, resistances: Set(species.resistances)
        )
        let result = resolve(
            power: weaponMove.power,
            attackerMaxHit: input.character.maxHit,
            attackerAccuracy: input.character.accuracy + activeBuffPercent(.accuracy),
            defenderDefence: species.defence,
            defenderRating: species.defence,
            multipliersPercent: [
                TypeChart.multiplierPercent(effectiveness, rules: rules),
                100 + activeBuffPercent(.strength)
            ]
        )
        events.append(.attacked(
            actor: .character, move: weaponMove.name, hit: result.hit,
            damage: result.damage, critical: result.critical,
            effectiveness: result.hit ? effectiveness : nil
        ))
        enemyHitPoints = max(0, enemyHitPoints - result.damage)
        if enemyHitPoints == 0 {
            let drops = DropRoll.roll(table: species.drops, stream: &stream)
            end(.won(drops: drops))
        }
    }
```

Replace `enemyActs` so a defence buff reduces incoming damage and Redemption fires:

```swift
    private mutating func enemyActs() {
        defer { parryArmed = false }
        if enemyStaggered {
            enemyStaggered = false
            events.append(.staggered)
            return
        }
        let move = species.moves[intent]
        let result = resolve(
            power: move.power,
            attackerMaxHit: species.maxHit,
            attackerAccuracy: species.accuracy,
            defenderDefence: input.character.defence,
            defenderRating: input.character.defence + input.armourDefence,
            multipliersPercent: [max(0, 100 - activeBuffPercent(.defence))]
        )
        var damage = result.damage
        var blocked = false
        if result.hit, parryArmed {
            if stream.passes(percent: blockChancePercent) {
                damage = 0
                blocked = true
                enemyStaggered = true
            } else {
                damage = damage * (100 - parryReductionPercent) / 100
            }
        }
        events.append(.attacked(
            actor: .enemy, move: move.name, hit: result.hit, damage: damage,
            critical: result.critical, effectiveness: nil
        ))
        if blocked { events.append(.blocked) }
        characterHitPoints = max(0, characterHitPoints - damage)
        if characterHitPoints == 0 {
            end(.knockedOut)
            return
        }
        let maximum = input.character.hitPoints
        if redemptionArmed, characterHitPoints * 100 < maximum * rules.redemptionThresholdPercent {
            redemptionArmed = false
            let healed = min(maximum * rules.redemptionHealPercent / 100, maximum - characterHitPoints)
            characterHitPoints += healed
            events.append(.redeemed(healed: healed))
        }
    }
```

- [ ] **Step 5: Run the tests and see them pass**

Run: `./scripts/test.sh --filter FightStateTests`
Expected: PASS, 14 tests.

- [ ] **Step 6: Full suite, then commit**

Run: `./scripts/test.sh` — every earlier suite still passes; the count is 797 + 6 + 8 + 6 + 9 + 3 + 40 + 3 + 14 = 886.

```bash
git add Sources/IronroadCore/FightLog.swift Sources/IronroadCore/FightState.swift Tests/IronroadCoreTests/FightStateTests.swift
git commit -m "Add Bag, Pray and Run to the fight"
```

---

### Task 10: `FightEngine.run`, the log and its fingerprint

**Parallelism:** depends on Task 9. Tasks 11, 16, 21 depend on it.

**Files:**
- Create: `Sources/IronroadCore/FightEngine.swift`
- Modify: `Sources/IronroadCore/FightLog.swift` (add `FightLog` and two error cases)
- Test: `Tests/IronroadCoreTests/FightEngineTests.swift`

**Interfaces:**
- Produces: `FightLog(input:choices:events:outcome:)` with `rounds: Int` and `fingerprint() throws -> String` (sixteen lowercase hex digits of FNV‑1a over the canonical JSON); `FightEngine.run(input:choices:rules:) throws -> FightLog`; `FightError.choicesAfterEnd`, `FightError.unfinished`.

**Why:** the server verifies a submitted fight by folding the same choices through the same engine and comparing fingerprints. The fingerprint is FNV‑1a rather than SHA‑256 because `IronroadCore` has no `CryptoKit` on Linux and the hash only needs to detect drift, not resist an adversary; the server holds the seed and replays anyway.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/FightEngineTests.swift`:

```swift
import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight engine")
struct FightEngineTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static let goldenInput = FightInput(
        character: CombatStatistics.project(levelsBySkill: uniform(30)),
        weapon: "iron_maul", armourDefence: 21, prayersUnlocked: ["protect_item", "ward"],
        bag: [ItemStack(itemID: "stew", quantity: 2)], speciesID: "moor_bandit",
        seed: 42, rulesVersion: 1
    )

    /// Recorded once from the first passing run of `goldenChoices` and never
    /// changed except by a deliberate rules or content change, which is
    /// then a `CombatRules` schema bump.
    static let goldenFingerprint = "0000000000000000"

    static func attackOnly(_ input: FightInput) throws -> [FightChoice] {
        var state = try FightState(input: input)
        while !state.isOver {
            try state.apply(.attack(move: 0))
            try #require(state.round < 500)
        }
        return state.choices
    }

    @Test("Folding the choices reproduces the stepped events")
    func foldMatchesStep() throws {
        let choices = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, choices: choices)
        var stepped = try FightState(input: Self.goldenInput)
        for choice in choices { try stepped.apply(choice) }
        #expect(log.events == stepped.events)
        #expect(log.outcome == stepped.outcome)
        #expect(log.rounds == stepped.round)
    }

    @Test("A choice after the end and an unfinished list are both refused")
    func boundaries() throws {
        let choices = try Self.attackOnly(Self.goldenInput)
        #expect(throws: FightError.choicesAfterEnd) {
            try FightEngine.run(input: Self.goldenInput, choices: choices + [.parry])
        }
        #expect(throws: FightError.unfinished) {
            try FightEngine.run(input: Self.goldenInput, choices: Array(choices.dropLast()))
        }
    }

    @Test("The fingerprint is a function of the log and changes with the seed")
    func fingerprint() throws {
        let choices = try Self.attackOnly(Self.goldenInput)
        let first = try FightEngine.run(input: Self.goldenInput, choices: choices).fingerprint()
        let second = try FightEngine.run(input: Self.goldenInput, choices: choices).fingerprint()
        #expect(first == second)
        #expect(first.count == 16)
        #expect(first.allSatisfy { $0.isHexDigit && !$0.isUppercase })

        let otherInput = FightInput(
            character: Self.goldenInput.character, weapon: Self.goldenInput.weapon,
            armourDefence: Self.goldenInput.armourDefence, prayersUnlocked: Self.goldenInput.prayersUnlocked,
            bag: Self.goldenInput.bag, speciesID: Self.goldenInput.speciesID, seed: 43, rulesVersion: 1
        )
        let otherChoices = try Self.attackOnly(otherInput)
        #expect(try FightEngine.run(input: otherInput, choices: otherChoices).fingerprint() != first)
    }

    @Test("The golden fight reproduces its recorded fingerprint")
    func golden() throws {
        let choices = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, choices: choices)
        #expect(try log.fingerprint() == Self.goldenFingerprint)
    }

    @Test("The log round-trips through the API coding")
    func codable() throws {
        let choices = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, choices: choices)
        let data = try APIJSONCoding.encode(log)
        let decoded = try APIJSONCoding.decode(FightLog.self, from: data)
        #expect(decoded == log)
    }

    @Test("Drops roll every entry at its rate and coins in range")
    func dropRoll() {
        let table = DropTable(coinsMinimum: 3, coinsMaximum: 5, entries: [
            DropEntry(itemID: "bread", minimum: 2, maximum: 2, perMille: 1_000),
            DropEntry(itemID: "pie", perMille: 0)
        ])
        for seed in 1...50 {
            var stream = SeededStream(seed: UInt64(seed), name: "drops")
            let drops = DropRoll.roll(table: table, stream: &stream)
            #expect(drops.count == 2)
            #expect(drops[0].itemID == ItemCatalog.coins && (3...5).contains(drops[0].quantity))
            #expect(drops[1] == ItemStack(itemID: "bread", quantity: 2))
        }
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter FightEngineTests`
Expected: compile FAIL — `cannot find 'FightEngine' in scope`.

- [ ] **Step 3: Implement**

Append to `Sources/IronroadCore/FightLog.swift`:

```swift
/// One finished fight: the inputs, every choice, every event, the outcome.
public struct FightLog: Codable, Sendable, Equatable {
    public let input: FightInput
    public let choices: [FightChoice]
    public let events: [FightEvent]
    public let outcome: FightOutcome

    public init(input: FightInput, choices: [FightChoice], events: [FightEvent], outcome: FightOutcome) {
        self.input = input
        self.choices = choices
        self.events = events
        self.outcome = outcome
    }

    public var rounds: Int {
        events.reduce(0) { count, event in
            if case .roundStarted = event { count + 1 } else { count }
        }
    }

    /// Sixteen lowercase hex digits of FNV-1a 64 over the canonical JSON
    /// (`APIJSONCoding`, sorted keys). Detects drift between the phone's
    /// engine and the server's; the server replays regardless.
    public func fingerprint() throws -> String {
        let hex = String(FNV1a64.hash(try APIJSONCoding.encode(self)), radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
```

and add two cases to `FightError`:

```swift
    case choicesAfterEnd
    case unfinished
```

Create `Sources/IronroadCore/FightEngine.swift`:

```swift
import Foundation

/// `fight(character, gear, prayers, bag, species, seed, choices) → log`,
/// the spec's pure function. Both the app and the server call this.
public enum FightEngine {
    public static func run(
        input: FightInput,
        choices: [FightChoice],
        rules: CombatRules = .default
    ) throws -> FightLog {
        var state = try FightState(input: input, rules: rules)
        for choice in choices {
            guard !state.isOver else { throw FightError.choicesAfterEnd }
            try state.apply(choice)
        }
        guard let outcome = state.outcome else { throw FightError.unfinished }
        return FightLog(input: input, choices: choices, events: state.events, outcome: outcome)
    }
}
```

- [ ] **Step 4: Run, record the golden, run again**

Run: `./scripts/test.sh --filter FightEngineTests`
Expected: 5 pass and `golden` FAILS, its message showing the actual fingerprint beside `"0000000000000000"`. Copy the actual sixteen digits into `goldenFingerprint`, and run again.
Expected: PASS, 6 tests.

- [ ] **Step 5: Prove the golden guards the draw order**

In `FightState.resolve`, temporarily swap the variance draw and the crit roll. Run the filter: `golden` must fail. Restore the order and confirm it passes.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadCore/FightEngine.swift Sources/IronroadCore/FightLog.swift Tests/IronroadCoreTests/FightEngineTests.swift
git commit -m "Fold choices into a fight log and pin the draw order with a fingerprint"
```

---

### Task 11: The property tests and `Loadout`

**Parallelism:** depends on Task 10.

**Files:**
- Create: `Sources/IronroadCore/Loadout.swift`
- Test: `Tests/IronroadCoreTests/FightPropertyTests.swift`

**Interfaces:**
- Produces: `Loadout(weapon:worn:)` with `armourDefence: Int` and `static func best(levelsBySkill:against:) -> Loadout`, the best gear a level can wear against a species: the equippable weapon whose stronger move does the most against the weakness, and the highest-defence equippable piece per armour slot.

**Why:** spec invariant 26 (two routes to every win), 22 (rest-day player), 24 (route disjointness) as tests, not sentences. If `twoRoutes` fails for a species, the fix is that species' `hitPoints` or move `power` in the registry, or an item's numbers in the catalogue — content — and the commit message says which and why. The engine is not tuned to pass a content test.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/FightPropertyTests.swift`:

```swift
import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight properties")
struct FightPropertyTests {

    static let seeds: [UInt64] = Array(1...11)
    static let majority = 6

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static func bestMove(_ state: FightState) -> Int {
        var best = 0
        var bestScore = -1
        for (index, move) in state.weaponMoves.enumerated() {
            let effectiveness = TypeChart.effectiveness(
                of: move.type, weakness: state.species.weakness, resistances: Set(state.species.resistances)
            )
            let score = move.power * TypeChart.multiplierPercent(effectiveness, rules: state.rules)
            if score > bestScore { best = index; bestScore = score }
        }
        return best
    }

    static func wins(species: Species, level: Int, geared: Bool) throws -> Int {
        let levels = uniform(level)
        let loadout = geared
            ? Loadout.best(levelsBySkill: levels, against: species)
            : Loadout(weapon: nil, worn: [:])
        var wins = 0
        for seed in seeds {
            let input = FightInput(
                character: CombatStatistics.project(levelsBySkill: levels),
                weapon: loadout.weapon, armourDefence: loadout.armourDefence,
                prayersUnlocked: [], bag: [], speciesID: species.id, seed: seed, rulesVersion: 1
            )
            var state = try FightState(input: input)
            let move = bestMove(state)
            while !state.isOver {
                try state.apply(.attack(move: move))
                try #require(state.round < 1_000, "\(species.id.rawValue) at level \(level) never ended")
            }
            if case .won = state.outcome { wins += 1 }
        }
        return wins
    }

    static func firstWinningLevel(species: Species, geared: Bool) throws -> Int? {
        for level in LevelCurve.minimumLevel...LevelCurve.maximumLevel
        where try wins(species: species, level: level, geared: geared) >= majority {
            return level
        }
        return nil
    }

    @Test("Two routes to every win, and the geared route is lower", arguments: SpeciesRegistry.all)
    func twoRoutes(species: Species) throws {
        let naked = try #require(
            try Self.firstWinningLevel(species: species, geared: false),
            "\(species.id.rawValue) has no naked route"
        )
        let geared = try #require(
            try Self.firstWinningLevel(species: species, geared: true),
            "\(species.id.rawValue) has no geared route"
        )
        #expect(geared < naked, "\(species.id.rawValue): geared \(geared), naked \(naked)")
    }

    @Test("The engine's inputs carry no date, session or Energy")
    func restDayPlayer() {
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill: Self.uniform(1)),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 1, rulesVersion: 1
        )
        for child in Mirror(reflecting: input).children {
            #expect(!(child.value is Date), child.label ?? "")
            #expect(child.label?.lowercased().contains("energy") != true, child.label ?? "")
            #expect(child.label?.lowercased().contains("session") != true, child.label ?? "")
        }
        for child in Mirror(reflecting: input.character).children {
            #expect(child.value is Int, child.label ?? "")
        }
    }

    @Test("No species drops anything ledger-side or unknown", arguments: SpeciesRegistry.all)
    func routeDisjointness(species: Species) throws {
        for entry in species.drops.entries {
            let item = try #require(ItemCatalog.item(entry.itemID), entry.itemID.rawValue)
            #expect(!item.ledgerSide, "\(species.id.rawValue) drops \(item.id.rawValue)")
        }
    }

    @Test("The best loadout only wears what the level allows and prefers the weakness")
    func loadoutRespectsRequirements() {
        let anvil = SpeciesRegistry.species("anvil")!
        let low = Loadout.best(levelsBySkill: Self.uniform(1), against: anvil)
        #expect(low.weapon == "moor_cudgel")   // crush at level one beats the barbell's power? no — see below
        for (_, itemID) in low.worn {
            #expect(ItemCatalog.canEquip(ItemCatalog.item(itemID)!, levelsBySkill: Self.uniform(1)))
        }
        let mid = Loadout.best(levelsBySkill: Self.uniform(30), against: anvil)
        #expect(mid.weapon == "iron_maul")
        #expect(mid.worn[.body] == "chain_hauberk")
        #expect(mid.armourDefence == 14 + 7 + 10)
    }
}
```

Note on the first expectation in `loadoutRespectsRequirements`: at level one the equippable crush weapons are the Moor Cudgel (power 10 on its stronger move) and the Ironbound Barbell (power 11). Both are super effective against the Anvil, so the barbell scores higher. Change that line to `#expect(low.weapon == "ironbound_barbell")` before running; it is written out here so the reasoning is on record.

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter FightPropertyTests`
Expected: compile FAIL — `cannot find 'Loadout' in scope`.

- [ ] **Step 3: Implement**

Create `Sources/IronroadCore/Loadout.swift`:

```swift
import Foundation

/// A weapon and worn armour. `best` is what the property test wears and
/// what a compendium card can recommend: the strongest gear the level allows.
public struct Loadout: Sendable, Equatable {
    public let weapon: ItemID?
    public let worn: [WornSlot: ItemID]

    public init(weapon: ItemID?, worn: [WornSlot: ItemID]) {
        self.weapon = weapon
        self.worn = worn
    }

    public var armourDefence: Int {
        worn.values.compactMap { ItemCatalog.item($0)?.defence }.reduce(0, +)
    }

    public static func best(
        levelsBySkill: [Skill: Int],
        against species: Species,
        rules: CombatRules = .default
    ) -> Loadout {
        let equippable = ItemCatalog.all.filter { ItemCatalog.canEquip($0, levelsBySkill: levelsBySkill) }

        var weapon: ItemID?
        var weaponScore = -1
        for item in equippable where item.kind == .weapon {
            let score = item.moves.map { move -> Int in
                let effectiveness = TypeChart.effectiveness(
                    of: move.type, weakness: species.weakness, resistances: Set(species.resistances)
                )
                return move.power * TypeChart.multiplierPercent(effectiveness, rules: rules)
            }.max() ?? 0
            if score > weaponScore {
                weapon = item.id
                weaponScore = score
            }
        }

        var worn: [WornSlot: ItemID] = [:]
        var defenceBySlot: [WornSlot: Int] = [:]
        for item in equippable where item.kind == .armour {
            guard let slot = item.slot else { continue }
            if item.defence > (defenceBySlot[slot] ?? -1) {
                worn[slot] = item.id
                defenceBySlot[slot] = item.defence
            }
        }
        return Loadout(weapon: weapon, worn: worn)
    }
}
```

- [ ] **Step 4: Run the test and see it pass**

Run: `./scripts/test.sh --filter FightPropertyTests`
Expected: PASS, 39 tests. `twoRoutes` is the one that may fail on content. If it does for a species, the failure names the species and the two levels; adjust that species' `hitPoints` or a move's `power` in `SpeciesRegistry.swift` by the smallest step that passes, re-run, and record the change and its reason in the commit message. Do not change `CombatRules`.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/Loadout.swift Tests/IronroadCoreTests/FightPropertyTests.swift
git commit -m "Prove two routes to every win, route disjointness and the rest-day player"
```

---

### Task 12: Death resolution and pile rot

**Parallelism:** depends on Task 4 only; can run alongside Tasks 8–11.

**Files:**
- Create: `Sources/IronroadCore/DeathResolution.swift`
- Test: `Tests/IronroadCoreTests/DeathResolutionTests.swift`

**Interfaces:**
- Produces: `DeathResolution(kept:dropped:)`; `DeathResolver.resolve(bag:protectItem:rules:) -> DeathResolution`; `PileRot.remaining(dropped:droppedAt:now:rules:) -> [ItemStack]`.

**Why:** the spec keeps the three most valuable items, four with Protect Item, and rots the pile lowest value first. Units are the atom: a stack of coins is one coin per unit, so a purse never outranks a weapon. Both functions are pure over stacks, dates injected.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/DeathResolutionTests.swift`:

```swift
import Foundation
import Testing

@testable import IronroadCore

@Suite("Death resolution")
struct DeathResolutionTests {

    static let bag: [ItemStack] = [
        ItemStack(itemID: "coins", quantity: 500),
        ItemStack(itemID: "iron_maul", quantity: 1),
        ItemStack(itemID: "stew", quantity: 3),
        ItemStack(itemID: "chain_hauberk", quantity: 1)
    ]

    @Test("Three most valuable units are kept, the rest drop, in bag order")
    func keepsThree() {
        let resolution = DeathResolver.resolve(bag: Self.bag, protectItem: false)
        #expect(resolution.kept == [
            ItemStack(itemID: "iron_maul", quantity: 1),
            ItemStack(itemID: "stew", quantity: 1),
            ItemStack(itemID: "chain_hauberk", quantity: 1)
        ])
        #expect(resolution.dropped == [
            ItemStack(itemID: "coins", quantity: 500),
            ItemStack(itemID: "stew", quantity: 2)
        ])
    }

    @Test("Protect Item keeps a fourth")
    func protectItem() {
        let resolution = DeathResolver.resolve(bag: Self.bag, protectItem: true)
        #expect(resolution.kept.first { $0.itemID == "stew" }?.quantity == 2)
    }

    @Test("A purse of coins is coins, one unit each")
    func coinsAreUnits() {
        let resolution = DeathResolver.resolve(
            bag: [ItemStack(itemID: "coins", quantity: 500), ItemStack(itemID: "bread", quantity: 1)],
            protectItem: false
        )
        #expect(resolution.kept == [
            ItemStack(itemID: "coins", quantity: 2),
            ItemStack(itemID: "bread", quantity: 1)
        ])
        #expect(resolution.dropped == [ItemStack(itemID: "coins", quantity: 498)])
    }

    @Test("An empty bag resolves to nothing")
    func empty() {
        let resolution = DeathResolver.resolve(bag: [], protectItem: true)
        #expect(resolution.kept.isEmpty && resolution.dropped.isEmpty)
    }

    @Test("The pile sheds one unit per interval, lowest value first")
    func rot() {
        let dropped = [ItemStack(itemID: "coins", quantity: 2), ItemStack(itemID: "stew", quantity: 1)]
        let droppedAt = Date(timeIntervalSince1970: 1_788_270_000)
        let day: TimeInterval = 86_400
        let interval = TimeInterval(CombatRules.default.pileRotIntervalDays) * day
        #expect(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: droppedAt) == dropped)
        #expect(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: droppedAt.addingTimeInterval(interval - 1)) == dropped)
        #expect(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: droppedAt.addingTimeInterval(interval))
            == [ItemStack(itemID: "coins", quantity: 1), ItemStack(itemID: "stew", quantity: 1)])
        #expect(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: droppedAt.addingTimeInterval(interval * 3))
            == [])
        #expect(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: droppedAt.addingTimeInterval(-day)) == dropped)
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter DeathResolutionTests`
Expected: compile FAIL — `cannot find 'DeathResolver' in scope`.

- [ ] **Step 3: Implement**

Create `Sources/IronroadCore/DeathResolution.swift`:

```swift
import Foundation

public struct DeathResolution: Sendable, Equatable {
    public let kept: [ItemStack]
    public let dropped: [ItemStack]

    public init(kept: [ItemStack], dropped: [ItemStack]) {
        self.kept = kept
        self.dropped = dropped
    }
}

/// On a knock-out the character keeps its most valuable units, valued at
/// sell price, and drops the rest where it fell. Units are the atom: five
/// stews are five units, five hundred coins are five hundred.
public enum DeathResolver {
    public static func resolve(
        bag: [ItemStack],
        protectItem: Bool,
        rules: CombatRules = .default
    ) -> DeathResolution {
        let keepCount = rules.keptItemsOnDeath + (protectItem ? rules.protectItemBonus : 0)
        let keptByItem = Self.keptUnits(bag: bag, count: keepCount, mostValuableFirst: true)
        var kept: [ItemStack] = []
        var dropped: [ItemStack] = []
        for stack in bag {
            let keptQuantity = min(stack.quantity, keptByItem[stack.itemID] ?? 0)
            if keptQuantity > 0 {
                kept.append(ItemStack(itemID: stack.itemID, quantity: keptQuantity))
            }
            if stack.quantity - keptQuantity > 0 {
                dropped.append(ItemStack(itemID: stack.itemID, quantity: stack.quantity - keptQuantity))
            }
        }
        return DeathResolution(kept: kept, dropped: dropped)
    }

    /// How many units of each item fall in the first `count` when every unit
    /// is ordered by sell price (descending when `mostValuableFirst`, else
    /// ascending) and then by item id, so ties are deterministic.
    static func keptUnits(bag: [ItemStack], count: Int, mostValuableFirst: Bool) -> [ItemID: Int] {
        var units: [(itemID: ItemID, price: Int)] = []
        for stack in bag {
            let price = ItemCatalog.item(stack.itemID)?.sellPrice ?? 0
            for _ in 0..<max(0, stack.quantity) {
                units.append((stack.itemID, price))
            }
        }
        units.sort { lhs, rhs in
            if lhs.price != rhs.price {
                return mostValuableFirst ? lhs.price > rhs.price : lhs.price < rhs.price
            }
            return lhs.itemID.rawValue < rhs.itemID.rawValue
        }
        var counts: [ItemID: Int] = [:]
        for unit in units.prefix(max(0, count)) {
            counts[unit.itemID, default: 0] += 1
        }
        return counts
    }
}

/// The pile sheds one unit per elapsed interval, lowest value first, so the
/// stakes rise toward the item the player actually cares about.
public enum PileRot {
    public static func remaining(
        dropped: [ItemStack],
        droppedAt: Date,
        now: Date,
        rules: CombatRules = .default
    ) -> [ItemStack] {
        let interval = TimeInterval(rules.pileRotIntervalDays) * 86_400
        let elapsed = now.timeIntervalSince(droppedAt)
        guard elapsed >= interval else { return dropped }
        let shed = Int((elapsed / interval).rounded(.down))
        let shedByItem = DeathResolver.keptUnits(bag: dropped, count: shed, mostValuableFirst: false)
        var remaining: [ItemStack] = []
        for stack in dropped {
            let left = stack.quantity - (shedByItem[stack.itemID] ?? 0)
            if left > 0 {
                remaining.append(ItemStack(itemID: stack.itemID, quantity: left))
            }
        }
        return remaining
    }
}
```

- [ ] **Step 4: Run the test and see it pass**

Run: `./scripts/test.sh --filter DeathResolutionTests`
Expected: PASS, 5 tests.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/DeathResolution.swift Tests/IronroadCoreTests/DeathResolutionTests.swift
git commit -m "Resolve a death: keep three, four with Protect Item, and rot the pile"
```

---

### Task 13: The wild-encounter roll

**Parallelism:** depends on Tasks 1 and 6; can run alongside Tasks 8–12.

**Files:**
- Create: `Sources/IronroadCore/WildEncounter.swift`
- Test: `Tests/IronroadCoreTests/WildEncounterTests.swift`

**Interfaces:**
- Produces: `WildEncounter.streamName = "encounter"`; `WildEncounter.roll(regionSeed:legID:spendOrdinal:biome:regionTier:ratePerMille:registry:) -> SpeciesID?`.

**Why:** spec invariant 33 — a wild encounter is a deterministic function of the spend-log entry that produced it. The stream is named for the leg and given the spend ordinal, exactly the world contract's `(name, ordinals…)` shape, so the generator's future Swift port and this roll never disagree about what a stream is.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/WildEncounterTests.swift`:

```swift
import Testing

@testable import IronroadCore

@Suite("Wild encounters")
struct WildEncounterTests {

    @Test("The same spend rolls the same encounter")
    func deterministic() {
        let a = WildEncounter.roll(regionSeed: 42, legID: "moor_gate_grey_cairn", spendOrdinal: 3,
                                   biome: "lowland_moor", regionTier: 2, ratePerMille: 1_000)
        let b = WildEncounter.roll(regionSeed: 42, legID: "moor_gate_grey_cairn", spendOrdinal: 3,
                                   biome: "lowland_moor", regionTier: 2, ratePerMille: 1_000)
        #expect(a != nil && a == b)
    }

    @Test("A rate of zero never rolls anything; an unknown biome never does either")
    func nothing() {
        for ordinal in Int64(0)..<200 {
            #expect(WildEncounter.roll(regionSeed: 1, legID: "leg", spendOrdinal: ordinal,
                                       biome: "lowland_moor", regionTier: 3, ratePerMille: 0) == nil)
            #expect(WildEncounter.roll(regionSeed: 1, legID: "leg", spendOrdinal: ordinal,
                                       biome: "the_moon", regionTier: 3, ratePerMille: 1_000) == nil)
        }
    }

    @Test("A certain roll always meets something that lives there at or below the tier")
    func eligibility() {
        for ordinal in Int64(0)..<200 {
            let id = WildEncounter.roll(regionSeed: 9, legID: "leg", spendOrdinal: ordinal,
                                        biome: "pine_scarp", regionTier: 1, ratePerMille: 1_000)
            let species = SpeciesRegistry.species(id!)!
            #expect(species.biomes.contains("pine_scarp"))
            #expect(species.tier <= 1)
            #expect(!species.isBoss)
        }
    }

    @Test("The rate is honoured across many spends")
    func rate() {
        var met = 0
        for ordinal in Int64(0)..<2_000 {
            if WildEncounter.roll(regionSeed: 5, legID: "leg", spendOrdinal: ordinal,
                                  biome: "high_fell", regionTier: 3, ratePerMille: 250) != nil {
                met += 1
            }
        }
        #expect((400...600).contains(met), "met \(met) of 2000 at 250 per mille")
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter WildEncounterTests`
Expected: compile FAIL — `cannot find 'WildEncounter' in scope`.

- [ ] **Step 3: Implement**

Create `Sources/IronroadCore/WildEncounter.swift`:

```swift
import Foundation

/// The Pokémon tall grass, keyed to the spend log so replay reproduces it.
/// The stream is `("encounter:<leg id>", spend ordinal)` on the region seed,
/// the world contract's own shape for a named stream.
public enum WildEncounter {
    public static let streamName = "encounter"

    public static func roll(
        regionSeed: UInt64,
        legID: String,
        spendOrdinal: Int64,
        biome: String,
        regionTier: Int,
        ratePerMille: Int,
        registry: [Species] = SpeciesRegistry.lesser
    ) -> SpeciesID? {
        var stream = SeededStream(seed: regionSeed, name: "\(streamName):\(legID)", ordinals: [spendOrdinal])
        guard stream.passes(perMille: ratePerMille) else { return nil }
        let eligible = registry.filter {
            !$0.isBoss && $0.biomes.contains(biome) && $0.tier <= regionTier
        }
        guard !eligible.isEmpty else { return nil }
        return eligible[stream.draw(0, eligible.count - 1)].id
    }
}
```

- [ ] **Step 4: Run the test and see it pass**

Run: `./scripts/test.sh --filter WildEncounterTests`
Expected: PASS, 4 tests.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/WildEncounter.swift Tests/IronroadCoreTests/WildEncounterTests.swift
git commit -m "Roll wild encounters from the spend-log entry that produced them"
```

---

### Task 14: Wire types and the compendium read-model

**Parallelism:** depends on Tasks 6, 10, 12. Tasks 16–19, 21, 23 depend on it.

**Files:**
- Create: `Sources/IronroadCore/FightPayloads.swift`
- Test: `Tests/IronroadCoreTests/FightPayloadsTests.swift`

**Interfaces:**
- Produces: `SeedHex.encode(_:) -> String`, `SeedHex.decode(_:) -> UInt64?`; `FightOpenRequest(speciesID:)`; `FightTicketPayload(fightID:seed:input:species:)`; `FightSubmitRequest(choices:fingerprint:)`; `WornItemPayload(slot:itemID:)`; `BagPayload(stacks:worn:coins:)`; `WornSlotUpdateRequest(itemID:)` whose key must be present and may be null; `FightResultPayload(fightID:outcome:rounds:fingerprint:kept:dropped:bag:)`; `PilePayload(fightID:speciesID:droppedAt:remaining:)`; `RevealState`; `SpeciesRecordCounts(speciesID:fought:killed:killedYou:dropsSeen:)`; `SpeciesCardPayload`; `SpeciesRecordPayload`; `CompendiumPayload`; `Compendium.build(records:rules:) -> CompendiumPayload`.

**Why:** the spec's four reveal states and the card's contents, as one pure function over per-species counts so the server route is a query plus a call, and so the app's card renders from the same payload the tests check. Seeds travel as sixteen hex digits, the world contract's own form.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/FightPayloadsTests.swift`:

```swift
import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight payloads")
struct FightPayloadsTests {

    @Test("Seeds are sixteen lowercase hex digits and round-trip")
    func seedHex() {
        #expect(SeedHex.encode(0) == "0000000000000000")
        #expect(SeedHex.encode(.max) == "ffffffffffffffff")
        #expect(SeedHex.decode(SeedHex.encode(0xDEAD_BEEF)) == 0xDEAD_BEEF)
        #expect(SeedHex.decode("DEADBEEF") == nil)
        #expect(SeedHex.decode("00000000000000000") == nil)
        #expect(SeedHex.decode("zz00000000000000") == nil)
    }

    @Test("A worn-slot update needs the key and accepts null")
    func wornSlotUpdate() throws {
        let unequip = try APIJSONCoding.decode(WornSlotUpdateRequest.self, from: Data(#"{"itemID":null}"#.utf8))
        #expect(unequip.itemID == nil)
        let equip = try APIJSONCoding.decode(WornSlotUpdateRequest.self, from: Data(#"{"itemID":"iron_maul"}"#.utf8))
        #expect(equip.itemID == "iron_maul")
        #expect(throws: DecodingError.self) {
            try APIJSONCoding.decode(WornSlotUpdateRequest.self, from: Data("{}".utf8))
        }
        #expect(String(data: try APIJSONCoding.encode(WornSlotUpdateRequest(itemID: nil)), encoding: .utf8) == #"{"itemID":null}"#)
    }

    @Test("Reveal states follow the counts and the threshold")
    func revealStates() {
        let threshold = CombatRules.default.killedRepeatedlyThreshold
        let records = [
            SpeciesRecordCounts(speciesID: "anvil", fought: 0, killed: 0, killedYou: 0, dropsSeen: []),
            SpeciesRecordCounts(speciesID: "moor_bandit", fought: 2, killed: 0, killedYou: 2, dropsSeen: []),
            SpeciesRecordCounts(speciesID: "bog_zombie", fought: 3, killed: 1, killedYou: 0, dropsSeen: ["bread"]),
            SpeciesRecordCounts(speciesID: "fell_wolf", fought: 9, killed: threshold, killedYou: 1, dropsSeen: ["stew"])
        ]
        let compendium = Compendium.build(records: records)
        #expect(compendium.records.count == SpeciesRegistry.all.count)
        #expect(compendium.speciesCount == SpeciesRegistry.all.count)
        #expect(compendium.encounteredCount == 3)
        #expect(compendium.killedCount == 2)
        func record(_ id: String) -> SpeciesRecordPayload {
            compendium.records.first { $0.speciesID == id }!
        }
        #expect(record("anvil").revealState == .undiscovered && record("anvil").card == nil)
        #expect(record("anvil").art == "boss_anvil")
        #expect(record("moor_bandit").revealState == .encountered)
        #expect(record("moor_bandit").card?.weakness == .crush)
        #expect(record("moor_bandit").card?.moves.allSatisfy { $0.tell == nil } == true)
        #expect(record("moor_bandit").card?.dropTable == nil)
        #expect(record("bog_zombie").revealState == .killed)
        #expect(record("bog_zombie").card?.dropsSeen == ["bread"])
        #expect(record("bog_zombie").card?.dropTable == nil)
        #expect(record("fell_wolf").revealState == .killedRepeatedly)
        #expect(record("fell_wolf").card?.moves.contains { $0.tell != nil } == true)
        #expect(record("fell_wolf").card?.dropTable == SpeciesRegistry.species("fell_wolf")!.drops)
    }

    @Test("Payloads round-trip through the API coding")
    func roundTrip() throws {
        let species = SpeciesRegistry.species("anvil")!
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill: [:]), weapon: nil, armourDefence: 0,
            prayersUnlocked: [], bag: [], speciesID: species.id, seed: 7, rulesVersion: 1
        )
        let ticket = FightTicketPayload(fightID: 12, seed: SeedHex.encode(7), input: input, species: species)
        #expect(try APIJSONCoding.decode(FightTicketPayload.self, from: try APIJSONCoding.encode(ticket)) == ticket)

        let submit = FightSubmitRequest(choices: [.attack(move: 1), .parry, .eat("stew"), .run], fingerprint: "00")
        #expect(try APIJSONCoding.decode(FightSubmitRequest.self, from: try APIJSONCoding.encode(submit)) == submit)

        let bag = BagPayload(stacks: [ItemStack(itemID: "coins", quantity: 3)],
                             worn: [WornItemPayload(slot: "weapon", itemID: "iron_maul")], coins: 3)
        let result = FightResultPayload(fightID: 12, outcome: .knockedOut, rounds: 4, fingerprint: "00",
                                        kept: [], dropped: [ItemStack(itemID: "coins", quantity: 3)], bag: bag)
        #expect(try APIJSONCoding.decode(FightResultPayload.self, from: try APIJSONCoding.encode(result)) == result)

        let pile = PilePayload(fightID: 12, speciesID: "anvil", droppedAt: Date(timeIntervalSince1970: 1_788_270_000),
                               remaining: [ItemStack(itemID: "coins", quantity: 3)])
        #expect(try APIJSONCoding.decode(PilePayload.self, from: try APIJSONCoding.encode(pile)) == pile)
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter FightPayloadsTests`
Expected: compile FAIL — `cannot find 'SeedHex' in scope`.

- [ ] **Step 3: Implement**

Create `Sources/IronroadCore/FightPayloads.swift`:

```swift
import Foundation

/// Seeds travel as sixteen lowercase hex digits, the world contract's form.
public enum SeedHex {
    public static func encode(_ seed: UInt64) -> String {
        let hex = String(seed, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }

    public static func decode(_ text: String) -> UInt64? {
        guard text.count == 16,
              text.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return nil }
        return UInt64(text, radix: 16)
    }
}

public struct FightOpenRequest: Codable, Sendable, Equatable {
    public let speciesID: String
    public init(speciesID: String) { self.speciesID = speciesID }
}

public struct FightTicketPayload: Codable, Sendable, Equatable {
    public let fightID: Int64
    public let seed: String
    public let input: FightInput
    public let species: Species

    public init(fightID: Int64, seed: String, input: FightInput, species: Species) {
        self.fightID = fightID
        self.seed = seed
        self.input = input
        self.species = species
    }
}

public struct FightSubmitRequest: Codable, Sendable, Equatable {
    public let choices: [FightChoice]
    public let fingerprint: String

    public init(choices: [FightChoice], fingerprint: String) {
        self.choices = choices
        self.fingerprint = fingerprint
    }
}

public struct WornItemPayload: Codable, Sendable, Equatable {
    public let slot: String
    public let itemID: String

    public init(slot: String, itemID: String) {
        self.slot = slot
        self.itemID = itemID
    }
}

public struct BagPayload: Codable, Sendable, Equatable {
    public let stacks: [ItemStack]
    public let worn: [WornItemPayload]
    public let coins: Int

    public init(stacks: [ItemStack], worn: [WornItemPayload], coins: Int) {
        self.stacks = stacks
        self.worn = worn
        self.coins = coins
    }

    public static let empty = BagPayload(stacks: [], worn: [], coins: 0)
}

/// `itemID` must be present; null unequips. Same contract as
/// `EquipmentSlotUpdateRequest`.
public struct WornSlotUpdateRequest: Codable, Sendable, Equatable {
    public let itemID: String?

    public init(itemID: String?) { self.itemID = itemID }

    private enum CodingKeys: String, CodingKey { case itemID }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.contains(.itemID) else {
            throw DecodingError.keyNotFound(
                CodingKeys.itemID,
                .init(codingPath: decoder.codingPath, debugDescription: "itemID must be present, null to unequip.")
            )
        }
        itemID = try container.decodeIfPresent(String.self, forKey: .itemID)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(itemID, forKey: .itemID)
    }
}

public struct FightResultPayload: Codable, Sendable, Equatable {
    public let fightID: Int64
    public let outcome: FightOutcome
    public let rounds: Int
    public let fingerprint: String
    /// On a knock-out, what stayed in the bag and what fell. Empty otherwise.
    public let kept: [ItemStack]
    public let dropped: [ItemStack]
    public let bag: BagPayload

    public init(
        fightID: Int64, outcome: FightOutcome, rounds: Int, fingerprint: String,
        kept: [ItemStack], dropped: [ItemStack], bag: BagPayload
    ) {
        self.fightID = fightID
        self.outcome = outcome
        self.rounds = rounds
        self.fingerprint = fingerprint
        self.kept = kept
        self.dropped = dropped
        self.bag = bag
    }
}

public struct PilePayload: Codable, Sendable, Equatable {
    public let fightID: Int64?
    public let speciesID: String?
    public let droppedAt: Date?
    public let remaining: [ItemStack]

    public init(fightID: Int64?, speciesID: String?, droppedAt: Date?, remaining: [ItemStack]) {
        self.fightID = fightID
        self.speciesID = speciesID
        self.droppedAt = droppedAt
        self.remaining = remaining
    }

    public static let empty = PilePayload(fightID: nil, speciesID: nil, droppedAt: nil, remaining: [])
}

public enum RevealState: String, Codable, Sendable, Equatable {
    case undiscovered
    case encountered
    case killed
    case killedRepeatedly
}

/// Per-species counts, the compendium's only input. The server derives
/// them from the fight log; nothing else is stored.
public struct SpeciesRecordCounts: Codable, Sendable, Equatable {
    public let speciesID: SpeciesID
    public let fought: Int
    public let killed: Int
    public let killedYou: Int
    public let dropsSeen: [ItemID]

    public init(speciesID: SpeciesID, fought: Int, killed: Int, killedYou: Int, dropsSeen: [ItemID]) {
        self.speciesID = speciesID
        self.fought = fought
        self.killed = killed
        self.killedYou = killedYou
        self.dropsSeen = dropsSeen
    }
}

public struct SpeciesCardPayload: Codable, Sendable, Equatable {
    public let name: String
    public let kind: String
    public let tier: Int
    public let lean: Lean
    public let weakness: DamageType
    public let resistances: [DamageType]
    public let maxHit: Int
    public let accuracy: Int
    public let defence: Int
    public let hitPoints: Int
    public let escapeThreshold: Int
    /// Tells are present only at `killedRepeatedly`.
    public let moves: [EnemyMove]
    public let dropsSeen: [ItemID]
    /// Present only at `killedRepeatedly`.
    public let dropTable: DropTable?
}

public struct SpeciesRecordPayload: Codable, Sendable, Equatable {
    public let speciesID: String
    public let art: String
    public let isBoss: Bool
    public let revealState: RevealState
    public let fought: Int
    public let killed: Int
    public let killedYou: Int
    public let card: SpeciesCardPayload?
}

public struct CompendiumPayload: Codable, Sendable, Equatable {
    public let records: [SpeciesRecordPayload]
    public let speciesCount: Int
    public let encounteredCount: Int
    public let killedCount: Int
    public let killedRepeatedlyThreshold: Int
}

/// The spec's four reveal states over the registry and the counts.
public enum Compendium {
    public static func build(
        records: [SpeciesRecordCounts],
        rules: CombatRules = .default
    ) -> CompendiumPayload {
        let countsByID = Dictionary(uniqueKeysWithValues: records.map { ($0.speciesID, $0) })
        var payloads: [SpeciesRecordPayload] = []
        var encountered = 0
        var killed = 0
        for species in SpeciesRegistry.all {
            let counts = countsByID[species.id]
                ?? SpeciesRecordCounts(speciesID: species.id, fought: 0, killed: 0, killedYou: 0, dropsSeen: [])
            let state: RevealState
            if counts.fought == 0 {
                state = .undiscovered
            } else if counts.killed == 0 {
                state = .encountered
            } else if counts.killed < rules.killedRepeatedlyThreshold {
                state = .killed
            } else {
                state = .killedRepeatedly
            }
            if state != .undiscovered { encountered += 1 }
            if counts.killed > 0 { killed += 1 }

            let card: SpeciesCardPayload? = state == .undiscovered ? nil : SpeciesCardPayload(
                name: species.name, kind: species.kind, tier: species.tier, lean: species.lean,
                weakness: species.weakness, resistances: species.resistances,
                maxHit: species.maxHit, accuracy: species.accuracy, defence: species.defence,
                hitPoints: species.hitPoints, escapeThreshold: species.escapeThreshold,
                moves: state == .killedRepeatedly
                    ? species.moves
                    : species.moves.map { EnemyMove(name: $0.name, power: $0.power, tell: nil) },
                dropsSeen: state == .encountered ? [] : counts.dropsSeen,
                dropTable: state == .killedRepeatedly ? species.drops : nil
            )
            payloads.append(SpeciesRecordPayload(
                speciesID: species.id.rawValue, art: species.art, isBoss: species.isBoss,
                revealState: state, fought: counts.fought, killed: counts.killed,
                killedYou: counts.killedYou, card: card
            ))
        }
        return CompendiumPayload(
            records: payloads, speciesCount: SpeciesRegistry.all.count,
            encounteredCount: encountered, killedCount: killed,
            killedRepeatedlyThreshold: rules.killedRepeatedlyThreshold
        )
    }
}
```

- [ ] **Step 4: Run the test and see it pass**

Run: `./scripts/test.sh --filter FightPayloadsTests`
Expected: PASS, 4 tests.

- [ ] **Step 5: Full suite and commit**

Run: `./scripts/test.sh`. Expected count: 886 + 6 + 39 + 5 + 4 + 4 = 944.

```bash
git add Sources/IronroadCore/FightPayloads.swift Tests/IronroadCoreTests/FightPayloadsTests.swift
git commit -m "Add the fight, bag, pile and compendium wire types"
```

---

### Task 15: Migration `v11-fights`

**Parallelism:** independent of Tasks 1–14; Tasks 16–17 depend on it.

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (append one migration after `v10-workout-outcomes-and-push`)
- Test: `Tests/IronroadPersistenceTests/FightMigrationTests.swift`

**Interfaces:**
- Produces: tables `fight`, `bag_item`, `fight_drop`, `pile_item`; indexes `idx_fight_user_species`, `idx_bag_item_worn` (unique, partial), `idx_pile_item_user_open`.

**Why:** the spec's one new persisted structure is the append-only fight log; the bag, the drop audit and the pile are what a fight writes. Every constraint is in a `CREATE TABLE` so the construct that crash-looped v7 and v10 cannot recur here, and `MigrationPortabilityTests` proves it.

- [ ] **Step 1: Check master's highest migration**

Run: `git log origin/master --oneline -1 -- Sources/IronroadPersistence/Database.swift` and `grep -n 'registerMigration("v' Sources/IronroadPersistence/Database.swift | tail -1`.
Expected: the last registered migration is `v10-workout-outcomes-and-push`. If master has moved to `v11`, this migration becomes `v12` everywhere below.

- [ ] **Step 2: Write the failing test**

Create `Tests/IronroadPersistenceTests/FightMigrationTests.swift`:

```swift
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("Fight migration")
struct FightMigrationTests {

    @Test("v11 creates the four fight tables")
    func tablesExist() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.read { db in
            for table in ["fight", "bag_item", "fight_drop", "pile_item"] {
                #expect(try db.tableExists(table), table)
            }
        }
    }

    @Test("A fight row is either open or fully submitted, never half")
    func fightRowShape() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
                VALUES ('owner', 'anvil', '000000000000002a', 1, '{}', 1788270000)
                """)
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    UPDATE fight SET submitted_at = 1788270100, outcome = 'won' WHERE id = 1
                    """)
            }
            try db.execute(sql: """
                UPDATE fight SET submitted_at = 1788270100, choices_json = '[]', outcome = 'won',
                    fingerprint = '0123456789abcdef' WHERE id = 1
                """)
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
                    VALUES ('owner', 'anvil', 'short', 1, '{}', 1788270000)
                    """)
            }
        }
    }

    @Test("One worn item per slot per user")
    func wornSlotIsUnique() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                VALUES ('owner', 'iron_maul', 1, 'weapon', 1788270000)
                """)
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                    VALUES ('owner', 'ash_spear', 1, 'weapon', 1788270000)
                    """)
            }
            try db.execute(sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                VALUES ('owner', 'ash_spear', 1, NULL, 1788270000)
                """)
            try db.execute(sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                VALUES ('someone_else', 'quarry_blade', 1, 'weapon', 1788270000)
                """)
        }
    }

    @Test("Drops and piles reference a fight and refuse zero quantities")
    func dropsReferenceFights() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    INSERT INTO fight_drop (fight_id, user_id, item_id, quantity) VALUES (99, 'owner', 'coins', 1)
                    """)
            }
            try db.execute(sql: """
                INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
                VALUES ('owner', 'anvil', '000000000000002a', 1, '{}', 1788270000)
                """)
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    INSERT INTO pile_item (user_id, fight_id, item_id, quantity, dropped_at)
                    VALUES ('owner', 1, 'coins', 0, 1788270000)
                    """)
            }
            try db.execute(sql: """
                INSERT INTO pile_item (user_id, fight_id, item_id, quantity, dropped_at)
                VALUES ('owner', 1, 'coins', 3, 1788270000)
                """)
        }
    }
}
```

- [ ] **Step 3: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter FightMigrationTests`
Expected: FAIL — `tablesExist` reports `fight` does not exist.

- [ ] **Step 4: Implement**

In `Sources/IronroadPersistence/Database.swift`, after the closing brace of the `v10-workout-outcomes-and-push` registration and before `return migrator`, add:

```swift
        // Fights, the bag, the drop audit and the death pile. Every
        // constraint lives in a CREATE TABLE: no ALTER TABLE ADD COLUMN
        // with a CHECK, the construct MigrationPortabilityTests rejects.
        migrator.registerMigration("v11-fights") { db in
            try db.execute(sql: """
                CREATE TABLE fight (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    species_id TEXT NOT NULL,
                    seed TEXT NOT NULL CHECK (length(seed) = 16),
                    rules_version INTEGER NOT NULL CHECK (rules_version >= 1),
                    input_json TEXT NOT NULL,
                    opened_at DOUBLE NOT NULL,
                    submitted_at DOUBLE,
                    choices_json TEXT,
                    outcome TEXT CHECK (outcome IN ('won', 'knocked_out', 'fled')),
                    fingerprint TEXT CHECK (fingerprint IS NULL OR length(fingerprint) = 16),
                    CHECK (
                        (submitted_at IS NULL AND choices_json IS NULL
                            AND outcome IS NULL AND fingerprint IS NULL)
                        OR
                        (submitted_at IS NOT NULL AND choices_json IS NOT NULL
                            AND outcome IS NOT NULL AND fingerprint IS NOT NULL)
                    )
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_fight_user_species
                ON fight (user_id, species_id, submitted_at)
                """)

            try db.execute(sql: """
                CREATE TABLE bag_item (
                    user_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    quantity INTEGER NOT NULL CHECK (quantity >= 0),
                    worn_slot TEXT,
                    updated_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, item_id)
                )
                """)
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_bag_item_worn
                ON bag_item (user_id, worn_slot) WHERE worn_slot IS NOT NULL
                """)

            try db.execute(sql: """
                CREATE TABLE fight_drop (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    fight_id INTEGER NOT NULL
                        REFERENCES fight(id) ON UPDATE RESTRICT ON DELETE RESTRICT,
                    user_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    quantity INTEGER NOT NULL CHECK (quantity > 0)
                )
                """)

            try db.execute(sql: """
                CREATE TABLE pile_item (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    fight_id INTEGER NOT NULL
                        REFERENCES fight(id) ON UPDATE RESTRICT ON DELETE RESTRICT,
                    item_id TEXT NOT NULL,
                    quantity INTEGER NOT NULL CHECK (quantity > 0),
                    dropped_at DOUBLE NOT NULL,
                    recovered_at DOUBLE
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_pile_item_user_open
                ON pile_item (user_id, recovered_at)
                """)
        }
```

- [ ] **Step 5: Run the tests and the portability guard**

Run: `./scripts/test.sh --filter FightMigrationTests` — PASS, 4 tests.
Run: `./scripts/test.sh --filter MigrationPortabilityTests` — PASS, 1 test.
Run: `./scripts/test.sh --filter DatabaseTests` — PASS, the count unchanged from baseline for that suite.
Run: `scripts/rehearse-sqlite-migrations.sh` if Docker is present; it must complete. If Docker is absent, say so in the commit message.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadPersistence/Database.swift Tests/IronroadPersistenceTests/FightMigrationTests.swift
git commit -m "Add the v11 fight, bag, drop and pile tables"
```

---

### Task 16: `FightStore` and `SQLiteFightStore` — open, submit, records

**Parallelism:** depends on Tasks 14 and 15.

**Files:**
- Create: `Sources/IronroadServer/FightStores.swift`, `Sources/IronroadPersistence/SQLiteFightStore.swift`
- Test: `Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift`

**Interfaces:**
- Consumes: `FightEngine`, `FightInput`, `SeedHex`, `DeathResolver`, `CombatStatistics`, `PrayerRegistry`, `ItemCatalog`, `EquipmentStore` (for the Barbell bridge), `IronroadDatabase`.
- Produces (server): `FightTicket(fightID:input:species:)`; `FightRejection` (`notFound`, `alreadySubmitted`, `invalidChoices`, `replayMismatch`); `FightSubmission` (`accepted(FightResultPayload)`, `rejected(FightRejection)`); `protocol FightStore` with `open(speciesID:levelsBySkill:seed:at:for:) async throws -> FightTicket?`, `submit(fightID:choices:fingerprint:at:for:) async throws -> FightSubmission`, `records(for:) async throws -> [SpeciesRecordCounts]`; `BagUpdateResult` and `protocol BagStore` (declared here, conformed in Task 17).
- Produces (persistence): `SQLiteFightStore(database:equipment:rules:)` conforming to `FightStore`; Task 17 adds `BagStore`.

**Why:** the spec's seed-and-verify architecture. `open` snapshots every input into the row, so replay is exact whatever the ledger does afterwards; `submit` folds the choices through the engine, compares fingerprints, and in one transaction records the outcome, debits consumed food and potions, credits drops, and on a knock-out resolves the death into the pile. The Ironbound Barbell stays in `equipment_drop` and is bridged in as a wieldable weapon; it never drops on death because it is not a bag item, which is a deliberate simplification recorded here.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift`:

```swift
import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite fight store")
struct SQLiteFightStoreTests {
    private static let openedAt = Date(timeIntervalSince1970: 1_788_270_000)
    private static let submittedAt = Date(timeIntervalSince1970: 1_788_270_300)

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static func makeStore() throws -> SQLiteFightStore {
        let database = try IronroadDatabase.inMemory()
        return SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
    }

    /// Plays the ticket attack-only through the real engine and returns the
    /// choices and the log, exactly as a phone would.
    static func play(_ ticket: FightTicket) throws -> (choices: [FightChoice], log: FightLog) {
        var state = try FightState(input: ticket.input)
        while !state.isOver {
            try state.apply(.attack(move: 0))
            try #require(state.round < 1_000)
        }
        let log = try FightEngine.run(input: ticket.input, choices: state.choices)
        return (state.choices, log)
    }

    @Test("Opening snapshots the inputs and issues the seed")
    func open() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 42,
            at: Self.openedAt, for: .owner
        ))
        #expect(ticket.fightID == 1)
        #expect(ticket.input.seed == 42)
        #expect(ticket.input.speciesID == "moor_bandit")
        #expect(ticket.input.weapon == nil)
        #expect(ticket.input.character == CombatStatistics.project(levelsBySkill: Self.uniform(40)))
        #expect(ticket.input.prayersUnlocked == PrayerRegistry.unlocked(atLevel: 40).map(\.id))
        #expect(ticket.species.id == "moor_bandit")
        #expect(try await store.open(speciesID: "nobody", levelsBySkill: [:], seed: 1, at: Self.openedAt, for: .owner) == nil)
    }

    @Test("A won fight is accepted once, credits its drops, and counts in the records")
    func win() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 5,
            at: Self.openedAt, for: .owner
        ))
        let played = try Self.play(ticket)
        guard case .won(let drops) = played.log.outcome else {
            Issue.record("a maxed character should win"); return
        }
        let submission = try await store.submit(
            fightID: ticket.fightID, choices: played.choices,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        guard case .accepted(let result) = submission else {
            Issue.record("expected acceptance, got \(submission)"); return
        }
        #expect(result.outcome == played.log.outcome)
        #expect(result.fingerprint == (try played.log.fingerprint()))
        #expect(result.kept.isEmpty && result.dropped.isEmpty)
        for drop in drops {
            #expect(result.bag.stacks.contains { $0.itemID == drop.itemID && $0.quantity >= drop.quantity })
        }
        #expect(result.bag.coins == drops.first { $0.itemID == ItemCatalog.coins }?.quantity ?? 0)

        let again = try await store.submit(
            fightID: ticket.fightID, choices: played.choices,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        #expect(again == .rejected(.alreadySubmitted))

        let records = try await store.records(for: .owner)
        let bandit = try #require(records.first { $0.speciesID == "moor_bandit" })
        #expect(bandit.fought == 1 && bandit.killed == 1 && bandit.killedYou == 0)
        #expect(Set(bandit.dropsSeen) == Set(drops.map(\.itemID)))
    }

    @Test("A knock-out keeps three items and drops the rest into the pile")
    func knockOut() async throws {
        let store = try Self.makeStore()
        // Earn a purse first, through a real win.
        let first = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 8,
            at: Self.openedAt, for: .owner
        ))
        let firstPlay = try Self.play(first)
        _ = try await store.submit(fightID: first.fightID, choices: firstPlay.choices,
                                   fingerprint: try firstPlay.log.fingerprint(), at: Self.submittedAt, for: .owner)
        let before = try await store.bag(for: .owner)
        #expect(before.coins >= 2)

        let second = try #require(try await store.open(
            speciesID: "reeve", levelsBySkill: Self.uniform(1), seed: 8,
            at: Self.submittedAt, for: .owner
        ))
        let secondPlay = try Self.play(second)
        #expect(secondPlay.log.outcome == .knockedOut)
        let submission = try await store.submit(
            fightID: second.fightID, choices: secondPlay.choices,
            fingerprint: try secondPlay.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        guard case .accepted(let result) = submission else {
            Issue.record("expected acceptance"); return
        }
        let expected = DeathResolver.resolve(bag: before.stacks, protectItem: false)
        #expect(result.kept == expected.kept)
        #expect(result.dropped == expected.dropped)
        // As a set: a debited stack moves to the end of the bag's order.
        #expect(Set(result.bag.stacks) == Set(expected.kept))

        let pile = try await store.pile(at: Self.submittedAt, for: .owner)
        #expect(pile.fightID == second.fightID)
        #expect(pile.remaining == expected.dropped)

        let records = try await store.records(for: .owner)
        let reeve = try #require(records.first { $0.speciesID == "reeve" })
        #expect(reeve.fought == 1 && reeve.killed == 0 && reeve.killedYou == 1)
    }

    @Test("Bad submissions are rejected and change nothing")
    func rejections() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(50), seed: 3,
            at: Self.openedAt, for: .owner
        ))
        let played = try Self.play(ticket)
        #expect(try await store.submit(fightID: 99, choices: played.choices, fingerprint: "0",
                                       at: Self.submittedAt, for: .owner) == .rejected(.notFound))
        #expect(try await store.submit(fightID: ticket.fightID, choices: [.attack(move: 7)], fingerprint: "0",
                                       at: Self.submittedAt, for: .owner) == .rejected(.invalidChoices))
        #expect(try await store.submit(fightID: ticket.fightID, choices: Array(played.choices.dropLast()),
                                       fingerprint: "0", at: Self.submittedAt, for: .owner) == .rejected(.invalidChoices))
        #expect(try await store.submit(fightID: ticket.fightID, choices: played.choices,
                                       fingerprint: "0000000000000000", at: Self.submittedAt, for: .owner)
            == .rejected(.replayMismatch))
        #expect(try await store.submit(fightID: ticket.fightID, choices: played.choices,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt,
                                       for: UserID(rawValue: "someone_else")!) == .rejected(.notFound))
        #expect(try await store.records(for: .owner).allSatisfy { $0.fought == 0 })
    }
}
```

`bag(for:)` and `pile(at:for:)` are `BagStore` members added in Task 17; the compiler will fail on them until then, so the `knockOut` test and the `bag` calls in `win` are written now and made to pass in Task 17. Run only `open` and `rejections` in this task by adding `.disabled("Task 17")` to `win` and `knockOut`, and remove the trait in Task 17.

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter SQLiteFightStoreTests`
Expected: compile FAIL — `cannot find 'SQLiteFightStore' in scope`.

- [ ] **Step 3: Implement the protocols**

Create `Sources/IronroadServer/FightStores.swift`:

```swift
import Foundation
import IronroadCore

public struct FightTicket: Sendable, Equatable {
    public let fightID: Int64
    public let input: FightInput
    public let species: Species

    public init(fightID: Int64, input: FightInput, species: Species) {
        self.fightID = fightID
        self.input = input
        self.species = species
    }
}

public enum FightRejection: String, Sendable, Equatable {
    case notFound
    case alreadySubmitted
    case invalidChoices
    case replayMismatch
}

public enum FightSubmission: Sendable, Equatable {
    case accepted(FightResultPayload)
    case rejected(FightRejection)
}

/// Opens a fight by snapshotting its inputs against a server-issued seed,
/// replays a submission through the engine, and records what happened.
public protocol FightStore: Sendable {
    /// Nil when the species is unknown.
    func open(
        speciesID: SpeciesID,
        levelsBySkill: [Skill: Int],
        seed: UInt64,
        at date: Date,
        for user: UserID
    ) async throws -> FightTicket?

    func submit(
        fightID: Int64,
        choices: [FightChoice],
        fingerprint: String,
        at date: Date,
        for user: UserID
    ) async throws -> FightSubmission

    /// One entry per species the user has fought, derived from the log.
    func records(for user: UserID) async throws -> [SpeciesRecordCounts]
}

public enum BagUpdateResult: Sendable, Equatable {
    case updated(BagPayload)
    case unknownItem
    case notOwned
    case wrongSlot
    case requirementNotMet(EquipRequirement)
}

public protocol BagStore: Sendable {
    func bag(for user: UserID) async throws -> BagPayload

    /// Wears `itemID` in `slot`, or clears the slot when nil. The requirement
    /// is checked against `levelsBySkill` here and nowhere else.
    func wear(
        itemID: ItemID?,
        slot: WornSlot,
        levelsBySkill: [Skill: Int],
        at date: Date,
        for user: UserID
    ) async throws -> BagUpdateResult

    /// What is lying where the character last fell, after rot.
    func pile(at date: Date, for user: UserID) async throws -> PilePayload

    /// Moves what remains of every open pile into the bag.
    func recoverPile(at date: Date, for user: UserID) async throws -> PilePayload
}
```

- [ ] **Step 4: Implement the store's `FightStore` half**

Create `Sources/IronroadPersistence/SQLiteFightStore.swift`:

```swift
import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteFightStoreError: Error, Equatable {
    case corruptRow(Int64)
    case invalidDate
}

/// Fights, the bag and the pile share one type because a submission writes
/// all three in one transaction.
public struct SQLiteFightStore: FightStore, Sendable {
    let database: IronroadDatabase
    let equipment: any EquipmentStore
    let rules: CombatRules

    public init(
        database: IronroadDatabase,
        equipment: any EquipmentStore,
        rules: CombatRules = .default
    ) {
        self.database = database
        self.equipment = equipment
        self.rules = rules
    }

    // MARK: FightStore

    public func open(
        speciesID: SpeciesID,
        levelsBySkill: [Skill: Int],
        seed: UInt64,
        at date: Date,
        for user: UserID
    ) async throws -> FightTicket? {
        guard let species = SpeciesRegistry.species(speciesID) else { return nil }
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        let barbellEquipped = try await equipment.state(for: user)
            .equippedItemIDs.contains(.ironboundBarbell)
        let rules = self.rules
        return try await database.writer.write { db in
            let stacks = try readStacks(db, for: user)
            let wornWeapon = stacks.first { $0.wornSlot == .weapon }?.itemID
            let armourDefence = stacks
                .filter { $0.wornSlot != nil && $0.wornSlot != .weapon }
                .compactMap { ItemCatalog.item($0.itemID)?.defence }
                .reduce(0, +)
            let consumables = stacks
                .filter { [.food, .potion].contains(ItemCatalog.item($0.itemID)?.kind) }
                .map { ItemStack(itemID: $0.itemID, quantity: $0.quantity) }
            let character = CombatStatistics.project(levelsBySkill: levelsBySkill, rules: rules)
            let input = FightInput(
                character: character,
                weapon: wornWeapon ?? (barbellEquipped ? ItemID(rawValue: EquipmentItemID.ironboundBarbell.rawValue) : nil),
                armourDefence: armourDefence,
                prayersUnlocked: PrayerRegistry.unlocked(atLevel: character.prayer).map(\.id),
                bag: consumables,
                speciesID: speciesID,
                seed: seed,
                rulesVersion: rules.schemaVersion
            )
            try db.execute(
                sql: """
                    INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    user.rawValue, speciesID.rawValue, SeedHex.encode(seed), rules.schemaVersion,
                    String(decoding: try APIJSONCoding.encode(input), as: UTF8.self),
                    date.timeIntervalSince1970
                ]
            )
            return FightTicket(fightID: db.lastInsertedRowID, input: input, species: species)
        }
    }

    public func submit(
        fightID: Int64,
        choices: [FightChoice],
        fingerprint: String,
        at date: Date,
        for user: UserID
    ) async throws -> FightSubmission {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        return try await database.writer.write { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT input_json, submitted_at FROM fight WHERE id = ? AND user_id = ?",
                arguments: [fightID, user.rawValue]
            ) else {
                return .rejected(.notFound)
            }
            if (row["submitted_at"] as Double?) != nil {
                return .rejected(.alreadySubmitted)
            }
            let inputJSON: String = row["input_json"]
            guard let input = try? APIJSONCoding.decode(FightInput.self, from: Data(inputJSON.utf8)),
                  let storedRules = CombatRules.supported(schemaVersion: input.rulesVersion) else {
                throw SQLiteFightStoreError.corruptRow(fightID)
            }
            // The fight replays under the rules it was opened with, never
            // the store's current default.
            let log: FightLog
            do {
                log = try FightEngine.run(input: input, choices: choices, rules: storedRules)
            } catch is FightError {
                return .rejected(.invalidChoices)
            }
            let computed = try log.fingerprint()
            guard computed == fingerprint else {
                return .rejected(.replayMismatch)
            }

            // Consumption: every unit eaten or drunk must still be in the bag.
            var consumed: [ItemID: Int] = [:]
            for event in log.events {
                switch event {
                case .ate(let item, _), .drank(let item, _, _, _):
                    consumed[item, default: 0] += 1
                default:
                    break
                }
            }
            let current = try readStacks(db, for: user)
            for (item, quantity) in consumed {
                guard (current.first { $0.itemID == item }?.quantity ?? 0) >= quantity else {
                    return .rejected(.invalidChoices)
                }
                try adjust(db, item: item, by: -quantity, at: date, for: user)
            }

            var kept: [ItemStack] = []
            var dropped: [ItemStack] = []
            let outcomeName: String
            switch log.outcome {
            case .won(let drops):
                outcomeName = "won"
                for drop in drops {
                    try adjust(db, item: drop.itemID, by: drop.quantity, at: date, for: user)
                    try db.execute(
                        sql: "INSERT INTO fight_drop (fight_id, user_id, item_id, quantity) VALUES (?, ?, ?, ?)",
                        arguments: [fightID, user.rawValue, drop.itemID.rawValue, drop.quantity]
                    )
                }
            case .knockedOut:
                outcomeName = "knocked_out"
                let protectItem = log.events.contains {
                    if case .prayed(let prayer, _) = $0 { return prayer == "protect_item" }
                    return false
                }
                let bag = try readStacks(db, for: user).map { ItemStack(itemID: $0.itemID, quantity: $0.quantity) }
                let resolution = DeathResolver.resolve(bag: bag, protectItem: protectItem, rules: storedRules)
                kept = resolution.kept
                dropped = resolution.dropped
                for stack in dropped {
                    try adjust(db, item: stack.itemID, by: -stack.quantity, at: date, for: user)
                    try db.execute(
                        sql: """
                            INSERT INTO pile_item (user_id, fight_id, item_id, quantity, dropped_at)
                            VALUES (?, ?, ?, ?, ?)
                            """,
                        arguments: [user.rawValue, fightID, stack.itemID.rawValue, stack.quantity,
                                    date.timeIntervalSince1970]
                    )
                }
            case .fled:
                outcomeName = "fled"
            }

            try db.execute(
                sql: """
                    UPDATE fight SET submitted_at = ?, choices_json = ?, outcome = ?, fingerprint = ?
                    WHERE id = ?
                    """,
                arguments: [
                    date.timeIntervalSince1970,
                    String(decoding: try APIJSONCoding.encode(choices), as: UTF8.self),
                    outcomeName, computed, fightID
                ]
            )
            let bag = try readBag(db, for: user)
            return .accepted(FightResultPayload(
                fightID: fightID, outcome: log.outcome, rounds: log.rounds, fingerprint: computed,
                kept: kept, dropped: dropped, bag: bag
            ))
        }
    }

    public func records(for user: UserID) async throws -> [SpeciesRecordCounts] {
        try await database.writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT species_id,
                        COUNT(*) AS fought,
                        SUM(CASE WHEN outcome = 'won' THEN 1 ELSE 0 END) AS killed,
                        SUM(CASE WHEN outcome = 'knocked_out' THEN 1 ELSE 0 END) AS killed_you
                    FROM fight
                    WHERE user_id = ? AND submitted_at IS NOT NULL
                    GROUP BY species_id
                    ORDER BY species_id
                    """,
                arguments: [user.rawValue]
            )
            var records: [SpeciesRecordCounts] = []
            for row in rows {
                let speciesID: String = row["species_id"]
                let drops = try Row.fetchAll(
                    db,
                    sql: """
                        SELECT DISTINCT drop_row.item_id
                        FROM fight_drop drop_row
                        JOIN fight ON fight.id = drop_row.fight_id
                        WHERE fight.user_id = ? AND fight.species_id = ?
                        ORDER BY drop_row.item_id
                        """,
                    arguments: [user.rawValue, speciesID]
                ).map { ItemID(rawValue: $0["item_id"] as String) }
                records.append(SpeciesRecordCounts(
                    speciesID: SpeciesID(rawValue: speciesID),
                    fought: row["fought"], killed: row["killed"], killedYou: row["killed_you"],
                    dropsSeen: drops
                ))
            }
            return records
        }
    }

    // MARK: Rows

    struct StackRow: Sendable, Equatable {
        let itemID: ItemID
        let quantity: Int
        let wornSlot: WornSlot?
    }

    func readStacks(_ db: Database, for user: UserID) throws -> [StackRow] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT item_id, quantity, worn_slot FROM bag_item
                WHERE user_id = ? AND quantity > 0
                ORDER BY updated_at, item_id
                """,
            arguments: [user.rawValue]
        ).map { row in
            StackRow(
                itemID: ItemID(rawValue: row["item_id"]),
                quantity: row["quantity"],
                wornSlot: (row["worn_slot"] as String?).flatMap(WornSlot.init(rawValue:))
            )
        }
    }

    func readBag(_ db: Database, for user: UserID) throws -> BagPayload {
        let stacks = try readStacks(db, for: user)
        return BagPayload(
            stacks: stacks.map { ItemStack(itemID: $0.itemID, quantity: $0.quantity) },
            worn: stacks.compactMap { stack in
                stack.wornSlot.map { WornItemPayload(slot: $0.rawValue, itemID: stack.itemID.rawValue) }
            },
            coins: stacks.first { $0.itemID == ItemCatalog.coins }?.quantity ?? 0
        )
    }

    /// Adds `delta` units (negative to remove). A stack that reaches zero
    /// keeps its row with quantity 0 and loses its worn slot.
    func adjust(_ db: Database, item: ItemID, by delta: Int, at date: Date, for user: UserID) throws {
        try db.execute(
            sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                VALUES (?, ?, ?, NULL, ?)
                ON CONFLICT (user_id, item_id) DO UPDATE SET
                    quantity = quantity + excluded.quantity,
                    worn_slot = CASE WHEN quantity + excluded.quantity <= 0 THEN NULL ELSE worn_slot END,
                    updated_at = excluded.updated_at
                """,
            arguments: [user.rawValue, item.rawValue, delta, date.timeIntervalSince1970]
        )
    }
}
```

The `ON CONFLICT … DO UPDATE` upsert needs SQLite 3.24; the jammy container's SQLite is newer than that, and `MigrationPortabilityTests` does not cover store SQL, so run `scripts/rehearse-sqlite-migrations.sh` (which boots the store against the container's SQLite) if Docker is present. The `bag_item` `CHECK (quantity >= 0)` refuses a debit past zero, which is the second line of defence behind the explicit check above.

- [ ] **Step 5: Run the enabled tests and see them pass**

Run: `./scripts/test.sh --filter SQLiteFightStoreTests`
Expected: 2 pass (`open`, `rejections`), 2 disabled.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadServer/FightStores.swift Sources/IronroadPersistence/SQLiteFightStore.swift Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift
git commit -m "Open fights against a seed and replay submissions through the engine"
```

---

### Task 17: `BagStore` — the bag, wearing, the pile

**Parallelism:** depends on Task 16.

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteFightStore.swift` (add the `BagStore` conformance)
- Modify: `Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift` (remove the two `.disabled` traits; append two tests)

**Interfaces:**
- Produces: `SQLiteFightStore: BagStore` with `bag(for:)`, `wear(itemID:slot:levelsBySkill:at:for:)`, `pile(at:for:)`, `recoverPile(at:for:)`.

- [ ] **Step 1: Enable and append the failing tests**

Remove `.disabled("Task 17")` from `win` and `knockOut`. Append inside the suite:

```swift
    @Test("Wearing checks ownership, slot and requirement, and one item per slot")
    func wear() async throws {
        let store = try Self.makeStore()
        // Farm bandits until a weapon drops, through real fights.
        var weapon: ItemID?
        var seed: UInt64 = 1
        while weapon == nil && seed < 200 {
            let ticket = try #require(try await store.open(
                speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: seed,
                at: Self.openedAt, for: .owner
            ))
            let played = try Self.play(ticket)
            _ = try await store.submit(fightID: ticket.fightID, choices: played.choices,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner)
            if case .won(let drops) = played.log.outcome {
                weapon = drops.map(\.itemID).first { ItemCatalog.item($0)?.kind == .weapon }
            }
            seed += 1
        }
        let owned = try #require(weapon, "no weapon dropped in 200 bandit fights")

        #expect(try await store.wear(itemID: "iron_maul", slot: .weapon, levelsBySkill: Self.uniform(99),
                                     at: Self.submittedAt, for: .owner) == .notOwned)
        #expect(try await store.wear(itemID: "no_such_thing", slot: .weapon, levelsBySkill: Self.uniform(99),
                                     at: Self.submittedAt, for: .owner) == .unknownItem)
        #expect(try await store.wear(itemID: owned, slot: .head, levelsBySkill: Self.uniform(99),
                                     at: Self.submittedAt, for: .owner) == .wrongSlot)
        let requirement = ItemCatalog.item(owned)!.requirement!
        if requirement.level > 1 {
            #expect(try await store.wear(itemID: owned, slot: .weapon, levelsBySkill: [:],
                                         at: Self.submittedAt, for: .owner) == .requirementNotMet(requirement))
        }
        guard case .updated(let worn) = try await store.wear(
            itemID: owned, slot: .weapon, levelsBySkill: Self.uniform(99), at: Self.submittedAt, for: .owner
        ) else { Issue.record("expected an update"); return }
        #expect(worn.worn == [WornItemPayload(slot: "weapon", itemID: owned.rawValue)])

        let ticket = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 500,
            at: Self.submittedAt, for: .owner
        ))
        #expect(ticket.input.weapon == owned)

        guard case .updated(let cleared) = try await store.wear(
            itemID: nil, slot: .weapon, levelsBySkill: Self.uniform(99), at: Self.submittedAt, for: .owner
        ) else { Issue.record("expected an update"); return }
        #expect(cleared.worn.isEmpty)
    }

    @Test("Recovering the pile returns what rot has left")
    func recover() async throws {
        let store = try Self.makeStore()
        let first = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 8,
            at: Self.openedAt, for: .owner
        ))
        let firstPlay = try Self.play(first)
        _ = try await store.submit(fightID: first.fightID, choices: firstPlay.choices,
                                   fingerprint: try firstPlay.log.fingerprint(), at: Self.submittedAt, for: .owner)
        let second = try #require(try await store.open(
            speciesID: "reeve", levelsBySkill: Self.uniform(1), seed: 8,
            at: Self.submittedAt, for: .owner
        ))
        let secondPlay = try Self.play(second)
        guard case .accepted(let result) = try await store.submit(
            fightID: second.fightID, choices: secondPlay.choices,
            fingerprint: try secondPlay.log.fingerprint(), at: Self.submittedAt, for: .owner
        ) else { Issue.record("expected acceptance"); return }
        try #require(!result.dropped.isEmpty)

        let interval = TimeInterval(CombatRules.default.pileRotIntervalDays) * 86_400
        let later = Self.submittedAt.addingTimeInterval(interval)
        let expected = PileRot.remaining(dropped: result.dropped, droppedAt: Self.submittedAt, now: later)
        #expect(try await store.pile(at: later, for: .owner).remaining == expected)

        let recovered = try await store.recoverPile(at: later, for: .owner)
        #expect(recovered.remaining == expected)
        let bag = try await store.bag(for: .owner)
        for stack in expected {
            #expect(bag.stacks.contains { $0.itemID == stack.itemID && $0.quantity >= stack.quantity })
        }
        #expect(try await store.pile(at: later, for: .owner) == .empty)
        #expect(try await store.recoverPile(at: later, for: .owner) == .empty)
    }
```

- [ ] **Step 2: Run the tests and see them fail for the right reason**

Run: `./scripts/test.sh --filter SQLiteFightStoreTests`
Expected: compile FAIL — `value of type 'SQLiteFightStore' has no member 'bag'`.

- [ ] **Step 3: Implement the conformance**

Append to `Sources/IronroadPersistence/SQLiteFightStore.swift`:

```swift
extension SQLiteFightStore: BagStore {
    public func bag(for user: UserID) async throws -> BagPayload {
        try await database.writer.read { db in
            try readBag(db, for: user)
        }
    }

    public func wear(
        itemID: ItemID?,
        slot: WornSlot,
        levelsBySkill: [Skill: Int],
        at date: Date,
        for user: UserID
    ) async throws -> BagUpdateResult {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        return try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE bag_item SET worn_slot = NULL, updated_at = ? WHERE user_id = ? AND worn_slot = ?",
                arguments: [date.timeIntervalSince1970, user.rawValue, slot.rawValue]
            )
            if let itemID {
                guard let item = ItemCatalog.item(itemID) else { return .unknownItem }
                guard item.slot == slot else { return .wrongSlot }
                let owned = try readStacks(db, for: user).contains { $0.itemID == itemID }
                guard owned else { return .notOwned }
                if let requirement = item.requirement,
                   !ItemCatalog.canEquip(item, levelsBySkill: levelsBySkill) {
                    return .requirementNotMet(requirement)
                }
                try db.execute(
                    sql: "UPDATE bag_item SET worn_slot = ?, updated_at = ? WHERE user_id = ? AND item_id = ?",
                    arguments: [slot.rawValue, date.timeIntervalSince1970, user.rawValue, itemID.rawValue]
                )
            }
            return .updated(try readBag(db, for: user))
        }
    }

    public func pile(at date: Date, for user: UserID) async throws -> PilePayload {
        try await database.writer.read { db in
            try readPile(db, at: date, for: user)
        }
    }

    public func recoverPile(at date: Date, for user: UserID) async throws -> PilePayload {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        return try await database.writer.write { db in
            let pile = try readPile(db, at: date, for: user)
            for stack in pile.remaining {
                try adjust(db, item: stack.itemID, by: stack.quantity, at: date, for: user)
            }
            try db.execute(
                sql: "UPDATE pile_item SET recovered_at = ? WHERE user_id = ? AND recovered_at IS NULL",
                arguments: [date.timeIntervalSince1970, user.rawValue]
            )
            return pile
        }
    }

    /// Every open pile, each rotted from its own drop time, merged in drop
    /// order. `fightID`, `speciesID` and `droppedAt` describe the most recent.
    func readPile(_ db: Database, at date: Date, for user: UserID) throws -> PilePayload {
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT pile.fight_id, pile.item_id, pile.quantity, pile.dropped_at, fight.species_id
                FROM pile_item pile JOIN fight ON fight.id = pile.fight_id
                WHERE pile.user_id = ? AND pile.recovered_at IS NULL
                ORDER BY pile.dropped_at, pile.id
                """,
            arguments: [user.rawValue]
        )
        guard !rows.isEmpty else { return .empty }
        var remaining: [ItemStack] = []
        var latest: (fightID: Int64, speciesID: String, droppedAt: Date)?
        let groups = Dictionary(grouping: rows) { $0["fight_id"] as Int64 }
        for fightID in groups.keys.sorted() {
            let group = groups[fightID]!
            let droppedAt = Date(timeIntervalSince1970: group[0]["dropped_at"])
            let dropped = group.map { ItemStack(itemID: ItemID(rawValue: $0["item_id"]), quantity: $0["quantity"]) }
            remaining += PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: date, rules: rules)
            latest = (fightID, group[0]["species_id"], droppedAt)
        }
        return PilePayload(
            fightID: latest?.fightID, speciesID: latest?.speciesID,
            droppedAt: latest?.droppedAt, remaining: remaining
        )
    }
}
```

- [ ] **Step 4: Run the tests and see them pass**

Run: `./scripts/test.sh --filter SQLiteFightStoreTests`
Expected: PASS, 6 tests.

- [ ] **Step 5: Full suite and commit**

Run: `./scripts/test.sh`. Expected count: 944 + 4 + 6 = 954.

```bash
git add Sources/IronroadPersistence/SQLiteFightStore.swift Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift
git commit -m "Add the bag, wearing and the death pile to the fight store"
```

---

### Task 18: The fight routes

**Parallelism:** depends on Task 16 (for the protocol) and Task 14. Task 19 can run alongside it in the same file only if the two implementers coordinate on the parameter list; otherwise run 18 then 19.

**Files:**
- Modify: `Sources/IronroadServer/WebhookRouter.swift`
- Test: `Tests/IronroadServerTests/FightRouteTests.swift`

**Interfaces:**
- Produces: `WebhookRouter.build(…, fights: (any FightStore)? = nil, bag: (any BagStore)? = nil, seedGenerator: @escaping @Sendable () -> UInt64 = { UInt64.random(in: .min ... .max) }, now: …, logger: …)`, the three new parameters immediately before `now:`; `WebhookRouter.maximumFightBodyBytes = 64 * 1_024`; routes `POST /fights` (write key; `201` `FightTicketPayload`, `404 species_not_found`), `POST /fights/:fightID/choices` (write key; `200` `FightResultPayload`, `404 fight_not_found`, `409 fight_already_submitted`, `400 invalid_choices`, `422 replay_mismatch`), `GET /fights/records` (read key; `200` `CompendiumPayload`). A router built without `fights` answers all three with `503 service_unavailable`.

**Why:** the seed is generated at the boundary and never chosen by the phone, following the `dropRoll` seam. Levels come from `xpStore.totals(for:)`, the only ledger read a fight makes. Choices for a long fight exceed the 8 KiB mutation cap, so fights get their own cap, named.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadServerTests/FightRouteTests.swift`:

```swift
import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Fight routes")
struct FightRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingFightStore: FightStore {
        private(set) var opened: [(SpeciesID, UInt64, Date)] = []
        private(set) var submitted: [(Int64, [FightChoice], String)] = []
        var submission: FightSubmission = .rejected(.notFound)

        func setSubmission(_ value: FightSubmission) { submission = value }

        func open(speciesID: SpeciesID, levelsBySkill: [Skill: Int], seed: UInt64,
                  at date: Date, for user: UserID) async throws -> FightTicket? {
            guard let species = SpeciesRegistry.species(speciesID) else { return nil }
            opened.append((speciesID, seed, date))
            let input = FightInput(
                character: CombatStatistics.project(levelsBySkill: levelsBySkill), weapon: nil,
                armourDefence: 0, prayersUnlocked: [], bag: [], speciesID: speciesID,
                seed: seed, rulesVersion: 1
            )
            return FightTicket(fightID: 7, input: input, species: species)
        }

        func submit(fightID: Int64, choices: [FightChoice], fingerprint: String,
                    at date: Date, for user: UserID) async throws -> FightSubmission {
            submitted.append((fightID, choices, fingerprint))
            return submission
        }

        func records(for user: UserID) async throws -> [SpeciesRecordCounts] {
            [SpeciesRecordCounts(speciesID: "anvil", fought: 2, killed: 1, killedYou: 1, dropsSeen: ["coins"])]
        }
    }

    private func makeApplication(fights: (any FightStore)?) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            appWriteAPIKey: Self.writeKey,
            fights: fights,
            seedGenerator: { 0xDEAD_BEEF },
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    @Test("Opening needs the write key, issues the seed and snapshots the inputs")
    func open() async throws {
        let store = RecordingFightStore()
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.readKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)
            ) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)
            ) { response in
                #expect(response.status == .created)
                let ticket = try Self.decode(response.body, as: FightTicketPayload.self)
                #expect(ticket.fightID == 7)
                #expect(ticket.seed == "00000000deadbeef")
                #expect(ticket.input.seed == 0xDEAD_BEEF)
                #expect(ticket.species.id == "anvil")
            }
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"speciesID":"nobody"}"#)
            ) { response in
                #expect(response.status == .notFound)
            }
            try await client.execute(
                uri: "/fights", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"speciesID":"anvil","extra":1}"#)
            ) { response in
                #expect(response.status == .badRequest)
            }
        }
        let opened = await store.opened
        #expect(opened.count == 1)
        #expect(opened.first?.1 == 0xDEAD_BEEF)
        #expect(opened.first?.2 == Self.instant)
    }

    @Test("Submitting maps every store answer to a status",
          arguments: [
            (FightSubmission.rejected(.notFound), HTTPResponse.Status.notFound),
            (.rejected(.alreadySubmitted), .conflict),
            (.rejected(.invalidChoices), .badRequest),
            (.rejected(.replayMismatch), .unprocessableContent)
          ])
    func submitRejections(submission: FightSubmission, status: HTTPResponse.Status) async throws {
        let store = RecordingFightStore()
        await store.setSubmission(submission)
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(
                uri: "/fights/7/choices", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"choices":[{"attack":{"move":0}}],"fingerprint":"0123456789abcdef"}"#)
            ) { response in
                #expect(response.status == status)
            }
        }
    }

    @Test("An accepted submission returns the result")
    func submitAccepted() async throws {
        let store = RecordingFightStore()
        let result = FightResultPayload(
            fightID: 7, outcome: .fled, rounds: 3, fingerprint: "0123456789abcdef",
            kept: [], dropped: [], bag: .empty
        )
        await store.setSubmission(.accepted(result))
        try await makeApplication(fights: store).test(.router) { client in
            try await client.execute(
                uri: "/fights/7/choices", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"choices":[{"parry":{}},{"run":{}}],"fingerprint":"0123456789abcdef"}"#)
            ) { response in
                #expect(response.status == .ok)
                #expect(try Self.decode(response.body, as: FightResultPayload.self) == result)
            }
            try await client.execute(
                uri: "/fights/not-a-number/choices", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"choices":[],"fingerprint":"0"}"#)
            ) { response in
                #expect(response.status == .notFound)
            }
        }
        let submitted = await store.submitted
        #expect(submitted.first?.0 == 7)
        #expect(submitted.first?.1 == [.parry, .run])
    }

    @Test("Records need only the read key and come back as the compendium")
    func records() async throws {
        try await makeApplication(fights: RecordingFightStore()).test(.router) { client in
            try await client.execute(uri: "/fights/records", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let compendium = try Self.decode(response.body, as: CompendiumPayload.self)
                #expect(compendium.encounteredCount == 1)
                #expect(compendium.records.first { $0.speciesID == "anvil" }?.revealState == .killed)
            }
        }
    }

    @Test("Without a fight store every fight route is unavailable")
    func unavailable() async throws {
        try await makeApplication(fights: nil).test(.router) { client in
            try await client.execute(uri: "/fights", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(string: #"{"speciesID":"anvil"}"#)) { response in
                #expect(response.status == .serviceUnavailable)
            }
            try await client.execute(uri: "/fights/records", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
}
```

The JSON shape of `FightChoice` in the bodies above is Swift's synthesised enum encoding: `{"attack":{"move":0}}`, `{"parry":{}}`, `{"run":{}}`. If `submitAccepted` fails decoding the body, print `String(decoding: try APIJSONCoding.encode([FightChoice.parry, .run]), as: UTF8.self)` in a scratch test and use that form.

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter FightRouteTests`
Expected: compile FAIL — `extra arguments 'fights', 'seedGenerator' in call`.

- [ ] **Step 3: Implement**

In `Sources/IronroadServer/WebhookRouter.swift`:

Add the constant after `maximumAppMutationBodyBytes`:

```swift
    /// A long fight's choice list outgrows the mutation cap; named so a
    /// reviewer can find it.
    public static let maximumFightBodyBytes = 64 * 1_024
```

Add the parameters to `build` immediately before `now:`:

```swift
        fights: (any FightStore)? = nil,
        bag: (any BagStore)? = nil,
        // The seed is issued here, never chosen by the phone, so luck cannot
        // be rerolled. Injected so tests and the QA server are deterministic.
        seedGenerator: @escaping @Sendable () -> UInt64 = { UInt64.random(in: .min ... .max) },
```

Add three routes before `return router`:

```swift
        @Sendable func levels(for user: UserID) async throws -> [Skill: Int] {
            let totals = try await xpStore.totals(for: user)
            return Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.level) })
        }

        router.post("/fights") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            do {
                let data = try await collectFightBody(request)
                let open = try decodeExactJSON(FightOpenRequest.self, from: data, keys: ["speciesID"])
                let user = try currentUser.user(origin: .apiRequest)
                guard let ticket = try await fights.open(
                    speciesID: SpeciesID(rawValue: open.speciesID),
                    levelsBySkill: try await levels(for: user),
                    seed: seedGenerator(), at: now(), for: user
                ) else {
                    return apiError(.notFound, code: "species_not_found", message: "No such species.")
                }
                return try apiJSONResponse(.created, FightTicketPayload(
                    fightID: ticket.fightID, seed: SeedHex.encode(ticket.input.seed),
                    input: ticket.input, species: ticket.species
                ))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 64 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the fight contract.")
            } catch {
                logger.error("Could not open a fight", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
        }

        router.post("/fights/:fightID/choices") { request, context -> Response in
            guard appAuthenticator.verify(
                scope: .appWrite, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            guard let fightID = context.parameters.get("fightID").flatMap({ Int64($0) }) else {
                return apiError(.notFound, code: "fight_not_found", message: "No such fight.")
            }
            do {
                let data = try await collectFightBody(request)
                // Not decodeExactJSON: its duplicate-key scan is document-wide,
                // and a choice list repeats "attack" many times by design.
                let submit = try decodeFightJSON(
                    FightSubmitRequest.self, from: data, keys: ["choices", "fingerprint"]
                )
                let user = try currentUser.user(origin: .apiRequest)
                switch try await fights.submit(
                    fightID: fightID, choices: submit.choices, fingerprint: submit.fingerprint,
                    at: now(), for: user
                ) {
                case .accepted(let result):
                    return try apiJSONResponse(.ok, result)
                case .rejected(.notFound):
                    return apiError(.notFound, code: "fight_not_found", message: "No such fight.")
                case .rejected(.alreadySubmitted):
                    return apiError(.conflict, code: "fight_already_submitted",
                        message: "This fight has already been played.")
                case .rejected(.invalidChoices):
                    return apiError(.badRequest, code: "invalid_choices",
                        message: "The choices do not play out to an ending.")
                case .rejected(.replayMismatch):
                    return apiError(.unprocessableContent, code: "replay_mismatch",
                        message: "The server's replay disagrees with the submitted fight.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 64 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the fight contract.")
            } catch {
                logger.error("Could not submit a fight", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
        }

        router.get("/fights/records") { request, _ -> Response in
            guard appAuthenticator.verify(
                scope: .read, header: request.headers[.authorization]
            ) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let fights else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
            do {
                let records = try await fights.records(for: try currentUser.user(origin: .apiRequest))
                return try apiJSONResponse(.ok, Compendium.build(records: records))
            } catch {
                logger.error("Could not read fight records", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Fights are temporarily unavailable.")
            }
        }
```

Add the body collector and the decoder beside `collectAppMutationBody`:

```swift
private func collectFightBody(_ request: Request) async throws -> Data {
    do {
        let buffer = try await request.body.collect(upTo: WebhookRouter.maximumFightBodyBytes)
        return Data(buffer.readableBytesView)
    } catch {
        throw StrictJSONError.tooLarge
    }
}

/// Exact top-level keys, then normal decoding. `decodeExactJSON`'s
/// document-wide duplicate-key scan cannot be used on a choice list, whose
/// objects repeat the same key by design.
private func decodeFightJSON<Value: Decodable>(
    _ type: Value.Type,
    from data: Data,
    keys: Set<String>
) throws -> Value {
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          Set(object.keys) == keys else {
        throw StrictJSONError.invalid
    }
    return try APIJSONCoding.decode(type, from: data)
}
```

- [ ] **Step 4: Run the test and see it pass**

Run: `./scripts/test.sh --filter FightRouteTests`
Expected: PASS, 8 tests.

- [ ] **Step 5: Prove production is unchanged**

Run: `./scripts/test.sh --filter IronroadServerTests` — every pre-existing test passes; `git diff --stat -- Tests/` lists only the new file.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadServer/WebhookRouter.swift Tests/IronroadServerTests/FightRouteTests.swift
git commit -m "Open, submit and record fights over HTTP"
```

---

### Task 19: The bag and pile routes

**Parallelism:** depends on Task 18 (same file, same parameter list).

**Files:**
- Modify: `Sources/IronroadServer/WebhookRouter.swift`
- Test: `Tests/IronroadServerTests/BagRouteTests.swift`

**Interfaces:**
- Produces: `GET /bag` (read; `200` `BagPayload`), `PUT /bag/worn/:slot` (write; body `{"itemID": "…" | null}`; `200` `BagPayload`, `404 item_not_found`, `409 item_not_owned`, `400 wrong_slot`, `409 requirement_not_met` whose message names the skill and level), `GET /pile` (read; `200` `PilePayload`), `POST /pile/recover` (write; `200` `PilePayload`). All `503` without `bag`.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadServerTests/BagRouteTests.swift`:

```swift
import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Bag routes")
struct BagRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingBagStore: BagStore {
        private(set) var wears: [(ItemID?, WornSlot, Date)] = []
        private(set) var recoveries: [Date] = []
        var wearResult: BagUpdateResult = .updated(.empty)

        func setWearResult(_ value: BagUpdateResult) { wearResult = value }

        func bag(for user: UserID) async throws -> BagPayload {
            BagPayload(stacks: [ItemStack(itemID: "coins", quantity: 5)], worn: [], coins: 5)
        }

        func wear(itemID: ItemID?, slot: WornSlot, levelsBySkill: [Skill: Int],
                  at date: Date, for user: UserID) async throws -> BagUpdateResult {
            wears.append((itemID, slot, date))
            return wearResult
        }

        func pile(at date: Date, for user: UserID) async throws -> PilePayload {
            PilePayload(fightID: 3, speciesID: "anvil", droppedAt: date,
                        remaining: [ItemStack(itemID: "stew", quantity: 1)])
        }

        func recoverPile(at date: Date, for user: UserID) async throws -> PilePayload {
            recoveries.append(date)
            return .empty
        }
    }

    private func makeApplication(bag: (any BagStore)?) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            appWriteAPIKey: Self.writeKey,
            bag: bag,
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    @Test("The bag reads with the read key")
    func readBag() async throws {
        try await makeApplication(bag: RecordingBagStore()).test(.router) { client in
            try await client.execute(uri: "/bag", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                #expect(try Self.decode(response.body, as: BagPayload.self).coins == 5)
            }
        }
    }

    @Test("Wearing maps every store answer to a status",
          arguments: [
            (BagUpdateResult.updated(.empty), HTTPResponse.Status.ok),
            (.unknownItem, .notFound),
            (.notOwned, .conflict),
            (.wrongSlot, .badRequest),
            (.requirementNotMet(EquipRequirement(skill: .back, level: 25)), .conflict)
          ])
    func wear(result: BagUpdateResult, status: HTTPResponse.Status) async throws {
        let store = RecordingBagStore()
        await store.setWearResult(result)
        try await makeApplication(bag: store).test(.router) { client in
            try await client.execute(
                uri: "/bag/worn/weapon", method: .put,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"itemID":"iron_maul"}"#)
            ) { response in
                #expect(response.status == status)
                if case .requirementNotMet = result {
                    let text = String(decoding: response.body.readableBytesView, as: UTF8.self)
                    #expect(text.contains("Back 25"))
                }
            }
        }
        let wears = await store.wears
        #expect(wears.first?.0 == "iron_maul" && wears.first?.1 == .weapon && wears.first?.2 == Self.instant)
    }

    @Test("Null unequips, a bad slot is 404, the read key cannot wear")
    func wearEdges() async throws {
        let store = RecordingBagStore()
        try await makeApplication(bag: store).test(.router) { client in
            try await client.execute(
                uri: "/bag/worn/weapon", method: .put,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"itemID":null}"#)
            ) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(
                uri: "/bag/worn/tail", method: .put,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"itemID":null}"#)
            ) { response in
                #expect(response.status == .notFound)
            }
            try await client.execute(
                uri: "/bag/worn/weapon", method: .put,
                headers: [.authorization: Self.readKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"itemID":null}"#)
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        let wears = await store.wears
        #expect(wears.count == 1 && wears.first?.0 == nil)
    }

    @Test("The pile reads and recovers")
    func pile() async throws {
        let store = RecordingBagStore()
        try await makeApplication(bag: store).test(.router) { client in
            try await client.execute(uri: "/pile", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                #expect(try Self.decode(response.body, as: PilePayload.self).speciesID == "anvil")
            }
            try await client.execute(uri: "/pile/recover", method: .post, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: "/pile/recover", method: .post, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .ok)
                #expect(try Self.decode(response.body, as: PilePayload.self) == .empty)
            }
        }
        #expect(await store.recoveries == [Self.instant])
    }

    @Test("Without a bag store every bag route is unavailable")
    func unavailable() async throws {
        try await makeApplication(bag: nil).test(.router) { client in
            for (uri, method, key) in [("/bag", HTTPRequest.Method.get, Self.readKey),
                                       ("/pile", .get, Self.readKey),
                                       ("/pile/recover", .post, Self.writeKey)] {
                try await client.execute(uri: uri, method: method, headers: [.authorization: key]) { response in
                    #expect(response.status == .serviceUnavailable, uri)
                }
            }
        }
    }
}
```

- [ ] **Step 2: Run the test and see it fail for the right reason**

Run: `./scripts/test.sh --filter BagRouteTests`
Expected: FAIL — `readBag` gets `404`.

- [ ] **Step 3: Implement**

Add before `return router` in `WebhookRouter.build`, after the fight routes:

```swift
        @Sendable func bagUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "The bag is temporarily unavailable.")
        }

        router.get("/bag") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let bag else { return bagUnavailable() }
            do {
                return try apiJSONResponse(.ok, try await bag.bag(for: try currentUser.user(origin: .apiRequest)))
            } catch {
                logger.error("Could not read the bag", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        router.put("/bag/worn/:slot") { request, context -> Response in
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let bag else { return bagUnavailable() }
            guard let slot = context.parameters.get("slot").flatMap(WornSlot.init(rawValue:)) else {
                return apiError(.notFound, code: "slot_not_found", message: "No such slot.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(WornSlotUpdateRequest.self, from: data, keys: ["itemID"])
                let user = try currentUser.user(origin: .apiRequest)
                let totals = try await xpStore.totals(for: user)
                let levels = Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.level) })
                switch try await bag.wear(
                    itemID: update.itemID.map { ItemID(rawValue: $0) }, slot: slot,
                    levelsBySkill: levels, at: now(), for: user
                ) {
                case .updated(let payload):
                    return try apiJSONResponse(.ok, payload)
                case .unknownItem:
                    return apiError(.notFound, code: "item_not_found", message: "No such item.")
                case .notOwned:
                    return apiError(.conflict, code: "item_not_owned", message: "That item is not in the bag.")
                case .wrongSlot:
                    return apiError(.badRequest, code: "wrong_slot", message: "That item does not fit this slot.")
                case .requirementNotMet(let requirement):
                    return apiError(.conflict, code: "requirement_not_met",
                        message: "Needs \(requirement.skill.displayName) \(requirement.level).")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the bag contract.")
            } catch {
                logger.error("Could not update the worn slot", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        router.get("/pile") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .read, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let bag else { return bagUnavailable() }
            do {
                return try apiJSONResponse(.ok, try await bag.pile(at: now(), for: try currentUser.user(origin: .apiRequest)))
            } catch {
                logger.error("Could not read the pile", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        router.post("/pile/recover") { request, _ -> Response in
            guard appAuthenticator.verify(scope: .appWrite, header: request.headers[.authorization]) == .authenticated else {
                return apiError(.unauthorized, code: "unauthorized",
                    message: "The supplied credential is not authorised for this route.")
            }
            guard let bag else { return bagUnavailable() }
            do {
                return try apiJSONResponse(.ok, try await bag.recoverPile(at: now(), for: try currentUser.user(origin: .apiRequest)))
            } catch {
                logger.error("Could not recover the pile", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
```

- [ ] **Step 4: Run the test and see it pass**

Run: `./scripts/test.sh --filter BagRouteTests`
Expected: PASS, 9 tests.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadServer/WebhookRouter.swift Tests/IronroadServerTests/BagRouteTests.swift
git commit -m "Serve the bag, wearing and the pile over HTTP"
```

---

### Task 20: Thread the stores through the composition

**Parallelism:** depends on Tasks 17 and 19.

**Files:**
- Modify: `Sources/IronroadServer/ServerStores.swift`, `Sources/IronroadPersistence/SQLiteStoreSet.swift`, `Sources/IronroadServer/ServerComposition.swift`
- Modify (append one test each): `Tests/IronroadPersistenceTests/SQLiteStoreSetTests.swift`, `Tests/IronroadServerTests/ServerCompositionTests.swift`

**Interfaces:**
- Produces: `ServerStores.fights: (any FightStore)?` and `.bag: (any BagStore)?`, both defaulted `nil` in the initialiser after `notificationOutbox`; `SQLiteStoreSet.fights: SQLiteFightStore`, filling both slots; `ServerComposition.build` forwards both to `WebhookRouter.build`.

**Why:** the production entrypoint spells out no store by name (that was the QA rig's Task 5), so adding the fight store to the set and the composition is the whole of production wiring. Nothing in `Entrypoint.swift` changes.

- [ ] **Step 1: Append the failing tests**

In `Tests/IronroadPersistenceTests/SQLiteStoreSetTests.swift`, inside `everySlotIsTheSQLiteImplementation` after the last existing `#expect`:

```swift
        #expect(stores.fights is SQLiteFightStore)
        #expect(stores.bag is SQLiteFightStore)
```

In `Tests/IronroadServerTests/ServerCompositionTests.swift`, add a private double at file scope beside the others:

```swift
private struct EmptyBagStore: BagStore {
    func bag(for user: UserID) async throws -> BagPayload { .empty }
    func wear(itemID: ItemID?, slot: WornSlot, levelsBySkill: [Skill: Int],
              at date: Date, for user: UserID) async throws -> BagUpdateResult { .updated(.empty) }
    func pile(at date: Date, for user: UserID) async throws -> PilePayload { .empty }
    func recoverPile(at date: Date, for user: UserID) async throws -> PilePayload { .empty }
}
```

and append inside the suite:

```swift
    @Test("The composition forwards the bag store, and serves 503 without one")
    func forwardsTheBagStore() async throws {
        let archiveDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: archiveDirectory) }

        let without = try await ServerComposition.build(
            stores: makeStores(),
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )
        try await Application(router: without.router).test(.router) { client in
            try await client.execute(uri: "/bag", method: .get, headers: [.authorization: readAPIKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }

        let stores = ServerStores(
            ingestLedger: InMemoryIngestLedger(),
            skillXP: InMemorySkillXPStore(),
            workoutScores: RecordingScoreStore(),
            exerciseTemplates: StubTemplates(),
            workoutHistory: EmptyWorkoutHistoryStore(),
            skillLedger: EmptySkillLedgerStore(),
            equipment: EmptyEquipmentStore(),
            workoutEnergyDebits: EmptyWorkoutEnergyDebitStore(),
            workoutEnergyXP: EmptyWorkoutEnergyXPStore(),
            workoutEnergyXPTimeouts: EmptyWorkoutEnergyXPTimeoutStore(),
            bag: EmptyBagStore()
        )
        let with = try await ServerComposition.build(
            stores: stores,
            settings: makeSettings(archiveDirectory: archiveDirectory),
            fetchWorkout: { id in benchWorkout(id: id) },
            currentUser: SingleOwnerUserResolver(),
            logger: Logger(label: "test.server-composition")
        )
        try await Application(router: with.router).test(.router) { client in
            try await client.execute(uri: "/bag", method: .get, headers: [.authorization: readAPIKey]) { response in
                #expect(response.status == .ok)
            }
        }
    }
```

- [ ] **Step 2: Run the tests and see them fail for the right reason**

Run: `./scripts/test.sh --filter ServerCompositionTests`
Expected: compile FAIL — `extra argument 'bag' in call`.

- [ ] **Step 3: Implement**

In `Sources/IronroadServer/ServerStores.swift`, after `public let notificationOutbox: (any NotificationOutbox)?` add:

```swift
    // Fights and the bag are optional for the same reason the notification
    // stores are: a router built without them serves those routes as 503.
    public let fights: (any FightStore)?
    public let bag: (any BagStore)?
```

extend the initialiser with `fights: (any FightStore)? = nil, bag: (any BagStore)? = nil` after `notificationOutbox:` and assign both.

In `Sources/IronroadPersistence/SQLiteStoreSet.swift`, add `public let fights: SQLiteFightStore` after `notificationOutbox`, construct it last in `init`:

```swift
        self.fights = SQLiteFightStore(database: database, equipment: self.equipment)
```

and in `stores` pass `fights: fights, bag: fights` after `notificationOutbox: notificationOutbox`.

In `Sources/IronroadServer/ServerComposition.swift`, in the `WebhookRouter.build(` call add after `devicePushRegistrations: stores.devicePushRegistrations,`:

```swift
            fights: stores.fights,
            bag: stores.bag,
```

- [ ] **Step 4: Run the tests and see them pass**

Run: `./scripts/test.sh --filter ServerCompositionTests` — PASS, one more than before.
Run: `./scripts/test.sh --filter SQLiteStoreSetTests` — PASS.
Run: `grep -n "fights: stores.fights" Sources/IronroadServer/ServerComposition.swift` — one line.
Run: `git diff --stat -- Sources/ironroad-server/` — no output.
Run: `swift build --product ironroad-server` — builds.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadServer/ServerStores.swift Sources/IronroadPersistence/SQLiteStoreSet.swift Sources/IronroadServer/ServerComposition.swift Tests/IronroadPersistenceTests/SQLiteStoreSetTests.swift Tests/IronroadServerTests/ServerCompositionTests.swift
git commit -m "Thread the fight store through the store set and the composition"
```

---

### Task 21: The dev affordance — `POST /dev/fights/replay`

> **Superseded** by `docs/superpowers/plans/2026-09-04-fight-hand-and-screen.md` Tasks 5, 6 and 11. Do not run.

**Parallelism:** depends on Task 10 only; can run alongside Tasks 15–20.

**Files:**
- Modify: `Sources/IronroadQA/QADevRoutes.swift`, `Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift` (append one argument)
- Test: `Tests/IronroadQATests/QADevFightReplayTests.swift`

**Interfaces:**
- Produces: `POST /dev/fights/replay`, authenticated with the webhook secret like every dev route; body `{"input": FightInput, "choices": [FightChoice]}`; `200` with the `FightLog` plus its fingerprint as `{"log": …, "fingerprint": "…"}`; `400` for a body that does not play out; `QADevRoutes.Constants.maximumFightBodyBytes = 64 * 1_024`.

**Why:** the QA rig's standing rule — each mechanic ships with its own affordance, decided at design time, and never a state poke. A fixture is an input and a choice list; the route runs the real engine and shows the log. There is no kill route, no grant route and no drop-table override, and `ProductionRouterDevRoutesTests` proves production has no `/dev/fights/replay`.

- [ ] **Step 1: Write the failing tests**

Append to the `arguments:` array in `Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift`:

```swift
        (.post, "/dev/fights/replay")
```

Create `Tests/IronroadQATests/QADevFightReplayTests.swift`. Build the router exactly as `QADevClockRouteTests` does (same `QAClock`, `FixtureStash`, `InMemoryIngestLedger`, timeout store and authenticator construction; copy that file's `makeApplication` helper verbatim into this suite), then:

```swift
    @Test("Replay runs the real engine and returns the log and fingerprint")
    func replay() async throws {
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill:
                Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 99) })),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 5, rulesVersion: 1
        )
        var state = try FightState(input: input)
        while !state.isOver { try state.apply(.attack(move: 0)) }
        let expected = try FightEngine.run(input: input, choices: state.choices)
        let body = try APIJSONCoding.encode(QAFightReplayRequest(input: input, choices: state.choices))

        try await makeApplication().test(.router) { client in
            try await client.execute(
                uri: "/dev/fights/replay", method: .post,
                headers: [.authorization: webhookSecret, .contentType: "application/json"],
                body: ByteBuffer(data: body)
            ) { response in
                #expect(response.status == .ok)
                let payload = try APIJSONCoding.decode(QAFightReplayPayload.self, from: Data(response.body.readableBytesView))
                #expect(payload.log == expected)
                #expect(payload.fingerprint == (try expected.fingerprint()))
            }
            try await client.execute(
                uri: "/dev/fights/replay", method: .post,
                headers: [.authorization: "Bearer wrong", .contentType: "application/json"],
                body: ByteBuffer(data: body)
            ) { response in
                #expect(response.status == .unauthorized)
            }
            let unfinished = try APIJSONCoding.encode(QAFightReplayRequest(input: input, choices: [.parry]))
            try await client.execute(
                uri: "/dev/fights/replay", method: .post,
                headers: [.authorization: webhookSecret, .contentType: "application/json"],
                body: ByteBuffer(data: unfinished)
            ) { response in
                #expect(response.status == .badRequest)
            }
        }
    }
```

`webhookSecret` is whatever name `QADevClockRouteTests` gives its secret constant; use the same.

- [ ] **Step 2: Run the tests and see them fail for the right reason**

Run: `./scripts/test.sh --filter QADevFightReplayTests`
Expected: compile FAIL — `cannot find 'QAFightReplayRequest' in scope`.

- [ ] **Step 3: Implement**

In `Sources/IronroadQA/QADevPayloads.swift` append:

```swift
public struct QAFightReplayRequest: Codable, Sendable, Equatable {
    public let input: FightInput
    public let choices: [FightChoice]

    public init(input: FightInput, choices: [FightChoice]) {
        self.input = input
        self.choices = choices
    }
}

public struct QAFightReplayPayload: Codable, Sendable, Equatable {
    public let log: FightLog
    public let fingerprint: String

    public init(log: FightLog, fingerprint: String) {
        self.log = log
        self.fingerprint = fingerprint
    }
}
```

In `Sources/IronroadQA/QADevRoutes.swift`, add to `Constants` a field `public var maximumFightBodyBytes: Int` defaulting to `64 * 1_024` (declare it, add the initialiser parameter after `maximumTemplatesBodyBytes`, assign it), and at the end of `mount` add:

```swift
        // The fight's dev affordance is replay: an input and a choice list
        // run through the real engine. Never a kill, grant or drop override.
        router.post("\(constants.pathPrefix)/fights/replay") { request, _ -> Response in
            guard isAuthenticated(request) else {
                return Response(status: .unauthorized)
            }
            let data: Data
            do {
                let buffer = try await request.body.collect(upTo: constants.maximumFightBodyBytes)
                data = Data(buffer.readableBytesView)
            } catch {
                return Response(status: .contentTooLarge)
            }
            do {
                let replay = try APIJSONCoding.decode(QAFightReplayRequest.self, from: data)
                let log = try FightEngine.run(input: replay.input, choices: replay.choices)
                let payload = QAFightReplayPayload(log: log, fingerprint: try log.fingerprint())
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: ByteBuffer(data: try APIJSONCoding.encode(payload)))
                )
            } catch is FightError {
                return Response(status: .badRequest)
            } catch is DecodingError {
                return Response(status: .badRequest)
            } catch {
                logger.error("Could not replay a fight", metadata: ["error": .string(String(describing: error))])
                return Response(status: .internalServerError)
            }
        }
```

`IronroadQA` already imports `IronroadCore`; if `FightEngine` is not visible, add `import IronroadCore` at the top of the file.

- [ ] **Step 4: Run the tests and see them pass**

Run: `./scripts/test.sh --filter QADevFightReplayTests` — PASS, 1 test.
Run: `./scripts/test.sh --filter ProductionRouterDevRoutesTests` — PASS, 7 tests.
Run: `swift build --product ironroad-server` and `grep -n "IronroadQA" Package.swift` — the QA target is still only a dependency of QA targets.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadQA/QADevPayloads.swift Sources/IronroadQA/QADevRoutes.swift Tests/IronroadQATests/QADevFightReplayTests.swift Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift
git commit -m "Add the fight replay dev route, the mechanic's only affordance"
```

---

### Task 22: The `den` node kind

**Parallelism:** depends on nothing in this plan; can run first or last. It is the only task that edits `Apps/Shared/Orchestration` and `Apps/iOS`.

**Files:**
- Modify: `Apps/Shared/Orchestration/WorldMapRegion.swift`, `Apps/iOS/WorldMap/WorldMapNodeMarker.swift`
- Modify (append): `Tests/IronroadAppOrchestrationTests/WorldMapRegionTests.swift`

**Interfaces:**
- Produces: `WorldMapNode.Kind.den`; `WorldMapNode.speciesID: String?` with `init(id:kind:legIndex:position:speciesID: String? = nil)`; `WorldMapRegion.ValidationError.denWithoutSpecies(String)`; the lowlands' `moor` node becomes a den of `moor_bandit`; the marker draws `pawprint.fill` for a den.

**Why:** the spec's new node kind, in the app's own model so the route map can show it and the region validator can hold that a den names its species. The world contract's generator gains den placement on its own branch; until then the one authored region carries one den by hand.

- [ ] **Step 1: Find every exhaustive switch over the kind**

Run: `grep -rn "case .boss" Apps/ AppsTests/ Tests/`
Expected: `Apps/iOS/WorldMap/WorldMapNodeMarker.swift` twice (glyph and diameter) and `Apps/Shared/Orchestration/WorldMapRegion.swift` in `validate()`. Any other hit is a switch this task must also extend; add a `.den` arm there that behaves as `.waypoint`.

- [ ] **Step 2: Append the failing tests**

Append inside the suite in `Tests/IronroadAppOrchestrationTests/WorldMapRegionTests.swift`:

```swift
    @Test("Seven node kinds, the den among them")
    func denKindExists() {
        #expect(WorldMapNode.Kind.allCases.count == 7)
        #expect(WorldMapNode.Kind(rawValue: "den") == .den)
    }

    @Test("A den must name its species")
    func denNeedsASpecies() {
        func region(speciesID: String?) -> WorldMapRegion {
            WorldMapRegion(
                id: "r", name: "R", contentSize: MapSize(width: 100, height: 400),
                nodes: [
                    WorldMapNode(id: "a", kind: .waypoint, legIndex: 0, position: MapPoint(x: 50, y: 380)),
                    WorldMapNode(id: "b", kind: .campfire, legIndex: 1, position: MapPoint(x: 50, y: 300)),
                    WorldMapNode(id: "c", kind: .den, legIndex: 2, position: MapPoint(x: 50, y: 200), speciesID: speciesID),
                    WorldMapNode(id: "d", kind: .boss, legIndex: 3, position: MapPoint(x: 50, y: 100))
                ]
            )
        }
        #expect(throws: WorldMapRegion.ValidationError.denWithoutSpecies("c")) {
            try region(speciesID: nil).validate()
        }
        #expect(throws: WorldMapRegion.ValidationError.denWithoutSpecies("c")) {
            try region(speciesID: "").validate()
        }
        #expect(throws: Never.self) { try region(speciesID: "moor_bandit").validate() }
    }

    @Test("A node without a species still decodes")
    func speciesIsOptionalOnTheWire() throws {
        let json = #"{"id":"x","kind":"waypoint","legIndex":0,"position":{"x":1,"y":2}}"#
        let node = try JSONDecoder().decode(WorldMapNode.self, from: Data(json.utf8))
        #expect(node.speciesID == nil)
    }

    @Test("The lowlands carry one den, on the moor")
    func lowlandsHaveADen() throws {
        try WorldMapRegion.lowlands.validate()
        let dens = WorldMapRegion.lowlands.nodes.filter { $0.kind == .den }
        #expect(dens.map(\.id) == ["moor"])
        #expect(dens.first?.speciesID == "moor_bandit")
        #expect(dens.first?.legIndex == 8)
    }
```

Add `import Foundation` at the top of the file if it is not already there.

- [ ] **Step 3: Run the tests and see them fail for the right reason**

Run: `./scripts/test.sh --filter WorldMapRegionTests`
Expected: compile FAIL — `type 'WorldMapNode.Kind' has no member 'den'`.

- [ ] **Step 4: Implement**

In `Apps/Shared/Orchestration/WorldMapRegion.swift`:

Add `case den` after `case boss` in `Kind`. Add the stored property and extend the initialiser:

```swift
    /// The species that lives here. Required for a den, nil otherwise.
    public let speciesID: String?

    public init(id: String, kind: Kind, legIndex: Int, position: MapPoint, speciesID: String? = nil) {
        self.id = id
        self.kind = kind
        self.legIndex = legIndex
        self.position = position
        self.speciesID = speciesID
    }
```

Add `case denWithoutSpecies(String)` to `ValidationError`. In `validate()`, after the existing campfire check, add:

```swift
        for node in nodes where node.kind == .den {
            guard let speciesID = node.speciesID, !speciesID.isEmpty else {
                throw ValidationError.denWithoutSpecies(node.id)
            }
        }
```

Change the lowlands' `moor` node to:

```swift
            WorldMapNode(
                id: "moor",
                kind: .den,
                legIndex: 8,
                position: MapPoint(x: 500, y: 450),
                speciesID: "moor_bandit"
            ),
```

In `Apps/iOS/WorldMap/WorldMapNodeMarker.swift`, add `case .den: "pawprint.fill"` to the `glyph` switch. The `diameter` switch's `default` already covers it.

- [ ] **Step 5: Run the tests and see them pass**

Run: `./scripts/test.sh --filter WorldMapRegionTests` — PASS, four more than before.
Run: `./scripts/test.sh --filter IronroadAppOrchestrationTests` — every existing test still passes, including `WorldMapRevealTests`.

- [ ] **Step 6: Commit**

```bash
git add Apps/Shared/Orchestration/WorldMapRegion.swift Apps/iOS/WorldMap/WorldMapNodeMarker.swift Tests/IronroadAppOrchestrationTests/WorldMapRegionTests.swift
git commit -m "Add the den node kind and put one on the moor"
```

---

### Task 23: Typed client methods and the app build gates

> **Superseded** by `docs/superpowers/plans/2026-09-04-fight-hand-and-screen.md` Tasks 5, 6 and 11. Do not run.

**Parallelism:** depends on Tasks 14, 18, 19 (route shapes) and 22 (so both app gates run once, at the end).

**Files:**
- Modify: `Apps/Shared/SkillsAPIClient.swift`

**Interfaces:**
- Produces: `openFight(speciesID:) -> FightTicketPayload`, `submitFight(fightID:choices:fingerprint:) -> FightResultPayload`, `fightRecords() -> CompendiumPayload`, `bag() -> BagPayload`, `wear(itemID:slot:) -> BagPayload`, `pile() -> PilePayload`, `recoverPile() -> PilePayload`; a private `sendAPI(_:as:)` that decodes with `APIJSONCoding` because the new routes encode dates as RFC 3339 strings.

**Why:** the fight screen plan needs a client that already speaks every route. This file is not under SPM, so its proof is the two simulator build gates; there is no unit test for it and none is invented.

- [ ] **Step 1: Implement**

In `Apps/Shared/SkillsAPIClient.swift`, after `updateEquipment`, add:

```swift
    // MARK: Fights, bag and pile

    func openFight(speciesID: String) async throws -> FightTicketPayload {
        try await sendAPI(
            try writeRequest(path: ["fights"], method: "POST", body: FightOpenRequest(speciesID: speciesID)),
            as: FightTicketPayload.self
        )
    }

    func submitFight(fightID: Int64, choices: [FightChoice], fingerprint: String) async throws -> FightResultPayload {
        try await sendAPI(
            try writeRequest(
                path: ["fights", String(fightID), "choices"], method: "POST",
                body: FightSubmitRequest(choices: choices, fingerprint: fingerprint)
            ),
            as: FightResultPayload.self
        )
    }

    func fightRecords() async throws -> CompendiumPayload {
        try await sendAPI(readRequest(path: ["fights", "records"]), as: CompendiumPayload.self)
    }

    func bag() async throws -> BagPayload {
        try await sendAPI(readRequest(path: ["bag"]), as: BagPayload.self)
    }

    func wear(itemID: String?, slot: WornSlot) async throws -> BagPayload {
        try await sendAPI(
            try writeRequest(path: ["bag", "worn", slot.rawValue], method: "PUT",
                             body: WornSlotUpdateRequest(itemID: itemID)),
            as: BagPayload.self
        )
    }

    func pile() async throws -> PilePayload {
        try await sendAPI(readRequest(path: ["pile"]), as: PilePayload.self)
    }

    func recoverPile() async throws -> PilePayload {
        try await sendAPI(try writeRequest(path: ["pile", "recover"], method: "POST", body: nil as Data?),
                          as: PilePayload.self)
    }

    private func readRequest(path: [String]) -> URLRequest {
        var request = URLRequest(url: path.reduce(baseURL) { $0.appendingPathComponent($1) })
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(readKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        return request
    }

    private func writeRequest<Body: Encodable>(path: [String], method: String, body: Body?) throws -> URLRequest {
        guard let appWriteKey,
              !appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SkillsAPIError.writeNotConfigured }
        var request = URLRequest(url: path.reduce(baseURL) { $0.appendingPathComponent($1) })
        request.httpMethod = method
        request.setValue(appWriteKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try APIJSONCoding.encode(body)
        }
        return request
    }

    /// Like `send`, but decodes with `APIJSONCoding`: the fight routes encode
    /// dates as RFC 3339 strings, which a bare `JSONDecoder` rejects.
    private func sendAPI<Value: Decodable & Sendable>(
        _ request: URLRequest, as type: Value.Type
    ) async throws -> Value {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SkillsAPIError.transport
        }
        guard let http = response as? HTTPURLResponse else {
            throw SkillsAPIError.malformedResponse
        }
        switch http.statusCode {
        case 200..<300: break
        case 400: throw SkillsAPIError.invalidRequest
        case 401, 403: throw SkillsAPIError.unauthorised
        case 409: throw SkillsAPIError.conflict
        case 412: throw SkillsAPIError.stale
        default: throw SkillsAPIError.server(status: http.statusCode)
        }
        do {
            return try APIJSONCoding.decode(type, from: data)
        } catch {
            throw SkillsAPIError.malformedResponse
        }
    }
```

`recoverPile` passes `nil as Data?` because `writeRequest` is generic over the body; `Data` is `Encodable`, so the nil literal types.

- [ ] **Step 2: Run both app build gates**

```sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: both succeed. Do not run `xcodegen generate`; `project.yml` is unchanged. If either build fails on an exhaustive switch over `WorldMapNode.Kind`, that switch was missed in Task 22 Step 1 — fix it there and re-run.

- [ ] **Step 3: Full suite and commit**

Run: `./scripts/test.sh`. Expected count: 954 + 8 + 9 + 2 + 1 + 4 = 978.

```bash
git add Apps/Shared/SkillsAPIClient.swift
git commit -m "Give the app typed client methods for fights, the bag and the pile"
```

---

### Task 24: Documentation

> **Superseded** by `docs/superpowers/plans/2026-09-04-fight-hand-and-screen.md` Tasks 5, 6 and 11. Do not run.

**Parallelism:** last.

**Files:**
- Modify: `README.md`, `HANDOVER.md`, `docs/product/2026-09-03-fights-monsters-and-loot.md`

- [ ] **Step 1: README**

After the existing "QA rig" subsection (or at the end of the running-it section if none), add:

```markdown
### Fights

The fight engine lives in `IronroadCore` (`FightState`, `FightEngine`) and is
pure: a fight reads levels, gear and the prayer level, never a session, a day or
Energy. The server opens a fight with a seed (`POST /fights`), the phone plays,
and the server replays the submitted choices through the same engine
(`POST /fights/:id/choices`) before paying out. Fighting never writes XP.
The bag (`GET /bag`, `PUT /bag/worn/:slot`), the death pile (`GET /pile`,
`POST /pile/recover`) and the compendium (`GET /fights/records`) sit beside it.
The only dev affordance is `POST /dev/fights/replay` on the QA server, which
runs a fixture through the real engine; there is no kill or grant route.
See `docs/product/2026-09-03-fights-monsters-and-loot.md`.
```

- [ ] **Step 2: HANDOVER**

Add a section "Fights, monsters and loot" recording: what exists (the engine, the registries, the four tables, the eight routes, the dev route, the `den` kind, the client methods); what is deliberately absent (every screen, the shop, the spend log and the walk to the pile, generator changes owed to the world contract branch); the three standing rules (no session, day or Energy in a fight; no ledger-side drop from a fight; no state pokes); and the calibration note that every number lives in `CombatRules` or a registry and the golden fingerprint in `FightEngineTests` changes whenever one moves.

- [ ] **Step 3: Amend the product doc's dev-affordance line**

In `docs/product/2026-09-03-fights-monsters-and-loot.md`, under "The dev affordance", the sentence beginning "This mechanic's affordance is **replay**: a QA fixture is a seed and a move list, run through the real engine by the QA CLI" gains, after it: "Until the QA CLI lands on master, the route `POST /dev/fights/replay` is that affordance, and the CLI will call it." Make the same addition to the last acceptance criterion. Nothing else in the doc changes.

- [ ] **Step 4: Commit**

```bash
git add README.md HANDOVER.md docs/product/2026-09-03-fights-monsters-and-loot.md
git commit -m "Document the fight engine, its routes and its one dev affordance"
```

---

## Notes for the reviewer

- **Tasks 1–14 are pure `IronroadCore`.** `grep -n "import" Sources/IronroadCore/*.swift` must show only `Foundation`. The Linux job runs them; nothing Darwin-only may appear.
- **The engine reads no clock.** `grep -nE "Date|Energy" Sources/IronroadCore/FightState.swift Sources/IronroadCore/FightEngine.swift Sources/IronroadCore/FightLog.swift` must print nothing, and `FightPropertyTests.restDayPlayer` must be green. That is invariant 22.
- **Content tuning is the only allowed answer to a property-test failure.** If `twoRoutes` fails, the commit changes a species' or item's numbers and says so; a change to `CombatRules` or to the engine to make a content test pass is rejected.
- **The golden fingerprint is recorded once.** Task 10 Step 4 pins it from the first run and Step 5 proves it guards the draw order. A later commit that changes it must name the rule or content change that moved it.
- **Every fight drop is checked against the ledger.** `FightPropertyTests.routeDisjointness` and `ItemCatalogTests.barbellBridge` together hold that the Barbell is the only ledger-side item and that no species drops it.
- **Migration numbering follows master.** Task 15 Step 1 is not optional. `MigrationPortabilityTests` must be green at every commit from Task 15 onwards.
- **Production behaviour is unchanged.** `git diff --stat -- Tests/` for Tasks 18–20 lists only new files and the three named appends. `Sources/ironroad-server/Entrypoint.swift` is not modified by any task. `swift build --product ironroad-server` never links `IronroadQA`.
- **The only dev route is replay.** `ProductionRouterDevRoutesTests` gains exactly one path. Any `/dev/fights/grant`, `/dev/bag`, `/dev/kill` or similar is a design change, not an implementation detail, and is rejected.
- **`Apps/` is touched by two tasks only**, 22 and 23, in three named files. A task that edits `project.yml`, regenerates the project, or adds a view has left the plan.
- **Three test doubles are not conformances to worry about.** `RecordingFightStore`, `RecordingBagStore` and `EmptyBagStore` live in test files; if a protocol gains a member, they change with it.
