# The seven open TestFlight reports of October 2026

Status: built and tested on `claude/tf-october-reports`; what was run and what was not is on the
[evidence page](../../qa/2026-12-22-october-testflight-reports.md). What is
deployed and uploaded is at the top of the [joint release page](../../operations/2026-12-22-joint-release.md).
App: Iron Road (6817876444), builds 3604 and 3605, iPhone18,1, iOS 27.0.1.
Raw reports and screenshots stay outside Git; each row below carries the marker's last part (`testflight:local-apple:6817876444:<id>`).

| Report | What the tester said | Node |
|---|---|---|
| `AFEMwaOHdM1VBOnaR4F4-Ps` (15 Oct) | A cardio result shows no levels and no change per skill | `tf-activity-result-levels` |
| `AIZjV8b3r-r8BlxdV2yd91o` (18 Oct) | The Log row has a personal best rosette and nothing says which lift | `tf-new-best-where` |
| `AIafGcDmOSeFexvAc3Bvalg` (18 Oct) | A finished workout does not mark the day done on the XP forecast | `tf-forecast-day-done` |
| `AAHalMbPTzR9rAeIB3Rdxrw` (18 Oct) | Apple Health workouts show no detail, no basis for their XP, and 38k for 15 minutes looks too much | `sh-cardio-workout-details` |
| `AKSrT0o4n0Z_iKlVtxNlBf0` (20 Oct) | Tapping an achievement should show a set that would earn it, stepped like the XP forecast, in a half-height sheet | `tf-diary-task-examples` |
| `ABXrEBNLKji3HFLZ4sjrolo` (18 Oct) | Only the Power level-up notification arrived | `nt-level-up-push-siblings` (PR #425) |
| `AFrvb8FWdXUA-oBzBh2wm9A` (19 Oct) | The reward lamp above the chest is tiny | `tf-diary-lamp-size` (PR #424) |

Found while tracing the first report and fixed here too: `nt-outcome-extra-fields`, a workout that wins a pet could stop every result from loading.

## Achievements: a set that would earn it

Cause: the server sent each task as finished sentences. The rule, the kilograms it means for this player and the lifts that count never reached the phone, so a tap had nothing to open.

Change:
- `GET /diaries` gives every open task an optional `guide`: an example the player can step, a note on what counts, and up to eight exercises that count, the player's own most recent first, with how many more there are.
- The example is worked out from today's body weight by the rules that tick the task (`DiaryGuide`, `DiaryExample`). Stepping one number moves the others to the lightest answer that still counts, so the sheet can only ever show something that earns the task. `DiaryGuideTests` proves this for all 167 built-in tasks by doing exactly what the sheet says and asking the judge.
- The row keeps its checkbox, title, bar and, once done, the date and the set. Its detail, progress and "Counted:" lines move to the sheet.
- The steppers share the forecast editor's button (`stepButtonPlate`).
- An older server sends no guide, and the sheet then shows the task's own words.

Cost, measured on the built-in catalogue with 148 tasks open and 400 logged workouts: `GET /diaries` grows from 45 KB to 85 KB, and working the guides out adds about 7% to the time the judge already takes.

Speech rule: a diary task's sheet may show an exercise, a weight, sets and reps that would earn the task, because the report asks for exactly that. It still never says when or how often to train; `DiaryCopy.recordStrings()` keeps the new wording under the same scan.

Choices made here, not in the report: the sheet shows only qualifying sets rather than a pass or fail verdict, open rows keep their progress bar, and done rows keep the set beside the date.

## Deleting a recorded activity takes its XP back

Found while tracing the cardio reports (`in-activity-delete-xp`). Deleting an Apple Health workout from the Log hid the row and left its XP in every skill. The owner's rule of 15 October 2026 is that a real duplicate is deleted from the Log, so the XP has to go with it.

Cause: a replay rebuilds XP from what is stored. It asks whether a legacy Health award was deleted; the read added for activities, `readActivityEntries`, never asked. The branch that hands back a deleted activity's unopened reward was already written, and could not be reached for the same reason.

Change: one rule, `activityIsDeletedSQL`, wherever an activity is treated as something that happened:
- what it earns (`readActivityEntries`);
- what a later copy of the same session may join (`readMatchCandidates`), so deleting the Health copy leaves the workout app's copy to count on its own;
- how much of the day's yoga or Pilates allowance is used (`flexibilityMinutesEarlier`);
- which achievements it ticks (`readStoredOutings`), and whether it can still be settled (`dueActivityIDs`);
- whether it ends a gap for the comeback bonus, or holds one as paid (`SQLiteComebackStore`, once that bonus is switched on).

A deletion also puts right what the activity had already changed for others (`settleAroundDeletedActivities`):
- A Hevy row joined to it, or waiting on "Same activity?", is matched again, because its workout is still in the Log. It joins a second Apple Health recording of the same session, or waits on that one with its question. With none left, or once that question is answered "Separate", it becomes an activity of its own. The session already had its one reward roll, so that one is settled as waived and rolls nothing.
- An Apple Health recording still waiting on the entry that went is matched again in the same way. It was never paid, so once it stands alone it earns its XP and gets its own reward roll.
- A yoga or Pilates class later that day had been priced as if the deleted minutes came first. It goes back to the price it would have had, and its receipt says "Updated when you deleted an earlier recording that day". This only ever raises a price: a class that reached the server before an earlier one was paid in full, and keeps that.

Activities deleted on an older server get the same treatment from the sweep that already runs every five minutes. It finds nothing on every later pass. Each repair is named for the moment it ran, so it works again if this release is rolled back (the older server pays a deleted activity again at its next replay) and then put back. A level that changes is noted in the inbox as "Stats updated", without an alert.

What stands (D4 and D5 of the [activity-scoring plan](2026-09-19-source-agnostic-activity-scoring.md)): Kinetics an activity has already forged, rewards already opened, diary tiers already claimed, and an activity whose parent Hevy workout was deleted, which goes back to its own Log row and keeps its XP until that row is deleted too.

## Which lift set a new best

Cause: the workout's page named the lift in 13-point text beside one exercise in a folded list, and only when that set had scored XP. A custom exercise never scores, so a custom lift's best gave the row a rosette and the page nothing. A row could also wear a rosette its page would never explain, when the page shows a preserved original.

Change:
- The page names each new best near the top, outside any fold: the lift, the set, the estimated one-rep max before and after, and the gain. Past three bests each takes one line and the heading says what the kilograms measure.
- The same rosette marks the exercise's row and page, the exact set and its page, the exercise on a skill page, and the entry in the lift's own history.
- One rule, `WorkoutDetailPayload.presentableNewBests`, decides what a page may show, and `GET /workouts` sets the row's flag only when that page would show something.

The full rules are in `docs/operations/2026-10-15-personal-best-presentation.md`. No stored row, XP rule or schema changed. The stricter row flag and the lift history need the new server.

Part of this report was already fixed on master and is waiting for a server deploy: `87470f32` stops an unchanged workout being treated as edited, which had hidden the sentence on its page.

## Cardio results that showed no change

Cause: a result compares each skill's total before and after the workout. An activity held back, by the old six-hour window or while its workout waited for Energy, was only settled after its XP had been credited, so both readings already held the XP and every skill read as unchanged. Answering "Separate" to "Same activity?" had the same gap, and left the result to a later sweep. No level was announced either.

Change:
- Settling takes the "before" totals without the activity's own XP (`totalsWithoutActivity`), however late it runs. A Separate answer now settles in the same write as the answer, unless the record came from a Hevy workout that still waits for its Energy.
- Stored results are never rewritten. One stored with nothing raised is put right each time it is read, by the server, the phone's saved tray and the Watch's saved copy (`restoringProgressionBeforeAward`): before is after minus what was paid. The figures shown can therefore differ from the stored row. No old level-up is announced late. A result settled more than a week after its workout stays as it was stored: its skills had begun to fade, and its totals look the same as a right one's.
- A skill that only faded by under one XP between the readings is no longer listed as changed, and a change of nothing no longer reads "−0".
- The result is dated by when the workout happened, not when it was settled.

Limit: when two activities settle late for the same skill, each counts from the same total, so both can name the same level.

## A pet win hid every result

Found while tracing the report above (`nt-outcome-extra-fields`). The installed app refuses a result that carries a field it does not know. The server has sent two such fields, for pet wins and bonus weekends, since version 37, and the comeback bonus adds a third, so one workout that wins a pet stops the whole results list from loading.

Change: the new app says it can read them (`X-Ironroad-Outcome-Extras: 1`), and the server leaves them out for any app that does not. A server deploy alone cures the installed app; nobody has to update.

## Apple Health workouts: what was measured and how the XP was worked out

Cause: the server stored each activity's time, distance and power and never sent them. Its start time was lost once the entry was saved for Energy history. The page could only name the method.

Change:
- A receipt carries what its recording measured (`measurements`) and the sum behind its XP (`basis`), both optional. The phone lists time, distance and speed, pace or power, then the sum line by line: minutes at the reference speed, the XP a minute, the speed bonus, then what each skill took at the level it held.
- The sum is worked back out from the stored record by the rules that priced it. When it does not come to exactly the XP shown, the page shows the facts and no sum.
- The page's skill tiles open, its Log row says how long it was, and the Watch gives the facts one line.
- Settings no longer says cardio XP is scored only from heart rate.

Not changed: any rate, limit or stored XP. The report also finds the XP too much for a short ride. That came from the distance an indoor bike shows, which earns nothing from this release on (D4 in `docs/product/2026-12-22-decisions-made-for-ollie.md`). Rides already recorded keep their XP.

## The loot a run, ride or swim wins

Not reported by anyone: found while testing the deletion fix, which had no reward
to take away. Settling an activity stores its loot rolls and leaves the chest to
the replay, and the replay passed every activity by, because it looked the rolls
up through the older `derived_award` table. So fragments, potions, lamps and the
four dropped weapons never arrived from an Apple Health activity or a cardio row
in Hevy. Pets, equipment finds, clue scrolls and Kinetics take another route and
were paid.

- The replay fills the chest from the stored rolls, at the base XP the activity
  settled at. No rolls (backpay) still means no chest.
- `v87-activity-chests` pays what activities already recorded had won, once, from
  those same rolls, as unopened chests. Without it they would have turned up a few
  at a time, whenever some other change made the replay reach back that far.
- A chest belongs to the activity but is offered on the entry the Log lists it
  under, which for cardio logged in Hevy is the workout's row.
- The page about an activity says a loot box is waiting instead of naming what is
  in it.
- An entry stays in the Log until its chest is opened. The Log answered its newest
  50 entries and `GET /drops` its newest 100 chests, opened ones included, so one
  left shut long enough could never be opened again.
- That can make the list longer, and the list was slow: for each entry the server
  read and decoded the stored original of every workout the player has, up to six
  times. A page now reads them once.

## A finished workout marks its day done

Cause: the phone read the week's forecast when Home first appeared and kept that copy until the app was opened afresh. The workout reached the server and the server marked the day done, but nothing told the phone to read the forecast again. Behind it sat a second fault: nothing told a plan that its day had been trained, so the plan stayed in the week's totals and on the Watch until its own hour passed.

Change:
- The phone reads the forecast again when the player's progress or Energy moves, on coming back from the background, on a pull to refresh and when the day changes. Nothing asks on a timer, because each forecast replays the whole history on the server. A read that fails is tried again after the next workout check.
- On the server, today's plan stays ahead until the local day ends. A gym workout finished that day settles every plan for the day except one added, or moved to that day, after it, whatever the workout was. A workout that earned nothing still makes its day done, with its title and 0 XP.
- What only Apple Health recorded settles a plan to do the same activity again, and no other. A planned swim can only be finished that way, but a walk to work should not cancel an evening session.
- A finished today can still take another session.
- A day is done only when something finished on it and nothing is still ahead. A day with both shows what was earned first, then each session ahead, on the week strip, Home, the planning screen and the month.
- A week or month still being read, or one that cannot be read, shows its name and its days, and nothing of the one before it.
- Nudges keep their own reading and still leave out a session whose time has passed.
- One reading of the clock serves a whole request, so a week that ends while it is being answered no longer fails.

The QA server now answers the forecast, so a report about it can be replayed. It has no Hevy routines to offer, only past sessions to plan again.

Not changed: plans are not matched to workouts. The rule is written into `docs/product/2026-10-04-xp-forecast-hevy-routines-brief.md`.
