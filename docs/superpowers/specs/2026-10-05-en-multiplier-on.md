# Energy XP multiplier switched on in production

**Status:** The switch is committed on this branch. It is not merged and not deployed. Merging `fly.toml` turns it on at the next server deploy, whatever that deploy is for, so this PR stays a draft until the fixes below land and Ollie chooses the deploy.

## Summary

On 4 October 2026 Ollie said "Yes switch on multipler". Today production pays every workout 1.00× (`WORKOUT_XP_FINALIZATION_POLICY = immediateNeutral`, roadmap node `en-workout-only-xp`, live since September). Setting the policy to `energyEvidence` makes a workout's XP depend on the player's Energy tier: Fresh legs pays more, Exhausted pays less. Switched on as the code stands, the server would wait for the iPhone's Energy reading before scoring a Hevy workout, holding levels back for up to 24 hours. Ollie's design (5 October) removes the wait: score at once from a cached Energy reading, and reconcile in the background.

## What a player would experience if the switch were deployed without this card

These come from the review of PR #318 on 5 October 2026 (`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth-core/review.txt`, finding I-1), which read the code.

- The iPhone sends its Energy reading only when Ironroad is opened or brought back to the front, on pull-to-refresh in Energy detail, or when a new Apple Health sleep sample wakes it (if sleep recovery is on). Nothing sends it in the background, and the 15-second workout poll doesn't trigger it (`RecoveryEnergyStore.swift:691`, `:886`; `RecoveryEnergyRefreshOrchestration.swift:198-204`; `PhoneWorkoutRefreshCoordinator.swift:115-140`).
- So a workout that arrives while the app is already open stays pending until the app is left and reopened.
- If the app isn't opened, or if sleep recovery is on and no sleep ended in the 20 hours before the workout, the workout waits the full 24 hours and is then paid at 1.00×. A player can dodge the 0.75× and 0.25× penalties by not opening the app for a day.
- Ollie's iPhone has no push registration on the server, so there is no lock-screen alert either way.
- On the day of the switch, the Home Energy card follows the policy saved on the newest workout, and every workout so far was saved under the old policy. So a player on 8 Energy sees "FULL XP" and "Energy bonuses are switched off", then gets 0.25× (finding I-3, `PhoneHomeScreen.swift:329-331`). A rollback shows the reverse.

## Ollie's decisions

