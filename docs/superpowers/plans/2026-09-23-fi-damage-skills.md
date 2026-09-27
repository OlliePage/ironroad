# Damage from the weapon's lifting skills: implementation plan

> **For agentic workers:** steps use checkbox (`- [ ]`) syntax for tracking.
> Roadmap node `fi-damage-skills`, branch `claude/fi-damage-skills`.

**Goal.** How hard the player hits depends on the lifting skills the wielded
weapon uses, not on the average of all eleven. A maul hits harder for a lifter
with a strong back and shoulders; bare hands read chest and triceps for Punch,
quads and glutes for Kick. This ships as fight rules v3. Every fight opened
under v2 keeps replaying exactly as it did.

**Binding design.** `docs/product/2026-09-06-grill-session-decisions.md` §18:
"A maul reads back and shoulders, a bow back and forearms, a blade forearms and
triceps, a shield core. Damage from lifting, Stamina from cardio, Chi from
prayer." Assumption A6 (`docs/superpowers/plans/2026-09-06-grill-session-pivots.md`,
C10): "Punch chest and triceps; Kick quads and glutes." §19 (hit points) is
`fi-hit-points`, not this node.

**Verified on master.** `CombatStatistics.project` sets `maxHit` to the mean of
all eleven lifting levels, and `FightState.characterAttacks` reads that one
number for every attack. Each weapon names one requirement skill, and that is
an equip gate, not a damage source. `CombatRules.v2` is the only rules
version. The catalogue has no bow or shield.

## Design

**One table.** `DamageSkills` (new, `Sources/IronroadCore/DamageSkills.swift`)
holds the lifting skills every attack reads: one row per weapon, plus Punch
and Kick. It is data, and the engine never branches on a weapon. The table
below is the same content, for Ollie to edit.

