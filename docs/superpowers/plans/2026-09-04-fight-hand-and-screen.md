# Fight Hand, Stamina and the Fight Screen — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Date:** 2026-09-04 (evening)

**Goal:** Play a full fight on the phone at the moor den and verify it end to end: the server's replay matches the phone's log, the screen matches the reference frame, the spoils land in the bag, and a knock-out keeps three items. To get there, the engine moves from one menu choice a round to a fixed hand of cards played on a Stamina budget with prayers as lit toggles that drain Chi; plays replace choices over the wire and through the server's replay; and the fight is drawn inside the shell as the reference frame shows it.

**Definition of done:** Task 10 Step 7, run by hand against a local server, with its outcome recorded in that task's commit message. The automated half of the same proof is `FightEngineTests.golden`, `SQLiteFightStoreTests.win`, `.knockOut` and `.protectItemPerk`, and the UI smoke test.

**Architecture:** `IronroadCore` keeps one pure engine. `FightHand.cards(input:bag:)` derives the hand from the worn weapon, the character's defence and armour, and the bag; `FightState` steps one `FightPlay` at a time (a card, a prayer toggle, End Turn or Run) and the enemy resolves once per turn; `FightEngine.run` folds a play list into a `FightLog`. `CombatRules` bumps to a frozen `v2` carrying every new number. `CombatStatistics` gains Stamina (maximum and regeneration, from the cardio levels) and renames the prayer pool to Chi. The wire, the store and the routes rename choices to plays and nothing else about them changes; the `choices_json` column keeps its name and holds the plays. On the phone, a pure `FightSession` in `Apps/Shared/Orchestration` (SwiftPM-tested) wraps `FightState` and produces every row the screen draws; a `PhoneFightCoordinator` owns the network and the phase; SwiftUI views under `Apps/iOS/Fight` draw the bands of the reference frame inside the map well with the top tile row folded and the Map tile become Bag.

**Tech Stack:** Swift 6.1 tools, strict concurrency, swift-testing, Hummingbird 2, GRDB 7, `HummingbirdTesting`, SwiftUI (iOS 18), XcodeGen 2.46. No new package dependency.

**Spec:** `docs/product/2026-09-03-fights-monsters-and-loot.md` as revised on 2026-09-04 (commits `b2cad68`, `4e81c66`, `437f49d`, `81b5bfe`) is authoritative, with `design/fight/fight-screen-reference.png` and `design/fight/fight-screen-reference-addendum.md` as the screen's reference. Where the spec leaves a constant open, this plan chooses a default and names it in `CombatRules`; every such default is calibration, not decision. Where the picture and the spec differ, the spec wins (the addendum lists the six places).

**Repository baseline:** branch `worktree-fights-and-loot` at `81b5bfe` (master `5460215`). `./scripts/test.sh` passes **891 tests across 125 suites** (recorded in `task-18-report.md`). The previous plan, `docs/superpowers/plans/2026-09-04-fights-monsters-and-loot.md`, is complete through Task 18 (routes, commit `6c9c7c1`); of its Tasks 19–24, this plan's own sequencing section below ran Tasks 19, 20 and 22 as written, while Tasks 21, 23 and 24 were superseded by, and re-executed as, this plan's Tasks 5, 6 and 11 respectively — none of the six remain unstarted. Nothing under `Apps/` knows fights exist: no client method, no `ShellDestination` case, no view, no art. `WorldMapNode.Kind` has six cases; `den` arrives with the previous plan's Task 22.

## Sequencing with the previous plan

Run the previous plan's **Tasks 19, 20 and 22 first** (the bag and pile routes, the composition wiring, the `den` node kind). They do not depend on the choice model and this plan's Tasks 6 and 10 depend on them. The previous plan's **Tasks 21, 23 and 24 are superseded** by this plan's Tasks 5, 6 and 11 respectively and must not be run: they would be written against the retired choice model. Record the supersession in that plan's ledger before starting here.

## Scope

This plan implements the revised spec's *The fight* (the screen, the turn, three bars, the hand, attacks, Block and Catch Breath, prayers, food and potions, Run), *Three axes*, *Interface*, the engine and log changes under *Architecture*, and the new *Testing* entries (hand derivation, prayer drain, play gap, Stamina and Chi inputs, Catch Breath). It builds the encounter card, the fight screen, the Bag tab, the spoils, knock-out and flight endings, and the dev replay route and client methods against the play model.

**Deferred:** gathering nodes (a world-generator and map-model change, its own short plan); the shop; the walk to the pile; species and item art (the rendering amendment — this plan ships pixel placeholders); the compendium screen and the species card as a destination (the encounter card here shows what the compendium has revealed, from the same payload).

## Global Constraints

- **UK English in all user-facing copy and documentation.** Card names, effect lines, tell-line copy, error messages and every document use British spelling. Existing identifiers keep theirs.
- **Every constant is configurable, never inlined.** Every number the fight uses is a named field of `CombatRules` with a `.v2` frozen value and a `.default` alias. Card costs on weapons, powers and drains are content in the registries. A reviewer should be able to find every number by name.
- **`CombatRules.v1` is retired, not kept.** The choice model changed shape, so a v1 log cannot replay by construction. No v1 fight exists outside development databases. `CombatRules.supported(schemaVersion:)` answers `v2` only; the store rejects a v1 row as `staleRules` (Task 4) rather than throwing.
- **`IronroadCore` has no dependencies and must compile and pass on Linux.** Only `Foundation`.
- **The engine reads no session, day or Energy.** `FightInput` carries no `Date`, no Energy balance and no workout; `FightPropertyTests.restDayPlayer` holds it and Task 3 extends it to Stamina and Chi. The fight bar is called Stamina, never Energy.
- **Fighting never writes XP.** No task touches `xp_event`, `xp_award`, the scorer or any `SkillXPStore` write path.
- **A card is never an item.** `FightHand.cards` is the only source of cards; no card table, no card column, no card drop. Spec invariant 35.
- **No migration in this plan.** `choices_json` keeps its v11 name and holds the plays JSON; it is write-only (nothing decodes it). If a later plan needs to query plays it adds `v12`.
- **Display strings pass the banned-vocabulary scan.** `FightCopyPolicy.allDisplayStrings()` gains the cards' names, kinds and effect lines (Task 2). **"run" is a banned word**, so the fleeing button on the phone reads **FLEE**; the mechanic keeps the name Run in code, the log and the spec, and Task 11 records the word choice in the spec.
- **`Apps/Shared/Orchestration` is compiled twice** (SPM target `IronroadAppOrchestration` and both app targets) and may import only `Foundation` and `IronroadCore`. Task 7 puts `FightSession` there so it is tested under `swift test`.
- **New app files require `xcodegen generate` and a committed `Ironroad.xcodeproj`.** CI runs `xcodegen generate && git diff --exit-code -- Ironroad.xcodeproj`. Tasks 8, 9 and 10 add files under `Apps/iOS/Fight`, so each of them runs `xcodegen generate` and commits `Ironroad.xcodeproj/project.pbxproj` alongside the sources. `project.yml` is not edited (its sources are folder-based).
- **Append `ShellDestination` cases at the end.** `seed` derives from `allCases.firstIndex(of:)`; inserting earlier shifts every tile's stone texture.
- **Production behaviour must not change beyond the named routes.** The renamed submit route is the one intended change. A router built without the fight stores still serves `503`. `swift build --product ironroad-server` must not link `IronroadQA`; `ProductionRouterDevRoutesTests` stays green.
- **Filtered test runs use the type name and you read the count.** `./scripts/test.sh --filter FightStateTests`, never the `@Suite` string. A filtered run that reports zero tests proved nothing. Prove every new guard by breaking it once.
- **The golden fingerprint is re-recorded exactly twice,** in Tasks 1 and 3, each time in a commit whose message names the change that moved it. Any other commit that changes it is rejected.
- **Content tuning is the only allowed answer to a property-test failure.** If `twoRoutes` or `playGap` fails, the commit changes a species' or item's numbers, or a `CombatRules` calibration default, and says so; a change to the engine or to a policy to make a content test pass is rejected.
- **Do not deploy.** Everything lands in the repository only.
- **Work only inside the assigned worktree, with absolute paths.** Never `git stash`. Never edit the shared checkout. Commit after every task with the suite green.

## File structure

**Engine (`Sources/IronroadCore`)**
- `CombatRules.swift` — modify: v2, Stamina, Block, Chi, unarmed and consumable costs, the Protect Item level; parry fields removed in Task 3.
- `CombatStatistics.swift` — modify: `stamina`, `staminaRegen`, `chi`.
- `FightHand.swift` — create: `CardID`, `CardKind`, `Card`, `FightHand` (the pure hand and Block value).
- `Item.swift` — modify: `WeaponMove.staminaCost`, `.staggerPercent`.
- `ItemCatalog.swift` — modify: per-move costs, the maul's and hammer's stagger, unarmed costs.
- `FightLog.swift` — modify: `FightPlay`, the v2 `FightEvent` vocabulary, `FightError`, `FightLog.plays`, `.turns`.
- `FightState.swift` — rewrite: turns, plays, Stamina, Block, Chi drain, lit prayers, stagger.
- `FightEngine.swift` — modify: `run(input:plays:rules:)`.
- `Prayer.swift` — modify: drain per turn, `staminaRegen` effect, no Protect Item, `PrayerRegistry.redemption`.
- `FightPayloads.swift` — modify: `FightSubmitRequest.plays`, `FightResultPayload.turns`.
- `FightCopyPolicy.swift` — modify: scan the cards.

**Server and persistence**
- `Sources/IronroadServer/FightStores.swift` — modify: `submit(fightID:plays:…)`, `FightRejection.invalidPlays`, `.staleRules`.
- `Sources/IronroadPersistence/SQLiteFightStore.swift` — modify: replay plays, Protect Item by level, stale rules.
- `Sources/IronroadServer/WebhookRouter.swift` — modify: `POST /fights/:fightID/plays`, `410 fight_rules_retired`.
- `Sources/IronroadQA/QADevPayloads.swift`, `QADevRoutes.swift` — modify: `POST /dev/fights/replay`.

**App**
- `Apps/Shared/Orchestration/ShellDestination.swift` — modify: `.bag`, `bottomRow(inFight:)`.
- `Apps/Shared/Orchestration/FightSession.swift` — create: the screen's pure model over `FightState`.
- `Apps/Shared/Orchestration/FightCopy.swift` — create: tell-line and intent copy from events.
- `Apps/Shared/SkillsAPIClient.swift` — modify: fight, bag and pile methods; two error cases.
- `Apps/Shared/IronroadStyle.swift` — modify: four fight tokens.
- `Apps/iOS/Fight/FightPixelArt.swift`, `FightPreviewData.swift`, `FightStageView.swift`, `FightEnemyPlate.swift`, `FightYourPlate.swift`, `FightIntentPanel.swift`, `FightTellLine.swift` — create (Task 8).
- `Apps/iOS/Fight/FightCardView.swift`, `FightHandView.swift`, `FightActionRow.swift`, `FightLoadoutStrip.swift`, `FightScreen.swift` — create (Task 9).
- `Apps/iOS/Fight/PhoneFightCoordinator.swift`, `FightEncounterCard.swift`, `FightBagScreen.swift`, `FightEndingView.swift` — create (Task 10).
- `Apps/iOS/PhoneRootScreen.swift`, `Apps/iOS/WorldMap/WorldMapView.swift`, `WorldMapNodeMarker.swift` — modify (Task 10).
- `Tests/iOSUITests/IronroadUISmokeTests.swift` — modify (Task 10).

**Tests** — `Tests/IronroadCoreTests/{CombatStatisticsTests, FightHandTests, FightStateTests, FightEngineTests, FightPropertyTests, FightPayloadsTests, PrayerRegistryTests, ItemCatalogTests}.swift`; `Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift`; `Tests/IronroadServerTests/{FightRouteTests, ProductionRouterDevRoutesTests}.swift`; `Tests/IronroadQATests/QADevFightReplayTests.swift`; `Tests/IronroadAppOrchestrationTests/{ShellDestinationTests, FightSessionTests, FightCopyTests}.swift`.

---

### Task 1: Rules v2, Stamina and Chi in the statistics

**Parallelism:** first. Everything else depends on it.

**Files:**
- Modify: `Sources/IronroadCore/CombatRules.swift`, `Sources/IronroadCore/CombatStatistics.swift`, `Sources/IronroadCore/FightState.swift` (four lines), `Tests/IronroadCoreTests/FightStateTests.swift` (four lines)
- Modify: `Tests/IronroadCoreTests/FightEngineTests.swift`, `Tests/IronroadCoreTests/FightPropertyTests.swift`, `Tests/IronroadCoreTests/FightPayloadsTests.swift`, `Tests/IronroadServerTests/FightRouteTests.swift` (the `rulesVersion: 1` literals)
- Rewrite: `Tests/IronroadCoreTests/CombatStatisticsTests.swift`

**Interfaces:**
- Produces: `CombatRules.v2` (`schemaVersion: 2`) as `.default`; fields `chiBase`, `chiPerLevelNumerator`, `chiPerLevelDenominator` (renamed from `prayerPool*`), `staminaBase`, `staminaPerLevelNumerator`, `staminaPerLevelDenominator`, `staminaRegenBase`, `staminaRegenPerLevelNumerator`, `staminaRegenPerLevelDenominator`, `catchBreathRestore`, `blockBasePoints`, `blockPerDefencePointNumerator`, `blockPerDefencePointDenominator`, `blockPerArmourPointNumerator`, `blockPerArmourPointDenominator`, `blockStaminaCost`, `punchStaminaCost`, `kickStaminaCost`, `kickStaggerChancePercent`, `consumableStaminaCost`, `protectItemPrayerLevel`, `buffDurationTurns` (renamed from `buffDurationRounds`); `CombatStatistics.stamina`, `.staminaRegen`, `.chi` (renamed from `prayerPool`).
- The parry fields (`parryReduction*`, `maximumParryReductionPercent`, `blockChance*`, `maximumBlockChancePercent`) stay in this task so `FightState` still compiles; Task 3 removes and renames them.

**Why:** the spec's three bars and the numbers behind them, named before the engine uses them. The version bumps here because `CombatStatistics` changes shape and a v1 input no longer decodes.

- [ ] **Step 1: Rewrite the statistics test**

Replace `Tests/IronroadCoreTests/CombatStatisticsTests.swift` with:

```swift
import Testing

@testable import IronroadCore

@Suite("Combat statistics")
struct CombatStatisticsTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    @Test("Uniform levels project to that level everywhere", arguments: [1, 30, 60, 99])
    func uniformLevels(level: Int) {
        let rules = CombatRules.default
        let stats = CombatStatistics.project(levelsBySkill: Self.uniform(level))
        #expect(stats.maxHit == level)
        #expect(stats.accuracy == level)
        #expect(stats.defence == level)
        #expect(stats.escape == level)
        #expect(stats.prayer == level)
        let fitness = HeadlineNumbers.fitnessLevel(levelsBySkill: Self.uniform(level))
        #expect(stats.hitPoints == rules.baseHitPoints + rules.hitPointsPerFitnessLevel * fitness)
        #expect(stats.stamina == rules.staminaBase
            + level * rules.staminaPerLevelNumerator / rules.staminaPerLevelDenominator)
        #expect(stats.staminaRegen == rules.staminaRegenBase
            + level * rules.staminaRegenPerLevelNumerator / rules.staminaRegenPerLevelDenominator)
        #expect(stats.chi == rules.chiBase + level * rules.chiPerLevelNumerator / rules.chiPerLevelDenominator)
    }

    @Test("Each statistic reads only its source skills")
    func sources() {
        var levels = Self.uniform(10)
        levels[.core] = 40
        levels[.forearms] = 40
        levels[.conditioning] = 40
        let stats = CombatStatistics.project(levelsBySkill: levels)
        let rules = CombatRules.default
        #expect(stats.accuracy == 40)
        #expect(stats.defence == 10)   // endurance 10, flexibility 10; conditioning is not a defence source
        #expect(stats.escape == 25)    // endurance 10, conditioning 40
        #expect(stats.maxHit == (10 * 9 + 40 * 2) / 11)
        // Stamina reads the same two cardio levels as escape: (10 + 40) / 2 = 25.
        #expect(stats.stamina == rules.staminaBase + 25 * rules.staminaPerLevelNumerator / rules.staminaPerLevelDenominator)
        #expect(stats.staminaRegen == rules.staminaRegenBase
            + 25 * rules.staminaRegenPerLevelNumerator / rules.staminaRegenPerLevelDenominator)
        // Chi reads the prayer level and nothing else.
        #expect(stats.chi == rules.chiBase + 10 * rules.chiPerLevelNumerator / rules.chiPerLevelDenominator)
    }

    @Test("Stamina moves with the cardio levels only, and Chi with prayer only")
    func staminaAndChiInputs() {
        let base = CombatStatistics.project(levelsBySkill: Self.uniform(20))

        var lifting = Self.uniform(20)
        for skill in Skill.lifting { lifting[skill] = 90 }
        let liftingOnly = CombatStatistics.project(levelsBySkill: lifting)
        #expect(liftingOnly.stamina == base.stamina)
        #expect(liftingOnly.staminaRegen == base.staminaRegen)
        #expect(liftingOnly.chi == base.chi)

        var cardio = Self.uniform(20)
        cardio[.endurance] = 90
        cardio[.conditioning] = 90
        let cardioOnly = CombatStatistics.project(levelsBySkill: cardio)
        #expect(cardioOnly.stamina > base.stamina)
        #expect(cardioOnly.staminaRegen >= base.staminaRegen)
        #expect(cardioOnly.chi == base.chi)

        var prayer = Self.uniform(20)
        prayer[.prayer] = 90
        let prayerOnly = CombatStatistics.project(levelsBySkill: prayer)
        #expect(prayerOnly.chi > base.chi)
        #expect(prayerOnly.stamina == base.stamina)
    }

    @Test("Missing skills count as level one, as headline numbers do")
    func missingSkills() {
        let stats = CombatStatistics.project(levelsBySkill: [:])
        #expect(stats.maxHit == 1)
        #expect(stats.prayer == 1)
        #expect(stats.hitPoints == CombatRules.default.baseHitPoints + CombatRules.default.hitPointsPerFitnessLevel)
    }

    @Test("Raising a lifting level never lowers max hit")
    func monotone() {
        var previous = 0
        for level in 1...99 {
            var levels = Self.uniform(1)
            levels[.chest] = level
            let maxHit = CombatStatistics.project(levelsBySkill: levels).maxHit
            #expect(maxHit >= previous)
            previous = maxHit
        }
    }

    @Test("The frozen v2 rules are the default and are looked up by version")
    func frozenRules() {
        #expect(CombatRules.default == CombatRules.v2)
        #expect(CombatRules.default.schemaVersion == 2)
        #expect(CombatRules.supported(schemaVersion: 2) == CombatRules.v2)
        #expect(CombatRules.supported(schemaVersion: 1) == nil)
        #expect(CombatRules.supported(schemaVersion: 3) == nil)
    }
}
```

- [ ] **Step 2: Run the test to see it fail for the right reason**

Run: `./scripts/test.sh --filter CombatStatisticsTests`
Expected: compile FAIL — `value of type 'CombatStatistics' has no member 'stamina'`.

- [ ] **Step 3: Edit `CombatRules`**

In `Sources/IronroadCore/CombatRules.swift`:

1. Replace the three `prayerPool*` declarations, parameters, precondition and assignments with `chiBase`, `chiPerLevelNumerator`, `chiPerLevelDenominator` (same defaults `4`, `1`, `2`; the comment line `// Hit points and prayer.` becomes `// Hit points and Chi.`).
2. Rename `buffDurationRounds` to `buffDurationTurns` in the declaration, the parameter (default `3`), the precondition and the assignment.
3. After the `// Damage.` group's `unarmedPower` declaration, add:

```swift
    // Stamina: a pool for the whole fight, refilled by the regeneration at
    // each turn's start, never above the maximum. Both from the cardio levels.
    public let staminaBase: Int
    public let staminaPerLevelNumerator: Int
    public let staminaPerLevelDenominator: Int
    public let staminaRegenBase: Int
    public let staminaRegenPerLevelNumerator: Int
    public let staminaRegenPerLevelDenominator: Int
    public let catchBreathRestore: Int

    // Block: points raised for one turn, from defence and worn armour.
    public let blockBasePoints: Int
    public let blockPerDefencePointNumerator: Int
    public let blockPerDefencePointDenominator: Int
    public let blockPerArmourPointNumerator: Int
    public let blockPerArmourPointDenominator: Int
    public let blockStaminaCost: Int

    // Card costs the catalogue does not own.
    public let punchStaminaCost: Int
    public let kickStaminaCost: Int
    public let kickStaggerChancePercent: Int
    public let consumableStaminaCost: Int
```

and after `redemptionHealPercent` add:

```swift
    /// At and above this prayer level a fourth item is always kept on death.
    public let protectItemPrayerLevel: Int
```

4. In `init`, change `schemaVersion: Int = 1` to `schemaVersion: Int = 2`, and add the parameters in the same positions as the declarations:

```swift
        staminaBase: Int = 5,
        staminaPerLevelNumerator: Int = 1,
        staminaPerLevelDenominator: Int = 10,
        staminaRegenBase: Int = 2,
        staminaRegenPerLevelNumerator: Int = 1,
        staminaRegenPerLevelDenominator: Int = 33,
        catchBreathRestore: Int = 3,
        blockBasePoints: Int = 4,
        blockPerDefencePointNumerator: Int = 1,
        blockPerDefencePointDenominator: Int = 2,
        blockPerArmourPointNumerator: Int = 1,
        blockPerArmourPointDenominator: Int = 2,
        blockStaminaCost: Int = 1,
        punchStaminaCost: Int = 1,
        kickStaminaCost: Int = 2,
        kickStaggerChancePercent: Int = 20,
        consumableStaminaCost: Int = 1,
```

and `protectItemPrayerLevel: Int = 30,` after `redemptionHealPercent`.

5. Add preconditions after the existing ones:

```swift
        precondition(staminaBase > 0 && staminaPerLevelNumerator >= 0 && staminaPerLevelDenominator > 0)
        precondition(staminaRegenBase > 0 && staminaRegenPerLevelNumerator >= 0 && staminaRegenPerLevelDenominator > 0)
        precondition(catchBreathRestore > 0)
        precondition(blockBasePoints >= 0 && blockPerDefencePointDenominator > 0 && blockPerArmourPointDenominator > 0)
        precondition(blockPerDefencePointNumerator >= 0 && blockPerArmourPointNumerator >= 0)
        precondition(blockStaminaCost >= 0 && punchStaminaCost >= 0 && kickStaminaCost >= punchStaminaCost)
        precondition(0 <= kickStaggerChancePercent && kickStaggerChancePercent <= 100)
        precondition(consumableStaminaCost >= 0)
        precondition(protectItemPrayerLevel >= LevelCurve.minimumLevel)
```

and the matching `self.x = x` assignments.

6. Replace the frozen block at the bottom with:

```swift
    /// Frozen. A fight opened under v2 replays under v2 after any later
    /// default changes. v1, the menu-and-parry engine, is retired: its play
    /// model no longer exists, so no v1 log can replay and none is kept.
    public static let v2 = CombatRules(schemaVersion: 2)
    public static let `default` = v2

    public static func supported(schemaVersion: Int) -> CombatRules? {
        switch schemaVersion {
        case v2.schemaVersion: v2
        default: nil
        }
    }
```

- [ ] **Step 4: Rewrite `CombatStatistics`**

Replace `Sources/IronroadCore/CombatStatistics.swift` with:

```swift
import Foundation

/// The numbers a character brings to a fight, read from levels and nothing
/// else. Never trained directly; never stored. Hit points, Stamina and Chi
/// are the three bars; the rest are the legible statistics behind them.
public struct CombatStatistics: Codable, Sendable, Equatable {
    public let maxHit: Int
    public let accuracy: Int
    public let defence: Int
    public let hitPoints: Int
    /// Maximum Stamina, full at every fight's start.
    public let stamina: Int
    /// Stamina returned at the start of every turn after the first.
    public let staminaRegen: Int
    public let escape: Int
    public let prayer: Int
    /// The Chi pool, full at every fight's start and never refilled during it.
    public let chi: Int

    public init(
        maxHit: Int, accuracy: Int, defence: Int, hitPoints: Int,
        stamina: Int, staminaRegen: Int, escape: Int, prayer: Int, chi: Int
    ) {
        self.maxHit = maxHit
        self.accuracy = accuracy
        self.defence = defence
        self.hitPoints = hitPoints
        self.stamina = stamina
        self.staminaRegen = staminaRegen
        self.escape = escape
        self.prayer = prayer
        self.chi = chi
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
        let cardio = mean([.endurance, .conditioning])
        let clampedLevels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level($0)) })
        let fitness = HeadlineNumbers.fitnessLevel(levelsBySkill: clampedLevels)

        return CombatStatistics(
            maxHit: mean(Skill.lifting),
            accuracy: mean([.core, .forearms, .conditioning]),
            defence: mean([.endurance, .flexibility]),
            hitPoints: rules.baseHitPoints + rules.hitPointsPerFitnessLevel * fitness,
            stamina: rules.staminaBase
                + cardio * rules.staminaPerLevelNumerator / rules.staminaPerLevelDenominator,
            staminaRegen: rules.staminaRegenBase
                + cardio * rules.staminaRegenPerLevelNumerator / rules.staminaRegenPerLevelDenominator,
            escape: cardio,
            prayer: prayer,
            chi: rules.chiBase + prayer * rules.chiPerLevelNumerator / rules.chiPerLevelDenominator
        )
    }
}
```

- [ ] **Step 5: The four mechanical edits that keep the engine compiling**

In `Sources/IronroadCore/FightState.swift`: `prayerPool = input.character.prayerPool` becomes `prayerPool = input.character.chi`; the three `rules.buffDurationRounds` become `rules.buffDurationTurns`. In `Tests/IronroadCoreTests/FightStateTests.swift`, the four `CombatRules.default.buffDurationRounds` become `CombatRules.default.buffDurationTurns`.

