# Skill Pets on the Server — Implementation Plan

> **For agentic workers:** one implementer builds this on the current branch, proved by
> `./scripts/test.sh` inside the running Swift 6.2.4 container (HANDOVER.md, *Running it*, "The
> Linux gate with no toolchain on the host"). A second, independent reviewer reads the result
> adversarially before it is committed. Steps use checkbox syntax; tick them in the commit that
> completes them. Nothing here touches `Apps/`.

**Date:** 2026-09-05
**Roadmap node:** `it-pets-server` (new; claimed on `claude/fight-screen-xcode-gates-b45tnt`).
The phone's fifteen-slot card grid stays `it-pets`.
**Spec:** `ironroad-app-spec.md`, *Drops → Skill pet* (lines 611–643) and *The earned / granted
ledger* (680–690): "the pet curve reads earned XP only". Depends on `it-barbell`, whose roll,
atomic commit and terminal-only visibility this plan copies.
**Architect:** this document is the design; the implementer does not widen it. Choices the spec
leaves open are marked **Decision**; the ones Ollie may want to overturn are also marked
**Assumption** and repeated in the commit message.

## Goal

Every scored session rolls, for each skill it fed, for that skill's pet, with the spec's exact
conditional probability; a won pet is recorded atomically with the workout award, can never be
rolled again, is never lost to decay, and becomes visible on `GET /pets` once the workout's
Energy outcome is terminal, exactly as the Ironbound Barbell does. Pets have no mechanical
effect.

## The spec, restated as rules

1. `F(x) = min(1, x / SkillPetConstants.xpForCertainty)` with `xpForCertainty = 13,034,431`, the
   level-99 XP (`LevelCurve.xp(forLevel: 99)`; assert the constant equals it by name in a test
   rather than duplicating the literal in two places — read it from `LevelCurve`).
2. Per session, if the pet is not already owned and the skill's XP went from `a` to `b`:
   `P = (F(b) − F(a)) / (1 − F(a))`; when `F(a) == 1` the pet is already certain and would
   already be owned, so `P = 0` is the safe answer for a denominator of zero. `P` is 0 when
   `b <= a`.
3. **`a` and `b` are peak earned XP** — the spec: "Use peak XP for the skill, not current" and
   "the pet curve reads earned XP only". **Decision:** peak earned XP is the sum of `xp_event`
   rows of kind `earned` for the skill, as written at ingest (base XP, before the Recovery
   Energy projection, which is a read-time multiplier that never touches `xp_event.xp`), and
   excluding granted XP, muscle memory and decay. `a` is that sum before this workout's rows;
   `b = a + this workout's base earned XP for the skill`. Rolling on the pre-Energy figure is
   what lets the roll be atomic with the award at ingest, while the Energy outcome is still
   pending. **Assumption** for Ollie: the pet curve reads base earned XP, not Energy-multiplied.
4. One roll per skill per session, only for skills whose base earned XP in the session is
   greater than 0, in `Skill.allCases` order. Rolls are unit values from the same injected
   `dropRoll` the Barbell uses, drawn in that order after the Barbell's own roll, so a test can
   script every roll and production stays uniformly random.
5. Won when `roll < P`. One pet per skill per account, forever: `UNIQUE (user_id, skill)`.
6. **Visibility follows the Barbell:** a pet whose source workout's Energy outcome is still
   `pending` is owned (the row exists, it can never be re-rolled) but is not listed by `GET
   /pets` until the outcome is terminal, so the reveal is one moment with the outcome's XP.
   Legacy-shaped rows with no outcome at all (none can exist for pets, but the query must not
   fall over) are treated as terminal.
7. Pets are never removed: no route, store method or migration deletes or updates a
   `skill_pet` row after insert.

## Design

### IronroadCore (`Sources/IronroadCore/SkillPets.swift`, Foundation only)

```swift
public struct SkillPetConstants: Sendable, Equatable {
    /// XP at which owning the pet is certain: the level-99 XP.
    public var xpForCertainty: Double
    public init(xpForCertainty: Double = Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel)))  // precondition finite, > 0
    public static let `default`
}
public enum SkillPets {
    /// F(x): cumulative probability of owning the pet at peak earned XP `x`. Clamped to [0, 1]; non-finite or negative x → 0.
    public static func cumulativeProbability(peakEarnedXP: Double, constants: SkillPetConstants = .default) -> Double
    /// P for one session moving peak earned XP from `before` to `after`. 0 when after <= before, when either is non-finite, or when F(before) == 1.
    public static func chance(peakEarnedXPBefore: Double, after: Double, constants: SkillPetConstants = .default) -> Double
    /// The roll decision, pure: `roll < chance`. `roll` must be in [0, 1); anything else is treated as a miss.
    public static func wins(roll: Double, chance: Double) -> Bool
}
/// A won pet, as committed beside the award.
public struct WorkoutPetDrop: Sendable, Equatable {
    public let skill: Skill
    public let peakEarnedXPBefore: Double
    public let peakEarnedXPAfter: Double
    public let roll: Double
    public let chance: Double
    public let acquiredAt: Date     // == the workout's occurredAt
}
```

`Sources/IronroadCore/SkillPetPayloads.swift`:

```swift
public struct SkillPetPayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { skill }
    public let skill: String                 // Skill raw value
    public let owned: Bool
    public let acquiredAt: Date?
    public let sourceWorkoutID: String?
    /// F(peak earned XP now): how likely it is the pet would already be owned. Reported for unowned slots too, so the phone can say "15 % by now".
    public let cumulativeProbability: Double
}
public struct SkillPetsPayload: Codable, Sendable, Equatable {
    public let pets: [SkillPetPayload]       // all fifteen, Skill.allCases order
    public let owned: Int
}
```

### IronroadServer

- `WorkoutScoreStore.commit(...)` gains a final overload with `petRolls: [Skill: Double]`
  (the unit rolls drawn by the processor, keyed by skill), after `equipmentDrop`. Provide the
  protocol-extension fallback that forwards without the rolls, as the earlier overloads do, so
  test doubles keep compiling; the SQLite store overrides it.
- `ScoringWorkoutProcessor`: after the Barbell roll, draw `dropRoll()` once per skill in
  `Skill.allCases` order for which `baseResult.xpBySkill[skill] > 0`, and pass the dictionary
  to the new commit overload. Log a won pet at `info` with the skill only (no roll values in
  logs beyond what the Barbell already logs).
- `Stores.swift`: `public protocol SkillPetStore: Sendable { func pets(for user: UserID) async
  throws -> SkillPetsPayload }`.
- Route `GET /pets` (read key; 503 when the store is nil or throws), same shape as
  `/collection-log`. `WebhookRouter.build` parameter `skillPets: (any SkillPetStore)? = nil`
  after `derivedAwards`; `ServerStores` and `ServerComposition` thread it.

### IronroadPersistence

Migration **`v16-skill-pets`** after `v15-derived-awards`:

```sql
CREATE TABLE skill_pet (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    skill TEXT NOT NULL CHECK (skill IN (…Skill raw values…)),
    source_workout_id TEXT NOT NULL,
    peak_earned_xp_before DOUBLE NOT NULL CHECK (peak_earned_xp_before >= 0),
    peak_earned_xp_after DOUBLE NOT NULL CHECK (peak_earned_xp_after > peak_earned_xp_before),
    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
    chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
    acquired_at DOUBLE NOT NULL,
    UNIQUE (user_id, skill),
    FOREIGN KEY (source_workout_id) REFERENCES workout_log (workout_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT
);
CREATE INDEX idx_skill_pet_user ON skill_pet (user_id);
```

Add to `MigrationLedgerTests`, `DatabaseTests`, the runbook ledger ("through v16"; additive).

`SQLiteWorkoutScoreStore.commit` (the full overload with `equipmentDrop` and now `petRolls`):
inside the existing write transaction, after `writeAward` and `writeWorkoutHistory` (the FK
needs the `workout_log` row) — for each skill in `petRolls` in `Skill.allCases` order: skip if a
`skill_pet` row exists for `(user, skill)`; `a` = `SELECT COALESCE(SUM(xp), 0) FROM xp_event
WHERE user_id = ? AND skill = ? AND kind = 'earned' AND workout_id <> ?` (this workout's rows
are already written, hence the exclusion), `b = a + xpBySkill[skill]`; `chance =
SkillPets.chance(...)`; if `SkillPets.wins(roll:chance:)`, insert the row. Validate the rolls
before the transaction (`validate(petRolls:)`: finite, in `[0, 1)`), in the same place the
Barbell's drop is validated, so a bad roll is refused before the award marker is claimed. The
two shorter `commit` overloads (no history / no debit) do not roll pets: a pet's row needs a
`workout_log` parent, and production always takes the full path.

`SQLiteSkillPetStore: SkillPetStore` reads `skill_pet` joined to `recovery_energy_xp_outcome`
on `source_workout_id` with the Barbell's terminal clause (`readEquipmentState`'s
`includePending: false` shape — read it and copy the predicate exactly, including how a
missing outcome row is treated), plus the per-skill peak earned XP sum for
`cumulativeProbability`, in one read transaction. `SQLiteStoreSet` and `ServerStores` gain
`skillPets`.