**The number.** Under v3, `CombatStatistics.project(levelsBySkill:weapon:rules:)`
also fills `maxHitByAttack`, one figure per attack card (the mean of that
attack's damage skills, truncated as `project` already truncates). The fight
input snapshots these figures when the fight opens, so editing the table later
changes new fights only, never one already in progress. Under v2 the field is
absent from the JSON, so every v2 snapshot and fingerprint is byte-identical.

**Rules v3.** `CombatRules.v3` is v2 plus `damageFromWeaponSkills`, frozen like
v2. `FightState` reads `maxHitByAttack[index]` under v3 and `maxHit` under v2,
and refuses a v3 input without one figure per attack. A fight with no rules
passed in now runs under the rules its input names, so v2 logs, the QA
fixture and the dev replay route keep replaying after `default` becomes v3.

**Old phones.** The installed phone can only play v2; given a v3 ticket, its
`FightState` throws. So the server opens v3 only for a phone that asks. New
phones send `X-Ironroad-Fight-Rules: 3` (the capability-header pattern of
`X-Ironroad-Kinetics`), and the server opens under the newest rules at or
below that. With no header it opens v2. The new phone plays whichever version
its ticket names, so it also works against a server that has not deployed v3.

**Encounter card.** Its "MAX HIT" shows the player's scaling stat, which is not
a damage ceiling under the bestiary's definition (PR #137). It is replaced by
the true Max Hit of the player's attacks against this creature: the same
arithmetic `MaxHit` uses (top of the roll, a critical where possible, the
type chart, before the creature's defence). The label stays "MAX HIT". The
exact layout waits for PR #141, which also edits the card.

## Damage skills table

`[ASSUMPTION]` for every row except the decision 18 examples. Reasoned by
analogy to decision 18's classes: heavy two-handed or crushing swings read
**back and shoulders** (the maul); bladed, thrusting or one-handed weapons read
**forearms and triceps** (the blade).

| Weapon | Type | Class by analogy | Damage skills | Source |
|---|---|---|---|---|
| Iron Maul | crush | maul | back, shoulders | Decision 18 |
| Quarry Blade | slash | blade | forearms, triceps | Decision 18 |
| Abbot's Blade | slash | blade | forearms, triceps | Decision 18 (a blade) |
| Moor Cudgel | crush | heavy crushing | back, shoulders | [ASSUMPTION] |
| Reeve's Hammer | crush | heavy crushing | back, shoulders | [ASSUMPTION] |
| Woodcutter's Axe | slash | heavy two-handed swing | back, shoulders | [ASSUMPTION] |
| Ironbound Barbell | crush | heavy two-handed | back, shoulders | [ASSUMPTION]; chest and triceps (a press) is the alternative |
| Rusted Dirk | pierce | blade | forearms, triceps | [ASSUMPTION] |
| Ash Spear | pierce | thrusting | forearms, triceps | [ASSUMPTION] |
| Hart Spear | pierce | thrusting | forearms, triceps | [ASSUMPTION] |
| Ember Brand | fire | blade (a brand is a sword) | forearms, triceps | [ASSUMPTION] |
| Ash King's Brand | fire | blade | forearms, triceps | [ASSUMPTION] |
| Pitch Torch | fire | one-handed | forearms, triceps | [ASSUMPTION] |
| Punch (no weapon) | crush | naked hand | chest, triceps | A6 |
| Kick (no weapon) | crush | naked hand | quads, glutes | A6 |

Decision 18's bow (back, forearms) and shield (core) have no catalogue item
yet. The table admits them as soon as one exists.

## Files

- Create `Sources/IronroadCore/DamageSkills.swift`.
- Modify `Sources/IronroadCore/CombatRules.swift` (`damageFromWeaponSkills`,
  `v3`, `default`, `supported`, client negotiation),
  `CombatStatistics.swift` (`maxHitByAttack`, `weapon:`), `FightState.swift`,
  `FightEngine.swift`, `FightLog.swift` (`FightError`).
- Modify `Sources/IronroadPersistence/SQLiteFightStore.swift` (the snapshot passes
  the weapon and the negotiated rules) and `Sources/IronroadServer` (store protocol,
  `POST /fights` reads the header), after PR #141 lands.
- Modify `Apps/Shared/SkillsAPIClient.swift` (send the header),
  `Apps/Shared/Orchestration/FightSession.swift` (rules from the ticket), and
  `Apps/iOS/Fight/FightEncounterCard.swift` (the MAX HIT figure).
- Tests: new `DamageSkillsTests`; `CombatStatisticsTests`, `CombatRulesTests`
  or equivalent, `FightEngineTests` (a v3 golden beside the untouched v2
  golden), `FightStateTests`, `SQLiteFightStoreTests`, `FightRouteTests`,
  `FightSessionTests`, the client tests.

## Tests (each able to fail for a real bug)

- Table: every catalogue weapon has a row; every row names catalogue weapons and
  lifting skills only; decision 18 and A6 rows read exactly as written.
- Projection: under v3 a maul gives the mean of back and shoulders for both
  attacks; bare hands give chest+triceps then quads+glutes; raising a skill the
  weapon does not read changes nothing. Under v2 the field is absent from JSON.
- Engine: two v3 inputs that differ only in Punch's figure resolve Punch hits
  differently and Kick hits identically, draw for draw. A v3 input with no
  figures is refused.
- Replay: `FightEngineTests`' v2 golden `ce361afe81335e0c` and the QA
  fixture `moor-bandit-win.json` replay unchanged; a new v3 golden is pinned.
- Negotiation: no header opens v2; header 3 opens v3; an unknown higher number
  opens the newest supported; the store snapshots v3 figures from the worn
  weapon, and a v3 fight submits and replays.
- Phone: a session built from a v2 ticket still plays after `default` moves to
  v3; the client sends the header.
- Card: the MAX HIT figure equals the damage arithmetic's top for the best
  attack, and never the raw scaling stat.

## Assumptions

- `[ASSUMPTION]` Every weapon row not named by decision 18, as in the table.
- `[ASSUMPTION]` A6 for the naked hand.
- `[ASSUMPTION]` v3 ships on its own. Plan G1 bundles open-encounter pursuit,
  hit points, the five prayers and the numeric telegraph into one v3; those
  are separate nodes and later rule versions (the numeric telegraph is
  withdrawn by AD-028).
- `[ASSUMPTION]` Header negotiation keeps the installed phone on v2 until it
  updates, with no setting to change.
- `[ASSUMPTION]` `maxHit` (the mean of all eleven lifting skills) stays in the
  snapshot, unchanged, for v2 fights and older phones; v3 fights ignore it.
- `[ASSUMPTION]` The card's MAX HIT becomes the true ceiling of the player's
  best attack against the creature.

## Steps

- [x] 1. Plan, draft PR.
- [x] 2. Failing table tests; `DamageSkills`.
- [x] 3. Failing rules and projection tests; `CombatRules.v3`, `maxHitByAttack`.
- [x] 4. Failing engine tests (per-attack figure, refusal, rules from input,
      v2 goldens untouched, v3 golden); engine.
- [x] 5. Merge master after PR #141; failing store, route and negotiation
      tests; server and store.
- [x] 6. Phone: rules from the ticket, the header, the card; tests.
- [x] 7. Merge master again; full Swift suite; iOS and Watch builds.
- [ ] 8. PR ready for review; claim stays active.