- [ ] **Step 6: Replace the version literals**

At these six sites, `rulesVersion: 1` becomes `rulesVersion: CombatRules.default.schemaVersion`:
`Tests/IronroadCoreTests/FightEngineTests.swift:17` and `:68`; `Tests/IronroadCoreTests/FightPropertyTests.swift:39` and `:78`; `Tests/IronroadCoreTests/FightPayloadsTests.swift:79`; `Tests/IronroadServerTests/FightRouteTests.swift:34`.

- [ ] **Step 7: Re-record the golden fingerprint**

Run: `./scripts/test.sh --filter FightEngineTests`
Expected: `golden` FAILS with the new fingerprint in the assertion message (`CombatStatistics` gained keys, so the canonical JSON moved). Paste that sixteen-digit value into `goldenFingerprint` in `Tests/IronroadCoreTests/FightEngineTests.swift:23`, and change the doc comment above it to:

```swift
    /// Recorded from the first passing run and re-recorded only by a
    /// deliberate rules or content change that says so in its commit
    /// message. Moved on 2026-09-04 by the v2 statistics (Stamina, Chi).
```

Run again: PASS.

- [ ] **Step 8: Full suite**

Run: `./scripts/test.sh`
Expected: PASS, **892** tests (891 + 1: `staminaAndChiInputs`; the parameterised `uniformLevels` still counts as one declaration).

- [ ] **Step 9: Commit**

```bash
git add Sources/IronroadCore/CombatRules.swift Sources/IronroadCore/CombatStatistics.swift Sources/IronroadCore/FightState.swift Tests/IronroadCoreTests/CombatStatisticsTests.swift Tests/IronroadCoreTests/FightStateTests.swift Tests/IronroadCoreTests/FightEngineTests.swift Tests/IronroadCoreTests/FightPropertyTests.swift Tests/IronroadCoreTests/FightPayloadsTests.swift Tests/IronroadServerTests/FightRouteTests.swift
git commit -m "Bump the combat rules to v2 and project Stamina and Chi from levels

The statistics gain Stamina (maximum and regeneration, from the two cardio
levels) and rename the prayer pool to Chi. The golden fingerprint moves
because the input's canonical JSON gained keys."
```

---

### Task 2: Cards and the hand

**Parallelism:** depends on Task 1. Pure additions; the old engine keeps running.

**Files:**
- Create: `Sources/IronroadCore/FightHand.swift`
- Modify: `Sources/IronroadCore/Item.swift`, `Sources/IronroadCore/ItemCatalog.swift`, `Sources/IronroadCore/FightCopyPolicy.swift`
- Test: `Tests/IronroadCoreTests/FightHandTests.swift` (new), `Tests/IronroadCoreTests/ItemCatalogTests.swift` (append one test)

**Interfaces:**
- Consumes: `CombatRules` fields from Task 1; `ItemCatalog.item(_:)`, `ItemCatalog.unarmedMoves(rules:)`; `FightInput`.
- Produces: `CardID` (`.attack(Int)`, `.block`, `.catchBreath`, `.eat(ItemID)`, `.drink(ItemID)`), `CardKind` (`.attack`, `.guard`, `.skill`, `.food`, `.potion`; `displayName`), `Card` (`id`, `name`, `kind`, `staminaCost`, `damageType`, `effect`, `count`), `FightHand.attackMoves(weapon:rules:) -> [WeaponMove]`, `FightHand.blockValue(defence:armourDefence:rules:) -> Int`, `FightHand.cards(input:bag:rules:) -> [Card]`; `WeaponMove.staminaCost`, `.staggerPercent`; `ItemCatalog.firstMoveStaminaCost`, `.secondMoveStaminaCost`; `DamageType.cardLabel`, `PotionEffect.cardLabel`.

**Why:** the spec's *The hand*: a pure function of gear and the bag, never stored, never an item. Costs live on the moves because heavier weapons cost more Stamina, which is the trade the naked and geared routes make differently.

- [ ] **Step 1: Write the failing tests**

Create `Tests/IronroadCoreTests/FightHandTests.swift`:

```swift
import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight hand")
struct FightHandTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static func input(level: Int, weapon: ItemID? = nil, armourDefence: Int = 0, bag: [ItemStack] = []) -> FightInput {
        FightInput(
            character: CombatStatistics.project(levelsBySkill: uniform(level)),
            weapon: weapon, armourDefence: armourDefence, prayersUnlocked: [], bag: bag,
            speciesID: "moor_bandit", seed: 1, rulesVersion: CombatRules.default.schemaVersion
        )
    }

    @Test("A naked character holds exactly Punch, Kick, Block and Catch Breath")
    func naked() {
        let rules = CombatRules.default
        let cards = FightHand.cards(input: Self.input(level: 30), bag: [])
        #expect(cards.map(\.name) == ["Punch", "Kick", "Block", "Catch Breath"])
        #expect(cards.map(\.id) == [.attack(0), .attack(1), .block, .catchBreath])
        #expect(cards.map(\.kind) == [.attack, .attack, .guard, .skill])
        #expect(cards.map(\.staminaCost) == [
            rules.punchStaminaCost, rules.kickStaminaCost, rules.blockStaminaCost, 0
        ])
        #expect(cards[0].damageType == .crush && cards[1].damageType == .crush)
        #expect(cards[1].effect.contains("Stagger chance."))
        #expect(!cards[0].effect.contains("Stagger"))
        #expect(cards[3].effect == "Restore \(rules.catchBreathRestore) Stamina. Ends your turn.")
        #expect(cards.allSatisfy { $0.count == nil })
    }

    @Test("A worn weapon replaces Punch and Kick with its two attacks")
    func weapon() {
        let maul = ItemCatalog.item("iron_maul")!
        let cards = FightHand.cards(input: Self.input(level: 30, weapon: "iron_maul"), bag: [])
        #expect(cards.count == 4)
        #expect(cards[0].name == maul.moves[0].name && cards[1].name == maul.moves[1].name)
        #expect(cards[0].staminaCost == maul.moves[0].staminaCost)
        #expect(cards[1].staminaCost == maul.moves[1].staminaCost)
        #expect(cards[1].effect.contains("Stagger chance."), "the maul's second move staggers")
        #expect(cards[0].effect.hasPrefix("Crush. Power \(maul.moves[0].power)."))
        #expect(cards[2].id == .block && cards[3].id == .catchBreath)
    }

    @Test("Bag stacks are cards while they are held, with their counts")
    func bag() {
        let rules = CombatRules.default
        let bag = [
            ItemStack(itemID: "stew", quantity: 3),
            ItemStack(itemID: "strength_draught", quantity: 1),
            ItemStack(itemID: "bread", quantity: 0),
            ItemStack(itemID: ItemCatalog.coins, quantity: 40)
        ]
        let cards = FightHand.cards(input: Self.input(level: 30, bag: bag), bag: bag)
        let consumables = cards.filter { $0.kind == .food || $0.kind == .potion }
        #expect(consumables.map(\.id) == [.eat("stew"), .drink("strength_draught")])
        #expect(consumables[0].count == 3 && consumables[1].count == 1)
        #expect(consumables[0].effect == "Heal 30.")
        #expect(consumables[1].effect == "Max hit +20% for \(rules.buffDurationTurns) turns.")
        #expect(consumables.allSatisfy { $0.staminaCost == rules.consumableStaminaCost })
        #expect(!cards.contains { $0.id == .eat("bread") }, "a stack at zero has no card")
        #expect(!cards.contains { $0.name == "Coins" }, "coins are not a card")
    }

    @Test("The same inputs give the same cards, and Block grows with defence and armour")
    func deterministicBlock() {
        let a = FightHand.cards(input: Self.input(level: 30, armourDefence: 21), bag: [])
        let b = FightHand.cards(input: Self.input(level: 30, armourDefence: 21), bag: [])
        #expect(a == b)
        let rules = CombatRules.default
        let naked = FightHand.blockValue(defence: 30, armourDefence: 0, rules: rules)
        let armoured = FightHand.blockValue(defence: 30, armourDefence: 21, rules: rules)
        let stronger = FightHand.blockValue(defence: 60, armourDefence: 0, rules: rules)
        #expect(naked == rules.blockBasePoints + 30 * rules.blockPerDefencePointNumerator / rules.blockPerDefencePointDenominator)
        #expect(armoured > naked && stronger > naked)
        #expect(a[2].effect == "Block \(armoured) this turn.")
    }

    @Test("Cards round-trip through the API coding")
    func codable() throws {
        let cards = FightHand.cards(
            input: Self.input(level: 30, weapon: "ash_spear", bag: [ItemStack(itemID: "pie", quantity: 2)]),
            bag: [ItemStack(itemID: "pie", quantity: 2)]
        )
        let data = try APIJSONCoding.encode(cards)
        #expect(try APIJSONCoding.decode([Card].self, from: data) == cards)
    }
}
```

Append to `Tests/IronroadCoreTests/ItemCatalogTests.swift`, inside the suite:

```swift
    @Test("Every weapon's second attack costs at least its first, and the unarmed moves carry the rules' costs")
    func moveCosts() {
        for item in ItemCatalog.all where item.kind == .weapon {
            #expect(item.moves.count == 2, "\(item.id.rawValue)")
            #expect(item.moves[0].staminaCost == ItemCatalog.firstMoveStaminaCost, "\(item.id.rawValue)")
            #expect(item.moves[1].staminaCost == ItemCatalog.secondMoveStaminaCost, "\(item.id.rawValue)")
            #expect(item.moves.allSatisfy { (0...100).contains($0.staggerPercent) }, "\(item.id.rawValue)")
        }
        #expect(ItemCatalog.item("iron_maul")!.moves[1].staggerPercent > 0)
        let rules = CombatRules.default
        let unarmed = ItemCatalog.unarmedMoves(rules: rules)
        #expect(unarmed.map(\.staminaCost) == [rules.punchStaminaCost, rules.kickStaminaCost])
        #expect(unarmed.map(\.staggerPercent) == [0, rules.kickStaggerChancePercent])
    }
```

(If the suite wraps `#expect` comments as `Comment(rawValue:)`, follow the file's existing convention.)

- [ ] **Step 2: Run the tests to see them fail**

Run: `./scripts/test.sh --filter FightHandTests`
Expected: compile FAIL — `cannot find 'FightHand' in scope`.

- [ ] **Step 3: Extend `WeaponMove` and the catalogue**

In `Sources/IronroadCore/Item.swift`, replace `WeaponMove` with:

```swift
public struct WeaponMove: Codable, Sendable, Equatable {
    public let name: String
    public let power: Int
    public let type: DamageType
    /// Stamina the card costs to play.
    public let staminaCost: Int
    /// Chance, on a hit, of staggering the enemy so it loses its next move.
    public let staggerPercent: Int

    public init(name: String, power: Int, type: DamageType, staminaCost: Int = 1, staggerPercent: Int = 0) {
        self.name = name
        self.power = power
        self.type = type
        self.staminaCost = staminaCost
        self.staggerPercent = staggerPercent
    }
}
```

In `Sources/IronroadCore/ItemCatalog.swift`:

1. After `maximumWeaponRequirementSharePercent` add:

```swift
    /// A weapon's first attack is its cheap one and its second its dear one.
    public static let firstMoveStaminaCost = 1
    public static let secondMoveStaminaCost = 2
```

2. Change the `weapon` helper's signature to add `staggerPercent: Int = 0` after `second`, and build the moves as:

```swift
            moves: [
                WeaponMove(name: first.0, power: first.1, type: type, staminaCost: firstMoveStaminaCost),
                WeaponMove(name: second.0, power: second.1, type: type,
                           staminaCost: secondMoveStaminaCost, staggerPercent: staggerPercent)
            ],
```

3. Give the two crushing second moves their stagger: the `iron_maul` line gains `staggerPercent: 25` before `sell: 60`, and `reeve_hammer` gains `staggerPercent: 25` before `sell: 220`.

4. Replace `unarmedMoves`:

```swift
    /// Punch and Kick, every character's attacks. Kick costs more and can stagger.
    public static func unarmedMoves(rules: CombatRules) -> [WeaponMove] {
        [
            WeaponMove(name: "Punch", power: rules.unarmedPower, type: .crush,
                       staminaCost: rules.punchStaminaCost),
            WeaponMove(name: "Kick", power: rules.unarmedPower, type: .crush,
                       staminaCost: rules.kickStaminaCost, staggerPercent: rules.kickStaggerChancePercent)
        ]
    }
```

- [ ] **Step 4: Create the hand**

Create `Sources/IronroadCore/FightHand.swift`:

```swift
import Foundation

/// A card's identity. Attacks index the character's two attack moves: the
/// worn weapon's, or Punch and Kick.
public enum CardID: Codable, Sendable, Hashable {
    case attack(Int)
    case block
    case catchBreath
    case eat(ItemID)
    case drink(ItemID)
}

public enum CardKind: String, Codable, Sendable, Equatable {
    case attack
    case `guard`
    case skill
    case food
    case potion

    public var displayName: String {
        switch self {
        case .attack: "Attack"
        case .guard: "Guard"
        case .skill: "Skill"
        case .food: "Food"
        case .potion: "Potion"
        }
    }
}

/// One card as the screen shows it: a cost, a kind, one line of effect.
public struct Card: Codable, Sendable, Equatable, Identifiable {
    public let id: CardID
    public let name: String
    public let kind: CardKind
    public let staminaCost: Int
    /// Attacks only.
    public let damageType: DamageType?
    public let effect: String
    /// Bag cards only: how many are left in the stack.
    public let count: Int?

    public init(
        id: CardID, name: String, kind: CardKind, staminaCost: Int,
        damageType: DamageType?, effect: String, count: Int?
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.staminaCost = staminaCost
        self.damageType = damageType
        self.effect = effect
        self.count = count
    }
}

extension DamageType {
    /// The word on a card: "Crush", "Pierce", "Slash", "Fire".
    public var cardLabel: String { rawValue.capitalized }
}

extension PotionEffect {
    public var cardLabel: String {
        switch self {
        case .strength: "Max hit"
        case .accuracy: "Accuracy"
        case .defence: "Defence"
        }
    }
}

/// `hand(gear, bag) → cards`: a pure function of the worn weapon, the
/// character's defence and armour, and the bag. Derived, never stored, so
/// there is no card table and nothing to drift. Spec invariant 35: a card is
/// never an item.
public enum FightHand {
    /// The two attacks: the weapon's, or Punch and Kick.
    public static func attackMoves(weapon: ItemID?, rules: CombatRules = .default) -> [WeaponMove] {
        if let weapon, let item = ItemCatalog.item(weapon), item.kind == .weapon, item.moves.count == 2 {
            return item.moves
        }
        return ItemCatalog.unarmedMoves(rules: rules)
    }

    /// Block points for one turn: from defence, raised by worn armour.
    public static func blockValue(defence: Int, armourDefence: Int, rules: CombatRules = .default) -> Int {
        rules.blockBasePoints
            + defence * rules.blockPerDefencePointNumerator / rules.blockPerDefencePointDenominator
            + armourDefence * rules.blockPerArmourPointNumerator / rules.blockPerArmourPointDenominator
    }

    /// The fixed hand: two attacks, Block, Catch Breath, then one card per
    /// food or potion stack in `bag`. `bag` is the fight's current bag, which
    /// starts as `input.bag` and shrinks as stacks are used.
    public static func cards(input: FightInput, bag: [ItemStack], rules: CombatRules = .default) -> [Card] {
        var cards: [Card] = []
        for (index, move) in attackMoves(weapon: input.weapon, rules: rules).enumerated() {
            cards.append(Card(
                id: .attack(index), name: move.name, kind: .attack, staminaCost: move.staminaCost,
                damageType: move.type, effect: attackEffect(move), count: nil
            ))
        }
        let block = blockValue(defence: input.character.defence, armourDefence: input.armourDefence, rules: rules)
        cards.append(Card(
            id: .block, name: "Block", kind: .guard, staminaCost: rules.blockStaminaCost,
            damageType: nil, effect: "Block \(block) this turn.", count: nil
        ))
        cards.append(Card(
            id: .catchBreath, name: "Catch Breath", kind: .skill, staminaCost: 0,
            damageType: nil, effect: "Restore \(rules.catchBreathRestore) Stamina. Ends your turn.", count: nil
        ))
        for stack in bag where stack.quantity > 0 {
            guard let item = ItemCatalog.item(stack.itemID) else { continue }
            switch item.kind {
            case .food:
                cards.append(Card(
                    id: .eat(item.id), name: item.name, kind: .food, staminaCost: rules.consumableStaminaCost,
                    damageType: nil, effect: "Heal \(item.heals).", count: stack.quantity
                ))
            case .potion:
                guard let effect = item.potion else { continue }
                cards.append(Card(
                    id: .drink(item.id), name: item.name, kind: .potion, staminaCost: rules.consumableStaminaCost,
                    damageType: nil,
                    effect: "\(effect.cardLabel) +\(item.potionPercent)% for \(rules.buffDurationTurns) turns.",
                    count: stack.quantity
                ))
            default:
                continue
            }
        }
        return cards
    }

    static func attackEffect(_ move: WeaponMove) -> String {
        var line = "\(move.type.cardLabel). Power \(move.power)."
        if move.staggerPercent > 0 {
            line += " Stagger chance."
        }
        return line
    }
}
```

- [ ] **Step 5: Scan the cards' copy**

In `Sources/IronroadCore/FightCopyPolicy.swift`, replace the `unarmed move` loop at the end of `allDisplayStrings()` with:

```swift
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
```

- [ ] **Step 6: Run the tests**

Run: `./scripts/test.sh --filter FightHandTests` — PASS, 5 tests.
Run: `./scripts/test.sh --filter ItemCatalogTests` — PASS (count rises by 1).
Run: `./scripts/test.sh --filter FightCopyPolicyTests` — PASS; then prove the guard: temporarily rename the Block card to "Block a rep" in `FightHand.cards`, run again, see `registriesAreClean` fail naming `card Block`, restore, re-run.

- [ ] **Step 7: Full suite and commit**

Run: `./scripts/test.sh` — PASS, **898** tests (892 + 5 + 1).

```bash
git add Sources/IronroadCore/FightHand.swift Sources/IronroadCore/Item.swift Sources/IronroadCore/ItemCatalog.swift Sources/IronroadCore/FightCopyPolicy.swift Tests/IronroadCoreTests/FightHandTests.swift Tests/IronroadCoreTests/ItemCatalogTests.swift
git commit -m "Derive the hand: Punch, Kick, Block, Catch Breath, the weapon's attacks and the bag's stacks"
```

---

### Task 3: The engine — plays, turns, Stamina, Block, Chi drain and lit prayers

**Parallelism:** depends on Tasks 1 and 2. The largest task in the plan; it is one task because a reviewer cannot approve half of a state machine.

**Files:**
- Rewrite: `Sources/IronroadCore/FightState.swift`, `Sources/IronroadCore/FightLog.swift`, `Sources/IronroadCore/FightEngine.swift`, `Sources/IronroadCore/Prayer.swift`
- Modify: `Sources/IronroadCore/CombatRules.swift` (remove the parry fields, rename the block-chance fields), `Sources/IronroadCore/FightPayloads.swift`, `Sources/IronroadServer/FightStores.swift`, `Sources/IronroadPersistence/SQLiteFightStore.swift`, `Sources/IronroadServer/WebhookRouter.swift`
- Rewrite: `Tests/IronroadCoreTests/FightStateTests.swift`, `Tests/IronroadCoreTests/FightEngineTests.swift`, `Tests/IronroadCoreTests/FightPropertyTests.swift`, `Tests/IronroadCoreTests/PrayerRegistryTests.swift`
- Modify: `Tests/IronroadCoreTests/FightPayloadsTests.swift`, `Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift`, `Tests/IronroadServerTests/FightRouteTests.swift`

**Interfaces:**
- Consumes: `FightHand`, `Card`, `CardID` (Task 2); `CombatRules` v2 (Task 1).
- Produces: `FightPlay` (`.play(CardID)`, `.pray(PrayerID, lit: Bool)`, `.endTurn`, `.run`); `FightEvent` v2 (below); `FightError` v2; `FightLog(input:plays:events:outcome:)`, `.turns`; `FightEngine.run(input:plays:rules:)`; `FightState` with `turn`, `stamina`, `chi`, `block`, `intent: Int?`, `litPrayers`, `enemyStaggered`, `playsThisTurn`, `hand`, `blockValue`, `staggerChancePercent`, `staminaRegen`, `chiDrainPerTurn`, `canLight(_:)`, `apply(_ play:)`; `Prayer.drain`, `PrayerEffect.staminaRegen(bonus:)`, `PrayerRegistry.redemption`; `CombatRules.staggerChancePerDefencePointNumerator/Denominator`, `.maximumStaggerChancePercent`; `FightSubmitRequest.plays`, `FightResultPayload.turns`; `FightStore.submit(fightID:plays:fingerprint:at:for:)`, `FightRejection.invalidPlays`; route `POST /fights/:fightID/plays` with error code `invalid_plays`.

**Why:** the revised spec's *The turn*, *Three bars*, *Block and Catch Breath*, *Prayers* and the Testing entries they add. The server and persistence edits here are the rename the compiler drives; their semantics are Task 4.

- [ ] **Step 1: Rewrite the log types**

Replace `Sources/IronroadCore/FightLog.swift` with:

```swift
import Foundation

/// Everything a fight reads. This type deliberately carries nothing
/// time-shaped, session-shaped or ledger-shaped: spec invariant 22, held by
/// this type's shape. Stamina and Chi arrive inside `character`, projected
/// from levels (invariant 36).
public struct FightInput: Codable, Sendable, Equatable {
    public let character: CombatStatistics
    /// Nil fights with Punch and Kick.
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

/// One thing the player does. A card play or a prayer toggle leaves the turn
/// open; End Turn, Catch Breath (a card that is its own End Turn) and a failed
/// Run resolve the enemy's move.
public enum FightPlay: Codable, Sendable, Equatable {
    case play(CardID)
    case pray(PrayerID, lit: Bool)
    case endTurn
    case run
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
    case turnStarted(turn: Int)
    /// Stamina returned at the start of a turn (never on the first).
    case staminaRegained(amount: Int, stamina: Int)
    /// Emitted at the start of the turn in which the move lands, before the player acts. Never a number.
    case tell(text: String)
    case played(card: CardID, staminaCost: Int, stamina: Int)
    case attacked(
        actor: FightActor, move: String, hit: Bool, damage: Int,
        critical: Bool, effectiveness: TypeChart.Effectiveness?
    )
    case blockRaised(points: Int)
    /// How much of the enemy's hit the raised Block took. Follows the hit.
    case blocked(absorbed: Int)
    /// The enemy will lose its next move.
    case staggered
    /// The enemy lost its move.
    case reeled
    case caughtBreath(restored: Int, stamina: Int)
    case ate(item: ItemID, healed: Int)
    case drank(item: ItemID, effect: PotionEffect, percent: Int, turns: Int)
    case prayerLit(PrayerID)
    case prayerSnuffed(PrayerID)
    case chiDrained(amount: Int, chi: Int)
    /// Chi could not cover the drain: every prayer went out and the pool is spent.
    case prayersFaded
    case redeemed(healed: Int)
    case ranAway(success: Bool, chancePercent: Int)
    case turnEnded(turn: Int)
    case buffExpired(effect: PotionEffect)
    case ended(FightOutcome)
}

public enum FightError: Error, Equatable, Sendable {
    case unknownSpecies(SpeciesID)
    case unknownWeapon(ItemID)
    case unsupportedRules(Int)
    case fightIsOver
    case cardNotInHand(CardID)
    case staminaUnaffordable(CardID)
    case catchBreathNotFirst
    case blockAlreadyRaised
    case prayerLocked(PrayerID)
    case prayerAlreadyLit(PrayerID)
    case prayerNotLit(PrayerID)
    case chiUnaffordable(PrayerID)
    case runLocked
    case playsAfterEnd
    case unfinished
}

/// One finished fight: the inputs, every play, every event, the outcome.
public struct FightLog: Codable, Sendable, Equatable {
    public let input: FightInput
    public let plays: [FightPlay]
    public let events: [FightEvent]
    public let outcome: FightOutcome

    public init(input: FightInput, plays: [FightPlay], events: [FightEvent], outcome: FightOutcome) {
        self.input = input
        self.plays = plays
        self.events = events
        self.outcome = outcome
    }

    public var turns: Int {
        events.reduce(0) { count, event in
            if case .turnStarted = event { count + 1 } else { count }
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

Replace `Sources/IronroadCore/FightEngine.swift` with:

```swift
import Foundation

/// `fight(character, gear, prayers, bag, species, seed, plays) → log`,
/// the spec's pure function. Both the app and the server call this.
public enum FightEngine {
    public static func run(
        input: FightInput,
        plays: [FightPlay],
        rules: CombatRules = .default
    ) throws -> FightLog {
        var state = try FightState(input: input, rules: rules)
        for play in plays {
            guard !state.isOver else { throw FightError.playsAfterEnd }
            try state.apply(play)
        }
        guard let outcome = state.outcome else { throw FightError.unfinished }
        return FightLog(input: input, plays: plays, events: state.events, outcome: outcome)
    }
}
```

- [ ] **Step 2: Rewrite the prayers**

Replace `Sources/IronroadCore/Prayer.swift` with:

```swift
import Foundation

public struct PrayerID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
}

/// What a prayer does while it is lit.
public enum PrayerEffect: Codable, Sendable, Equatable {
    /// Ward, Strength and Eagle Eye: a buff for as long as the prayer is lit.
    case buff(PotionEffect, percent: Int)
    /// Steady: more Stamina back at each turn's start.
    case staminaRegen(bonus: Int)
    /// Restore hit points once when they fall below the rules' threshold, and
    /// the pool empties.
    case redemption
}

