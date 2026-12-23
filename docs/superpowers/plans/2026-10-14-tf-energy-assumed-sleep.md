# Undo the heavy Energy drain, rescore 14 Oct, count a standard night when sleep is off, and keep the sleep setting across updates

Status: proposed; no implementation or device verification claimed.
App: Iron Road (App Store Connect 6817876444, `uk.co.ollie.ironroad`); inspected source: master `326c391f`.
Roadmap node: `tf-energy-assumed-sleep`.
Related: #366 (Energy rules v2, merged 10 Oct, live 11 Oct 17:12 UTC; plan `docs/superpowers/plans/2026-10-10-tf-energy-balance-tuning.md`, now superseded), #365 (the workout's Energy box shows only the XP multiplier, merged), #333 (Energy wording on every screen, open backlog plan with no code).

## Rulings (Ollie, 14 Oct 2026)

1. **Undo rules v2's drain.** On a split routine each day trains different muscles, so a hard session yesterday should not cut today's XP. Energy is not tracked per skill or per muscle (too complicated for now), so one shared Energy must not punish a split week. Return to the v1 behaviour: workout cost by duration (8 to 35), and passive recovery of 1 point every 3 hours. A per-skill or per-muscle Energy is possible later work, not this plan.
2. **Rescore 14 Oct's "Day 2: Lower (Strength)"** under the restored rules.
3. **A standard night when Sleep recovery is off:** "if there's no sleep toggled, it should assume a standard 8 hours flat".
4. **The sleep setting must survive app updates.** At present every update switches it off.

## Evidence

Submission marker: `testflight:local-apple:6817876444:AAQFrHTN4RhgKhPfuahO0Zc` (build 3598, iOS 27.0.1, reported 14 Oct 12:58 BST). Its evidence hash covers the canonical JSON of {comment, build, device, OS, created date, attachment SHA-256} and is kept in the private run receipt. The figures below come from a read-only copy of the production database taken 14 Oct 13:51 BST (private testflight-feedback run `ironroad-20261014-1341`).

| When (BST) | Event | Energy |
|---|---|---|
| 12 Oct 22:10 → 13 Oct 07:10 | a night | 74 → 76 (+2) |
| 13 Oct 17:20–18:21 | Day 1 Upper: v2 cost 107, started at 77, paid ×1.00 | 77 → −25 (the floor) |
| 14 Oct 08:21 | first reading after the night | −23 (+2) |
| 14 Oct 09:49 | the reading used for scoring | −23 |
| 14 Oct 11:22–12:17 | Day 2 Lower: v2 cost 122, started at −23, paid Exhausted ×0.25 | −23 → −25 |
| 14 Oct 12:57 | the phone confirmed −23; no correction | |

Scoring was faithful to the phone, and the workout's own cost was excluded. Sleep added nothing on either night because Sleep recovery was off (`Apps/iOS/RecoveryEnergyPersistence.swift:54`, default off). Only two workouts were priced under v2: sequence 12 (Day 1 Upper, 107) and sequence 13 (Day 2 Lower, 122).

## What the player should see after this ships

Under v1 prices, Day 1 Upper (61 min) would have cost 20 and Day 2 Lower (55 min) 19. Replayed with those prices, Energy would have been about 59 when Day 2 started (77 − 20, plus the two passive points that v2 actually credited overnight). That is Normal ×1.00, so Day 2's XP rises from 17,216 to about 68,900, four times the amount paid. Current Energy rises from −25 to about 40, plus passive points since. Levels already shown never go down (the existing level protection), and here every change is upward.

## Design

**Energy rules v3** (v1 and v2 stay frozen; a rules change is a new version). v3 is v1's prices and passive rate plus one new value:
- workout cost formula 1 (duration, 8 to 35), with no effort reference;
- passive recovery of 1 point every 3 hours;
- the balance floor stays at −25. Existing stored balances are already negative and every boundary accepts −25. With v1 prices a player only reaches debt after several long days without rest. [ASSUMPTION] I kept the floor to avoid another data migration; it has no effect at v1 prices;
- `assumedNightPoints = 24`: while Sleep recovery is off, a "Standard night +24" event at 07:00 local time each day, with the stable ID `sleep:assumed:<local date>`. 24 is what `sleepRestoration` gives 8 hours asleep with awake time unknown. [ASSUMPTION] I chose 24 over 28 because continuity points need measured wake time; 28 is one constant. Turning sleep on stops future standard nights and never removes past ones.

The server switches to v3 through the existing `ENERGY_RULES_VERSION` epoch (`Sources/IronroadPersistence/SQLiteRecoveryEnergyRules.swift`). This appends an epoch starting at boot and never rewrites history.

**Re-pricing the two v2 workouts.** Debits are append-only, and the phone reads them by cursor (`refreshWorkoutDebits`). Re-inserting an existing event with a different cost would be refused as a contradiction. So add a separate, append-only list of cost revisions:
- server table `recovery_energy_debit_revision` (sequence, user_id, workout_id, revised_cost, formula_version, reason, recorded_at), with one row per re-priced workout;
- a new read endpoint `GET /energy/workout-cost-revisions?after=&limit=`, separate from `/energy/workout-debits` so older phones' strict decoders are untouched;
- the server's own replays (the immediate-score projection, re-estimate, Energy checks and the Energy history) use the revised cost wherever one exists;
- the phone pulls revisions after debits, keeping its own `revisionCursor`. It replaces the matching workout event's cost through a new `RecoveryEnergyLedger.revisingWorkoutCost`, replays, then uploads a fresh reading.

