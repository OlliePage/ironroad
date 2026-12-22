# The seven open TestFlight reports of October 2026

Status: in progress on `claude/tf-october-reports`. Nothing deployed or uploaded.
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

Change: one rule, `activityIsDeletedSQL`, in the three reads that treat an activity as something that happened:
- what it earns (`readActivityEntries`);
- what a later copy of the same session may join (`readMatchCandidates`), so deleting the Health copy leaves the workout app's copy to count on its own;
- how much of the day's yoga or Pilates allowance is used (`flexibilityMinutesEarlier`).

Activities deleted on an older server are put right once, by the sweep that already runs every five minutes. A level that changes is noted in the inbox as "Stats updated", without an alert.

What stands: Kinetics an activity has already forged (decision D5), rewards already opened, and an activity whose parent Hevy workout was deleted, which goes back to its own Log row and keeps its XP until that row is deleted too (decision D4).

## Which lift set a new best

Cause: the workout's page named the lift in 13-point text beside one exercise in a folded list, and only when that set had scored XP. A custom exercise never scores, so a custom lift's best gave the row a rosette and the page nothing. A row could also wear a rosette its page would never explain, when the page shows a preserved original.

Change:
- The page names each new best near the top, outside any fold: the lift, the set, the estimated one-rep max before and after, and the gain. Past three bests each takes one line and the heading says what the kilograms measure.
- The same rosette marks the exercise's row and page, the exact set and its page, the exercise on a skill page, and the entry in the lift's own history.
- One rule, `WorkoutDetailPayload.presentableNewBests`, decides what a page may show, and `GET /workouts` sets the row's flag only when that page would show something.

The full rules are in `docs/operations/2026-10-15-personal-best-presentation.md`. No stored row, XP rule or schema changed. The stricter row flag and the lift history need the new server.

Part of this report was already fixed on master and is waiting for a server deploy: `87470f32` stops an unchanged workout being treated as edited, which had hidden the sentence on its page.