/// RuneScape's toggle: lit, it stays lit and drains Chi every turn until it
/// is put out or the pool runs dry.
public struct Prayer: Codable, Sendable, Equatable, Identifiable {
    public let id: PrayerID
    public let name: String
    public let unlockLevel: Int
    /// Chi taken at every End Turn while lit.
    public let drain: Int
    public let effect: PrayerEffect

    public init(id: PrayerID, name: String, unlockLevel: Int, drain: Int, effect: PrayerEffect) {
        self.id = id
        self.name = name
        self.unlockLevel = unlockLevel
        self.drain = drain
        self.effect = effect
    }
}

/// Fight prayers are buffs. Protect Item is not here: it is a perk of the
/// prayer level (`CombatRules.protectItemPrayerLevel`), never lit.
public enum PrayerRegistry {
    public static let redemption: PrayerID = "redemption"

    public static let all: [Prayer] = [
        Prayer(id: "ward", name: "Ward", unlockLevel: 20, drain: 2, effect: .buff(.defence, percent: 30)),
        Prayer(id: "strength", name: "Strength", unlockLevel: 35, drain: 3, effect: .buff(.strength, percent: 25)),
        Prayer(id: "eagle_eye", name: "Eagle Eye", unlockLevel: 50, drain: 2, effect: .buff(.accuracy, percent: 15)),
        Prayer(id: "steady", name: "Steady", unlockLevel: 60, drain: 2, effect: .staminaRegen(bonus: 2)),
        Prayer(id: redemption, name: "Redemption", unlockLevel: 70, drain: 4, effect: .redemption)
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

- [ ] **Step 3: Finish the rules**

In `Sources/IronroadCore/CombatRules.swift` remove `parryReductionBasePercent`, `parryReductionPerDefencePointNumerator`, `parryReductionPerDefencePointDenominator` and `maximumParryReductionPercent` (declarations, parameters, preconditions, assignments), and rename `blockChancePerDefencePointNumerator` → `staggerChancePerDefencePointNumerator`, `blockChancePerDefencePointDenominator` → `staggerChancePerDefencePointDenominator`, `maximumBlockChancePercent` → `maximumStaggerChancePercent` (same defaults `1`, `2`, `50`). The group comment `// Parry.` becomes `// Full block: chance of staggering the enemy.` The remaining precondition on that group is:

```swift
        precondition(staggerChancePerDefencePointDenominator > 0 && maximumStaggerChancePercent <= 100)
```

- [ ] **Step 4: Rewrite the state machine**

Replace `Sources/IronroadCore/FightState.swift` with:

```swift
import Foundation

/// One fight, stepped one play at a time.
///
/// A turn is any number of card plays and prayer toggles, ended by End Turn,
/// by Catch Breath (which is its own End Turn) or by a failed Run. At End
/// Turn every lit prayer drains Chi, then the enemy's one move resolves
/// against Block, then defence and armour, then hit points. The enemy's move
/// for a turn is chosen when the turn begins, before the player acts, and its
/// tell is emitted then; the hit splash is rolled on the enemy's turn and only
/// then. A staggered enemy makes no move: its intent is nil and its
/// resolution is a `.reeled` event.
public struct FightState: Sendable, Equatable {
    public let input: FightInput
    public let species: Species
    public let rules: CombatRules
    /// Punch and Kick, or the worn weapon's two.
    public let attackMoves: [WeaponMove]

    public private(set) var turn = 0
    public private(set) var characterHitPoints: Int
    public private(set) var enemyHitPoints: Int
    public private(set) var stamina: Int
    public private(set) var chi: Int
    /// Block points raised this turn; absorbed by the enemy's hit, gone at turn end.
    public private(set) var block = 0
    /// Index into `species.moves` of the enemy's move this turn; nil while it reels.
    public private(set) var intent: Int?
    public private(set) var litPrayers: [PrayerID] = []
    /// True from the stagger until the enemy's next resolution, which it loses.
    public private(set) var enemyStaggered = false
    /// Card plays so far this turn. Catch Breath must be the first.
    public private(set) var playsThisTurn = 0
    public private(set) var outcome: FightOutcome?
    public private(set) var events: [FightEvent] = []
    public private(set) var plays: [FightPlay] = []
    public private(set) var bag: [ItemStack]

    private struct Buff: Sendable, Equatable {
        let effect: PotionEffect
        let percent: Int
        var turnsLeft: Int
    }
    private var buffs: [Buff] = []
    private var stream: SeededStream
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
        }
        attackMoves = FightHand.attackMoves(weapon: input.weapon, rules: rules)
        self.input = input
        self.species = species
        self.rules = rules
        characterHitPoints = input.character.hitPoints
        enemyHitPoints = species.hitPoints
        stamina = input.character.stamina
        chi = input.character.chi
        bag = input.bag.filter { $0.quantity > 0 }
        stream = SeededStream(seed: input.seed, name: "fight")
        beginTurn()
    }

    public var isOver: Bool { outcome != nil }

    /// The cards the character can play now: `hand(gear, bag) → cards`.
    public var hand: [Card] { FightHand.cards(input: input, bag: bag, rules: rules) }

    public var pendingTell: String? {
        guard let intent else { return nil }
        return species.moves[intent].tell
    }

    public var blockValue: Int {
        FightHand.blockValue(defence: input.character.defence, armourDefence: input.armourDefence, rules: rules)
    }

    /// Chance that a full block staggers the enemy.
    public var staggerChancePercent: Int {
        min(
            rules.maximumStaggerChancePercent,
            input.character.defence * rules.staggerChancePerDefencePointNumerator
                / rules.staggerChancePerDefencePointDenominator
        )
    }

    /// Stamina returned at the start of every turn: the projection's, plus any lit Steady.
    public var staminaRegen: Int {
        litPrayers.reduce(input.character.staminaRegen) { total, id in
            if case .staminaRegen(let bonus)? = PrayerRegistry.prayer(id)?.effect {
                return total + bonus
            }
            return total
        }
    }

    /// What every lit prayer takes together at End Turn.
    public var chiDrainPerTurn: Int {
        litPrayers.reduce(0) { $0 + (PrayerRegistry.prayer($1)?.drain ?? 0) }
    }

    /// A prayer can be lit when it is unlocked, not already lit, and Chi can
    /// cover the total drain with it included.
    public func canLight(_ prayerID: PrayerID) -> Bool {
        guard input.prayersUnlocked.contains(prayerID),
              let prayer = PrayerRegistry.prayer(prayerID),
              !litPrayers.contains(prayerID) else { return false }
        return chi >= chiDrainPerTurn + prayer.drain
    }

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

    /// The summed percent of every active potion buff and lit prayer of one effect.
    public func activeBuffPercent(_ effect: PotionEffect) -> Int {
        let potions = buffs.filter { $0.effect == effect }.reduce(0) { $0 + $1.percent }
        let prayers = litPrayers.reduce(0) { total, id in
            if case .buff(let lit, let percent)? = PrayerRegistry.prayer(id)?.effect, lit == effect {
                return total + percent
            }
            return total
        }
        return potions + prayers
    }

    /// Applies one play. Returns the events this play produced.
    @discardableResult
    public mutating func apply(_ play: FightPlay) throws -> [FightEvent] {
        guard !isOver else { throw FightError.fightIsOver }
        let start = events.count
        switch play {
        case .play(let card):
            try playCard(card)
        case .pray(let prayerID, let lit):
            try setPrayer(prayerID, lit: lit)
        case .endTurn:
            endTurn()
        case .run:
            try run()
        }
        plays.append(play)
        return Array(events[start...])
    }

    // MARK: Cards

    private mutating func playCard(_ cardID: CardID) throws {
        guard let card = hand.first(where: { $0.id == cardID }) else {
            throw FightError.cardNotInHand(cardID)
        }
        if cardID == .catchBreath, playsThisTurn > 0 { throw FightError.catchBreathNotFirst }
        if cardID == .block, block > 0 { throw FightError.blockAlreadyRaised }
        guard stamina >= card.staminaCost else { throw FightError.staminaUnaffordable(cardID) }
        stamina -= card.staminaCost
        playsThisTurn += 1
        events.append(.played(card: cardID, staminaCost: card.staminaCost, stamina: stamina))
        switch cardID {
        case .attack(let index):
            characterAttacks(index)
        case .block:
            block = blockValue
            events.append(.blockRaised(points: block))
        case .catchBreath:
            let restored = min(rules.catchBreathRestore, input.character.stamina - stamina)
            stamina += restored
            events.append(.caughtBreath(restored: restored, stamina: stamina))
            endTurn()
        case .eat(let itemID):
            eat(itemID)
        case .drink(let itemID):
            drink(itemID)
        }
    }

    /// Takes one unit; the card's presence in the hand guarantees the stack.
    private mutating func takeFromBag(_ itemID: ItemID) -> ItemDefinition? {
        guard let index = bag.firstIndex(where: { $0.itemID == itemID }), bag[index].quantity > 0,
              let item = ItemCatalog.item(itemID) else {
            return nil
        }
        let remaining = bag[index].quantity - 1
        if remaining == 0 {
            bag.remove(at: index)
        } else {
            bag[index] = ItemStack(itemID: itemID, quantity: remaining)
        }
        return item
    }

    private mutating func eat(_ itemID: ItemID) {
        guard let item = takeFromBag(itemID) else { return }
        let healed = min(item.heals, input.character.hitPoints - characterHitPoints)
        characterHitPoints += healed
        events.append(.ate(item: itemID, healed: healed))
    }

    private mutating func drink(_ itemID: ItemID) {
        guard let item = takeFromBag(itemID), let effect = item.potion else { return }
        buffs.append(Buff(effect: effect, percent: item.potionPercent, turnsLeft: rules.buffDurationTurns))
        events.append(.drank(item: itemID, effect: effect, percent: item.potionPercent,
                             turns: rules.buffDurationTurns))
    }

    private mutating func characterAttacks(_ index: Int) {
        let move = attackMoves[index]
        let effectiveness = TypeChart.effectiveness(
            of: move.type, weakness: species.weakness, resistances: Set(species.resistances)
        )
        let result = resolve(
            power: move.power,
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
            actor: .character, move: move.name, hit: result.hit,
            damage: result.damage, critical: result.critical,
            effectiveness: result.hit ? effectiveness : nil
        ))
        enemyHitPoints = max(0, enemyHitPoints - result.damage)
        if enemyHitPoints == 0 {
            let drops = DropRoll.roll(table: species.drops, stream: &stream)
            end(.won(drops: drops))
            return
        }
        if result.hit, move.staggerPercent > 0, !enemyStaggered, stream.passes(percent: move.staggerPercent) {
            enemyStaggered = true
            events.append(.staggered)
        }
    }

    // MARK: Prayers

    private mutating func setPrayer(_ prayerID: PrayerID, lit: Bool) throws {
        guard input.prayersUnlocked.contains(prayerID), let prayer = PrayerRegistry.prayer(prayerID) else {
            throw FightError.prayerLocked(prayerID)
        }
        if lit {
            guard !litPrayers.contains(prayerID) else { throw FightError.prayerAlreadyLit(prayerID) }
            guard chi >= chiDrainPerTurn + prayer.drain else { throw FightError.chiUnaffordable(prayerID) }
            litPrayers.append(prayerID)
            events.append(.prayerLit(prayerID))
        } else {
            guard let index = litPrayers.firstIndex(of: prayerID) else { throw FightError.prayerNotLit(prayerID) }
            litPrayers.remove(at: index)
            events.append(.prayerSnuffed(prayerID))
        }
    }

    private mutating func drainChi() {
        let total = chiDrainPerTurn
        guard total > 0 else { return }
        if chi >= total {
            chi -= total
            events.append(.chiDrained(amount: total, chi: chi))
        } else {
            chi = 0
            litPrayers = []
            events.append(.prayersFaded)
        }
    }

    // MARK: Turns

    private mutating func run() throws {
        guard !runLocked else { throw FightError.runLocked }
        let chance = escapeChancePercent
        let success = stream.passes(percent: chance)
        events.append(.ranAway(success: success, chancePercent: chance))
        if success {
            end(.fled)
        } else {
            endTurn()
        }
    }

    private mutating func endTurn() {
        events.append(.turnEnded(turn: turn))
        drainChi()
        if outcome == nil { enemyActs() }
        block = 0
        if outcome == nil { tickBuffs() }
        if outcome == nil { beginTurn() }
    }

    private mutating func tickBuffs() {
        var remaining: [Buff] = []
        for var buff in buffs {
            buff.turnsLeft -= 1
            if buff.turnsLeft > 0 {
                remaining.append(buff)
            } else {
                events.append(.buffExpired(effect: buff.effect))
            }
        }
        buffs = remaining
    }

    private mutating func beginTurn() {
        turn += 1
        playsThisTurn = 0
        events.append(.turnStarted(turn: turn))
        if turn > 1 {
            let regained = min(staminaRegen, input.character.stamina - stamina)
            stamina += regained
            events.append(.staminaRegained(amount: regained, stamina: stamina))
        }
        if enemyStaggered {
            intent = nil
            return
        }
        let chosen = chooseIntent()
        intent = chosen
        if let tell = species.moves[chosen].tell {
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
            if turn % rounds == 0 { return heaviest }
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

    // MARK: The enemy's turn

    private mutating func enemyActs() {
        if enemyStaggered {
            enemyStaggered = false
            events.append(.reeled)
            return
        }
        guard let intent else { return }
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
        var absorbed = 0
        if result.hit, block > 0 {
            absorbed = min(block, damage)
            damage -= absorbed
        }
        events.append(.attacked(
            actor: .enemy, move: move.name, hit: result.hit, damage: damage,
            critical: result.critical, effectiveness: nil
        ))
        if absorbed > 0 {
            events.append(.blocked(absorbed: absorbed))
            if damage == 0, stream.passes(percent: staggerChancePercent) {
                enemyStaggered = true
                events.append(.staggered)
            }
        }
        characterHitPoints = max(0, characterHitPoints - damage)
        if characterHitPoints == 0 {
            end(.knockedOut)
            return
        }
        let maximum = input.character.hitPoints
        if litPrayers.contains(PrayerRegistry.redemption),
           characterHitPoints * 100 < maximum * rules.redemptionThresholdPercent {
            let healed = min(maximum * rules.redemptionHealPercent / 100, maximum - characterHitPoints)
            characterHitPoints += healed
            chi = 0
            litPrayers = []
            events.append(.redeemed(healed: healed))
            events.append(.prayersFaded)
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

- [ ] **Step 5: The wire and the server, driven by the compiler**

In `Sources/IronroadCore/FightPayloads.swift`: `FightSubmitRequest` gets `plays: [FightPlay]` in place of `choices` (property, init parameter and assignment); `FightResultPayload` gets `turns: Int` in place of `rounds` (property, init parameter, assignment; the doc comment on `kept` is unchanged).

In `Sources/IronroadServer/FightStores.swift`: `FightRejection.invalidChoices` becomes `.invalidPlays`; `FightStore.submit`'s parameter `choices: [FightChoice]` becomes `plays: [FightPlay]`.

In `Sources/IronroadPersistence/SQLiteFightStore.swift`, in `submit`: the parameter becomes `plays: [FightPlay]`; `FightEngine.run(input: input, choices: choices, rules: storedRules)` becomes `FightEngine.run(input: input, plays: plays, rules: storedRules)`; the two `.rejected(.invalidChoices)` become `.rejected(.invalidPlays)`; the `protectItem` block becomes

```swift
                // Protect Item is a perk of the prayer level, never lit in a fight.
                let protectItem = input.character.prayer >= storedRules.protectItemPrayerLevel
```

the `UPDATE fight` writes `APIJSONCoding.encode(plays)` into `choices_json` with the comment `// The column keeps its v11 name; it holds the plays.` above the statement; and `rounds: log.rounds` becomes `turns: log.turns`.

In `Sources/IronroadServer/WebhookRouter.swift`: the submit route becomes `router.post("/fights/:fightID/plays")`; the decode call becomes `decodeFightJSON(FightSubmitRequest.self, from: data, keys: ["plays", "fingerprint"])` and its comment reads `// Not decodeExactJSON: its duplicate-key scan is document-wide, and a play list repeats "play" many times by design.`; the store call passes `plays: submit.plays`; `case .rejected(.invalidChoices)` becomes `case .rejected(.invalidPlays)` returning `apiError(.badRequest, code: "invalid_plays", message: "The plays do not play out to an ending.")`.

- [ ] **Step 6: Rewrite the state tests**

Replace `Tests/IronroadCoreTests/FightStateTests.swift` with:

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

    /// Attacks with one move while Stamina allows, ends the turn otherwise.
    static func attackUntilOver(_ state: inout FightState, move: Int = 0, limit: Int = 2_000) throws {
        var guardCount = 0
        while !state.isOver {
            if state.stamina >= state.attackMoves[move].staminaCost {
                try state.apply(.play(.attack(move)))
            } else {
                try state.apply(.endTurn)
            }
            guardCount += 1
            try #require(guardCount < limit, "the fight did not end")
        }
    }

    static func enemyAttacks(_ events: [FightEvent]) -> [(hit: Bool, damage: Int)] {
        events.compactMap { event in
            if case .attacked(actor: .enemy, _, hit: let hit, damage: let damage, _, _) = event {
                return (hit, damage)
            }
            return nil
        }
    }

    @Test("A fight opens on turn one, full in every bar, with the enemy's intent chosen")
    func opens() throws {
        let state = try FightState(input: Self.input(level: 30, species: "moor_bandit"))
        #expect(state.turn == 1)
        #expect(state.events.first == .turnStarted(turn: 1))
        #expect(!state.events.contains { if case .staminaRegained = $0 { true } else { false } })
        #expect(state.characterHitPoints == state.input.character.hitPoints)
        #expect(state.stamina == state.input.character.stamina)
        #expect(state.chi == state.input.character.chi)
        #expect(state.block == 0)
        #expect(state.enemyHitPoints == SpeciesRegistry.species("moor_bandit")!.hitPoints)
        #expect(state.intent.map { (0..<2).contains($0) } == true)
        #expect(state.hand.map(\.id) == [.attack(0), .attack(1), .block, .catchBreath])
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

    @Test("A fight ends in a win or a knock-out and refuses further plays")
    func ends() throws {
        var state = try FightState(input: Self.input(level: 20, species: "moor_bandit", seed: 3))
        try Self.attackUntilOver(&state)
        switch state.outcome {
        case .won: #expect(state.events.last == .ended(state.outcome!))
        case .knockedOut: #expect(state.characterHitPoints == 0)
        default: Issue.record("unexpected outcome \(String(describing: state.outcome))")
        }
        #expect(throws: FightError.fightIsOver) { try state.apply(.endTurn) }
    }

    @Test("Cards cost Stamina, an unaffordable card is refused and not recorded, and regeneration refills at the turn's start")
    func stamina() throws {
        // The Anvil has 120 hit points, so one turn of punches cannot end the fight.
        var state = try FightState(input: Self.input(level: 30, species: "anvil", seed: 4))
        let rules = CombatRules.default
        let maximum = state.input.character.stamina
        var spent = 0
        while state.stamina >= rules.punchStaminaCost, !state.isOver {
            let before = state.stamina
            let events = try state.apply(.play(.attack(0)))
            spent += 1
            #expect(events.first == .played(card: .attack(0), staminaCost: rules.punchStaminaCost, stamina: before - rules.punchStaminaCost))
        }
        try #require(!state.isOver, "a level-30 character should not end an Anvil fight in one turn's punches")
        #expect(spent == maximum / rules.punchStaminaCost)
        #expect(throws: FightError.staminaUnaffordable(.attack(0))) { try state.apply(.play(.attack(0))) }
        #expect(state.plays.count == spent, "a refused play is not recorded")
        let events = try state.apply(.endTurn)
        #expect(events.first == .turnEnded(turn: 1))
        let regained = events.compactMap { event -> Int? in
            if case .staminaRegained(let amount, let stamina) = event {
                #expect(stamina <= maximum)
                return amount
            }
            return nil
        }
        if !state.isOver {
            #expect(regained == [min(state.staminaRegen, maximum)])
            #expect(state.turn == 2 && state.playsThisTurn == 0)
        }
    }

    @Test("Several plays a turn: the enemy swings once per End Turn, never per card")
    func onePlayerTurnOneEnemySwing() throws {
        var state = try FightState(input: Self.input(level: 40, species: "moor_bandit", seed: 9))
        var turnEvents: [FightEvent] = []
        while state.stamina >= state.attackMoves[0].staminaCost, !state.isOver {
            turnEvents += try state.apply(.play(.attack(0)))
        }
        #expect(Self.enemyAttacks(turnEvents).isEmpty, "the enemy acted before End Turn")
        if !state.isOver {
            let ending = try state.apply(.endTurn)
            #expect(Self.enemyAttacks(ending).count + ending.filter { $0 == .reeled }.count == 1)
        }
    }

    @Test("Block absorbs the enemy's next hit, can only be raised once a turn, and a full block can stagger")
    func block() throws {
        let state = try FightState(input: Self.input(level: 40, species: "moor_bandit"))
        let rules = CombatRules.default
        #expect(state.blockValue == FightHand.blockValue(defence: 40, armourDefence: 0, rules: rules))
        #expect(state.staggerChancePercent == min(rules.maximumStaggerChancePercent, 40 / 2))

        var staggered = false
        var seed: UInt64 = 1
        while !staggered && seed < 300 {
            var trial = try FightState(input: Self.input(level: 99, species: "moor_bandit", seed: seed))
            let raised = try trial.apply(.play(.block))
            #expect(raised.contains(.blockRaised(points: trial.blockValue)))
            #expect(throws: FightError.blockAlreadyRaised) { try trial.apply(.play(.block)) }
            let events = try trial.apply(.endTurn)
            for (index, event) in events.enumerated() {
                if case .attacked(actor: .enemy, _, hit: true, damage: let damage, _, _) = event {
                    let next = index + 1 < events.count ? events[index + 1] : nil
                    if case .blocked(let absorbed)? = next {
                        #expect(absorbed > 0 && absorbed <= trial.blockValue)
                        #expect(damage >= 0)
                    } else {
                        #expect(damage >= 1, "an unblocked hit dealt \(damage)")
                    }
                }
            }
            #expect(trial.block == 0, "Block is gone at the turn's end")
            if events.contains(.staggered) {
                staggered = true
                #expect(trial.enemyStaggered && trial.intent == nil && trial.pendingTell == nil)
                let reeling = try trial.apply(.endTurn)
                #expect(reeling.contains(.reeled))
                #expect(Self.enemyAttacks(reeling).isEmpty)
                #expect(!trial.enemyStaggered)
            }
            seed += 1
        }
        #expect(staggered, "a level-99 character never full-blocked and staggered in 300 seeds")
    }

    @Test("Kick can stagger, and the staggered enemy loses the move it was winding up")
    func kick() throws {
        var staggered = false
        var seed: UInt64 = 1
        while !staggered && seed < 300 {
            var trial = try FightState(input: Self.input(level: 99, species: "iron_golem", seed: seed))
            let events = try trial.apply(.play(.attack(1)))
            if events.contains(.staggered) {
                staggered = true
                #expect(trial.enemyStaggered)
                let ending = try trial.apply(.endTurn)
                #expect(ending.contains(.reeled))
                #expect(Self.enemyAttacks(ending).isEmpty)
                if !trial.isOver {
                    #expect(trial.intent != nil, "the turn after the lost move is chosen normally")
                }
            }
            seed += 1
        }
        #expect(staggered, "Kick never staggered in 300 seeds")
    }

    @Test("Catch Breath must be the first play of a turn, restores Stamina and ends the turn")
    func catchBreath() throws {
        // Against the Anvil so that spending every punch cannot end the fight.
        var state = try FightState(input: Self.input(level: 30, species: "anvil", seed: 4))
        let rules = CombatRules.default
        try state.apply(.play(.attack(0)))
        #expect(throws: FightError.catchBreathNotFirst) { try state.apply(.play(.catchBreath)) }
        try state.apply(.endTurn)
        try #require(!state.isOver)
        // Spend down so there is room to restore.
        while state.stamina >= rules.punchStaminaCost, !state.isOver {
            try state.apply(.play(.attack(0)))
        }
        try state.apply(.endTurn)
        try #require(!state.isOver)
        let before = state.stamina
        let events = try state.apply(.play(.catchBreath))
        #expect(events.contains { if case .caughtBreath = $0 { true } else { false } })
        #expect(events.contains { if case .turnEnded = $0 { true } else { false } }, "Catch Breath ends the turn")
        let restored = events.compactMap { event -> Int? in
            if case .caughtBreath(let restored, _) = event { return restored }
            return nil
        }
        #expect(restored == [min(rules.catchBreathRestore, state.input.character.stamina - before)])
        // In every log, a Catch Breath is both the first and the last play of its turn.
        var playsInTurn = 0
        for play in state.plays {
            switch play {
            case .play(.catchBreath):
                #expect(playsInTurn == 0)
                playsInTurn = 0
            case .endTurn, .run:
                playsInTurn = 0
            case .play:
                playsInTurn += 1
            case .pray:
                break
            }
        }
    }

    @Test("Food heals up to the maximum, costs Stamina, and the card goes when the stack does")
    func eat() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4, bag: [ItemStack(itemID: "stew", quantity: 1)]
        ))
        let rules = CombatRules.default
        while state.characterHitPoints == state.input.character.hitPoints, !state.isOver {
            try state.apply(.endTurn)
        }
        try #require(!state.isOver)
        #expect(state.hand.contains { $0.id == .eat("stew") })
        let events = try state.apply(.play(.eat("stew")))
        #expect(events.first == .played(card: .eat("stew"), staminaCost: rules.consumableStaminaCost,
                                        stamina: state.stamina))
        guard case .ate(item: "stew", healed: let healed)? = events.dropFirst().first else {
            Issue.record("expected an ate event"); return
        }
        #expect(healed > 0 && healed <= 30)
        #expect(state.bag.isEmpty)
        #expect(!state.hand.contains { $0.id == .eat("stew") })
        #expect(throws: FightError.cardNotInHand(.eat("stew"))) { try state.apply(.play(.eat("stew"))) }
        #expect(throws: FightError.cardNotInHand(.eat("pie"))) { try state.apply(.play(.eat("pie"))) }
    }

    @Test("A potion buffs for the rules' duration and then expires")
    func drink() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4,
            bag: [ItemStack(itemID: "strength_draught", quantity: 1)]
        ))
        let turns = CombatRules.default.buffDurationTurns
        let events = try state.apply(.play(.drink("strength_draught")))
        #expect(events.contains(.drank(item: "strength_draught", effect: .strength, percent: 20, turns: turns)))
        #expect(state.activeBuffPercent(.strength) == 20)
        #expect(state.bag.isEmpty)
        var expiredAfterTurns: Int?
        for ended in 1...turns where !state.isOver {
            if try state.apply(.endTurn).contains(.buffExpired(effect: .strength)) {
                expiredAfterTurns = ended
                break
            }
        }
        #expect(expiredAfterTurns == turns)
        #expect(state.activeBuffPercent(.strength) == 0)
    }

    @Test("A lit prayer drains Chi at every End Turn, cannot light beyond the pool, and every prayer goes out when Chi runs dry")
    func prayers() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4, prayers: ["ward", "strength"]
        ))
        let ward = PrayerRegistry.prayer("ward")!
        let pool = state.chi
        #expect(throws: FightError.prayerLocked("eagle_eye")) { try state.apply(.pray("eagle_eye", lit: true)) }
        #expect(throws: FightError.prayerNotLit("ward")) { try state.apply(.pray("ward", lit: false)) }
        #expect(state.canLight("ward"))
        #expect(try state.apply(.pray("ward", lit: true)) == [.prayerLit("ward")])
        #expect(throws: FightError.prayerAlreadyLit("ward")) { try state.apply(.pray("ward", lit: true)) }
        #expect(state.activeBuffPercent(.defence) == 30)
        #expect(state.chi == pool, "lighting is free; the drain comes at End Turn")
        let ending = try state.apply(.endTurn)
        #expect(ending.contains(.chiDrained(amount: ward.drain, chi: pool - ward.drain)))
        #expect(state.chi == pool - ward.drain)
        #expect(try state.apply(.pray("ward", lit: false)) == [.prayerSnuffed("ward")])
        #expect(state.activeBuffPercent(.defence) == 0)
        #expect(try state.apply(.endTurn).contains { if case .chiDrained = $0 { true } else { false } } == false)

        // Light both and end turns until the pool cannot cover the drain.
        try state.apply(.pray("ward", lit: true))
        try state.apply(.pray("strength", lit: true))
        var faded = false
        var previous = state.chi
        while !faded && !state.isOver {
            let events = try state.apply(.endTurn)
            #expect(state.chi <= previous, "Chi never rises during a fight")
            previous = state.chi
            if events.contains(.prayersFaded) {
                faded = true
                #expect(state.chi == 0 && state.litPrayers.isEmpty)
                #expect(!state.canLight("ward"))
                #expect(throws: FightError.chiUnaffordable("ward")) { try state.apply(.pray("ward", lit: true)) }
            }
        }
        #expect(faded || state.isOver)
    }

    @Test("Steady raises the Stamina regeneration while lit")
    func steady() throws {
        var state = try FightState(input: Self.input(
            level: 60, species: "moor_bandit", seed: 4, prayers: ["steady"]
        ))
        let base = state.staminaRegen
        try state.apply(.pray("steady", lit: true))
        #expect(state.staminaRegen == base + 2)
        try state.apply(.pray("steady", lit: false))
        #expect(state.staminaRegen == base)
    }

    @Test("Redemption, lit, heals once when hit points fall below the threshold and spends the pool")
    func redemption() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 6, prayers: ["redemption"]
        ))
        try state.apply(.pray("redemption", lit: true))
        var healed: [Int] = []
        while !state.isOver && healed.isEmpty {
            for event in try state.apply(.endTurn) {
                if case .redeemed(let amount) = event { healed.append(amount) }
            }
        }
        let rules = CombatRules.default
        let maximum = state.input.character.hitPoints
        #expect(healed.count == 1, "redeemed \(healed)")
        #expect((healed.first ?? 0) > 0)
        #expect((healed.first ?? 0) <= maximum * rules.redemptionHealPercent / 100)
        #expect(state.chi == 0 && state.litPrayers.isEmpty)
        while !state.isOver {
            let events = try state.apply(.endTurn)
            #expect(!events.contains { if case .redeemed = $0 { true } else { false } })
        }
        #expect(state.outcome == .knockedOut)
    }

    @Test("Run is locked below the threshold, rolls above it, and a failed Run ends the turn")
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
                #expect(events.contains { if case .turnEnded = $0 { true } else { false } })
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

    @Test("A cycling species alternates its moves, so its tell lands on even turns")
    func cyclePattern() throws {
        var state = try FightState(input: Self.input(level: 60, species: "bog_zombie", seed: 11))
        func tellTurns(_ events: [FightEvent]) -> [Int] {
            var current = 0
            var turns: [Int] = []
            for event in events {
                if case .turnStarted(let turn) = event { current = turn }
                if case .tell = event { turns.append(current) }
            }
            return turns
        }
        #expect(tellTurns(state.events).isEmpty)   // turn 1 is the first move, which has no tell
        try state.apply(.endTurn)
        #expect(tellTurns(state.events) == [2])
    }

    @Test("A boss winds up on every third turn and the tell precedes the heavy move")
    func heaviestEvery() throws {
        var state = try FightState(input: Self.input(level: 60, species: "anvil", seed: 2))
        // End turns without attacking or blocking, so nothing staggers the Anvil
        // and swallows the very Hammerfall this test is counting.
        while state.turn < 7 && !state.isOver {
            try state.apply(.endTurn)
        }
        var current = 0
        var tellTurns: [Int] = []
        var heavyTurns: [Int] = []
        for event in state.events {
            switch event {
            case .turnStarted(let turn): current = turn
            case .tell: tellTurns.append(current)
            case .attacked(actor: .enemy, move: "Hammerfall", _, _, _, _): heavyTurns.append(current)
            default: break
            }
        }
        #expect(tellTurns.filter { $0 <= 6 } == [3, 6])
        #expect(heavyTurns.filter { $0 <= 6 } == [3, 6])
    }

    @Test("Strength, accuracy and defence buffs move the resolved numbers")
    func buffsChangeOutcomes() throws {
        func fight(seed: UInt64, first: FightPlay) throws -> FightState {
            var state = try FightState(input: Self.input(
                level: 30, weapon: "iron_maul", species: "iron_golem", seed: seed,
                bag: [
                    ItemStack(itemID: "bread", quantity: 1),
                    ItemStack(itemID: "strength_draught", quantity: 1),
                    ItemStack(itemID: "hawkeye_tonic", quantity: 1),
                    ItemStack(itemID: "stoneskin_draught", quantity: 1)
                ]
            ))
            try state.apply(first)
            if !state.isOver { try state.apply(.play(.attack(0))) }
            if !state.isOver { try state.apply(.endTurn) }
            return state
        }
        func characterAttack(_ state: FightState) -> (hit: Bool, damage: Int)? {
            for event in state.events {
                if case .attacked(actor: .character, _, hit: let hit, damage: let damage, _, _) = event {
                    return (hit, damage)
                }
            }
            return nil
        }
        func enemyHit(_ state: FightState) -> Int? {
            Self.enemyAttacks(state.events).first { $0.hit }?.damage
        }
        var strengthStrictly = 0
        var accuracyStrictly = 0
        var defenceStrictly = 0
        for seed in UInt64(1)...60 {
            // Eating bread at full hit points is the control: same cost, no draw.
            let control = try fight(seed: seed, first: .play(.eat("bread")))
            let strength = try fight(seed: seed, first: .play(.drink("strength_draught")))
            let accuracy = try fight(seed: seed, first: .play(.drink("hawkeye_tonic")))
            let defence = try fight(seed: seed, first: .play(.drink("stoneskin_draught")))
            if let c = characterAttack(control), let s = characterAttack(strength), c.hit, s.hit {
                #expect(s.damage >= c.damage, "seed \(seed): strength lowered damage")
                if s.damage > c.damage { strengthStrictly += 1 }
            }
            if let c = characterAttack(control), let a = characterAttack(accuracy) {
                #expect(!(c.hit && !a.hit), "seed \(seed): the buffed attack missed where the control hit")
                if a.hit && !c.hit { accuracyStrictly += 1 }
            }
            if let c = enemyHit(control), let d = enemyHit(defence) {
                #expect(d <= c, "seed \(seed): the ward raised incoming damage")
                if d < c { defenceStrictly += 1 }
            }
        }
        #expect(strengthStrictly > 0, "strength never moved damage in 60 seeds")
        #expect(accuracyStrictly > 0, "accuracy never turned a miss into a hit in 60 seeds")
        #expect(defenceStrictly > 0, "defence never lowered a hit in 60 seeds")
    }
}
```

- [ ] **Step 7: Rewrite the engine and prayer-registry tests**

Replace `Tests/IronroadCoreTests/FightEngineTests.swift` with:

```swift
import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight engine")
struct FightEngineTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    /// Naked against the Anvil: a turn of punches takes a fraction of its 120
    /// hit points, so the golden fight spans several turns and several
    /// End Turns, which is what pins the draw order.
    static let goldenInput = FightInput(
        character: CombatStatistics.project(levelsBySkill: uniform(30)),
        weapon: nil, armourDefence: 21, prayersUnlocked: ["ward"],
        bag: [ItemStack(itemID: "stew", quantity: 2)], speciesID: "anvil",
        seed: 42, rulesVersion: CombatRules.default.schemaVersion
    )

    /// Recorded from the first passing run and re-recorded only by a
    /// deliberate rules or content change that says so in its commit
    /// message. Moved on 2026-09-04 by the hand, the turn and v2's events.
    static let goldenFingerprint = "0000000000000000"

    /// Attacks with the first move while Stamina allows, ends the turn otherwise.
    static func attackOnly(_ input: FightInput) throws -> [FightPlay] {
        var state = try FightState(input: input)
        while !state.isOver {
            if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
            try #require(state.turn < 500)
        }
        return state.plays
    }

    @Test("Folding the plays reproduces the stepped events")
    func foldMatchesStep() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, plays: plays)
        var stepped = try FightState(input: Self.goldenInput)
        for play in plays { try stepped.apply(play) }
        #expect(log.events == stepped.events)
        #expect(log.outcome == stepped.outcome)
        #expect(log.turns == stepped.turn)
    }

    @Test("A play after the end and an unfinished list are both refused")
    func boundaries() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        #expect(throws: FightError.playsAfterEnd) {
            try FightEngine.run(input: Self.goldenInput, plays: plays + [.endTurn])
        }
        #expect(throws: FightError.unfinished) {
            try FightEngine.run(input: Self.goldenInput, plays: Array(plays.dropLast()))
        }
    }

    @Test("The fingerprint is a function of the log and changes with the seed")
    func fingerprint() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        let first = try FightEngine.run(input: Self.goldenInput, plays: plays).fingerprint()
        let second = try FightEngine.run(input: Self.goldenInput, plays: plays).fingerprint()
        #expect(first == second)
        #expect(first.count == 16)
        #expect(first.allSatisfy { $0.isHexDigit && !$0.isUppercase })

        let otherInput = FightInput(
            character: Self.goldenInput.character, weapon: Self.goldenInput.weapon,
            armourDefence: Self.goldenInput.armourDefence, prayersUnlocked: Self.goldenInput.prayersUnlocked,
            bag: Self.goldenInput.bag, speciesID: Self.goldenInput.speciesID, seed: 43,
            rulesVersion: CombatRules.default.schemaVersion
        )
        let otherPlays = try Self.attackOnly(otherInput)
        #expect(try FightEngine.run(input: otherInput, plays: otherPlays).fingerprint() != first)
    }

    @Test("The golden fight reproduces its recorded fingerprint")
    func golden() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, plays: plays)
        #expect(try log.fingerprint() == Self.goldenFingerprint)
        #expect(log.turns > 1, "the golden fight must run long enough to exercise the draw order")
        #expect(plays.contains(.endTurn), "the golden fight must span more than one turn's Stamina")
    }

    @Test("The log round-trips through the API coding")
    func codable() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, plays: plays)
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