**Rescoring the workout.** A server operator command, `ironroad-server energy-reprice --operation <id> [--dry-run]`, follows the existing `preview`/`apply` command pattern in `Sources/IronroadServer/ServerCommandLine.swift`. In one transaction it:
1. writes v1-priced revisions for every debit with formula_version 2;
2. recomputes each affected workout's pre-workout balance from the replayed ledger, which needs the last phone reading before that workout's earlier debit, i.e. reading 28 (77) for Day 1;
3. for each workout whose tier changes, applies a correction through the existing Energy-check path (`applyEnergyCheck`), with a new source `rulesRevision`. That source is allowed past the "already confirmed by the phone" guard, because the rules themselves changed. It replays XP, records the correction in the history, and keeps level protection;
4. prints the before and after for each workout and changes nothing under `--dry-run`.

**The sleep setting resetting after updates.** Nothing in the code turns Sleep recovery off except the Settings toggle and the creation of a fresh Energy document. Suspects:
1. after an update the saved Energy document fails to decode and is replaced by a fresh one (`RecoveryEnergyStore.swift:345-353`);
2. Settings draws the toggle from the in-memory default (`@Published sleepRecoveryEnabled = false`) before the store has loaded, so it shows off and a tap can flip it the wrong way;
3. HealthKit read permission reads differently after an update and enabling falls into `needsAttention`.

Reproduce in the simulator first: install build A, turn Sleep recovery on, install build B over it, relaunch, and record the document flag, the `UserDefaults` mirror and the toggle.

## Tasks

- [ ] T1 Core (`Sources/IronroadCore`): add `RecoveryEnergyRules.v3` and `assumedNightPoints`; extend `supported(schemaVersion:)`; add standard-night event generation (local 07:00, stable IDs, sleep-off only); add `RecoveryEnergyLedger.revisingWorkoutCost`. Tests: v1 and v2 replay unchanged; the v3 switch boundary; a standard night across a time-zone change; the revision replays to the same balance as if v1 had priced the workout.
- [ ] T2 Server persistence: migration for `recovery_energy_debit_revision`; the revised cost used in `shadowEstimate`/`RecoveryEnergyRollForward`, the re-estimate sweep, `applyEnergyCheck` and the Energy history; snapshot upload fields `sleepSource` (`measured`/`assumed`) and the time zone identifier (nullable; an older phone keeps today's behaviour); the roll-forward adds standard nights when `assumed`.
- [ ] T3 Server: the `/energy/workout-cost-revisions` endpoint; the `energy-reprice` command with `--dry-run`; the `rulesRevision` check source. Test with a fixture reproducing the 13–14 Oct table: Day 2 goes Exhausted → Normal, and its XP rises by the expected amount.
- [x] T4 Phone: support v3; pull and apply revisions; materialise standard nights beside passive recovery while sleep is off; snapshot fields; Settings detail wording ("When off, Iron Road counts a standard 8-hour night each morning") and the Energy history row "Standard night +24"; Watch replica decodes the new event. No accessibility work.
- [ ] T5 Sleep setting: reproduce, fix the cause, keep the toggle hidden or disabled until the store has loaded, and add a UI test for install-over-install. In part: the switch is held until the setting loads (PR #392) and while a tap is being saved, and a missing or damaged Energy file keeps the account's last choice. A new phone starts with Sleep recovery off until the player switches it on once, and someone whose setting is already off after the October update must switch it on once more. Still to do: reproduce the original report, and add the install-over-install test.
- [x] T6 Wiki Energy guide and the product contract (`docs/product/2026-09-02-energy-and-sleep-recovery.md`; the sleep-off paragraph is amended in this PR). Mark the v2 plan superseded. Add a release-log line in `Apps/Shared/releases.json`.
- [ ] T7 Release order: (a) a TestFlight build carrying T4/T5, installed on the phone; (b) a server deploy with `ENERGY_RULES_VERSION = "3"`; (c) `energy-reprice --dry-run`, then apply; (d) confirm on the phone that Day 2 shows ×1.00 and Energy is about 40 or more. Ollie starts the deploy (auto mode blocks production deploys).

## Acceptance

- New workouts cost 8 to 35 Energy by duration. Passive recovery is 1 point every 3 hours.
- With Sleep recovery off, a standard night is credited at 07:00 on the phone, the Watch and the HUD. The server's immediate score agrees with the phone's confirmation.
- After the reprice, "Day 2: Lower (Strength)" on 14 Oct shows ×1.00 with about four times its XP. The correction appears in the Energy history. No level goes down.
- v1 and v2 history replays byte-identical apart from the two revised costs.
- Installing a newer build over an existing one keeps Sleep recovery on.
- The device check stays pending until the TestFlight build and the server deploy are both live.

## Open questions

- Should a standard night also count when Sleep recovery is on but a night has no data (the watch wasn't worn)? The ruling covers only the switched-off case, so the switched-on rule stays as it is today.