## Tests

- `Tests/IronroadCoreTests/SkillPetsTests.swift`: `xpForCertainty` equals
  `LevelCurve.xp(forLevel: 99)`; the spec's table within rounding — F at the XP of levels 50,
  70, 80, 90, 92, 97, 99 is 0.8 %, 5.7 %, 15 %, 41 %, 50 %, 82 %, 100 % (assert to one decimal
  place of a percentage); the conditional form: the session that reaches 99 has `chance == 1`
  regardless of `before`; `chance` is 0 for `after <= before`, for non-finite inputs, and for
  `before >= xpForCertainty`; the telescoping property — for any `a < m < b`, `1 − P(a→b) ==
  (1 − P(a→m)) × (1 − P(m→b))` within 1e-12 (this is what makes the running probability exact);
  `wins` for roll below, equal and above chance, and for roll 1 or NaN (miss); payload
  round-trip.
- `Tests/IronroadPersistenceTests/SQLiteSkillPetTests.swift`: with an injected roll of 0 and a
  session that adds XP, a pet row is written atomically with the award (count rows, then check
  a failing later step rolls it back — reuse `SQLiteInitialScoreFailpoint.afterEventShell` as
  `SQLiteStoresTests` does); with roll 0.999 and small XP no row; a skill with 0 XP in the
  session gets no roll even with roll 0; an owned pet is never rolled again (second session,
  roll 0, still one row); a retry of the same workout writes no second row; the pet is hidden
  by `pets(for:)` while the outcome is pending and appears once terminal (finalise the outcome
  the way `SQLiteEquipmentStoreTests` or the Energy tests do); `cumulativeProbability` reflects
  peak earned XP and ignores granted XP and decay rows; a second account sees neither the pet
  nor the probability; a roll outside `[0, 1)` is refused before the award marker is claimed;
  `MigrationLedgerTests` pins v16.
