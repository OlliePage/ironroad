# A standard night's sleep when Sleep recovery is off, and a sleep setting that survives updates

Status: proposed; no implementation or device verification claimed.
App: Iron Road (App Store Connect 6817876444, `uk.co.ollie.ironroad`); inspected source: master `326c391f`.
Roadmap node: `tf-energy-assumed-sleep`.
Related: #366 (Energy rules v2, merged; the plan is `docs/superpowers/plans/2026-10-10-tf-energy-balance-tuning.md`), #365 (the workout's Energy box shows only the XP multiplier, merged), #333 (Energy wording on every screen, open backlog plan with no code).

## Evidence

Submission marker: `testflight:local-apple:6817876444:AAQFrHTN4RhgKhPfuahO0Zc`. Its evidence hash is the SHA-256 of the canonical JSON of {comment, build 3598, device, OS, created date, attachment SHA-256}, and is kept in the private run receipt.

The tester ran build 3598 on an iPhone with iOS 27.0.1 and reported it on 14 Oct 2026 at 12:58 BST, from the Adventure Log. The workout "Day 2: Lower (Strength)" showed −122 Energy and "XP ×0.25", and the tester asked whether ×0.25 applied to that workout or to the next one. In follow-up the tester (Ollie) said they had plenty of Energy, that the app turns Sleep recovery off at every update, and gave this ruling: **if sleep isn't toggled on, assume a standard 8 hours flat.**

The private evidence is a read-only copy of the production database taken on 14 Oct at 13:51 BST, held in the testflight-feedback run `ironroad-20261014-1341`. The figures below come from it.

| When (BST) | Event | Energy |
|---|---|---|
| 12 Oct 22:10 → 13 Oct 07:10 | a night | 74 → 76 (+2) |
| 13 Oct 17:20–18:21 | Day 1 Upper: cost 107, started at 77 (×1.00) | 77 → −25 (the floor) |
| 14 Oct 08:21 | first reading after the night | −23 (+2) |
| 14 Oct 09:49 | the reading used for scoring, 33 minutes before the start | −23 |
| 14 Oct 11:22–12:17 | Day 2 Lower: cost 122, started at −23, so Exhausted ×0.25 | −23 → −25 |
| 14 Oct 12:57 | the phone confirmed −23; no correction | |

Scoring was faithful to the phone. The workout's own cost was excluded (by ID in `Sources/IronroadCore/RecoveryEnergyXP.swift` `replayImmediatelyBeforeWorkout`, and by time in `Sources/IronroadPersistence/SQLiteRecoveryEnergyXPStore.swift` `shadowEstimate`). On each of the last two nights the only gain was the two 6-hourly passive points: sleep contributed nothing. Sleep recovery is opt-in and starts off (`Apps/iOS/RecoveryEnergyPersistence.swift:54`). Rules v2 were tuned on the assumption of 31–35 points of recovery a day including sleep. Without sleep, recovery is 4 points a day, so getting from −25 back to Normal (30) takes about two weeks.

## Part 1: a standard night when Sleep recovery is off

Expected behaviour (Ollie, 14 Oct 2026): when Sleep recovery is off, Energy restores as if the player slept a standard 8 hours every night.