- 4 October 2026: "Yes switch on multipler" (answer to #283's decision 1).
- 4 October 2026: "Pass" on the missing iPhone push registration.
- **5 October 2026, the design (Ollie):** "We should get an idea of the energy before the workout on a given day and store it as a cache and then apply the levels and XP immediately. Only in the background do you do the reconciliation with the server to confirm that the cached logic holds up." And on the 24-hour deadline: "we can design a solution where we don't need to have this constraint, as we can have it immediately with the energy levels, by smart buffering and caching and doing that server update in the background." Levels never wait for the phone, and the 24-hour timeout goes away.

## What to build

The design is Ollie's from 5 October 2026: score immediately from a cached Energy reading, and reconcile in the background.

1. **Keep a cached Energy reading on the server.** Every time the iPhone works out its Energy, it already does so on open, on returning to the front, on pull-to-refresh, and when a new Apple Health sleep sample wakes it. Each time, it uploads a dated snapshot: the Energy value, its tier, and the time it was true. The server keeps a short timeline of these snapshots per player. Where the server can work Energy out itself (it already records workout debits, roadmap node `en-debits`, and receives sleep restoration, `en-sleep`), it rolls the last snapshot forward to the workout's start time instead of waiting.
2. **Score straight away.** When a Hevy workout arrives, the server takes the Energy tier from the latest snapshot at or before the workout's start, rolled forward as above. It scores the workout, its levels, the level-up notice, the result and the loot box at that tier immediately, in the same transaction as today's 1.00× path. With no snapshot at all (a brand-new player, say), it scores at 1.00× and marks the tier "provisional".
3. **Reconcile in the background.** When a later snapshot covers the workout's start time and gives a different tier, perhaps because a late sleep sample changed the night's restoration, the server appends one correction entry for the difference. It never rewrites the original, which keeps the ledger append-only as it is today. The correction shows in XP history as an "Energy check" line. [ASSUMPTION, ruled in this brief, overrule if wrong: corrections apply in both directions, but a correction never takes a skill below a level the player has already been shown. If it would, the loss is capped at the level boundary. Reconciliation stops once the workout is seven days old.]
4. **No deadline.** The 24-hour wait and its 1.00× fallback are removed, so a workout is never held back. A player can't dodge a low tier by not opening the app, because the cached reading (rolled forward from known debits) already reflects the tiring workouts.
5. **The Energy card follows the server's live policy.** Add the live finalisation policy as a field on an existing response the app already reads, and make the card use it instead of the newest workout's saved policy. Keep the old behaviour when the field is absent.
6. **Rehearse what ships.** `snapshot_rehearsal.py` currently forces the old policy for its rehearsal container. Make it rehearse the new one.
7. **Deploy deliberately.** Merge only when the deploy is planned. The deploy is `python3 scripts/snapshot_rehearsal.py all --preapprove-rehearsal`, then the `fly deploy -a ironroad --image … --only-machines …` it prints, run from the repo root. Ollie starts that run himself. Confirm it with `fly config show -a ironroad` and the first new workout's receipt showing a tier. To roll back, set the policy to `immediateNeutral` and deploy.
8. **Release log.** Add "Your Energy now raises or lowers the XP each workout earns, straight away." (73 characters) to the entry dated on the deploy day.

## Out of scope

The Energy screens' wording beyond the card's policy line (that is #333, `sh-energy-truth`). The iPhone push registration, which Ollie passed on.

## Depends on and blocks

- Depends on #318 (`sh-first-run-truth-core`), which makes the Energy forecast follow the server's policy.
- Blocks the honest version of #333's Energy story, since its receipts only show tiers once the multiplier is on.

## References

- Review of #318: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth-core/review.txt`, findings I-1, I-2 and I-3.
- Current policy node `en-workout-only-xp`: `docs/operations/2026-09-09-workout-slice-release.md`, `docs/superpowers/plans/2026-09-08-immediate-workout-outcomes.md`, PR #55.
- Finalisation by tier: roadmap node `en-finalisation`.
- The commit on this branch that flips `fly.toml` and adds the runbook note (cherry-picked from #318's f164bac2).

## Acceptance and proof

- With the app open, a new Hevy workout in the QA rig settles at its Energy tier within 30 seconds, and a test proves the poll triggers the reading.
- The Energy card shows the server's live policy on the day of the switch, with a test across "policy field present and on", "present and off" and "absent".
- The rehearsal runs under `energyEvidence`.
- After the deploy, the first real workout's receipt shows its tier, and the card agrees.

## Open questions for Ollie

None blocking. Ollie settled both earlier questions on 5 October with the cache-and-reconcile design above. The reconciliation rule in step 3 is ruled here as an assumption and can be overruled.

## Checklist

- [ ] Energy snapshot upload from the iPhone and a per-player snapshot timeline on the server, with tests.
- [ ] Roll the latest snapshot forward to the workout's start from known debits and restoration, with tests.
- [ ] Score immediately at the cached tier; provisional 1.00× when there is no snapshot; remove the 24-hour wait.
- [ ] Background reconciliation as an appended "Energy check" correction, with the level-floor and seven-day rules and tests.
- [ ] Live policy field on the server response; the card reads it, with fallback and tests.
- [ ] The rehearsal exercises the new policy.
- [ ] Release-log line on the deploy day.
- [ ] Merge, then Ollie runs the deploy; confirm with `fly config show` and the first receipt.
- [ ] Roadmap node `en-multiplier-on` released to live.