- `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift`: the processor draws one roll
  per skill with XP, in `Skill.allCases` order, after the Barbell roll (script `dropRoll` with a
  sequence and record what the fake store's commit receives).
- `Tests/IronroadServerTests/SkillPetRouteTests.swift`: 200 and decodes for the resolved
  account; 401; 503 without the store and when it throws.
- Full suite; record the count.

## Steps

- [x] **Step 1** Core: constants, `SkillPets`, `WorkoutPetDrop`, payloads, tests.
- [x] **Step 2** Migration v16, ledger and schema pins, runbook.
- [x] **Step 3** Persistence: the commit overload's pet rolls, `SQLiteSkillPetStore`, tests.
- [x] **Step 4** Server: protocol, processor rolls, route, `ServerStores`, composition,
  processor and route tests. Full suite; record the count.
- [x] **Step 5** Docs: README paragraph beside the equipment drop; HANDOVER paragraph
  "**Skill pets on the server.**" with the assumptions (base earned XP, not Energy-multiplied;
  pending-hidden like the Barbell) and the deliberately-absent list (the phone's card grid and
  active pet, the complication, any reveal in the outcome payload — `reward` stays null — and
  the wider drop table: cosmetic fragments, potions, clue scrolls, lamps).

## Rejected designs

Rolling at Energy finalisation so `b` could include the multiplier: it would split one
session's rewards across two transactions and two moments, and the spec's curve reads earned
XP, which the ledger stores pre-multiplier. A flat drop rate: the spec rejects it by name. A
`pet` column on `xp_award` or a flag on the outcome: the outcome contract is frozen at
`reward: null` and pets are their own table so the phone can list all fifteen slots.
