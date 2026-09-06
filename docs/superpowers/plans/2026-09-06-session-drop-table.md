# Session Drop Table — Implementation Plan

> **For agentic workers:** one implementer builds this on the current branch, proved by
> `./scripts/test.sh` inside the running Swift 6.2.4 container
> (`docker exec ironroad-swift ./scripts/test.sh -j 3`; see HANDOVER.md, *Running it*, "The
> Linux gate with no toolchain on the host"). A second, independent reviewer reads the result
> adversarially before it is committed. Steps use checkbox syntax; tick them in the commit that
> completes them. Nothing here touches `Apps/iOS` views; the one shared file it may touch is
> named in Task 1.

**Date:** 2026-09-06
**Roadmap node:** `it-drop-table` (claimed on `claude/fight-screen-xcode-gates-b45tnt`).
**Spec:** `ironroad-app-spec.md`, *Drops* ("Every logged session rolls a loot table. The roll's
quality scales with session XP"), *What drops*, *Lamp grades* (binding), *Freedom to combine*
(no hold caps, no expiry, lamps stack). Depends on `it-barbell` (live). Unblocks `it-quests`
(clue scrolls), the phone's `it-pets`, and the treasure and event behaviours in `wd-nodes`.
**Architect:** this document is the design. Decisions Ollie may want to overturn are marked
**Assumption** and must be repeated in the commit message.

## Goal

Every scored workout rolls the spec's session loot table — cosmetic fragments, the Preservation
potion, the Bonus XP potion and the four lamp grades — with a chance that rises with the
session's unmodified XP and is capped, exactly as the Ironbound Barbell's own roll already is.
What drops is recorded append-only in the score commit's transaction, sits unopened on the
workout until the workout's Energy outcome is terminal, and is credited to the bag when the
user opens it. Nothing here spends a lamp or drinks a potion: using them is `it-lamps`
(blocked on lamp stacking) and the multiplier-stacking decision.

## Decisions

1. **The table is rolled where the Barbell is rolled, from the same figure.**
   `ScoringWorkoutProcessor` already computes `baseWorkoutXP` (unmodified, before equipment
   and before Energy) and draws unit rolls from its injected `dropRoll()` closure in a fixed
   order (Barbell, then pets in `Skill.allCases` order). The session table draws its rolls
   **after the pet rolls**, one unit roll per table entry in the entry order of
   `SessionDropTable.entries`, so a test can script every roll deterministically. Equipment
   can never improve drop odds (the existing rule), because the table reads unmodified XP.
2. **Every entry rolls independently, no pity, no smoothing** (spec invariant 31, as
   `DropRoll` does for fights). Each entry's chance is
   `min(entry.maximumChance, baseWorkoutXP / entry.baseXPPerUnitChance)`, the Barbell's own
   shape, so a junk session rolls a junk table and fifteen trivial sessions cannot outperform
   one honest one. The constants are `SessionDropTable` fields, never inlined:

   | Entry | Item id | Kind | Rarity (spec) | `maximumChance` | `baseXPPerUnitChance` | Chance at 1,250 XP | at 10,000 XP |
   |---|---|---|---|---:|---:|---:|---:|
   | Cosmetic fragment | one of the fragment items, see 4 | fragment | common | 0.50 | 2,500 | 0.50 | 0.50 |
   | Preservation potion | `preservation_potion` | potion | uncommon | 0.10 | 12,500 | 0.10 | 0.10 |
   | Bonus XP potion | `bonus_xp_potion` | potion | uncommon | 0.10 | 12,500 | 0.10 | 0.10 |
   | Lesser lamp | `lamp_lesser` | lamp | common | 0.20 | 6,250 | 0.20 | 0.20 |
   | Standard lamp | `lamp_standard` | lamp | uncommon | 0.08 | 15,625 | 0.08 | 0.08 |
   | Greater lamp | `lamp_greater` | lamp | rare | 0.03 | 41,667 | 0.03 | 0.03 |
   | Radiant lamp | `lamp_radiant` | lamp | ultra rare | 0.005 | 250,000 | 0.005 | 0.005 |

   **Assumption:** every one of these fourteen numbers. The spec fixes the rarity words and
   the shape ("quality scales with session XP"), not the rates. The `baseXPPerUnitChance`
   values are chosen so every entry reaches its cap at 1,250 XP, the same session size at
   which the Barbell reaches its 25 % cap, so a normal hard session rolls the full table and a
   five-minute session rolls a proportionally thinner one. They are for Ollie to tune, and
   `it-drop-table` is released with that stated.
3. **Drops are opened from the workout row, not revealed.** The roll's result is written to a
   new append-only table `session_drop` (migration `v17-session-drop`) inside
   `SQLiteWorkoutScoreStore.commit`'s transaction, with `opened_at NULL`. `POST
   /drops/{workoutID}/open` (app-write key) credits the bag and stamps `opened_at` in one
   transaction. Opening is refused with `409 drops_pending` while the workout's Energy outcome
   is `pending` (the Barbell and pet rule: nothing loot-shaped is visible before the outcome
   is terminal); a second open answers `200` with `"duplicate": true` and the same items. A
   workout with no drops answers `200` with an empty list and `opened: true`. The bag's
   28-slot rule is whatever `SQLiteFightStore.submit` already does when it credits a fight's
   drops — read it and do exactly the same (Task 3 pins it); do not invent a second rule.
4. **New catalogue content, all ledger-side.** `ItemKind` gains `lamp` and `fragment`.
   `ItemCatalog.all` gains, every one with `ledgerSide: true`: `lamp_lesser` "Lesser Lamp",
   `lamp_standard` "Standard Lamp", `lamp_greater` "Greater Lamp", `lamp_radiant` "Radiant
   Lamp" (kind `.lamp`, `sellPrice` 0 — a lamp is XP, not coins; **Assumption**);
   `preservation_potion` "Preservation Potion" and `bonus_xp_potion` "Bonus XP Potion" (kind
   `.potion`, `potion: nil`, `sellPrice` 0); and three fragment items, one per cosmetic set
   in a new `FragmentSets` registry: `fragment_iron_frame` ("Iron Frame Fragment", set
   `iron_frame`), `fragment_ash_icons` ("Ash Icon Fragment", set `ash_icons`),
   `fragment_moor_palette` ("Moor Palette Fragment", set `moor_palette`), kind `.fragment`,
   `sellPrice` 1. `FragmentSets.fragmentsToUnlock` is **5** (**Assumption**; "collect enough
   of a set"). The fragment entry rolls once and then draws which set with a second unit
   roll, equal thirds, in `FragmentSets.all` order. Names are UK English and never name a
   skill (`FightCopyPolicy.bannedWords`; `FightCopyPolicyTests` will tell you).
   Existing invariants that must keep holding: a ledger-side item never appears in a fight
   drop table (the Task 11 test of the fights plan), and `FightHand.cards` must not turn a
   ledger-side potion into a fight card — add the `!ledgerSide` guard if it is missing and pin
   it. `ItemKind` is switched over in `Apps/Shared/Orchestration/FightSession.swift` and
   possibly under `Apps/iOS`; grep for `switch` on `kind` and add the two cases with the
   narrowest correct behaviour (a lamp or fragment is never a hand card). `Apps/iOS` cannot be
   compiled here; say so in the commit message and in HANDOVER.
5. **What the read side shows.** `GET /drops` (read key) lists one bundle per workout that
   rolled at least one drop, newest first, each `{workoutID, occurredAt, state, items:
   [{itemID, quantity}]}` where `state` is `pending` (Energy outcome not terminal; items are
   **omitted**, not just hidden, so nothing leaks), `unopened` or `opened`; plus
   `fragmentSets: [{setID, name, collected, needed, unlocked}]` as a projection over
   `bag_item` (opened fragments only). The bundle count is bounded by
   `SessionDropConstants.maximumBundlesListed` (default 100). `GET /workouts/{id}` is not
   changed in this plan.
6. **Death can lose a lamp.** Lamps, potions and fragments in the bag follow the bag's
   existing rules on death and in the pile; the spec's untouchables are XP, levels, the log,
   pets and standards, not bag contents. Nothing to build, one test to pin (Task 3).
7. **Idempotence and retries.** `session_drop` has `UNIQUE (user_id, workout_id, item_id)`;
   the commit that writes it is the same commit that writes `xp_award`. A retried ingest does
   draw fresh rolls and does call `commit` — nothing skips that — but `claimAward` throws
   `DuplicateXPAppend` earlier in that same transaction, before `session_drop` is ever written,
   so no second row is ever committed; the `UNIQUE` constraint is the backstop for that guard,
   not the mechanism itself. Opening is idempotent per 3.

## Tasks

### Task 1 — Core: catalogue, `SessionDropTable`, payloads
- [x] `ItemKind.lamp`, `ItemKind.fragment`; the nine items in `ItemCatalog.all` per Decision 4;
      `FragmentSets` registry (`all`, `fragmentsToUnlock`, `set(for itemID:)`).
- [x] `Sources/IronroadCore/SessionDrops.swift`: `SessionDropEntry {itemID?, kind, maximumChance,
      baseXPPerUnitChance}`; `SessionDropTable.default` (the table in Decision 2, entry order as
      listed); `SessionDropTable.chance(entry:baseWorkoutXP:)`; `SessionDropTable.roll(baseWorkoutXP:
      unitRolls: [Double]) -> [SessionDropRoll]` where `unitRolls` has exactly `entries.count + 1`
      values (the last is the fragment-set pick) and `SessionDropRoll {itemID, quantity: 1, roll,
      chance}`; `SessionDropConstants`. Rolls outside `[0, 1)` or non-finite are a precondition
      failure in core and a validation error in the store (Task 2), the pet rolls' pattern.
- [x] `SessionDropPayloads.swift`: `SessionDropBundlePayload`, `SessionDropsPayload`,
      `FragmentSetProgressPayload`, `OpenDropsResponse {workoutID, items, opened: true, duplicate}`.
- [x] Tests (`SessionDropsTests`): chance shape (zero at 0 XP, linear, capped at 1,250 XP for every
      entry); a scripted roll set that drops everything and one that drops nothing; the fragment
      pick thirds; every new item resolves and is `ledgerSide`; `FightHand` never makes a card of a
      ledger-side potion; the fight registry's drop tables still contain no ledger-side item.
- [x] `FightSession` (and any `Apps/iOS` switch you find by grep) compiles with the two new kinds.

### Task 2 — Persistence: `v17-session-drop`, commit path, open path
- [x] Migration `v17-session-drop`: `session_drop (id, user_id, workout_id, item_id, quantity > 0,
      roll, chance, occurred_at, opened_at NULL, UNIQUE (user_id, workout_id, item_id))`, index on
      `(user_id, opened_at)`. Pin the ledger in `MigrationLedgerTests` and `DatabaseTests`;
      runbook ledger through v17.
- [x] `SQLiteWorkoutScoreStore.commit` gains `sessionDrops: [SessionDropRoll]` (validated before
      the transaction like `petRolls`; the two-argument overloads pass `[]`), written after the pet
      rows. `SQLiteSkillXPStore` gets the same seam if it shares `writeAward`.
- [x] `SQLiteSessionDropStore: SessionDropStore` (protocol in `IronroadServer/Stores.swift`):
      `list(for:)` per Decision 5 (terminal test is the same `recovery_energy_xp_outcome` join the
      pet store uses; copy it, do not paraphrase it), `open(workoutID:at:for:)` per Decision 3 in
      one transaction using `SQLiteFightStore`'s bag `adjust` (extract it to a shared helper rather
      than duplicating it). Wire into `SQLiteStoreSet` and `ServerStores`.
- [x] Tests (`SQLiteSessionDropTests`): rows written atomically with the award and absent when the
      commit fails; `pending` omits items; open credits the bag and stamps the row; duplicate open
      is a no-op with `duplicate: true`; open on a workout that never rolled anything; a workout
      of another user is invisible; the full-bag behaviour pinned to `SQLiteFightStore.submit`'s.

### Task 3 — Server: processor and routes
- [x] `ScoringWorkoutProcessor`: draw `SessionDropTable.default.entries.count + 1` unit rolls after
      the pet rolls, roll the table, pass `sessionDrops` to `commit`. Log each drop at info with
      `workoutID`, `itemID`, `chance`, `roll`.
- [x] `GET /drops` (read key) and `POST /drops/{workoutID}/open` (app-write key; `503` when the
      store is nil, `401`, `404 unknown_workout`, `409 drops_pending`, `200`). Register in
      `WebhookRouter.build` with an optional `sessionDrops:` parameter, as `derivedAwards:` is.
- [x] Tests: `SessionDropRouteTests` (every status above with an in-memory store);
      `ScoringWorkoutProcessorTests` extended so scripted rolls produce the expected drops and a
      retried ingest re-rolls nothing; `ScoringPersistenceIntegrationTests` proves production
      dispatch writes `session_drop`; `DeathResolution` with a lamp in the bag (Decision 6).
- [x] README route paragraphs; HANDOVER *Items* paragraph ("Session drops on the server"), the
      Xcode note from Decision 4, and the assumptions of Decisions 2 and 4.

## Verification

`./scripts/test.sh -j 3` green on the branch; `FightEngineTests.golden` unmoved (this plan
changes no `CombatRules` and no species table); the migration ledger pinned through v17.