- [ ] Energy rules v3: v1 and v2 stay frozen. v3 equals v2 plus `assumedNightPoints`, which is 24: the score `sleepRestoration` gives 8 hours asleep when awake time is unknown. [ASSUMPTION] I chose 24 over 28 because continuity points need measured awake time, and "8 hours flat" names duration only. Raising it to 28 is a single constant. v3 takes effect at a recorded switch time, so earlier nights are never recalculated, the same way the v2 switch was handled.
- [ ] Credit time. One assumed night is credited at 07:00 local time each day, as a ledger event with a stable ID (`sleep:assumed:<local date>`) worth +`assumedNightPoints`. It is credited only while Sleep recovery is off. Turning sleep on stops future assumed nights and never removes past ones. Turning it off resumes from the next 07:00.
- [ ] Phone: materialise assumed nights in `Apps/iOS/RecoveryEnergyStore.swift` beside the passive recovery (`materialisePassiveRecovery`), using the same durability and idempotence rules. They count toward the pre-workout balance in `makeXPAttestation` (`replayImmediatelyBeforeWorkout` already includes any event effective before the start).
- [ ] Server: the immediate score projects the last phone reading forward to the workout's start (`RecoveryEnergyRollForward.projection`, which today never counts sleep). It must add the assumed nights the phone would have added. The snapshot upload carries two new fields: `sleepSource` (`measured` or `assumed`) and the phone's time zone identifier. When `assumed`, the projection adds `assumedNightPoints` for each local 07:00 crossed between the snapshot and the start. This adds a migration with two nullable columns on `recovery_energy_snapshot`, and an older phone that omits them gets today's behaviour.
- [ ] Watch replica and complications follow the phone ledger, so no separate rule is needed. Check that the replica decodes the new event kind.
- [ ] Wording: the Settings detail under Sleep recovery says that when it is off, Iron Road counts a standard 8-hour night each morning. The Energy history row reads "Standard night +24". Update the Wiki's Energy guide in the same wording. No accessibility work.
- [ ] Product contract: amend "Missing sleep data" in `docs/product/2026-09-02-energy-and-sleep-recovery.md` (done in this PR).
- [ ] Release-log line in `Apps/Shared/releases.json`.
- [ ] Server deploy (rules epoch v3) plus a TestFlight build. The phone and server must both know v3 before the epoch is recorded, as with the v2 hold (`pl-energy-v2-hold`).

Effect on today's report: none, even after the fix. Day 1 ended at 18:21 on Monday at −25. With a standard night at 07:00 (+24) and two passive points, Energy at 11:22 on Tuesday would have been 1, which is still Exhausted ×0.25. That is the outcome rules v2 chose for a hard session less than a day after another hard one. The fix changes how fast a player recovers from day to day. It does not change that outcome.

## Part 2: Sleep recovery switches itself off after an app update

Ollie reports that every update turns Sleep recovery off. Nothing in the code turns it off except the Settings toggle (`setSleepRecoveryEnabled(false)`) and the creation of a fresh Energy document. The flag lives in the saved Energy document (`RecoveryEnergyLocalDocument.sleepRecoveryEnabled`) and is mirrored to `UserDefaults` (`ironroad.sleepRecoveryEnabled`).

Hypotheses, unproven:
1. After an update the saved document fails to decode, gets quarantined, and is replaced by a fresh one (`RecoveryEnergyStore.swift:345-353`). That would also restart Energy at 100 and show "Energy restarted at 100…". The 14 Oct update showed no such restart (readings were continuous at −23), so this does not explain that update. Check older updates for a change of `store_instance_id` across snapshots.
2. Settings draws the toggle from the in-memory `@Published sleepRecoveryEnabled = false` before the store has loaded. A tap in that window could flip the setting the wrong way, and the toggle would look off.
3. HealthKit read authorisation is re-requested or reported differently after an update, and enabling fails silently into `needsAttention`. The flag stays off and the toggle shows off.

Steps:
- [ ] Reproduce in the simulator: install build A, turn Sleep recovery on, install build B over it (`simctl install` keeps app data), relaunch, open Settings. Record the document's flag, the `UserDefaults` mirror and the toggle as shown.
- [ ] Fix the cause found. Whatever it is, the toggle must not be drawn until the store has loaded, and a decode failure must keep the user's sleep choice.
- [ ] Add a UI test that installs over an existing install and keeps Sleep recovery on.

## Acceptance

- With Sleep recovery off, a player at −25 at 18:00 shows −25 + 24 + passive points at 08:00 the next day on the phone, Watch and HUD. A workout started then is scored at that balance by the server's immediate score, and the phone's confirmation agrees.
- With Sleep recovery on, nothing changes from today.
- The v1 and v2 history replays byte-identical. Tests cover rules v3 at the switch boundary, a night crossing a time-zone change, and an older phone without the new snapshot fields.
- Installing a newer build over an existing one keeps Sleep recovery on.
- Device check pending until a TestFlight build carries the fix.

## Open questions

- Should a standard night also be credited when Sleep recovery is on but a night has no sleep data (the watch wasn't worn, say)? Ollie's ruling covers only the switched-off case. This plan keeps it to that, and today's rule stays for the switched-on case: such a workout waits and then falls back to ×1.00.