Replace `Tests/IronroadCoreTests/PrayerRegistryTests.swift` with:

```swift
import Testing

@testable import IronroadCore

@Suite("Prayer registry")
struct PrayerRegistryTests {

    @Test("Prayers unlock one at a time at distinct levels, each with a drain, and none is Protect Item")
    func shape() {
        let all = PrayerRegistry.all
        #expect(all.count == 5)
        #expect(all.map(\.unlockLevel) == all.map(\.unlockLevel).sorted())
        #expect(Set(all.map(\.unlockLevel)).count == all.count)
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(all.allSatisfy { $0.drain > 0 })
        #expect(!all.contains { $0.id == "protect_item" })
        #expect(all.contains { $0.id == PrayerRegistry.redemption && $0.effect == .redemption })
        #expect(all.contains { if case .staminaRegen(let bonus) = $0.effect { bonus > 0 } else { false } })
    }

    @Test("Lookup by id and by level")
    func lookup() {
        #expect(PrayerRegistry.prayer("ward")?.name == "Ward")
        #expect(PrayerRegistry.prayer("nobody") == nil)
        #expect(PrayerRegistry.unlocked(atLevel: 1).isEmpty)
        #expect(PrayerRegistry.unlocked(atLevel: 35).map(\.id) == ["ward", "strength"])
        #expect(PrayerRegistry.unlocked(atLevel: 99).count == PrayerRegistry.all.count)
    }

    @Test("The Protect Item level is a rule, above the first prayer and within the level curve")
    func protectItemLevel() {
        let rules = CombatRules.default
        #expect(rules.protectItemPrayerLevel > PrayerRegistry.all[0].unlockLevel)
        #expect(rules.protectItemPrayerLevel <= LevelCurve.maximumLevel)
    }
}
```

- [ ] **Step 8: Rewrite the property tests**

Replace `Tests/IronroadCoreTests/FightPropertyTests.swift` with:

```swift
import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight properties")
struct FightPropertyTests {

    static let seeds: [UInt64] = Array(1...11)
    static let majority = 6
    /// How many naked levels play may buy. Play matters; it cannot stand in for the body.
    static let maximumPlayGapLevels = 20

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    /// The affordable attack with the best power times effectiveness per point of Stamina.
    static func bestAffordableMove(_ state: FightState) -> Int? {
        var best: Int?
        var bestScore = -1
        for (index, move) in state.attackMoves.enumerated() where state.stamina >= move.staminaCost {
            let effectiveness = TypeChart.effectiveness(
                of: move.type, weakness: state.species.weakness, resistances: Set(state.species.resistances)
            )
            let score = move.power * TypeChart.multiplierPercent(effectiveness, rules: state.rules)
                / max(1, move.staminaCost)
            if score > bestScore { best = index; bestScore = score }
        }
        return best
    }

    enum Policy {
        /// Attack with the best affordable move; End Turn when none is affordable.
        case attackOnly
        /// Block a telegraphed move first, attack with the best affordable move,
        /// Catch Breath when nothing is affordable and no blow is coming.
        case competent
        /// A uniform draw among the affordable attacks and Block; End Turn when
        /// nothing is affordable.
        case random
    }

    static func nextPlay(_ state: FightState, policy: Policy, chooser: inout SeededStream) -> FightPlay {
        let rules = state.rules
        switch policy {
        case .attackOnly:
            if let move = bestAffordableMove(state) { return .play(.attack(move)) }
            return .endTurn
        case .competent:
            if state.pendingTell != nil, state.block == 0, state.stamina >= rules.blockStaminaCost {
                return .play(.block)
            }
            if let move = bestAffordableMove(state) { return .play(.attack(move)) }
            if state.playsThisTurn == 0, state.pendingTell == nil { return .play(.catchBreath) }
            return .endTurn
        case .random:
            var legal: [FightPlay] = state.attackMoves.indices
                .filter { state.stamina >= state.attackMoves[$0].staminaCost }
                .map { .play(.attack($0)) }
            if state.block == 0, state.stamina >= rules.blockStaminaCost { legal.append(.play(.block)) }
            guard !legal.isEmpty else { return .endTurn }
            return legal[chooser.draw(0, legal.count - 1)]
        }
    }

    static func wins(species: Species, level: Int, geared: Bool, policy: Policy) throws -> Int {
        let levels = uniform(level)
        let loadout = geared
            ? Loadout.best(levelsBySkill: levels, against: species)
            : Loadout(weapon: nil, worn: [:])
        var wins = 0
        for seed in seeds {
            let input = FightInput(
                character: CombatStatistics.project(levelsBySkill: levels),
                weapon: loadout.weapon, armourDefence: loadout.armourDefence,
                prayersUnlocked: [], bag: [], speciesID: species.id, seed: seed,
                rulesVersion: CombatRules.default.schemaVersion
            )
            var state = try FightState(input: input)
            var chooser = SeededStream(seed: seed, name: "policy")
            while !state.isOver {
                try state.apply(nextPlay(state, policy: policy, chooser: &chooser))
                try #require(state.turn < 1_000, "\(species.id.rawValue) at level \(level) never ended")
            }
            if case .won = state.outcome { wins += 1 }
        }
        return wins
    }

    static func firstWinningLevel(species: Species, geared: Bool, policy: Policy = .attackOnly) throws -> Int? {
        for level in LevelCurve.minimumLevel...LevelCurve.maximumLevel
        where try wins(species: species, level: level, geared: geared, policy: policy) >= majority {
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

    @Test("Play matters and cannot stand in for the body", arguments: SpeciesRegistry.all)
    func playGap(species: Species) throws {
        let competent = try #require(
            try Self.firstWinningLevel(species: species, geared: false, policy: .competent),
            "\(species.id.rawValue): competent play never wins"
        )
        let random = try #require(
            try Self.firstWinningLevel(species: species, geared: false, policy: .random),
            "\(species.id.rawValue): random play never wins"
        )
        #expect(competent <= random, "\(species.id.rawValue): competent \(competent), random \(random)")
        #expect(random - competent <= Self.maximumPlayGapLevels,
                "\(species.id.rawValue): play bought \(random - competent) levels")
        #expect(try Self.wins(species: species, level: random, geared: false, policy: .competent)
            >= Self.wins(species: species, level: random, geared: false, policy: .random))
    }

    @Test("The engine's inputs carry no date, session or Energy, and Stamina and Chi are levels' numbers")
    func restDayPlayer() {
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill: Self.uniform(1)),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 1, rulesVersion: CombatRules.default.schemaVersion
        )
        for child in Mirror(reflecting: input).children {
            #expect(!(child.value is Date), "\(child.label ?? "")")
            #expect(child.label?.lowercased().contains("energy") != true, "\(child.label ?? "")")
            #expect(child.label?.lowercased().contains("session") != true, "\(child.label ?? "")")
        }
        var labels: Set<String> = []
        for child in Mirror(reflecting: input.character).children {
            #expect(child.value is Int, "\(child.label ?? "")")
            if let label = child.label { labels.insert(label) }
        }
        #expect(labels.isSuperset(of: ["stamina", "staminaRegen", "chi"]))
    }

    @Test("No species drops anything ledger-side or unknown", arguments: SpeciesRegistry.all)
    func routeDisjointness(species: Species) throws {
        for entry in species.drops.entries {
            let item = try #require(ItemCatalog.item(entry.itemID), "\(entry.itemID.rawValue)")
            #expect(!item.ledgerSide, "\(species.id.rawValue) drops \(item.id.rawValue)")
        }
    }

    @Test("The best loadout only wears what the level allows and prefers the weakness")
    func loadoutRespectsRequirements() {
        let anvil = SpeciesRegistry.species("anvil")!
        let low = Loadout.best(levelsBySkill: Self.uniform(1), against: anvil)
        #expect(low.weapon == "ironbound_barbell")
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

- [ ] **Step 9: The remaining test edits, mechanical**

`Tests/IronroadCoreTests/FightPayloadsTests.swift`: line 84 becomes

```swift
        let submit = FightSubmitRequest(
            plays: [.play(.attack(1)), .play(.block), .pray("ward", lit: true), .play(.eat("stew")), .endTurn, .run],
            fingerprint: "00"
        )
```

and line 89's `rounds: 4` becomes `turns: 4`.

`Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift`: replace the `play(_:)` helper with

```swift
    /// Plays the ticket attack-only through the real engine and returns the
    /// plays and the log, exactly as a phone would.
    static func play(_ ticket: FightTicket) throws -> (plays: [FightPlay], log: FightLog) {
        var state = try FightState(input: ticket.input)
        while !state.isOver {
            if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
            try #require(state.turn < 1_000)
        }
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        return (state.plays, log)
    }
```

then, throughout the file, `choices: played.choices` → `plays: played.plays`, `choices: firstPlay.choices` → `plays: firstPlay.plays`, `choices: secondPlay.choices` → `plays: secondPlay.plays`, `choices: state.choices` → `plays: state.plays`; in `rejections`, `choices: [.attack(move: 7)]` → `plays: [.play(.attack(7))]` and `.rejected(.invalidChoices)` → `.rejected(.invalidPlays)` (both occurrences), `Array(played.choices.dropLast())` → `Array(played.plays.dropLast())`; in `consumptionIsDebited`, the inline driver `try state.apply(.eat("bread"))` becomes `try state.apply(.play(.eat("bread")))` and its `while !state.isOver { try state.apply(.attack(move: 0)) … }` loop becomes the same affordability-aware loop as `play(_:)`, and `FightEngine.run(input: ticket.input, choices: state.choices)` becomes `FightEngine.run(input: ticket.input, plays: state.plays)`.

`Tests/IronroadServerTests/FightRouteTests.swift`: in `RecordingFightStore`, `submitted: [(Int64, [FightChoice], String)]` → `[(Int64, [FightPlay], String)]`, the `submit` signature's `choices: [FightChoice]` → `plays: [FightPlay]` and its append `(fightID, plays, fingerprint)`; the `arguments:` entry `(.rejected(.invalidChoices), .badRequest)` → `(.rejected(.invalidPlays), .badRequest)`; every `"/fights/7/choices"` and `"/fights/not-a-number/choices"` → `…/plays`; the three body literals become

```swift
#"{"plays":[{"play":{"_0":{"attack":{"_0":0}}}}],"fingerprint":"0123456789abcdef"}"#
#"{"plays":[{"endTurn":{}},{"run":{}}],"fingerprint":"0123456789abcdef"}"#
#"{"plays":[],"fingerprint":"0"}"#
```

`rounds: 3` → `turns: 3`; and the closing assertion becomes `#expect(submitted.first?.1 == [.endTurn, .run])`.

- [ ] **Step 10: Run, re-record the golden, run again**

Run: `./scripts/test.sh --filter FightStateTests` — PASS, 18 tests.
Run: `./scripts/test.sh --filter PrayerRegistryTests` — PASS, 3 tests.
Run: `./scripts/test.sh --filter FightEngineTests` — `golden` FAILS with the real fingerprint in the message; paste it into `goldenFingerprint` (the placeholder `0000000000000000` above is deliberate); run again — PASS, 6 tests.
Run: `./scripts/test.sh --filter FightPropertyTests` — PASS. If `twoRoutes` or `playGap` fails for a species, tune that species' `hitPoints`, `maxHit`, `accuracy` or `defence` in `SpeciesRegistry.swift`, or a card cost in `CombatRules`, and name the change in the commit; do not touch the engine or the policies. Note the run time; if it exceeds a minute, halve `seeds` to `1...7` and `majority` to `4` and say so.
Run: `./scripts/test.sh --filter SQLiteFightStoreTests` and `--filter FightRouteTests` — PASS, same counts as before.
Prove the guards: comment out the `drainChi()` call in `endTurn`, run `FightStateTests`, see `prayers` fail; restore. Comment out the `playsThisTurn > 0` check, see `catchBreath` fail; restore.

- [ ] **Step 11: Full suite and commit**

Run: `./scripts/test.sh` — PASS. Expected count: 898 + 3 (`stamina`, `onePlayerTurnOneEnemySwing`, `kick`, `catchBreath`, `steady` are five new declarations against the removed `parry` and `pray`, net +3) + 1 (`protectItemLevel`) + 1 (`playGap`) = **903**. Read the count; R6 of the previous plan applies (declarations, not cases).

```bash
git add Sources/IronroadCore/FightState.swift Sources/IronroadCore/FightLog.swift Sources/IronroadCore/FightEngine.swift Sources/IronroadCore/Prayer.swift Sources/IronroadCore/CombatRules.swift Sources/IronroadCore/FightPayloads.swift Sources/IronroadServer/FightStores.swift Sources/IronroadPersistence/SQLiteFightStore.swift Sources/IronroadServer/WebhookRouter.swift Tests/IronroadCoreTests/FightStateTests.swift Tests/IronroadCoreTests/FightEngineTests.swift Tests/IronroadCoreTests/FightPropertyTests.swift Tests/IronroadCoreTests/PrayerRegistryTests.swift Tests/IronroadCoreTests/FightPayloadsTests.swift Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift Tests/IronroadServerTests/FightRouteTests.swift
git commit -m "Play the fight as a hand on a Stamina budget with prayers that drain Chi

A turn is any number of card plays and prayer toggles ending in End Turn,
Catch Breath or a failed Run; the enemy swings once per turn. Block absorbs
the next hit and a full block can stagger; Kick can stagger. Prayers light,
drain Chi at every End Turn and go out together when the pool runs dry.
Protect Item is read from the prayer level at death. The golden fingerprint
moves because the play model and the event vocabulary changed."
```

---

### Task 4: Server semantics — Protect Item by level, retired rules, the renamed route

**Parallelism:** depends on Task 3.

**Files:**
- Modify: `Sources/IronroadServer/FightStores.swift`, `Sources/IronroadPersistence/SQLiteFightStore.swift`, `Sources/IronroadServer/WebhookRouter.swift`
- Modify (append): `Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift`, `Tests/IronroadServerTests/FightRouteTests.swift`

