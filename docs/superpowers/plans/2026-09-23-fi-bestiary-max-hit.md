# Bestiary damage ceilings: implementation plan

> **For agentic workers:** steps use checkbox (`- [ ]`) syntax for tracking.
> Roadmap node `fi-bestiary-max-hit`, branch `claude/fi-bestiary-max-hit`.

**Goal.** The compendium states each creature's true Max Hit, and each move's
once it has been learned, computed by the same integer arithmetic the fight
engine uses to resolve a blow. It stops handing the phone the registry's raw
`maxHit`, which is an offensive scaling stat and not a damage figure.

**Binding design.** `docs/product/2026-09-08-intent-only-combat.md`,
§"Bestiary Max Hit" and §"Acceptance and scope" (AD-028). It overrides the
exact-damage telegraph in Plan G1 of
`docs/superpowers/plans/2026-09-06-grill-session-pivots.md` and Card G1 of the
2026-09-07 workstreams. The lines this node implements:

1. Max Hit is the move's maximum single-hit damage under stated baseline
   conditions, including a possible crit, before the player's defence and Block.
2. Show the creature ceiling and per-move ceilings where learned, within the
   existing reveal policy.
3. Label conditional buffs and multi-hit totals separately; never present a
   normal hit as the absolute ceiling.
4. A pure calculation shared with the engine's damage arithmetic and integer
   rounding, under a named rules version. No random draws, no peeking at the
   pending attack.
5. Tests enumerate variance endpoints and crit/non-crit cases against actual
   resolved damage. The worked check (Anvil Hammerfall, power 14, stat 34:
   28 normal, 42 critical) holds, but neither number is hard-coded outside tests.
6. Seeded replay fingerprints and the hit → variance → crit draw order are
   unchanged.

## Design

**Shared arithmetic.** A new `DamageArithmetic` in `IronroadCore` holds every
pure step of `FightState.resolve()`: the crit chance and the damage pipeline
(scale by the attacker's stat, the multipliers, the variance percent, the crit,
the defence rating, the floor of 1), each with its own integer division in the
engine's order. `resolve()` keeps its three draws in the same order and hands
the drawn values to `DamageArithmetic`. `MaxHit` calls the same function with
the variance at its top, with and without a crit, the enemy's multiplier at no
potion or prayer, and a defence rating of zero. The golden fingerprint in
`FightEngineTests` proves the refactor changed nothing.

**Baseline.** Top of the variance roll; a critical where the attacker's crit
chance is above zero; no defence potion or lit prayer; defence rating 0; no
Block. Every real mitigation only lowers a hit from there, so the ceiling is a
true upper bound for one hit under rules v2.

**Payload.** `MaxHitCeiling { rulesVersion, maximum, withoutCritical, hits,
condition }`. `maximum` is Max Hit itself; `withoutCritical` is the top of an
ordinary hit and is only ever shown labelled as such. `hits` is 1 and
`condition` is nil for everything the engine can produce today; they exist so
a later engine version can label a multi-hit total or a conditional peak
without breaking installed phones (point 3). `SpeciesCardPayload.ceiling` is
the creature's; `BestiaryMovePayload.ceiling` is a move's.

**Reveal gates** (configurable in `CombatRules`, both `[ASSUMPTION]`s below):
creature ceiling from `encountered`, the same gate at which the card showed the
raw stat; per-move ceilings from `killedRepeatedly`, because the fights design
says nothing tells the player "how hard the move hits until the compendium has
revealed that move at the killed-n-times state"
(`docs/product/2026-09-03-fights-monsters-and-loot.md`, "The enemy's turn").

**Copy.** `FightCopy.maxHitLine(_:)` in the shared orchestration target renders
a ceiling as one plain line, with the multi-hit and conditional labels and
the baseline stated, and registers every real line with the display-copy
registry. There is no bestiary screen on the phone yet (`fi-compendium` builds
it), so no view changes; the phone only reads `revealState` from
`/fights/records` today.

## Retiring the raw fields safely

The installed phone decodes `/fights/records` with the old `SpeciesCardPayload`,
which requires `maxHit: Int` on the card and `power: Int` on every move. If the
server stopped sending either, its whole compendium decode would fail, the
coordinator's `try?` would fall back to `undiscovered`, and every fight would
hide the weakness and the learned move names. So the retirement is two-phase:

- **This change.** The Swift model loses its public `maxHit` and move `power`,
  so no new view can render them. The server still writes both keys, from
  internal `retired…` properties, so installed builds keep decoding. The new
  decoder does not need them, and new ceiling keys are ignored by old decoders.
  A test decodes the new payload with a frozen copy of the old types, and
  another decodes an old server's payload with the new ones.
