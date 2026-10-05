# Energy XP multiplier switched on in production

**Status:** The switch is committed on this branch. It is not merged and not deployed. Merging `fly.toml` turns it on at the next server deploy, whatever that deploy is for, so this PR stays a draft until the fixes below land and Ollie chooses the deploy.

## Summary

On 4 October 2026 Ollie said "Yes switch on multipler". Today production pays every workout 1.00× (`WORKOUT_XP_FINALIZATION_POLICY = immediateNeutral`, roadmap node `en-workout-only-xp`, live since September). Setting the policy to `energyEvidence` makes a workout's XP depend on the player's Energy tier: Fresh legs pays more, Exhausted pays less. The catch is that the server must wait for the iPhone's Energy reading before it can score a Hevy workout. Until the reading arrives, levels, the level-up notice, the workout result and its loot box all wait, for up to 24 hours. This card shortens that wait, makes the Home Energy card tell the truth on the day of the switch, and then deploys.

## What a player experiences if this is deployed as it stands

These come from the review of PR #318 on 5 October 2026 (`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth-core/review.txt`, finding I-1), which read the code.

- The iPhone sends its Energy reading only when Ironroad is opened or brought back to the front, on pull-to-refresh in Energy detail, or when a new Apple Health sleep sample wakes it (if sleep recovery is on). Nothing sends it in the background, and the 15-second workout poll doesn't trigger it (`RecoveryEnergyStore.swift:691`, `:886`; `RecoveryEnergyRefreshOrchestration.swift:198-204`; `PhoneWorkoutRefreshCoordinator.swift:115-140`).
- So a workout that arrives while the app is already open stays pending until the app is left and reopened.
- If the app isn't opened, or if sleep recovery is on and no sleep ended in the 20 hours before the workout, the workout waits the full 24 hours and is then paid at 1.00×. A player can dodge the 0.75× and 0.25× penalties by not opening the app for a day.
- Ollie's iPhone has no push registration on the server, so there is no lock-screen alert either way.
- On the day of the switch, the Home Energy card follows the policy saved on the newest workout, and every workout so far was saved under the old policy. So a player on 8 Energy sees "FULL XP" and "Energy bonuses are switched off", then gets 0.25× (finding I-3, `PhoneHomeScreen.swift:329-331`). A rollback shows the reverse.

## Ollie's decisions

- 4 October 2026: "Yes switch on multipler" (answer to #283's decision 1).
- 4 October 2026: "Pass" on the missing iPhone push registration.

## What to build

1. **Send the Energy reading as soon as a pending workout is seen.** When the workout poll or a push reveals a workout awaiting Energy evidence, the iPhone sends its reading straight away. A workout that lands while the app is open then settles within seconds. Background delivery (HealthKit background delivery or a background app refresh task) is worth adding if it fits the existing `RecoveryEnergyRefreshOrchestration`.
2. **The Energy card follows the server's live policy.** Add the live finalisation policy as a field on an existing response the app already reads, and make the card use it in place of the newest workout's saved policy. Keep the old behaviour when the field is absent, so an older server still works.
3. **Close the dodge.** Decide whether a workout that times out at 24 hours should pay 1.00× or the tier the phone would have reported. That is an open question for Ollie.
4. **Deploy deliberately.** Merge only when the deploy is planned. The deploy is `python3 scripts/snapshot_rehearsal.py all --preapprove-rehearsal`, then the `fly deploy -a ironroad --image … --only-machines …` it prints, run from the repo root so `fly.toml`'s settings apply. Ollie starts that run himself. Confirm it with `fly config show -a ironroad` and the first new workout's receipt showing a tier. To roll back, set the policy to `immediateNeutral` and deploy.
5. **Rehearsal.** `snapshot_rehearsal.py` forces the old policy for its rehearsal container, so the rehearsal never exercises the new one. Make it rehearse the policy that will ship.
6. **Release log.** Add "Your Energy now raises or lowers the XP each workout earns." (63 characters) to the entry dated on the deploy day.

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

1. Knowing that levels wait until you open the app (or up to 24 hours), do you still want the multiplier on? With fix 1, a workout that arrives while the app is open settles within seconds. A workout logged with the app closed still waits until you next open it.
2. When a workout times out at 24 hours without an Energy reading, should it pay 1.00× (as today) or the tier the phone would have reported?

## Checklist

- [ ] Send the Energy reading as soon as a pending workout is seen, with a test.
- [ ] Live policy field on the server response; the card reads it, with fallback and tests.
- [ ] The rehearsal exercises `energyEvidence`.
- [ ] Ollie's answers to the open questions recorded here.
- [ ] Release-log line on the deploy day.
- [ ] Merge, then Ollie runs the deploy; confirm with `fly config show` and the first receipt.
- [ ] Roadmap node `en-multiplier-on` released to live.