**Interfaces:**
- Consumes: `CombatRules.protectItemPrayerLevel`, `CombatRules.supported(schemaVersion:)`, `FightStore.submit(fightID:plays:…)`.
- Produces: `FightRejection.staleRules`; `POST /fights/:fightID/plays` answers `410` with code `fight_rules_retired` for a fight opened under rules the engine no longer supports; a knock-out at or above the Protect Item level keeps four items.

**Why:** the spec's Protect Item perk and the plan's retirement of v1. A v1 row in a development database must be refused with a status the client can show, not a `503` from a `corruptRow` throw.

- [ ] **Step 1: Write the failing tests**

Append to `Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift`, inside the suite:

```swift
    @Test("At the Protect Item prayer level a knock-out keeps four items, with nothing lit")
    func protectItemPerk() async throws {
        let store = try Self.makeStore()
        let rules = CombatRules.default
        // Earn a purse through real wins at a high level, then lose at the perk level.
        for seed: UInt64 in 1...3 {
            let ticket = try #require(try await store.open(
                speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: seed,
                at: Self.openedAt, for: .owner
            ))
            let played = try Self.play(ticket)
            _ = try await store.submit(fightID: ticket.fightID, plays: played.plays,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner)
        }
        let before = try await store.bag(for: .owner)
        try #require(before.stacks.reduce(0) { $0 + $1.quantity } >= 5, "the bag needs more than four units to prove a fourth is kept")

        var levels = Self.uniform(1)
        levels[.prayer] = rules.protectItemPrayerLevel
        let ticket = try #require(try await store.open(
            speciesID: "reeve", levelsBySkill: levels, seed: 8, at: Self.submittedAt, for: .owner
        ))
        #expect(ticket.input.character.prayer == rules.protectItemPrayerLevel)
        let played = try Self.play(ticket)
        try #require(played.log.outcome == .knockedOut)
        #expect(!played.log.events.contains { if case .prayerLit = $0 { true } else { false } })
        guard case .accepted(let result) = try await store.submit(
            fightID: ticket.fightID, plays: played.plays,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        ) else { Issue.record("expected acceptance"); return }
        let expected = DeathResolver.resolve(bag: before.stacks, protectItem: true, rules: rules)
        #expect(result.kept == expected.kept)
        #expect(result.kept.reduce(0) { $0 + $1.quantity } == rules.keptItemsOnDeath + rules.protectItemBonus)
    }

    @Test("A fight opened under retired rules is rejected, not thrown")
    func staleRules() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 42,
            at: Self.openedAt, for: .owner
        ))
        // Age the row to a rules version the engine no longer supports.
        try await store.database.writer.write { db in
            try db.execute(sql: "UPDATE fight SET rules_version = 1 WHERE id = ?", arguments: [ticket.fightID])
        }
        let played = try Self.play(ticket)
        let submission = try await store.submit(
            fightID: ticket.fightID, plays: played.plays,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        #expect(submission == .rejected(.staleRules))
        #expect(try await store.records(for: .owner).isEmpty)
    }
```

(`store.database` must be reachable from the test: if `SQLiteFightStore.database` is `private`, make it `let database: IronroadDatabase` with package-internal access, which `@testable import` sees.)

In `Tests/IronroadServerTests/FightRouteTests.swift`, append to the `submitRejections` `arguments:` array:

```swift
            (.rejected(.staleRules), .gone)
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `./scripts/test.sh --filter SQLiteFightStoreTests`
Expected: compile FAIL — `type 'FightRejection' has no member 'staleRules'`.

- [ ] **Step 3: Implement**

In `Sources/IronroadServer/FightStores.swift`, add to `FightRejection`:

```swift
    /// Opened under a rules version the engine no longer supports.
    case staleRules
```

In `Sources/IronroadPersistence/SQLiteFightStore.swift`, in `submit`, change the row fetch to select the version and gate on it before decoding:

```swift
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT input_json, submitted_at, rules_version FROM fight WHERE id = ? AND user_id = ?",
                arguments: [fightID, user.rawValue]
            ) else {
                return .rejected(.notFound)
            }
            if (row["submitted_at"] as Double?) != nil {
                return .rejected(.alreadySubmitted)
            }
            let rulesVersion: Int = row["rules_version"]
            guard let storedRules = CombatRules.supported(schemaVersion: rulesVersion) else {
                return .rejected(.staleRules)
            }
            let inputJSON: String = row["input_json"]
            guard let input = try? APIJSONCoding.decode(FightInput.self, from: Data(inputJSON.utf8)),
                  input.rulesVersion == storedRules.schemaVersion else {
                throw SQLiteFightStoreError.corruptRow(fightID)
            }
```

In `Sources/IronroadServer/WebhookRouter.swift`, add to the submit route's `switch`:

```swift
                case .rejected(.staleRules):
                    return apiError(.gone, code: "fight_rules_retired",
                        message: "This fight was opened under retired rules. Open a new one.")
```

- [ ] **Step 4: Run the tests**

Run: `./scripts/test.sh --filter SQLiteFightStoreTests` — PASS (count up by 2).
Run: `./scripts/test.sh --filter FightRouteTests` — PASS (5 declarations, 9 cases).

- [ ] **Step 5: Full suite and commit**

Run: `./scripts/test.sh` — PASS, **905**.

```bash
git add Sources/IronroadServer/FightStores.swift Sources/IronroadPersistence/SQLiteFightStore.swift Sources/IronroadServer/WebhookRouter.swift Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift Tests/IronroadServerTests/FightRouteTests.swift
git commit -m "Keep a fourth item at the Protect Item level and retire v1 fights cleanly"
```

---

### Task 5: The dev affordance — `POST /dev/fights/replay` over plays

**Parallelism:** depends on Task 3. Supersedes the previous plan's Task 21.

**Files:**
- Modify: `Sources/IronroadQA/QADevPayloads.swift`, `Sources/IronroadQA/QADevRoutes.swift`, `Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift` (append one argument)
- Test: `Tests/IronroadQATests/QADevFightReplayTests.swift` (new)

**Interfaces:**
- Produces: `POST /dev/fights/replay`, authenticated with the webhook secret like every dev route; body `{"input": FightInput, "plays": [FightPlay]}`; `200` with `{"log": FightLog, "fingerprint": "…"}`; `400` for a body that does not play out; `QADevRoutes.Constants.maximumFightBodyBytes = 64 * 1_024`; `QAFightReplayRequest(input:plays:)`, `QAFightReplayPayload(log:fingerprint:)`.

**Why:** the QA rig's standing rule — each mechanic ships with its own affordance, never a state poke. A fixture is an input and a play list; the route runs the real engine and shows the log. `ProductionRouterDevRoutesTests` proves production has no `/dev/fights/replay`.

- [ ] **Step 1: Write the failing tests**

Append to the `arguments:` array in `Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift`:

```swift
        (.post, "/dev/fights/replay")
```

Create `Tests/IronroadQATests/QADevFightReplayTests.swift`. Build the router exactly as `QADevClockRouteTests` does (copy that file's `makeApplication` helper and its secret constant verbatim into this suite), then:

```swift
    @Test("Replay runs the real engine and returns the log and fingerprint")
    func replay() async throws {
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill:
                Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 99) })),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 5, rulesVersion: CombatRules.default.schemaVersion
        )
        var state = try FightState(input: input)
        while !state.isOver {
            if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
        }
        let expected = try FightEngine.run(input: input, plays: state.plays)
        let body = try APIJSONCoding.encode(QAFightReplayRequest(input: input, plays: state.plays))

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
            let unfinished = try APIJSONCoding.encode(QAFightReplayRequest(input: input, plays: [.endTurn]))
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

- [ ] **Step 2: Run the tests to see them fail**

Run: `./scripts/test.sh --filter QADevFightReplayTests`
Expected: compile FAIL — `cannot find 'QAFightReplayRequest' in scope`.

- [ ] **Step 3: Implement**

Append to `Sources/IronroadQA/QADevPayloads.swift`:

```swift
public struct QAFightReplayRequest: Codable, Sendable, Equatable {
    public let input: FightInput
    public let plays: [FightPlay]

    public init(input: FightInput, plays: [FightPlay]) {
        self.input = input
        self.plays = plays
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
        // The fight's dev affordance is replay: an input and a play list run
        // through the real engine. Never a kill, grant or drop override.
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
                let log = try FightEngine.run(input: replay.input, plays: replay.plays)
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

- [ ] **Step 4: Run the tests**

Run: `./scripts/test.sh --filter QADevFightReplayTests` — PASS, 1 test.
Run: `./scripts/test.sh --filter ProductionRouterDevRoutesTests` — PASS (one more case).
Run: `swift build --product ironroad-server` and `grep -n "IronroadQA" Package.swift` — the QA target is still a dependency of QA targets only.

- [ ] **Step 5: Full suite and commit**

Run: `./scripts/test.sh` — PASS, **906**.

```bash
git add Sources/IronroadQA/QADevPayloads.swift Sources/IronroadQA/QADevRoutes.swift Tests/IronroadQATests/QADevFightReplayTests.swift Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift
git commit -m "Add the fight replay dev route over plays, the mechanic's only affordance"
```

---

### Task 6: Typed client methods

**Parallelism:** depends on Tasks 3 and 4, and on the previous plan's Task 19 for the bag and pile routes to exist. Supersedes the previous plan's Task 23.

**Files:**
- Modify: `Apps/Shared/SkillsAPIClient.swift`

**Interfaces:**
- Produces: `openFight(speciesID:) -> FightTicketPayload`, `submitFight(fightID:plays:fingerprint:) -> FightResultPayload`, `fightRecords() -> CompendiumPayload`, `bag() -> BagPayload`, `wear(itemID:slot:) -> BagPayload`, `pile() -> PilePayload`, `recoverPile() -> PilePayload`; `SkillsAPIError.replayMismatch` (422) and `.fightRetired` (410); a private `sendAPI(_:as:)` that decodes with `APIJSONCoding`.

**Why:** the fight screen needs a client that already speaks every route. This file is not under SPM, so its proof is the simulator build gate; there is no unit test for it and none is invented.

- [ ] **Step 1: Implement**

In `Apps/Shared/SkillsAPIClient.swift`, add two cases to `SkillsAPIError` and their `errorDescription` arms:

```swift
    case replayMismatch
    case fightRetired
```

```swift
        case .replayMismatch:
            "The server's replay disagrees with this fight. Nothing was recorded."
        case .fightRetired:
            "This fight was opened under retired rules. Open a new one."