- **Follow-up.** Once `make update-check` shows the iPhone and Watch at or after
  the build that merges this change, delete the two `retired…` properties and
  the legacy-decode test. Until then, removing them is the regression the
  frozen-type test exists to catch.

## Files

- Create `Sources/IronroadCore/DamageArithmetic.swift` (`DamageArithmetic`,
  `MaxHit`, `MaxHitCeiling`).
- Modify `Sources/IronroadCore/FightState.swift` (`resolve()` and `enemyActs()`
  use `DamageArithmetic`).
- Modify `Sources/IronroadCore/FightPayloads.swift` (`SpeciesCardPayload`,
  `BestiaryMovePayload`, `Compendium.build` gates, `RevealState: Comparable`).
- Modify `Sources/IronroadCore/CombatRules.swift` (two reveal gates).
- Modify `Apps/Shared/Orchestration/FightCopy.swift` (`maxHitLine`, registry
  samples).
- Tests: create `Tests/IronroadCoreTests/MaxHitTests.swift`; modify
  `FightPayloadsTests.swift`, `Tests/IronroadServerTests/FightRouteTests.swift`,
  `Tests/IronroadAppOrchestrationTests/FightCopyTests.swift`.

## Tests (each able to fail for a real bug)

- Worked check: Anvil Hammerfall is 28 without a crit and 42 with one.
- Rounding: power 13, stat 20 gives 20 and 30, not the real-number 31; fails if
  the ceiling is computed in floating point or in another order.
- Crit impossible: with zero crit chance, `maximum == withoutCritical`.
- Resolved damage: seeded fights against a defenceless, unblocking character.
  Every enemy hit is at or under its ceiling (critical or not), and across the
  seeds the non-crit hits reach both variance endpoints (floor and top) and a
  crit reaches `maximum`. Fails if `MaxHit` and `resolve()` drift apart.
- Fingerprint: the golden fight still reproduces `ce361afe81335e0c`.
- No draws: stepping the golden fight while computing every ceiling and the
  whole compendium between plays leaves the state (stream included) equal to a
  twin that computed nothing, and the fingerprint unchanged.
- Gates: undiscovered has no card; encountered and killed carry the creature
  ceiling and no move ceilings; killedRepeatedly carries every move's.
- Compatibility: a frozen copy of the pre-change types decodes the new
  payload; the new types decode an old server's payload and a payload without
  the retired keys.
- Route: `GET /fights/records` returns the engine's ceiling for a killed Anvil
  and no move ceilings.
- Copy: labels for a single hit, a crit-less attacker, a multi-hit total and a
  conditional peak; the normal maximum never appears as the headline figure;
  every real line passes `FightSurfaceStyle` and the app-wide policy.

## Assumptions

- `[ASSUMPTION]` Creature ceiling from `encountered`: it takes the slot where
  the card already showed the raw stat at that state
  (`CombatRules.creatureMaxHitRevealState`).
- `[ASSUMPTION]` Per-move ceilings from `killedRepeatedly`, per the fights
  design's "how hard the move hits" line
  (`CombatRules.moveMaxHitRevealState`). The dispatching survey suggested
  `killed`; the design text is the stricter reading.
- `[ASSUMPTION]` Baseline is fully unmitigated (no potion, no prayer, defence
  rating 0, no Block), matching the doc's "unmitigated" worked check.
- `[ASSUMPTION]` Conditional and multi-hit ceilings: the engine has neither
  today (enemies have no damage buffs and every move is one hit), so every
  ceiling is a single unconditional hit. The fields and copy exist; no content
  uses them.
- `[ASSUMPTION]` Move names stay visible from `encountered` in the compendium,
  as today. Aligning them with the fight's intent panel is `fi-telegraph` or
  `fi-compendium` work, not this node.

## Steps

- [ ] 1. Plan, draft PR.
- [ ] 2. Failing `MaxHitTests` (worked check, rounding, crit-impossible,
      resolved-damage endpoints, no-draw twin); then `DamageArithmetic`,
      `MaxHit`, and `resolve()` on the shared arithmetic. Golden fingerprint
      unchanged.
- [ ] 3. Failing gate and compatibility tests in `FightPayloadsTests`; then the
      payload types, `Compendium.build` gates and the two `CombatRules` gates.
- [ ] 4. Failing route assertions in `FightRouteTests`; make them pass.
- [ ] 5. Failing `FightCopyTests` for `maxHitLine`; then the copy and its
      registry samples.
- [ ] 6. Full Swift suite; iOS and Watch compile gates.
- [ ] 7. PR ready for review; claim stays active.