```

After `updateEquipment`, add:

```swift
    // MARK: Fights, bag and pile

    func openFight(speciesID: String) async throws -> FightTicketPayload {
        try await sendAPI(
            try writeRequest(path: ["fights"], method: "POST", body: FightOpenRequest(speciesID: speciesID)),
            as: FightTicketPayload.self
        )
    }

    func submitFight(fightID: Int64, plays: [FightPlay], fingerprint: String) async throws -> FightResultPayload {
        try await sendAPI(
            try writeRequest(
                path: ["fights", String(fightID), "plays"], method: "POST",
                body: FightSubmitRequest(plays: plays, fingerprint: fingerprint)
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
    /// dates as RFC 3339 strings, which a bare `JSONDecoder` rejects, and
    /// they answer 410 and 422, which `send` does not name.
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
        case 410: throw SkillsAPIError.fightRetired
        case 412: throw SkillsAPIError.stale
        case 422: throw SkillsAPIError.replayMismatch
        default: throw SkillsAPIError.server(status: http.statusCode)
        }
        do {
            return try APIJSONCoding.decode(type, from: data)
        } catch {
            throw SkillsAPIError.malformedResponse
        }
    }
```

`recoverPile` passes `nil as Data?` because `writeRequest` is generic over the body; `Data` is `Encodable`, so the nil literal types. If `SkillsAPIError` has an exhaustive `Equatable` or `switch` elsewhere (grep `case .stale`), add the two cases there too.

- [ ] **Step 2: Build gates**

```sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: both succeed. No new file, so no `xcodegen generate`.

- [ ] **Step 3: Full suite and commit**

Run: `./scripts/test.sh` — PASS, **906** (unchanged; nothing under SPM changed).

```bash
git add Apps/Shared/SkillsAPIClient.swift
git commit -m "Give the app typed client methods for fights, the bag and the pile, over plays"
```

---

### Task 7: The screen's pure model — `FightSession`, `FightCopy` and the Bag tile

**Parallelism:** depends on Task 3. Everything here compiles under SwiftPM and is tested there.

**Files:**
- Modify: `Apps/Shared/Orchestration/ShellDestination.swift`
- Create: `Apps/Shared/Orchestration/FightSession.swift`, `Apps/Shared/Orchestration/FightCopy.swift`
- Test: `Tests/IronroadAppOrchestrationTests/ShellDestinationTests.swift`, `Tests/IronroadAppOrchestrationTests/FightSessionTests.swift`, `Tests/IronroadAppOrchestrationTests/FightCopyTests.swift` (all new)

**Interfaces:**
- Consumes: `FightState`, `FightHand`, `Card`, `PrayerRegistry`, `FightTicketPayload`, `FightSubmitRequest`, `RevealState`, `FightCopyPolicy`.
- Produces: `ShellDestination.bag` (appended last), `ShellDestination.bottomRow(inFight:)`; `FightSession` with `HandEntry`, `PrayerEntry`, `ProtectItemPerk`, `Bar`, `TraitLine`, `IntentPanel`, the rows `hand`, `bagCards`, `prayers`, `protectItem`, `hitPoints`, `stamina`, `chi`, `enemyHitPoints`, `block`, `turn`, `traitLine`, `intentPanel`, `conditions`, `enemyConditions`, `tellLine`, `fleeLocked`, `fleeLevel`, `isOver`, `outcome`, `latestEvents`, the mutations `play(_:)`, `setPrayer(_:lit:)`, `endTurn()`, `flee()`, and `submitRequest()`; `FightCopy.lean(_:)`, `.gloss(for:of:)`, `.line(for:species:)`, `.tellLine(for:species:)`.

**Why:** the spec's *The screen* band by band, as data. Views draw rows; they never decide. The reveal rule for the intent panel (invariant 34) lives here, in one place, tested.

- [ ] **Step 1: Write the failing tests**

Create `Tests/IronroadAppOrchestrationTests/ShellDestinationTests.swift`:

```swift
import Testing

@testable import IronroadAppOrchestration

@Suite("Shell destinations")
struct ShellDestinationTests {

    @Test("The bag is a destination, appended last so every tile's stone seed holds")
    func bag() {
        #expect(ShellDestination.allCases.last == .bag)
        #expect(ShellDestination.bag.title == "Bag")
        #expect(ShellDestination.bag.compactTitle == "BAG")
        #expect(ShellDestination.bag.navigationAssetName == "NavInventory")
        #expect(ShellDestination.bag.accessibilityIDComponent == "bag")
        #expect(ShellDestination.map.seed == 2_000)
    }

    @Test("In a fight the Map tile becomes the Bag tile and the top row is unchanged")
    func rows() {
        #expect(ShellDestination.bottomRow == [.map, .home, .adventureLog])
        #expect(ShellDestination.bottomRow(inFight: false) == ShellDestination.bottomRow)
        #expect(ShellDestination.bottomRow(inFight: true) == [.bag, .home, .adventureLog])
        #expect(ShellDestination.topRow == [.skills, .quests, .inventory, .wornEquipment])
    }
}
```

Create `Tests/IronroadAppOrchestrationTests/FightSessionTests.swift`:

```swift
import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Fight session")
struct FightSessionTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static func ticket(
        level: Int, species: SpeciesID = "moor_bandit", weapon: ItemID? = nil,
        bag: [ItemStack] = [], prayerLevel: Int? = nil, seed: UInt64 = 4
    ) -> FightTicketPayload {
        var levels = uniform(level)
        if let prayerLevel { levels[.prayer] = prayerLevel }
        let character = CombatStatistics.project(levelsBySkill: levels)
        let input = FightInput(
            character: character, weapon: weapon, armourDefence: 0,
            prayersUnlocked: PrayerRegistry.unlocked(atLevel: character.prayer).map(\.id),
            bag: bag, speciesID: species, seed: seed, rulesVersion: CombatRules.default.schemaVersion
        )
        return FightTicketPayload(fightID: 7, seed: SeedHex.encode(seed), input: input, species: SpeciesRegistry.species(species)!)
    }

    @Test("At open, every row is derived from the ticket")
    func rows() throws {
        let rules = CombatRules.default
        let session = try FightSession(
            ticket: Self.ticket(level: 40, bag: [ItemStack(itemID: "stew", quantity: 2)], prayerLevel: 35),
            revealState: .undiscovered
        )
        #expect(session.turn == 1)
        #expect(session.hand.map(\.card.id) == [.attack(0), .attack(1), .block, .catchBreath])
        #expect(session.hand.allSatisfy(\.isPlayable))
        #expect(session.bagCards.map(\.card.id) == [.eat("stew")])
        #expect(session.bagCards[0].card.count == 2)
        #expect(session.prayers.map(\.id) == PrayerRegistry.all.map(\.id))
        #expect(session.prayers.map(\.isUnlocked) == [true, true, false, false, false])
        #expect(session.prayers.allSatisfy { !$0.isLit })
        #expect(session.prayers[0].canLight && !session.prayers[2].canLight)
        #expect(session.protectItem == FightSession.ProtectItemPerk(level: rules.protectItemPrayerLevel, isEarned: true))
        #expect(session.hitPoints == FightSession.Bar(current: session.state.input.character.hitPoints,
                                                       maximum: session.state.input.character.hitPoints))
        #expect(session.stamina.current == session.stamina.maximum)
        #expect(session.chi.current == session.chi.maximum)
        #expect(session.enemyHitPoints.maximum == SpeciesRegistry.species("moor_bandit")!.hitPoints)
        #expect(session.block == 0)
        #expect(session.traitLine.lean == FightCopy.lean(session.species.lean))
        #expect(session.traitLine.weakness == nil && session.traitLine.resistances == nil)
        #expect(session.conditions.isEmpty && session.enemyConditions.isEmpty)
        #expect(!session.isOver && session.outcome == nil)
        #expect(try session.submitRequest() == nil)
    }

    @Test("Affordability and availability follow the state")
    func availability() throws {
        // The Anvil: one turn of punches cannot end the fight.
        var session = try FightSession(ticket: Self.ticket(level: 30, species: "anvil"), revealState: .undiscovered)
        let rules = CombatRules.default
        try session.play(.block)
        #expect(session.hand.first { $0.id == .block }?.isAvailable == false)
        #expect(session.hand.first { $0.id == .catchBreath }?.isAvailable == false)
        #expect(session.block == session.state.blockValue)
        while session.stamina.current >= rules.punchStaminaCost, !session.isOver {
            try session.play(.attack(0))
        }
        try #require(!session.isOver)
        #expect(session.hand.first { $0.id == .attack(1) }?.isAffordable == false)
        try session.endTurn()
        try #require(!session.isOver)
        #expect(session.hand.first { $0.id == .catchBreath }?.isAvailable == true)
        #expect(session.block == 0)
    }

    @Test("Lighting a prayer lights its seal and names the condition")
    func prayers() throws {
        var session = try FightSession(ticket: Self.ticket(level: 30, prayerLevel: 40), revealState: .undiscovered)
        try session.setPrayer("ward", lit: true)
        #expect(session.prayers.first { $0.id == "ward" }?.isLit == true)
        #expect(session.conditions == ["WARDED"])
        try session.setPrayer("ward", lit: false)
        #expect(session.conditions.isEmpty)
    }

    @Test("The intent panel hides the move until the compendium has it, and reads Staggered while the enemy reels")
    func intent() throws {
        let blind = try FightSession(ticket: Self.ticket(level: 60, species: "anvil"), revealState: .encountered)
        if case .unknown = blind.intentPanel {} else { Issue.record("expected an unknown intent") }
        let read = try FightSession(ticket: Self.ticket(level: 60, species: "anvil"), revealState: .killedRepeatedly)
        guard case .revealed(let move, let gloss, _) = read.intentPanel else {
            Issue.record("expected a revealed intent"); return
        }
        #expect(SpeciesRegistry.species("anvil")!.moves.map(\.name).contains(move))
        #expect(!gloss.isEmpty)
        #expect(read.traitLine.weakness != nil)

        var staggered = try FightSession(ticket: Self.ticket(level: 99, species: "iron_golem", seed: 1), revealState: .encountered)
        var seed: UInt64 = 1
        while !staggered.state.enemyStaggered, seed < 300 {
            staggered = try FightSession(ticket: Self.ticket(level: 99, species: "iron_golem", seed: seed), revealState: .encountered)
            try staggered.play(.attack(1))
            seed += 1
        }
        try #require(staggered.state.enemyStaggered, "Kick never staggered in 300 seeds")
        #expect(staggered.intentPanel == .staggered)
        #expect(staggered.enemyConditions == ["STAGGERED"])
    }

    @Test("A finished session yields the submission the server will replay")
    func submission() throws {
        var session = try FightSession(ticket: Self.ticket(level: 99), revealState: .undiscovered)
        while !session.isOver {
            if session.stamina.current >= session.state.attackMoves[0].staminaCost {
                try session.play(.attack(0))
            } else {
                try session.endTurn()
            }
        }
        let request = try #require(try session.submitRequest())
        let log = try FightEngine.run(input: session.state.input, plays: request.plays)
        #expect(request.fingerprint == (try log.fingerprint()))
        #expect(session.tellLine == FightCopy.line(for: .ended(session.outcome!), species: session.species))
    }
}
```

Create `Tests/IronroadAppOrchestrationTests/FightCopyTests.swift`:

```swift
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Fight copy")
struct FightCopyTests {
    static let bandit = SpeciesRegistry.species("moor_bandit")!
    static let anvil = SpeciesRegistry.species("anvil")!

    @Test("Events read as one plain line each")
    func lines() {
        #expect(FightCopy.line(for: .attacked(actor: .character, move: "Punch", hit: true, damage: 7, critical: false, effectiveness: .neutral), species: Self.bandit)
            == "Punch hits Moor Bandit for 7.")
        #expect(FightCopy.line(for: .attacked(actor: .character, move: "Punch", hit: true, damage: 9, critical: true, effectiveness: .superEffective), species: Self.bandit)
            == "Punch hits Moor Bandit for 9. A critical. Super effective.")
        #expect(FightCopy.line(for: .attacked(actor: .character, move: "Punch", hit: false, damage: 0, critical: false, effectiveness: nil), species: Self.bandit)
            == "Punch misses.")
        #expect(FightCopy.line(for: .attacked(actor: .enemy, move: "Cosh", hit: true, damage: 5, critical: false, effectiveness: nil), species: Self.bandit)
            == "Cosh hits you for 5.")
        #expect(FightCopy.line(for: .blocked(absorbed: 12), species: Self.bandit) == "Blocked 12.")
        #expect(FightCopy.line(for: .reeled, species: Self.anvil) == "The Anvil reels and does nothing.")
        #expect(FightCopy.line(for: .prayersFaded, species: Self.bandit) == "Your Chi runs dry. Every prayer goes out.")
        #expect(FightCopy.line(for: .ended(.knockedOut), species: Self.bandit) == "You are knocked out.")
        #expect(FightCopy.line(for: .turnStarted(turn: 3), species: Self.bandit) == nil)
        #expect(FightCopy.line(for: .chiDrained(amount: 2, chi: 10), species: Self.bandit) == nil)
    }

    @Test("The tell line is the last thing worth saying, and the gloss marks the heaviest move")
    func tellLineAndGloss() {
        let events: [FightEvent] = [
            .turnEnded(turn: 1),
            .attacked(actor: .enemy, move: "Cosh", hit: true, damage: 5, critical: false, effectiveness: nil),
            .turnStarted(turn: 2),
            .staminaRegained(amount: 2, stamina: 7),
            .tell(text: "The bandit circles.")
        ]
        #expect(FightCopy.tellLine(for: events, species: Self.bandit) == "The bandit circles.")
        #expect(FightCopy.tellLine(for: [.turnStarted(turn: 1)], species: Self.bandit) == "")
        let heavy = Self.anvil.moves.max { $0.power < $1.power }!
        let light = Self.anvil.moves.min { $0.power < $1.power }!
        #expect(FightCopy.gloss(for: heavy, of: Self.anvil) == "Big damage, unless blocked.")
        #expect(FightCopy.gloss(for: light, of: Self.anvil) == "A blow.")
        #expect(FightCopy.lean(.maxHit) == "Hits hard")
        #expect(FightCopy.lean(.accuracy) == "Hits often")
        #expect(FightCopy.lean(.defence) == "Hard to hurt")
    }

    @Test("Every line the copy can produce passes the banned-vocabulary scan")
    func vocabulary() {
        var samples: [String] = []
        for species in SpeciesRegistry.all {
            let events: [FightEvent] = [
                .attacked(actor: .character, move: "Punch", hit: true, damage: 3, critical: true, effectiveness: .notVeryEffective),
                .attacked(actor: .enemy, move: species.moves[0].name, hit: false, damage: 0, critical: false, effectiveness: nil),
                .blockRaised(points: 4), .blocked(absorbed: 4), .staggered, .reeled,
                .caughtBreath(restored: 3, stamina: 5), .ate(item: "stew", healed: 30),
                .drank(item: "strength_draught", effect: .strength, percent: 20, turns: 3),
                .prayerLit("ward"), .prayerSnuffed("ward"), .prayersFaded, .redeemed(healed: 10),
                .ranAway(success: false, chancePercent: 50), .ranAway(success: true, chancePercent: 50),
                .buffExpired(effect: .accuracy), .ended(.won(drops: [])), .ended(.knockedOut), .ended(.fled)
            ]
            samples += events.compactMap { FightCopy.line(for: $0, species: species) }
            samples += species.moves.map { FightCopy.gloss(for: $0, of: species) }
            samples.append(FightCopy.lean(species.lean))
        }
        for sample in samples {
            #expect(FightCopyPolicy.violations(in: sample).isEmpty, "\(sample)")
        }
    }
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `./scripts/test.sh --filter ShellDestinationTests`
Expected: compile FAIL — `type 'ShellDestination' has no member 'bag'`.

- [ ] **Step 3: The Bag destination**

In `Apps/Shared/Orchestration/ShellDestination.swift`, append `case bag` after `case wornEquipment`, and add arms: `title` → `"Bag"`, `navigationAssetName` → `"NavInventory"` (the pack glyph; the Inventory tile is folded away whenever Bag shows, so the icon never appears twice), `accessibilityIDComponent` → `"bag"`. `compactTitle`'s `default` already yields `"BAG"`. After `bottomRow`, add:

```swift
    /// During a fight there is nowhere to go, and the bag is the one thing
    /// the player reaches for, so the Map tile becomes the Bag tile.
    public static func bottomRow(inFight: Bool) -> [ShellDestination] {
        inFight ? [.bag, .home, .adventureLog] : bottomRow
    }
```

- [ ] **Step 4: The copy**

Create `Apps/Shared/Orchestration/FightCopy.swift`:

```swift
import Foundation
import IronroadCore

/// Every sentence the fight screen says, from the log's events. Plain lines,
/// UK English, and every one passes `FightCopyPolicy`.
public enum FightCopy {
    public static func lean(_ lean: Lean) -> String {
        switch lean {
        case .maxHit: "Hits hard"
        case .accuracy: "Hits often"
        case .defence: "Hard to hurt"
        }
    }

    /// What the intent panel says once the compendium has revealed the move.
    public static func gloss(for move: EnemyMove, of species: Species) -> String {
        let heaviest = species.moves.map(\.power).max() ?? move.power
        return move.power >= heaviest ? "Big damage, unless blocked." : "A blow."
    }

    /// The last event worth a sentence, or an empty line.
    public static func tellLine(for events: [FightEvent], species: Species) -> String {
        for event in events.reversed() {
            if let line = line(for: event, species: species) { return line }
        }
        return ""
    }

    public static func line(for event: FightEvent, species: Species) -> String? {
        switch event {
        case .turnStarted, .turnEnded, .staminaRegained, .played, .chiDrained:
            return nil
        case .tell(let text):
            return text
        case .attacked(let actor, let move, let hit, let damage, let critical, let effectiveness):
            switch actor {
            case .character:
                guard hit else { return "\(move) misses." }
                var line = "\(move) hits \(species.name) for \(damage)."
                if critical { line += " A critical." }
                switch effectiveness {
                case .superEffective?: line += " Super effective."
                case .notVeryEffective?: line += " Not very effective."
                default: break
                }
                return line
            case .enemy:
                return hit ? "\(move) hits you for \(damage)." : "\(move) misses you."
            }
        case .blockRaised(let points):
            return "Block \(points) raised."
        case .blocked(let absorbed):
            return "Blocked \(absorbed)."
        case .staggered:
            return "\(species.name) staggers."
        case .reeled:
            return "\(species.name) reels and does nothing."
        case .caughtBreath(let restored, _):
            return "You catch your breath. Stamina +\(restored)."
        case .ate(let item, let healed):
            return "You eat the \(itemName(item)). +\(healed)."
        case .drank(let item, let effect, let percent, let turns):
            return "You drink the \(itemName(item)). \(effect.cardLabel) +\(percent)% for \(turns) turns."
        case .prayerLit(let prayer):
            return "\(prayerName(prayer)) lit."
        case .prayerSnuffed(let prayer):
            return "\(prayerName(prayer)) put out."
        case .prayersFaded:
            return "Your Chi runs dry. Every prayer goes out."
        case .redeemed(let healed):
            return "Redemption. +\(healed)."
        case .ranAway(let success, _):
            return success ? "You get away." : "You cannot get away."
        case .buffExpired(let effect):
            return "\(effect.cardLabel) wears off."
        case .ended(let outcome):
            switch outcome {
            case .won: return "\(species.name) falls."
            case .knockedOut: return "You are knocked out."
            case .fled: return "You get away."
            }
        }
    }

    private static func itemName(_ id: ItemID) -> String {
        (ItemCatalog.item(id)?.name ?? id.rawValue).lowercased()
    }

    private static func prayerName(_ id: PrayerID) -> String {
        PrayerRegistry.prayer(id)?.name ?? id.rawValue
    }
}
```

- [ ] **Step 5: The session**

Create `Apps/Shared/Orchestration/FightSession.swift`:

```swift
import Foundation
import IronroadCore

/// The fight screen's model: `FightState` and every row the screen draws
/// from it, derived so the views hold no fight logic. A value type; the
/// coordinator owns the network and the phase.
public struct FightSession: Sendable, Equatable {
    public let fightID: Int64
    public let species: Species
    public let revealState: RevealState
    public private(set) var state: FightState
    /// The events of the most recent play, for the tell line and the splashes.
    public private(set) var latestEvents: [FightEvent]

    public init(ticket: FightTicketPayload, revealState: RevealState, rules: CombatRules = .default) throws {
        fightID = ticket.fightID
        species = ticket.species
        self.revealState = revealState
        state = try FightState(input: ticket.input, rules: rules)
        latestEvents = state.events
    }

    // MARK: Rows

    public struct Bar: Sendable, Equatable {
        public let current: Int
        public let maximum: Int
        public init(current: Int, maximum: Int) {
            self.current = current
            self.maximum = maximum
        }
    }

    public struct HandEntry: Sendable, Equatable, Identifiable {
        public let card: Card
        public let isAffordable: Bool
        /// False for Catch Breath after a play this turn and for Block once raised.
        public let isAvailable: Bool
        public var id: CardID { card.id }
        public var isPlayable: Bool { isAffordable && isAvailable }
    }

    public struct PrayerEntry: Sendable, Equatable, Identifiable {
        public let prayer: Prayer
        public let isUnlocked: Bool
        public let isLit: Bool
        public let canLight: Bool
        public var id: PrayerID { prayer.id }
    }

    public struct ProtectItemPerk: Sendable, Equatable {
        public let level: Int
        public let isEarned: Bool
        public init(level: Int, isEarned: Bool) {
            self.level = level
            self.isEarned = isEarned
        }
    }

    public struct TraitLine: Sendable, Equatable {
        public let lean: String
        /// Nil until the compendium has encountered the species.
        public let weakness: String?
        public let resistances: [String]?
    }

    public enum IntentPanel: Sendable, Equatable {
        case staggered
        case unknown(tell: String?)
        case revealed(move: String, gloss: String, tell: String?)
    }

    public var turn: Int { state.turn }
    public var hitPoints: Bar { Bar(current: state.characterHitPoints, maximum: state.input.character.hitPoints) }
    public var stamina: Bar { Bar(current: state.stamina, maximum: state.input.character.stamina) }
    public var chi: Bar { Bar(current: state.chi, maximum: state.input.character.chi) }
    public var enemyHitPoints: Bar { Bar(current: state.enemyHitPoints, maximum: species.hitPoints) }
    public var block: Int { state.block }
    public var isOver: Bool { state.isOver }
    public var outcome: FightOutcome? { state.outcome }

    /// Attacks, Block and Catch Breath. Food and potions live behind the Bag tile.
    public var hand: [HandEntry] {
        state.hand.filter { $0.kind != .food && $0.kind != .potion }.map(entry)
    }

    public var bagCards: [HandEntry] {
        state.hand.filter { $0.kind == .food || $0.kind == .potion }.map(entry)
    }

    private func entry(_ card: Card) -> HandEntry {
        let available: Bool
        switch card.id {
        case .catchBreath: available = state.playsThisTurn == 0
        case .block: available = state.block == 0
        default: available = true
        }
        return HandEntry(card: card, isAffordable: state.stamina >= card.staminaCost, isAvailable: available)
    }

    /// Every prayer in the registry, in unlock order; the screen dims the locked ones.
    public var prayers: [PrayerEntry] {
        PrayerRegistry.all.map { prayer in
            PrayerEntry(
                prayer: prayer,
                isUnlocked: state.input.prayersUnlocked.contains(prayer.id),
                isLit: state.litPrayers.contains(prayer.id),
                canLight: state.canLight(prayer.id)
            )
        }
    }

    public var protectItem: ProtectItemPerk {
        ProtectItemPerk(level: state.rules.protectItemPrayerLevel,
                        isEarned: state.input.character.prayer >= state.rules.protectItemPrayerLevel)
    }

    public var traitLine: TraitLine {
        let revealed = revealState != .undiscovered
        return TraitLine(
            lean: FightCopy.lean(species.lean),
            weakness: revealed ? species.weakness.cardLabel : nil,
            resistances: revealed ? species.resistances.map(\.cardLabel) : nil
        )
    }

    public var intentPanel: IntentPanel {
        if state.enemyStaggered { return .staggered }
        guard let intent = state.intent else { return .staggered }
        let move = species.moves[intent]
        if revealState == .killedRepeatedly {
            return .revealed(move: move.name, gloss: FightCopy.gloss(for: move, of: species), tell: move.tell)
        }
        return .unknown(tell: move.tell)
    }

    /// Lit prayers, by name, upper-cased for the plate.
    public var conditions: [String] {
        state.litPrayers.compactMap { PrayerRegistry.prayer($0)?.name.uppercased() }
    }

    public var enemyConditions: [String] {
        state.enemyStaggered ? ["STAGGERED"] : []
    }

    public var tellLine: String { FightCopy.tellLine(for: latestEvents, species: species) }
    public var fleeLocked: Bool { state.runLocked }
    public var fleeLevel: Int { species.escapeThreshold }

    // MARK: Plays

    public mutating func play(_ card: CardID) throws {
        latestEvents = try state.apply(.play(card))
    }

    public mutating func setPrayer(_ prayerID: PrayerID, lit: Bool) throws {
        latestEvents = try state.apply(.pray(prayerID, lit: lit))
    }

    public mutating func endTurn() throws {
        latestEvents = try state.apply(.endTurn)
    }

    public mutating func flee() throws {
        latestEvents = try state.apply(.run)
    }

    /// The seed's plays and the log's fingerprint, once the fight is over.
    public func submitRequest() throws -> FightSubmitRequest? {
        guard state.isOver else { return nil }
        let log = try FightEngine.run(input: state.input, plays: state.plays)
        return FightSubmitRequest(plays: state.plays, fingerprint: try log.fingerprint())
    }
}
```

- [ ] **Step 6: Run the tests**

Run: `./scripts/test.sh --filter ShellDestinationTests` — PASS, 2 tests.
Run: `./scripts/test.sh --filter FightSessionTests` — PASS, 5 tests.
Run: `./scripts/test.sh --filter FightCopyTests` — PASS, 3 tests. Prove the vocabulary guard: change "You catch your breath." to "You catch your breath after the run.", see `vocabulary` fail naming the line, restore.
Run: `./scripts/test.sh --filter ShellOverlayPresentationTests` — PASS, unchanged: `retainedDestinations` now includes `.bag`, which is by design (its overlay is the bag panel, Task 10).

- [ ] **Step 7: Full suite and commit**

Run: `./scripts/test.sh` — PASS, **916** (906 + 2 + 5 + 3).

```bash
git add Apps/Shared/Orchestration/ShellDestination.swift Apps/Shared/Orchestration/FightSession.swift Apps/Shared/Orchestration/FightCopy.swift Tests/IronroadAppOrchestrationTests/ShellDestinationTests.swift Tests/IronroadAppOrchestrationTests/FightSessionTests.swift Tests/IronroadAppOrchestrationTests/FightCopyTests.swift
git commit -m "Model the fight screen: every row derived from the state, and the Bag tile"
```

---

### Task 8: The stage and the plates

**Parallelism:** depends on Task 7. First of three app tasks; each ends with a simulator build gate and a regenerated project.

**Files:**
- Create: `Apps/iOS/Fight/FightPixelArt.swift`, `Apps/iOS/Fight/FightPreviewData.swift`, `Apps/iOS/Fight/FightEnemyPlate.swift`, `Apps/iOS/Fight/FightYourPlate.swift`, `Apps/iOS/Fight/FightIntentPanel.swift`, `Apps/iOS/Fight/FightTellLine.swift`, `Apps/iOS/Fight/FightStageView.swift`
- Modify: `Apps/Shared/IronroadStyle.swift` (four tokens), `Ironroad.xcodeproj/project.pbxproj` (regenerated)

**Interfaces:**
- Consumes: `FightSession` and its rows (Task 7); `IronroadStyle`, `PixelIcon`, `stoneSurface`, `skillTileSurface`.
- Produces: `IronroadStyle.fightGuard`, `.fightSkill`, `.fightStamina`, `.fightChi`; `FightPixelArt` rows (`boot`, `shield`, `breath`, `halo`, `bowl`, `bottle`, `crush`, `pierce`, `slash`, `fire`, `enemySilhouette`); `FightSession.preview(species:revealState:)`; views `FightEnemyPlate(session:)`, `FightYourPlate(session:)`, `FightIntentPanel(panel:)`, `FightTellLine(text:)`, `FightStageView(session:)`; `FightIdentifiers.card(_:)`, `.prayer(_:)`.

**Why:** the reference frame's top half: enemy plate, turn pip, stage with both figures, the intent panel and your plate over it, the tell line under it. Art is placeholder pixel rows because no species or item art exists; the rendering amendment replaces `FightPixelArt` and nothing else.

- [ ] **Step 1: Tokens and pixel rows**

In `Apps/Shared/IronroadStyle.swift`, after `static let darkLabel`, add:

```swift
    // The fight's three card tints and its two resource colours. Guard and
    // skill are the only cool colours in the app; they mark cards that are
    // not attacks.
    static let fightGuard = Color(hex: 0x6FA8DC)
    static let fightSkill = Color(hex: 0x5FC8B8)
    static let fightStamina = Color(hex: 0x7FB3E6)
    static let fightChi = levelUp
```

Create `Apps/iOS/Fight/FightPixelArt.swift`:

```swift
import IronroadCore

/// Placeholder pixel rows for the fight until painted art lands with the
/// rendering amendment. Letters are `PixelPalette` symbols; `.` is clear.
enum FightPixelArt {
    static let boot: [String] = [
        "............",
        "....kkk.....",
        "...kddk.....",
        "...kddk.....",
        "...kddk.....",
        "...kddk.....",
        "...kdddkk...",
        "..kddddddk..",
        "..kdddddddk.",
        ".kkkkkkkkkk.",
        ".ksssssssssk",
        "..kkkkkkkkk."
    ]

    static let shield: [String] = [
        "....kkkk....",
        "..kkssssskk.",
        ".kssssssssk.",
        ".kssbbbbssk.",
        ".kssbbbbssk.",
        ".kssssssssk.",
        ".kssssssssk.",
        "..kssssssk..",
        "..kkssssk...",
        "...kkssk....",
        "....kkk.....",
        ".....k......"
    ]

    static let breath: [String] = [
        "............",
        "..cc........",
        ".c..cc......",
        ".c....cc....",
        "..cc....cc..",
        "....cc....c.",
        "......cc..c.",
        ".........cc.",
        "..ccc.......",
        ".c...cc.....",
        "......cc....",
        "............"
    ]

    static let halo: [String] = [
        ".....y......",
        ".....y......",
        "....yyy.....",
        "..yyyYyyy...",
        ".yyyYYYyyy..",
        "yyYYYYYYYyy.",
        ".yyyYYYyyy..",
        "..yyyYyyy...",
        "....yyy.....",
        ".....y......",
        ".....y......",
        "............"
    ]

    static let bowl: [String] = [
        "............",
        "............",
        "....ooo.....",
        "...ooooo....",
        "..kkkkkkkk..",
        ".kwwwwwwwwk.",
        ".kwwwwwwwwk.",
        "..kwwwwwwk..",
        "...kwwwwk...",
        "....kkkk....",
        "............",
        "............"
    ]

    static let bottle: [String] = [
        ".....kk.....",
        ".....kk.....",
        "....kkkk....",
        "....k..k....",
        "...k....k...",
        "..k......k..",
        "..k.rrrr.k..",
        "..k.rrrr.k..",
        "..k.rrrr.k..",
        "...k....k...",
        "....kkkk....",
        "............"
    ]

    static let crush: [String] = [
        "...yy...", "...yy...", "..yyyy..", "..yyyy..",
        ".yyyyyy.", ".yyyyyy.", "yyyyyyyy", "........"
    ]

    static let pierce: [String] = [
        "...ww...", "..wwww..", ".wwwwww.", "...ww...",
        "...ww...", "...ww...", "...ww...", "........"
    ]

    static let slash: [String] = [
        "......ww", ".....ww.", "....ww..", "...ww...",
        "..ww....", ".ww.....", "ww......", "........"
    ]

    static let fire: [String] = [
        "....r...", "...rr...", "..rrr...", "..rror..",
        ".rroor..", ".rooor..", ".rrorr..", "..rrr..."
    ]

    /// A hulking figure, front-facing. Stands in for every species' art.
    static let enemySilhouette: [String] = [
        "......ssss......",
        ".....ssssss.....",
        ".....ssssss.....",
        "......ssss......",
        "....ssssssss....",
        "..ssssssssssss..",
        ".ssssssssssssss.",
        ".sss.ssssss.sss.",
        ".sss.ssssss.sss.",
        ".sss.ssssss.sss.",
        ".sss.ssssss.sss.",
        ".sss.ssssss.sss.",
        ".....ssssss.....",
        ".....ssssss.....",
        ".....ssssss.....",
        ".....ss..ss.....",
        ".....ss..ss.....",
        ".....ss..ss.....",
        ".....ss..ss.....",
        ".....ss..ss.....",
        "....sss..sss....",
        "....sss..sss....",
        "...ssss..ssss...",
        "................"
    ]

    static func rows(for card: Card) -> [String] {
        switch card.id {
        case .attack(let index):
            return index == 0 ? InterfacePixelArt.fist : boot
        case .block:
            return shield
        case .catchBreath:
            return breath
        case .eat:
            return bowl
        case .drink:
            return bottle
        }
    }

    static func rows(for type: DamageType) -> [String] {
        switch type {
        case .crush: crush
        case .pierce: pierce
        case .slash: slash
        case .fire: fire
        }
    }
}

/// Accessibility identifiers, one place, so the UI test and the views agree.
enum FightIdentifiers {
    static func card(_ id: CardID) -> String {
        switch id {
        case .attack(let index): "phone.fight.card.attack-\(index)"
        case .block: "phone.fight.card.block"
        case .catchBreath: "phone.fight.card.catch-breath"
        case .eat(let item): "phone.fight.card.eat-\(item.rawValue)"
        case .drink(let item): "phone.fight.card.drink-\(item.rawValue)"
        }
    }

    static func prayer(_ id: PrayerID) -> String {
        "phone.fight.prayer.\(id.rawValue.replacingOccurrences(of: "_", with: "-"))"
    }
}
```

(If a `PixelPalette` letter used above is not defined, pick the nearest defined letter; the rows are placeholders and no test reads them.)

- [ ] **Step 2: Preview data**

Create `Apps/iOS/Fight/FightPreviewData.swift`:

```swift
import IronroadAppOrchestration
import IronroadCore

extension FightSession {
    /// A local fight for previews and the demo launch argument: no server, no seed issued, nothing recorded.
    static func preview(species: SpeciesID = "anvil", level: Int = 40, revealState: RevealState = .encountered) -> FightSession {
        var levels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
        levels[.prayer] = 40
        let character = CombatStatistics.project(levelsBySkill: levels)
        let input = FightInput(
            character: character, weapon: nil, armourDefence: 0,
            prayersUnlocked: PrayerRegistry.unlocked(atLevel: character.prayer).map(\.id),
            bag: [ItemStack(itemID: "stew", quantity: 3), ItemStack(itemID: "strength_draught", quantity: 1)],
            speciesID: species, seed: 4, rulesVersion: CombatRules.default.schemaVersion
        )
        let ticket = FightTicketPayload(fightID: 0, seed: SeedHex.encode(4), input: input,
                                        species: SpeciesRegistry.species(species)!)
        // The registry guarantees the species and the rules version is the default's.
        return try! FightSession(ticket: ticket, revealState: revealState)
    }
}
```

The app targets compile `Apps/Shared/Orchestration` directly, so `import IronroadAppOrchestration` is only needed if the project exposes it as a module; if the build reports "no such module", delete the import line (the types are in the same target).

- [ ] **Step 3: The plates, the panel and the line**

Create `Apps/iOS/Fight/FightEnemyPlate.swift`:

```swift
import IronroadCore
import SwiftUI

struct FightEnemyPlate: View {
    let session: FightSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(session.species.name.uppercased())
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.levelUp)
                Text("TIER \(session.species.tier)")
                    .font(IronroadStyle.gameFont(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
                Spacer()
            }
            HStack(spacing: 8) {
                FightBar(bar: session.enemyHitPoints, tint: IronroadStyle.decay)
                Text("\(session.enemyHitPoints.current) / \(session.enemyHitPoints.maximum)")
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.cream)
                    .monospacedDigit()
            }
            HStack(spacing: 6) {
                Text(traitText)
                    .font(IronroadStyle.gameFont(size: 10))
                    .tracking(0.6)
                    .foregroundStyle(IronroadStyle.header)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                ForEach(session.enemyConditions, id: \.self) { condition in
                    Label(condition, systemImage: "sparkles")
                        .font(IronroadStyle.gameFont(size: 10))
                        .foregroundStyle(IronroadStyle.levelUp)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: 7_100)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier("phone.fight.enemy")
    }

    private var traitText: String {
        let line = session.traitLine
        let weak = line.weakness.map { "WEAK: \($0.uppercased())" } ?? "WEAK: ?"
        let resists = line.resistances.map { "RESISTS: \($0.map { $0.uppercased() }.joined(separator: ", "))" } ?? "RESISTS: ?"
        return "\(line.lean.uppercased()) • \(weak) • \(resists)"
    }

    private var accessibilityLabel: String {
        var parts = [
            "\(session.species.name), tier \(session.species.tier)",
            "\(session.enemyHitPoints.current) of \(session.enemyHitPoints.maximum) hit points",
            session.traitLine.lean.lowercased()
        ]
        parts.append(session.traitLine.weakness.map { "weak to \($0.lowercased())" } ?? "weakness unknown")
        parts += session.enemyConditions.map { $0.lowercased() }
        return parts.joined(separator: ", ")
    }
}

/// A thin bar in a dark trough, the same at both plates.
struct FightBar: View {
    let bar: FightSession.Bar
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(IronroadStyle.inset)
                Rectangle()
                    .fill(tint)
                    .frame(width: proxy.size.width * fraction)
            }
            .overlay(Rectangle().stroke(IronroadStyle.phoneBevelDark, lineWidth: 1))
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    private var fraction: CGFloat {
        guard bar.maximum > 0 else { return 0 }
        return CGFloat(max(0, min(bar.current, bar.maximum))) / CGFloat(bar.maximum)
    }
}

#Preview("Enemy plate") {
    FightEnemyPlate(session: .preview())
        .padding()
        .background(IronroadStyle.background)
}
```

Create `Apps/iOS/Fight/FightYourPlate.swift`:

```swift
import IronroadCore
import SwiftUI

struct FightYourPlate: View {
    let session: FightSession

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("You")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.levelUp)
            row(symbol: "heart.fill", tint: IronroadStyle.decayText) {
                FightBar(bar: session.hitPoints, tint: IronroadStyle.progress)
                    .frame(width: 92)
                numbers(session.hitPoints)
            }
            row(symbol: "wind", tint: IronroadStyle.fightStamina) {
                HStack(spacing: 2) {
                    ForEach(0..<max(session.stamina.maximum, 1), id: \.self) { index in
                        Circle()
                            .fill(index < session.stamina.current ? IronroadStyle.fightStamina : IronroadStyle.subdued)
                            .frame(width: 7, height: 7)
                    }
                }
                numbers(session.stamina)
            }
            row(symbol: "sparkle", tint: IronroadStyle.fightChi) {
                FightBar(bar: session.chi, tint: IronroadStyle.fightChi)
                    .frame(width: 92)
                numbers(session.chi)
            }
            if session.block > 0 || !session.conditions.isEmpty {
                HStack(spacing: 8) {
                    if session.block > 0 {
                        Label("BLOCK \(session.block)", systemImage: "shield.fill")
                            .foregroundStyle(IronroadStyle.fightGuard)
                    }
                    ForEach(session.conditions, id: \.self) { condition in
                        Label(condition, systemImage: "sun.max.fill")
                            .foregroundStyle(IronroadStyle.fightChi)
                    }
                }
                .font(IronroadStyle.gameFont(size: 10))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: 7_200)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier("phone.fight.you")
    }

    private func row<Content: View>(symbol: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 14)
            content()
        }
    }

    private func numbers(_ bar: FightSession.Bar) -> some View {
        Text("\(bar.current) / \(bar.maximum)")
            .font(IronroadStyle.gameFont(size: 12))
            .foregroundStyle(IronroadStyle.cream)
            .monospacedDigit()
    }

    private var accessibilityLabel: String {
        var parts = [
            "You: \(session.hitPoints.current) of \(session.hitPoints.maximum) hit points",
            "Stamina \(session.stamina.current) of \(session.stamina.maximum)",
            "Chi \(session.chi.current) of \(session.chi.maximum)"
        ]
        if session.block > 0 { parts.append("Block \(session.block)") }
        parts += session.conditions.map { $0.lowercased() }
        return parts.joined(separator: ", ")
    }
}

#Preview("Your plate") {
    FightYourPlate(session: .preview())
        .padding()
        .background(IronroadStyle.background)
}
```

Create `Apps/iOS/Fight/FightIntentPanel.swift`:

```swift
import SwiftUI

struct FightIntentPanel: View {
    let panel: FightSession.IntentPanel

    var body: some View {
        VStack(spacing: 4) {
            Text("INTENT")
                .font(IronroadStyle.gameFont(size: 11))
                .tracking(1)
                .foregroundStyle(IronroadStyle.header)
            if let tell {
                Text(tell)
                    .font(.system(size: 12, design: .serif))
                    .italic()
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            switch panel {
            case .staggered:
                Image(systemName: "sparkles")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(IronroadStyle.levelUp)
                Text("Staggered")
                    .font(IronroadStyle.gameFont(size: 12))
                    .foregroundStyle(IronroadStyle.cream)
            case .unknown:
                Text("?")
                    .font(IronroadStyle.gameFont(size: 30))
                    .foregroundStyle(IronroadStyle.cream)
                Text("Unknown")
                    .font(IronroadStyle.gameFont(size: 12))
                    .foregroundStyle(IronroadStyle.muted)
            case .revealed(let move, let gloss, _):
                Label(move, systemImage: "bolt.fill")
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.decayText)
                Text(gloss)
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(8)
        .frame(width: 118)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: 7_300)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier("phone.fight.intent")
    }

    private var tell: String? {
        switch panel {
        case .staggered: nil
        case .unknown(let tell): tell
        case .revealed(_, _, let tell): tell
        }
    }

    private var accessibilityLabel: String {
        switch panel {
        case .staggered: "Intent: staggered, it makes no move"
        case .unknown(let tell): "Intent unknown" + (tell.map { ". \($0)" } ?? "")
        case .revealed(let move, let gloss, let tell): "Intent: \(move). \(gloss)" + (tell.map { " \($0)" } ?? "")
        }
    }
}

#Preview("Intent") {
    VStack {
        FightIntentPanel(panel: .unknown(tell: "The Anvil rears up."))
        FightIntentPanel(panel: .revealed(move: "Hammerfall", gloss: "Big damage, unless blocked.", tell: "The Anvil rears up."))
        FightIntentPanel(panel: .staggered)
    }
    .padding()
    .background(IronroadStyle.background)
}
```

Create `Apps/iOS/Fight/FightTellLine.swift`:

```swift
import SwiftUI

/// The parchment strip under the stage: one sentence, the latest.
struct FightTellLine: View {
    let text: String

    var body: some View {
        Text(text.isEmpty ? " " : text)
            .font(.system(size: 14, design: .serif))
            .italic()
            .foregroundStyle(IronroadStyle.darkLabel)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(IronroadStyle.cream)
            .overlay(Rectangle().stroke(IronroadStyle.phoneBevelDark, lineWidth: 1.5))
            .accessibilityLabel(text.isEmpty ? "Your turn" : text)
            .accessibilityIdentifier("phone.fight.tell")
    }
}
```

- [ ] **Step 4: The stage**

Create `Apps/iOS/Fight/FightStageView.swift`:

```swift
import IronroadCore
import SwiftUI

/// The forge: backdrop, the enemy centre-right on an ember ring, you from
/// behind bottom-left, your plate and the intent panel over the corners, and
/// the hit splashes. Reduce Motion holds poses and drops the transitions.
struct FightStageView: View {
    let session: FightSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                backdrop
                Ellipse()
                    .fill(IronroadStyle.lagging.opacity(0.28))
                    .frame(width: size.width * 0.42, height: size.height * 0.10)
                    .blur(radius: 6)
                    .position(x: size.width * 0.66, y: size.height * 0.62)
                enemyFigure
                    .frame(width: size.width * 0.34, height: size.height * 0.56)
                    .position(x: size.width * 0.66, y: size.height * 0.40)
                characterFigure
                    .frame(width: size.width * 0.26, height: size.height * 0.50)
                    .position(x: size.width * 0.30, y: size.height * 0.60)
                // Splashes are siblings positioned in stage coordinates, not
                // overlays on the figures, so they sit above each head.
                if let splash = enemySplash {
                    FightSplash(text: splash.text, tint: splash.tint)
                        .position(x: size.width * 0.66, y: size.height * 0.12)
                }
                if let splash = characterSplash {
                    FightSplash(text: splash.text, tint: splash.tint)
                        .position(x: size.width * 0.30, y: size.height * 0.32)
                }
                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        FightYourPlate(session: session)
                        Spacer()
                        FightIntentPanel(panel: session.intentPanel)
                    }
                    .padding(8)
                }
            }
            .id(session.state.events.count)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: session.state.events.count)
        }
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.fight.stage")
    }

    private var backdrop: some View {
        LinearGradient(
            colors: [IronroadStyle.inset, IronroadStyle.background, IronroadStyle.phoneRail.opacity(0.7)],
            startPoint: .top, endPoint: .bottom
        )
    }

    @ViewBuilder
    private var enemyFigure: some View {
        let art = session.species.art
        Group {
            if UIImage(named: art) != nil {
                Image(art).resizable().scaledToFit()
            } else {
                PixelIcon(rows: FightPixelArt.enemySilhouette)
                    .foregroundStyle(IronroadStyle.subdued)
            }
        }
        .scaleEffect(session.state.pendingTell != nil && !reduceMotion ? 1.06 : 1)
        .rotationEffect(.degrees(session.state.enemyStaggered && !reduceMotion ? -8 : 0))
        .opacity(session.state.enemyStaggered ? 0.85 : 1)
        .accessibilityLabel(session.species.name + (session.state.enemyStaggered ? ", staggered" : ""))
    }

    private var characterFigure: some View {
        Image("WorldMapAvatar")
            .resizable()
            .interpolation(.none)
            .scaledToFit()
            .accessibilityLabel("You")
    }

    private struct Splash: Equatable {
        let text: String
        let tint: Color
    }

    private var enemySplash: Splash? {
        for event in session.latestEvents.reversed() {
            if case .attacked(actor: .character, _, let hit, let damage, let critical, let effectiveness) = event {
                guard hit else { return Splash(text: "MISS", tint: IronroadStyle.muted) }
                var text = "\(damage)"
                if critical { text += " CRIT" }
                switch effectiveness {
                case .superEffective?: text += "\nSUPER EFFECTIVE"
                case .notVeryEffective?: text += "\nNOT VERY EFFECTIVE"
                default: break
                }
                return Splash(text: text, tint: critical ? IronroadStyle.levelUp : IronroadStyle.decayText)
            }
        }
        return nil
    }

    private var characterSplash: Splash? {
        var absorbed: Int?
        for event in session.latestEvents.reversed() {
            if case .blocked(let points) = event { absorbed = points }
            if case .attacked(actor: .enemy, _, let hit, let damage, _, _) = event {
                guard hit else { return Splash(text: "MISS", tint: IronroadStyle.muted) }
                if let absorbed {
                    return Splash(text: "BLOCKED \(absorbed)" + (damage > 0 ? "\n\(damage)" : ""), tint: IronroadStyle.fightGuard)
                }
                return Splash(text: "\(damage)", tint: IronroadStyle.decayText)
            }
        }
        return nil
    }
}

/// A number or a word that lands on a figure.
struct FightSplash: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: 18))
            .multilineTextAlignment(.center)
            .foregroundStyle(tint)
            .shadow(color: .black.opacity(0.9), radius: 1, x: 1, y: 1)
            .accessibilityLabel(text.replacingOccurrences(of: "\n", with: ", ").lowercased())
    }
}

#Preview("Stage") {
    FightStageView(session: .preview())
        .frame(width: 348, height: 240)
        .background(IronroadStyle.background)
}
```

- [ ] **Step 5: Regenerate the project and build**

```sh
xcodegen generate
git diff --stat -- Ironroad.xcodeproj
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: the diff touches only `project.pbxproj` (the seven new files under `Apps/iOS/Fight`); both builds succeed. If `IronroadStyle.fightGuard` fails on watchOS, the token file is shared and the fix is the same file, not a `#if`.

- [ ] **Step 6: Full suite and commit**

Run: `./scripts/test.sh` — PASS, 916 (unchanged).

```bash
git add Apps/Shared/IronroadStyle.swift Apps/iOS/Fight/FightPixelArt.swift Apps/iOS/Fight/FightPreviewData.swift Apps/iOS/Fight/FightEnemyPlate.swift Apps/iOS/Fight/FightYourPlate.swift Apps/iOS/Fight/FightIntentPanel.swift Apps/iOS/Fight/FightTellLine.swift Apps/iOS/Fight/FightStageView.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Draw the fight's stage, plates, intent panel and tell line"
```

---

### Task 9: The hand, the actions, the strip and the screen

**Parallelism:** depends on Task 8.

**Files:**
- Create: `Apps/iOS/Fight/FightCardView.swift`, `Apps/iOS/Fight/FightHandView.swift`, `Apps/iOS/Fight/FightActionRow.swift`, `Apps/iOS/Fight/FightLoadoutStrip.swift`, `Apps/iOS/Fight/FightScreen.swift`
- Modify: `Ironroad.xcodeproj/project.pbxproj` (regenerated)

**Interfaces:**
- Consumes: Task 8's views, `FightSession.HandEntry`, `.PrayerEntry`, `.ProtectItemPerk`, `FightPixelArt`, `FightIdentifiers`.
- Produces: `FightCardView(entry:play:)`, `FightHandView(entries:play:)`, `FightActionRow(session:endTurn:flee:)`, `FightLoadoutStrip(session:setPrayer:)`, `FightScreen(session:play:setPrayer:endTurn:flee:)`.

**Why:** the reference frame's bottom half. Cards are large buttons with a cost, a kind and one effect line; End Turn is prominent; Flee shows its lock and level; the strip shows the weapon and the armour the fight reads and the prayer row with lit seals and drains.

- [ ] **Step 1: The card and the hand**

Create `Apps/iOS/Fight/FightCardView.swift`:

```swift
import IronroadCore
import SwiftUI

struct FightCardView: View {
    let entry: FightSession.HandEntry
    let play: () -> Void

    private var card: Card { entry.card }

    var body: some View {
        Button(action: play) {
            VStack(spacing: 4) {
                HStack {
                    costBadge
                    Spacer()
                    if let count = card.count {
                        Text("×\(count)")
                            .font(IronroadStyle.gameFont(size: 11))
                            .foregroundStyle(IronroadStyle.cream)
                    }
                }
                PixelIcon(rows: FightPixelArt.rows(for: card))
                    .frame(width: 44, height: 44)
                Text(card.name.uppercased())
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 3) {
                    Text(card.kind.displayName.uppercased())
                    if let type = card.damageType {
                        PixelIcon(rows: FightPixelArt.rows(for: type))
                            .frame(width: 9, height: 9)
                    }
                }
                .font(IronroadStyle.gameFont(size: 9))
                .tracking(0.8)
                .foregroundStyle(tint)
                Text(card.effect)
                    .font(.system(size: 10))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            .padding(6)
            .frame(width: 88, height: 146)
            .stoneSurface(IronroadStyle.well, border: tint.opacity(entry.isPlayable ? 0.9 : 0.35), cornerRadius: 6, seed: seed)
            .opacity(entry.isPlayable ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!entry.isPlayable)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(entry.isPlayable ? "" : (entry.isAffordable ? "unavailable this turn" : "unaffordable"))
        .accessibilityHint(card.id == .catchBreath ? "Ends your turn" : "Plays the card")
        .accessibilityIdentifier(FightIdentifiers.card(card.id))
    }

    private var costBadge: some View {
        HStack(spacing: 2) {
            Image(systemName: "wind")
                .font(.system(size: 9, weight: .bold))
            Text("\(card.staminaCost)")
                .font(IronroadStyle.gameFont(size: 12))
        }
        .foregroundStyle(entry.isAffordable ? IronroadStyle.fightStamina : IronroadStyle.decayText)
    }

    private var tint: Color {
        switch card.kind {
        case .attack: IronroadStyle.decayText
        case .guard: IronroadStyle.fightGuard
        case .skill: IronroadStyle.fightSkill
        case .food, .potion: IronroadStyle.progress
        }
    }

    private var seed: UInt64 {
        switch card.id {
        case .attack(let index): 7_400 + UInt64(index)
        case .block: 7_402
        case .catchBreath: 7_403
        case .eat(let item): 7_410 + UInt64(item.rawValue.utf8.count)
        case .drink(let item): 7_430 + UInt64(item.rawValue.utf8.count)
        }
    }

    private var accessibilityLabel: String {
        var parts = ["\(card.name), \(card.kind.displayName.lowercased())"]
        if let type = card.damageType { parts.append(type.cardLabel.lowercased()) }
        parts.append("costs \(card.staminaCost) Stamina")
        parts.append(card.effect)
        if let count = card.count { parts.append("\(count) left") }
        return parts.joined(separator: ", ")
    }
}

#Preview("Cards") {
    HStack {
        ForEach(FightSession.preview().hand) { entry in
            FightCardView(entry: entry) {}
        }
    }
    .padding()
    .background(IronroadStyle.background)
}
```

Create `Apps/iOS/Fight/FightHandView.swift`:

```swift
import IronroadCore
import SwiftUI

/// The fixed hand, one row, scrolling sideways only if it must.
struct FightHandView: View {
    let entries: [FightSession.HandEntry]
    let play: (CardID) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(entries) { entry in
                    FightCardView(entry: entry) { play(entry.card.id) }
                }
            }
            .padding(.horizontal, 4)
        }
        .scrollIndicators(.hidden)
        .frame(height: 150)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your hand")
        .accessibilityIdentifier("phone.fight.hand")
    }
}
```

- [ ] **Step 2: The actions and the strip**

Create `Apps/iOS/Fight/FightActionRow.swift`:

```swift
import SwiftUI

/// End Turn, always; Flee, locked with its level below the escape threshold.
/// The button says FLEE because "run" is a banned display word; the mechanic
/// keeps the name Run.
struct FightActionRow: View {
    let session: FightSession
    let endTurn: () -> Void
    let flee: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: endTurn) {
                Text("END TURN")
                    .font(IronroadStyle.gameFont(size: 18))
                    .tracking(1)
                    .foregroundStyle(IronroadStyle.levelUp)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                    .skillTileSurface(colour: IronroadStyle.phoneSelectedTile, seed: 7_500, cornerCut: 7)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End turn")
            .accessibilityHint("The enemy makes its move")
            .accessibilityIdentifier("phone.fight.end-turn")

            Button(action: flee) {
                HStack(spacing: 6) {
                    if session.fleeLocked {
                        Image(systemName: "lock.fill")
                        Text("\(session.fleeLevel)")
                    } else {
                        Text("FLEE")
                    }
                }
                .font(IronroadStyle.gameFont(size: 15))
                .foregroundStyle(session.fleeLocked ? IronroadStyle.subdued : IronroadStyle.cream)
                .frame(width: 92, height: 44)
                .contentShape(Rectangle())
                .skillTileSurface(colour: IronroadStyle.frame, seed: 7_501, cornerCut: 7)
            }
            .buttonStyle(.plain)
            .disabled(session.fleeLocked)
            .accessibilityLabel(session.fleeLocked ? "Flee, locked, needs escape \(session.fleeLevel)" : "Flee")
            .accessibilityHint(session.fleeLocked ? "" : "Rolls to get away; a failed roll ends your turn")
            .accessibilityIdentifier("phone.fight.flee")
        }
    }
}
```

Create `Apps/iOS/Fight/FightLoadoutStrip.swift`:

```swift
import IronroadCore
import SwiftUI

/// Where the hand comes from: the weapon and armour the fight reads, and the
/// prayer row with lit seals, drains, locks and the Protect Item perk.
struct FightLoadoutStrip: View {
    let session: FightSession
    let setPrayer: (PrayerID, Bool) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            box(title: "EQUIPPED", seed: 7_600) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(weaponName)
                        .font(IronroadStyle.gameFont(size: 12))
                        .foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("ARMOUR \(session.state.input.armourDefence)")
                        .font(IronroadStyle.gameFont(size: 10))
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .frame(width: 104)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Equipped: \(weaponName), armour \(session.state.input.armourDefence)")

            box(title: "PRAYERS", seed: 7_601) {
                HStack(spacing: 6) {
                    ForEach(session.prayers) { entry in
                        seal(for: entry)
                    }
                    perkSeal
                }
            }
        }
        .accessibilityIdentifier("phone.fight.loadout")
    }

    private var weaponName: String {
        session.state.input.weapon.flatMap { ItemCatalog.item($0)?.name } ?? "Bare hands"
    }

    private func box<Content: View>(title: String, seed: UInt64, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 10))
                .tracking(1)
                .foregroundStyle(IronroadStyle.header)
            content()
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: seed)
    }

    private func seal(for entry: FightSession.PrayerEntry) -> some View {
        Button {
            setPrayer(entry.prayer.id, !entry.isLit)
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    Circle()
                        .fill(entry.isLit ? IronroadStyle.selectedTile : IronroadStyle.well)
                        .overlay(Circle().stroke(entry.isLit ? IronroadStyle.fightChi : IronroadStyle.subdued, lineWidth: 1.5))
                        .shadow(color: entry.isLit ? IronroadStyle.fightChi.opacity(0.8) : .clear, radius: 6)
                    if entry.isUnlocked {
                        PixelIcon(rows: FightPixelArt.halo)
                            .frame(width: 18, height: 18)
                            .opacity(entry.isLit ? 1 : 0.55)
                    } else {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(IronroadStyle.subdued)
                    }
                }
                .frame(width: 32, height: 32)
                Text(entry.isUnlocked ? "\(entry.prayer.drain)" : "\(entry.prayer.unlockLevel)")
                    .font(IronroadStyle.gameFont(size: 10))
                    .foregroundStyle(entry.isUnlocked ? IronroadStyle.cream : IronroadStyle.subdued)
            }
            .opacity(entry.isUnlocked && (entry.isLit || entry.canLight) ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!entry.isUnlocked || (!entry.isLit && !entry.canLight))
        .accessibilityLabel(sealLabel(entry))
        .accessibilityValue(entry.isLit ? "lit" : "")
        .accessibilityAddTraits(entry.isLit ? .isSelected : [])
        .accessibilityIdentifier(FightIdentifiers.prayer(entry.prayer.id))
    }

    private func sealLabel(_ entry: FightSession.PrayerEntry) -> String {
        guard entry.isUnlocked else { return "\(entry.prayer.name), locked, needs prayer \(entry.prayer.unlockLevel)" }
        var label = "\(entry.prayer.name), drains \(entry.prayer.drain) Chi a turn"
        if !entry.isLit && !entry.canLight { label += ", not enough Chi" }
        return label
    }

    private var perkSeal: some View {
        let perk = session.protectItem
        return VStack(spacing: 2) {
            ZStack {
                Circle()
                    .fill(perk.isEarned ? IronroadStyle.selectedTile : IronroadStyle.well)
                    .overlay(Circle().stroke(perk.isEarned ? IronroadStyle.fightChi : IronroadStyle.subdued, lineWidth: 1.5))
                    .shadow(color: perk.isEarned ? IronroadStyle.fightChi.opacity(0.8) : .clear, radius: 6)
                Image(systemName: perk.isEarned ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(perk.isEarned ? IronroadStyle.fightChi : IronroadStyle.subdued)
            }
            .frame(width: 32, height: 32)
            Text(perk.isEarned ? "KEPT" : "\(perk.level)")
                .font(IronroadStyle.gameFont(size: 10))
                .foregroundStyle(perk.isEarned ? IronroadStyle.fightChi : IronroadStyle.subdued)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(perk.isEarned
            ? "Protect Item: a fourth item is kept on death"
            : "Protect Item, locked, needs prayer \(perk.level)")
        .accessibilityIdentifier("phone.fight.protect-item")
    }
}
```

- [ ] **Step 3: The screen**

Create `Apps/iOS/Fight/FightScreen.swift`:

```swift
import IronroadCore
import SwiftUI

/// The fight inside the map well, band by band as the reference frame has it.
struct FightScreen: View {
    let session: FightSession
    let play: (CardID) -> Void
    let setPrayer: (PrayerID, Bool) -> Void
    let endTurn: () -> Void
    let flee: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            FightEnemyPlate(session: session)
            FightStageView(session: session)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .top) {
                    Text("TURN \(session.turn)")
                        .font(IronroadStyle.gameFont(size: 12))
                        .tracking(1)
                        .foregroundStyle(IronroadStyle.cream)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 3, seed: 7_700)
                        .padding(.top, 4)
                        .accessibilityLabel("Turn \(session.turn)")
                        .accessibilityIdentifier("phone.fight.turn")
                }
            FightTellLine(text: session.tellLine)
            FightHandView(entries: session.hand, play: play)
            FightActionRow(session: session, endTurn: endTurn, flee: flee)
            FightLoadoutStrip(session: session, setPrayer: setPrayer)
        }
        .padding(6)
        .background(IronroadStyle.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.fight.screen")
    }
}

#Preview("Fight") {
    FightScreen(session: .preview(), play: { _ in }, setPrayer: { _, _ in }, endTurn: {}, flee: {})
        .frame(width: 348, height: 675)
}
```

- [ ] **Step 4: Regenerate, build, commit**

```sh
xcodegen generate
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: succeeds. Open the `Fight` preview in Xcode if available and check the six bands fit in 348 by 675 without the hand scrolling for four cards; if the strip's seals overflow at 348 wide, reduce the seal to 28 points, not the count.

Run: `./scripts/test.sh` — PASS, 916.

```bash
git add Apps/iOS/Fight/FightCardView.swift Apps/iOS/Fight/FightHandView.swift Apps/iOS/Fight/FightActionRow.swift Apps/iOS/Fight/FightLoadoutStrip.swift Apps/iOS/Fight/FightScreen.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Draw the hand, End Turn and Flee, the loadout strip and the fight screen"
```

---

### Task 10: The coordinator, the encounter, the Bag tab, the endings and the shell

**Parallelism:** depends on Tasks 6, 7, 9, and on the previous plan's Task 22 (`WorldMapNode.Kind.den`, `speciesID`). Last code task; it makes the goal sentence true.

**Files:**
- Create: `Apps/iOS/Fight/PhoneFightCoordinator.swift`, `Apps/iOS/Fight/FightEncounterCard.swift`, `Apps/iOS/Fight/FightBagScreen.swift`, `Apps/iOS/Fight/FightEndingView.swift`
- Modify: `Apps/iOS/PhoneRootScreen.swift`, `Apps/iOS/WorldMap/WorldMapView.swift`, `Apps/iOS/WorldMap/WorldMapNodeMarker.swift`, `Apps/Shared/Orchestration/WorldMapRegion.swift` (the boss node names its species), `Tests/iOSUITests/IronroadUISmokeTests.swift`, `Ironroad.xcodeproj/project.pbxproj` (regenerated)

**Interfaces:**
- Consumes: `SkillsAPIClient.openFight/submitFight/fightRecords` (Task 6), `FightSession` (Task 7), `FightScreen` (Task 9), `ShellDestination.bottomRow(inFight:)`, `ShellOverlayPresentation`, `ConnectionSettings.configuration`/`.writeConfiguration`.
- Produces: `PhoneFightCoordinator` (`phase`, `isInFight`, `session`, `beginEncounter(speciesID:)`, `fight()`, `cancelEncounter()`, `play(_:)`, `setPrayer(_:lit:)`, `endTurn()`, `flee()`, `retrySubmit()`, `dismissEnding()`, `static demo()`); `FightEncounterCard`, `FightBagScreen`, `FightEndingView`; `WorldMapView(region:avatarLegIndex:obscuredBottomFraction:onSelectNode:)`; `WorldMapNodeMarker(node:isReached:onTap:)`; launch argument `--ironroad-demo-fight`.

**Why:** the spec's *Interface* and *Ending*, and invariant 9 (risk shown before committing) through the encounter card. The fight is opened on the server before the card shows, so the card reads the real ticket: the character's numbers, the species, and the compendium's reveal. Backing out leaves an open row that is never submitted, which records nothing and reveals nothing.

- [ ] **Step 1: The coordinator**

Create `Apps/iOS/Fight/PhoneFightCoordinator.swift`:

```swift
import Foundation
import IronroadCore

/// Owns the fight's phase and its two network calls: open, then submit.
/// Everything in between is `FightSession`, offline.
@MainActor
final class PhoneFightCoordinator: ObservableObject {
    enum Phase: Equatable {
        case idle
        case opening(speciesID: String)
        case encounter(FightTicketPayload, RevealState)
        case fighting(FightSession)
        case submitting(FightSession)
        case submitFailed(FightSession, String)
        /// A nil result is the demo: the fight was local and nothing was recorded.
        case ended(FightSession, FightResultPayload?)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle

    private let settings: ConnectionSettings?
    private let isDemo: Bool

    init(settings: ConnectionSettings) {
        self.settings = settings
        isDemo = false
    }

    private init(demo session: FightSession) {
        settings = nil
        isDemo = true
        phase = .fighting(session)
    }

    /// A local fight against a bandit for previews, the demo launch argument
    /// and the UI smoke test. No server, no seed issued, nothing recorded.
    static func demo(species: SpeciesID = "moor_bandit") -> PhoneFightCoordinator {
        PhoneFightCoordinator(demo: .preview(species: species, level: 40, revealState: .encountered))
    }

    var isInFight: Bool {
        switch phase {
        case .fighting, .submitting, .submitFailed, .ended: true
        case .idle, .opening, .encounter, .failed: false
        }
    }

    var session: FightSession? {
        switch phase {
        case .fighting(let session), .submitting(let session), .submitFailed(let session, _), .ended(let session, _):
            session
        default:
            nil
        }
    }

    // MARK: Opening

    func beginEncounter(speciesID: String) async {
        guard case .idle = phase else { return }
        phase = .opening(speciesID: speciesID)
        do {
            let client = try client()
            let ticket = try await client.openFight(speciesID: speciesID)
            let reveal = (try? await client.fightRecords())?
                .records.first { $0.speciesID == speciesID }?.revealState ?? .undiscovered
            guard case .opening = phase else { return }
            phase = .encounter(ticket, reveal)
        } catch {
            phase = .failed(message(for: error))
        }
    }

    func fight() {
        guard case .encounter(let ticket, let reveal) = phase else { return }
        do {
            phase = .fighting(try FightSession(ticket: ticket, revealState: reveal))
        } catch {
            phase = .failed(message(for: error))
        }
    }

    func cancelEncounter() {
        if case .encounter = phase { phase = .idle }
        if case .failed = phase { phase = .idle }
    }

    // MARK: Plays

    func play(_ card: CardID) { mutate { try $0.play(card) } }
    func setPrayer(_ prayerID: PrayerID, lit: Bool) { mutate { try $0.setPrayer(prayerID, lit: lit) } }
    func endTurn() { mutate { try $0.endTurn() } }
    func flee() { mutate { try $0.flee() } }

    private func mutate(_ body: (inout FightSession) throws -> Void) {
        guard case .fighting(var session) = phase else { return }
        do {
            try body(&session)
        } catch {
            // The screen disables every illegal play; an error here is a race
            // between two taps and the state is unchanged.
            return
        }
        phase = .fighting(session)
        if session.isOver {
            Task { await submit(session) }
        }
    }

    // MARK: Ending

    private func submit(_ session: FightSession) async {
        if isDemo {
            phase = .ended(session, nil)
            return
        }
        phase = .submitting(session)
        do {
            guard let request = try session.submitRequest() else { return }
            let result = try await client().submitFight(
                fightID: session.fightID, plays: request.plays, fingerprint: request.fingerprint
            )
            phase = .ended(session, result)
        } catch {
            phase = .submitFailed(session, message(for: error))
        }
    }

    func retrySubmit() {
        guard case .submitFailed(let session, _) = phase else { return }
        Task { await submit(session) }
    }

    func dismissEnding() {
        switch phase {
        case .ended, .submitFailed, .failed: phase = .idle
        default: break
        }
    }

    // MARK: Client

    private func client() throws -> SkillsAPIClient {
        guard let settings,
              let read = settings.configuration,
              let write = settings.writeConfiguration,
              write.url == read.url
        else { throw SkillsAPIError.writeNotConfigured }
        return SkillsAPIClient(baseURL: read.url, readKey: read.key, appWriteKey: write.key)
    }

    private func message(for error: Error) -> String {
        if let apiError = error as? SkillsAPIError {
            if apiError == .conflict { return "This fight has already been played." }
            return apiError.errorDescription ?? "Something went wrong."
        }
        return error.localizedDescription
    }
}
```

If `SkillsAPIError` is not `Equatable`, compare with `if case .conflict = apiError`.

- [ ] **Step 2: The encounter card, the Bag tab and the endings**

Create `Apps/iOS/Fight/FightEncounterCard.swift`:

```swift
import IronroadCore
import SwiftUI

/// Risk before the fight (invariant 9): the species beside your own numbers,
/// the carried weapon's type against the weakness, and Flee's lock.
struct FightEncounterCard: View {
    let ticket: FightTicketPayload
    let revealState: RevealState
    let fight: () -> Void
    let walkOn: () -> Void

    private var species: Species { ticket.species }
    private var character: CombatStatistics { ticket.input.character }

    var body: some View {
        VStack(spacing: 10) {
            Text(species.name.uppercased())
                .font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(IronroadStyle.levelUp)
            Text("\(species.kind.uppercased()) • TIER \(species.tier)")
                .font(IronroadStyle.gameFont(size: 11))
                .tracking(1)
                .foregroundStyle(IronroadStyle.header)
            PixelIcon(rows: FightPixelArt.enemySilhouette)
                .frame(width: 72, height: 108)
                .foregroundStyle(revealState == .undiscovered ? IronroadStyle.inset : IronroadStyle.subdued)
            Text(traitLine)
                .font(IronroadStyle.gameFont(size: 11))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
            Divider().overlay(IronroadStyle.skillBevel)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
                GridRow { stat("HIT POINTS", character.hitPoints); stat("STAMINA", character.stamina) }
                GridRow { stat("CHI", character.chi); stat("MAX HIT", character.maxHit) }
                GridRow { stat("ACCURACY", character.accuracy); stat("DEFENCE", character.defence) }
            }
            Text(weaponLine)
                .font(.system(size: 12))
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)
            Text(fleeLine)
                .font(.system(size: 12))
                .foregroundStyle(character.escape < species.escapeThreshold ? IronroadStyle.decayText : IronroadStyle.muted)
            HStack(spacing: 8) {
                Button(action: walkOn) {
                    Text("WALK ON")
                        .font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(IronroadStyle.cream)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .skillTileSurface(colour: IronroadStyle.frame, seed: 7_800, cornerCut: 7)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.fight.encounter.walk-on")
                Button(action: fight) {
                    Text("FIGHT")
                        .font(IronroadStyle.gameFont(size: 18))
                        .foregroundStyle(IronroadStyle.levelUp)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .skillTileSurface(colour: IronroadStyle.phoneSelectedTile, seed: 7_801, cornerCut: 7)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.fight.encounter.fight")
            }
        }
        .padding(14)
        .frame(maxWidth: 320)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_802, shadow: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.fight.encounter")
    }

    private func stat(_ label: String, _ value: Int) -> some View {
        HStack(spacing: 6) {
            Text(label).font(IronroadStyle.gameFont(size: 10)).foregroundStyle(IronroadStyle.header)
            Text("\(value)").font(IronroadStyle.gameFont(size: 12)).foregroundStyle(IronroadStyle.cream)
        }
    }

    private var traitLine: String {
        let lean = FightCopy.lean(species.lean).uppercased()
        guard revealState != .undiscovered else { return "\(lean) • WEAK: ? • RESISTS: ?" }
        let resists = species.resistances.map { $0.cardLabel.uppercased() }.joined(separator: ", ")
        return "\(lean) • WEAK: \(species.weakness.cardLabel.uppercased()) • RESISTS: \(resists)"
    }

    private var weaponLine: String {
        let moves = FightHand.attackMoves(weapon: ticket.input.weapon)
        let name = ticket.input.weapon.flatMap { ItemCatalog.item($0)?.name } ?? "Bare hands"
        let types = Set(moves.map { $0.type.cardLabel.lowercased() }).sorted().joined(separator: " and ")
        guard revealState != .undiscovered else { return "\(name): \(types). Its weakness is unknown." }
        let super_ = moves.contains { $0.type == species.weakness }
        return "\(name): \(types). " + (super_ ? "It hits the weakness." : "It does not hit the weakness.")
    }

    private var fleeLine: String {
        character.escape < species.escapeThreshold
            ? "Flee is locked. It needs escape \(species.escapeThreshold)."
            : "Flee is open."
    }
}
```

Create `Apps/iOS/Fight/FightBagScreen.swift`:

```swift
import IronroadCore
import SwiftUI

/// The Bag tile's panel during a fight: food and potions as cards; a tap
/// plays one and closes the bag.
struct FightBagScreen: View {
    @ObservedObject var coordinator: PhoneFightCoordinator
    let onPlayed: () -> Void

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text("BAG")
                    .font(IronroadStyle.gameFont(size: 18))
                    .tracking(1)
                    .foregroundStyle(IronroadStyle.levelUp)
                if let session = coordinator.session, !session.bagCards.isEmpty {
                    Text("Food and potions. A play takes one and ends nothing.")
                        .font(.system(size: 12))
                        .foregroundStyle(IronroadStyle.muted)
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(session.bagCards) { entry in
                                FightCardView(entry: entry) {
                                    coordinator.play(entry.card.id)
                                    onPlayed()
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                } else {
                    Text("Nothing to eat or drink.")
                        .font(.system(size: 13))
                        .foregroundStyle(IronroadStyle.muted)
                }
                Spacer()
            }
            .padding(14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.fight.bag")
    }
}
```

Create `Apps/iOS/Fight/FightEndingView.swift`:

```swift
import IronroadCore
import SwiftUI

/// Spoils, the knock-out, or the flight, over the stage. The server has
/// already credited every drop and resolved the pile by the time this shows;
/// the overlay reveals, it does not decide.
struct FightEndingView: View {
    let session: FightSession
    let result: FightResultPayload?
    let isSubmitting: Bool
    let failure: String?
    let retry: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(banner)
                .font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(bannerTint)
                .multilineTextAlignment(.center)
            if isSubmitting {
                ProgressView().tint(IronroadStyle.cream)
                Text("Recording the fight.")
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.muted)
            } else if let failure {
                Text(failure)
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.decayText)
                    .multilineTextAlignment(.center)
                Button(action: retry) {
                    Text("TRY AGAIN")
                        .font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(IronroadStyle.levelUp)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .skillTileSurface(colour: IronroadStyle.phoneSelectedTile, seed: 7_900, cornerCut: 7)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.fight.ending.retry")
            } else {
                rows
            }
            if result == nil && !isSubmitting && failure == nil {
                Text("Demo. Nothing was recorded.")
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.subdued)
            }
            Button(action: dismiss) {
                Text("CONTINUE")
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(IronroadStyle.cream)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .skillTileSurface(colour: IronroadStyle.frame, seed: 7_901, cornerCut: 7)
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)
            .accessibilityIdentifier("phone.fight.ending.continue")
        }
        .padding(14)
        .frame(maxWidth: 320)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_902, shadow: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.fight.ending")
    }

    private var banner: String {
        switch session.outcome {
        case .won?: "SPOILS"
        case .knockedOut?: "YOU WERE KNOCKED OUT"
        case .fled?: "YOU GET AWAY"
        case nil: ""
        }
    }

    private var bannerTint: Color {
        if case .knockedOut? = session.outcome { return IronroadStyle.decayText }
        return IronroadStyle.levelUp
    }

    @ViewBuilder
    private var rows: some View {
        switch session.outcome {
        case .won(let drops)?:
            stacks(drops, empty: "Nothing fell.")
        case .knockedOut?:
            if let result {
                Text("KEPT").font(IronroadStyle.gameFont(size: 11)).foregroundStyle(IronroadStyle.header)
                stacks(result.kept, empty: "Nothing.")
                Text("LEFT WHERE YOU FELL").font(IronroadStyle.gameFont(size: 11)).foregroundStyle(IronroadStyle.header)
                stacks(result.dropped, empty: "Nothing.")
                Text("You wake at the last campfire.")
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.muted)
            }
        case .fled?:
            Text("\(session.species.name) is where it was.")
                .font(.system(size: 12))
                .foregroundStyle(IronroadStyle.muted)
        case nil:
            EmptyView()
        }
    }

    private func stacks(_ stacks: [ItemStack], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if stacks.isEmpty {
                Text(empty).font(.system(size: 12)).foregroundStyle(IronroadStyle.muted)
            }
            ForEach(stacks, id: \.self) { stack in
                HStack {
                    Text(ItemCatalog.item(stack.itemID)?.name ?? stack.itemID.rawValue)
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer()
                    Text("×\(stack.quantity)")
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.levelUp)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
```

- [ ] **Step 3: A node can be fought when you stand on it**

In `Apps/Shared/Orchestration/WorldMapRegion.swift`, in `WorldMapRegion.lowlands`, give the boss node its species: the `anvil` node's initialiser gains `speciesID: "anvil"` (the parameter the previous plan's Task 22 added). If `WorldMapRegionTests` compares that node field by field, add `speciesID: "anvil"` to the expectation.

In `Apps/iOS/WorldMap/WorldMapNodeMarker.swift`, add `let onTap: (() -> Void)?` after `isReached`, move the existing `ZStack` (the circle and the glyph, without the accessibility modifiers) into a private `marker` property, and make the body:

```swift
    var body: some View {
        Group {
            if let onTap {
                Button(action: onTap) { marker }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the encounter")
            } else {
                marker
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(onTap != nil ? .isButton : [])
        .accessibilityIdentifier("phone.map.node.\(node.id)")
    }
```

Keep the label text and the `phone.map.node.<id>` identifier exactly as they are; the smoke test reads them.

In `Apps/iOS/WorldMap/WorldMapView.swift`, add `let onSelectNode: (WorldMapNode) -> Void` after `obscuredBottomFraction`, and in the `ForEach(revealed)` pass

```swift
                        onTap: node.speciesID != nil && node.legIndex == avatarLegIndex
                            ? { onSelectNode(node) } : nil
```

- [ ] **Step 4: The shell**

In `Apps/iOS/PhoneRootScreen.swift`:

1. Add `@StateObject private var fight: PhoneFightCoordinator` after `equipmentModel`, and in `init`, next to the equipment model:

```swift
        #if DEBUG
        let demoFight = CommandLine.arguments.contains("--ironroad-demo-fight")
        #else
        let demoFight = false
        #endif
        let coordinator = demoFight ? PhoneFightCoordinator.demo() : PhoneFightCoordinator(settings: settings)
        _fight = StateObject(wrappedValue: coordinator)
```

2. Wrap the top `PhoneFrameNavigationBar` in `if !fight.isInFight { … }`.

3. In the well's `ZStack`, replace the `WorldMapView(...)` call with:

```swift
                                if let session = fight.session {
                                    FightScreen(
                                        session: session,
                                        play: { fight.play($0) },
                                        setPrayer: { fight.setPrayer($0, lit: $1) },
                                        endTurn: { fight.endTurn() },
                                        flee: { fight.flee() }
                                    )
                                } else {
                                    WorldMapView(
                                        region: .lowlands,
                                        avatarLegIndex: avatarLegIndex,
                                        obscuredBottomFraction: obscuredBottomFraction(
                                            viewportHeight: wellProxy.size.height
                                        ),
                                        onSelectNode: { node in
                                            guard let speciesID = node.speciesID else { return }
                                            shell.dismiss()
                                            Task { await fight.beginEncounter(speciesID: speciesID) }
                                        }
                                    )
                                    .accessibilityHidden(!shell.mapIsVisible)
                                }
```

and after the `PhoneShellOverlay(...) { … }` block, still inside the well's `ZStack`, add the fight's own overlays:

```swift
                                fightOverlay
```

with, as a new private property:

```swift
    @ViewBuilder
    private var fightOverlay: some View {
        switch fight.phase {
        case .opening:
            ProgressView().tint(IronroadStyle.cream)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.5))
                .accessibilityLabel("Opening the fight")
        case .encounter(let ticket, let reveal):
            FightEncounterCard(ticket: ticket, revealState: reveal,
                               fight: { fight.fight() }, walkOn: { fight.cancelEncounter() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.6))
        case .submitting(let session):
            FightEndingView(session: session, result: nil, isSubmitting: true, failure: nil,
                            retry: {}, dismiss: {})
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.6))
        case .submitFailed(let session, let message):
            FightEndingView(session: session, result: nil, isSubmitting: false, failure: message,
                            retry: { fight.retrySubmit() }, dismiss: { fight.dismissEnding() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.6))
        case .ended(let session, let result):
            FightEndingView(session: session, result: result, isSubmitting: false, failure: nil,
                            retry: {}, dismiss: { fight.dismissEnding() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.6))
        case .failed(let message):
            VStack(spacing: 8) {
                Text(message).font(.system(size: 13)).foregroundStyle(IronroadStyle.decayText)
                    .multilineTextAlignment(.center)
                Button("Dismiss") { fight.cancelEncounter() }
                    .font(IronroadStyle.gameFont(size: 14))
                    .foregroundStyle(IronroadStyle.cream)
            }
            .padding(14)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_950)
            .accessibilityIdentifier("phone.fight.failed")
        case .idle, .fighting:
            EmptyView()
        }
    }
```

Place `fightOverlay` **below** the `PhoneShellOverlay` in the `ZStack` order so Home, Log and Settings still open over it: declare it before the `PhoneShellOverlay` call.

4. The bottom bar's `items:` becomes `ShellDestination.bottomRow(inFight: fight.isInFight)`.

5. In `overlayContent(for:)`, add:

```swift
        case .bag:
            FightBagScreen(coordinator: fight, onPlayed: { shell.dismiss() })
```

6. The `isShowingMap` accessibility hide on the map already moved with the map in step 3. Nothing else changes; `retainedDestinations` includes `.bag` by construction and its panel is empty outside a fight.

- [ ] **Step 5: The smoke test**

Append to `Tests/iOSUITests/IronroadUISmokeTests.swift`, following the file's launch helper (pass `"--ironroad-demo-fight"` alongside `"--ironroad-ui-smoke"`):

```swift
    func testDemoFightShowsTheHandAndSwapsMapForBag() {
        let app = launch(arguments: ["--ironroad-demo-fight"])
        XCTAssertTrue(app.descendants(matching: .any)["phone.fight.screen"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["phone.fight.card.attack-0"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["phone.fight.card.block"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["phone.fight.card.catch-breath"].exists)
        XCTAssertTrue(app.buttons["phone.navigation.bag"].exists)
        XCTAssertFalse(app.buttons["phone.navigation.map"].exists)
        XCTAssertFalse(app.buttons["phone.navigation.skills"].exists, "the top row folds away in a fight")

        app.descendants(matching: .any)["phone.fight.end-turn"].tap()
        XCTAssertTrue(app.staticTexts["TURN 2"].waitForExistence(timeout: 5))

        app.buttons["phone.navigation.bag"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.fight.bag"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["phone.fight.card.eat-stew"].exists)
    }
```

(If the file's helper has a different name or signature, use it; the arguments and the assertions are what matter.)

- [ ] **Step 6: Regenerate, build, run the simulator tests**

```sh
xcodegen generate
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
    -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.5' -destination-timeout 120 \
    -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 test
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: the app's unit and UI tests pass, including the new smoke test and the existing `testAvatarIsPresentOnTheMap` (node labels unchanged) and `testMapButtonDismissesAnyOpenOverlay` (no fight running). The Watch build is unaffected.

Run: `./scripts/test.sh` — PASS, 916 (`WorldMapRegionTests` unchanged or adjusted by one expectation).

- [ ] **Step 7: The goal, by hand**

This is the acceptance run. Record its outcome in the commit message.

1. Run the server locally as `README.md` describes and point the app at it in Settings with a write key.
2. Launch the app with `IRONROAD_DEMO_LEG` set to the moor den's leg index (read it from `WorldMapRegion.lowlands`) so the avatar stands on the den.
3. Tap the den. The encounter card shows the bandit, your numbers and Flee's state. Tap FIGHT.
4. Play: a card, Block on a tell, light Ward, End Turn, eat from the Bag tile. Check each band against `design/fight/fight-screen-reference.png` and the addendum's corrections: lit seal has a halo; Protect Item seal is a padlock with its level or lit with KEPT; a staggered enemy shows Staggered with no tell; Equipped agrees with the hand.
5. Win. The ending lists the drops. Then `curl -H "Authorization: <read key>" <server>/bag` shows them credited, and the server's `fight` row for that id has `fingerprint` equal to the one the app sent (read it from the app's request, or from `SELECT fingerprint FROM fight WHERE id = …`).
6. Lose. Fight the den again with the avatar deliberately weak (a fresh account, or the demo leg and a low-level ledger), take the knock-out, and check the ending's KEPT rows number three units and `GET /pile` lists the rest. The automated proofs of the same are `SQLiteFightStoreTests.knockOut` and `.protectItemPerk`.
7. Flee. Confirm the map returns with the den still there.

- [ ] **Step 8: Commit**

```bash
git add Apps/iOS/Fight/PhoneFightCoordinator.swift Apps/iOS/Fight/FightEncounterCard.swift Apps/iOS/Fight/FightBagScreen.swift Apps/iOS/Fight/FightEndingView.swift Apps/iOS/PhoneRootScreen.swift Apps/iOS/WorldMap/WorldMapView.swift Apps/iOS/WorldMap/WorldMapNodeMarker.swift Apps/Shared/Orchestration/WorldMapRegion.swift Tests/iOSUITests/IronroadUISmokeTests.swift Ironroad.xcodeproj/project.pbxproj
git commit -m "Fight from the map: the encounter card, the fight in the well, the Bag tile and the endings

Played one fight at the moor den against the local server: <win|loss|both>,
fingerprint matched, drops credited, <n> items kept on the knock-out."
```

---

### Task 11: Documentation and the ledger

**Parallelism:** last. Supersedes the previous plan's Task 24.

**Files:**
- Modify: `README.md`, `HANDOVER.md`, `docs/product/2026-09-03-fights-monsters-and-loot.md`, `docs/superpowers/plans/2026-09-04-fights-monsters-and-loot.md` (a supersession note), `design/fight/fight-screen-reference-addendum.md` (one line)

- [ ] **Step 1: README**

After the existing "QA rig" subsection (or at the end of the running-it section if none), add:

```markdown
### Fights

The fight engine lives in `IronroadCore` (`FightHand`, `FightState`, `FightEngine`)
and is pure: a fight reads levels, gear and the prayer level, never a session,
a day or Energy. The hand is derived from the worn weapon and the bag; a turn is
any number of card plays on a Stamina budget, then End Turn; prayers light and
drain Chi. The server opens a fight with a seed (`POST /fights`), the phone
plays, and the server replays the submitted plays through the same engine
(`POST /fights/:id/plays`) before paying out. Fighting never writes XP. The bag
(`GET /bag`, `PUT /bag/worn/:slot`), the death pile (`GET /pile`,
`POST /pile/recover`) and the compendium (`GET /fights/records`) sit beside it.
The only dev affordance is `POST /dev/fights/replay` on the QA server; there is
no kill or grant route. On the phone, `--ironroad-demo-fight` opens a local
fight that records nothing. See `docs/product/2026-09-03-fights-monsters-and-loot.md`
and `design/fight/`.
```

- [ ] **Step 2: HANDOVER**

Add a section "Fights, monsters and loot" recording: what exists (the v2 engine with the hand, Stamina, Block and Chi; the registries; the four tables; the routes including the renamed submit route and `410 fight_rules_retired`; the dev replay route; the `den` kind; the client methods; the fight screen, the encounter card, the Bag tile, the endings); what is deliberately absent (gathering nodes, the shop, the walk to the pile, species and item art, the compendium screen, per-row taking of spoils, which the server's accept-time crediting makes cosmetic until a later plan); the three standing rules (no session, day or Energy in a fight; no ledger-side drop from a fight; no state pokes); the two words (the button says FLEE because "run" is a banned display word; the fight bar is Stamina, never Energy); and the calibration note that every number lives in `CombatRules` or a registry and the golden fingerprint in `FightEngineTests` changes whenever one moves.

- [ ] **Step 3: The spec's two small amendments**

In `docs/product/2026-09-03-fights-monsters-and-loot.md`: under *Interface*, after the sentence ending "Home, Log and Settings stay.", add: "The fleeing button reads **Flee**, since *run* is a banned display word under the world contract's vocabulary; the mechanic keeps the name Run." Under *The dev affordance*, after "run through the real engine by the QA CLI against a species fixture.", add: "Until the QA CLI lands on master, the route `POST /dev/fights/replay` is that affordance, and the CLI will call it." Make the same addition to the last acceptance criterion.

In `design/fight/fight-screen-reference-addendum.md`, under "What the picture gets wrong", append item 7: "**The button reads FLEE, not Run.** *Run* is a banned display word; the mechanic is still called Run."

- [ ] **Step 4: The previous plan's ledger**

At the top of `docs/superpowers/plans/2026-09-04-fights-monsters-and-loot.md`'s Task 21, Task 23 and Task 24 headings, add the line `> **Superseded** by `docs/superpowers/plans/2026-09-04-fight-hand-and-screen.md` Tasks 5, 6 and 11. Do not run.` Append the same note to `.superpowers/sdd/2026-09-04-fights-monsters-and-loot/progress.md`.

- [ ] **Step 5: Commit**

```bash
git add README.md HANDOVER.md docs/product/2026-09-03-fights-monsters-and-loot.md docs/superpowers/plans/2026-09-04-fights-monsters-and-loot.md design/fight/fight-screen-reference-addendum.md
git commit -m "Document the hand, the plays route, the fight screen and the two words"
```

---

## Notes for the reviewer

- **Tasks 1–3 are pure `IronroadCore`.** `grep -n "import" Sources/IronroadCore/*.swift` must show only `Foundation`. `grep -nE "Date|Energy" Sources/IronroadCore/FightState.swift Sources/IronroadCore/FightHand.swift Sources/IronroadCore/FightEngine.swift Sources/IronroadCore/FightLog.swift` must print nothing, and `FightPropertyTests.restDayPlayer` must be green. That is invariants 22 and 36.
- **The golden fingerprint moves twice and only twice** (Tasks 1 and 3), each in a commit message that names why. A third move is a rules or content change that must say so.
- **Content tuning is the only allowed answer to `twoRoutes` or `playGap` failing.** A change to `FightState`, to the policies, or to `maximumPlayGapLevels` to make a species pass is rejected; a change to that species' numbers or to a `CombatRules` calibration default, named in the commit, is the fix.
- **A card is never an item.** `grep -rn "Card" Sources/IronroadPersistence Sources/IronroadServer` must show no table, column or payload carrying cards. The hand is derived on both sides from the same `FightHand.cards`.
- **Catch Breath is first and last.** `FightStateTests.catchBreath` scans the play list; a Catch Breath preceded by a card play in the same turn is an engine bug.
- **Chi never rises.** `FightStateTests.prayers` asserts it turn by turn; Redemption empties the pool rather than refilling it.
- **The only dev route is replay.** `ProductionRouterDevRoutesTests` gains exactly one path. Any `/dev/fights/grant`, `/dev/bag`, `/dev/kill` or similar is a design change, not an implementation detail, and is rejected.
- **`Apps/` is touched by Tasks 6–10 only,** in the files each names. A task that edits `project.yml` has left the plan; regenerating `Ironroad.xcodeproj` after adding files is required and its diff must list only the new files.
- **Views hold no fight logic.** Every `if` about affordability, availability, reveal, lock or stagger lives in `FightSession` (Task 7) and is tested there. A view that reads `FightState` directly for a decision is a defect; reading it for a number to display is fine.
- **Copy passes the scan.** `FightCopyTests.vocabulary` covers every line `FightCopy` can produce; card names, kinds and effects are scanned by `FightCopyPolicyTests.registriesAreClean` through Task 2's `allDisplayStrings`. New app copy that is not routed through either must be added to one of them.
- **The demo records nothing.** `PhoneFightCoordinator.demo()` has no client and its ending shows "Demo. Nothing was recorded." It exists for previews and the smoke test; it is not a state poke because it writes nowhere.
- **The submit route is renamed, not duplicated.** `POST /fights/:fightID/choices` is gone. `FightRouteTests` and the client agree on `/plays`.
- **Three test doubles are not conformances to worry about.** `RecordingFightStore` (server tests) changes with `FightStore`; `NoProcessor` and the QA fixtures do not.

<!-- END -->
