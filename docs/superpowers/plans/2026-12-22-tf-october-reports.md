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

Speech rule: a diary task's sheet may show an exercise, a weight, sets and reps that would earn the task, because the report asks for exactly that. It still never says when or how often to train; `DiaryCopy.recordStrings()` keeps the new wording under the same scan.

Choices made here, not in the report: the sheet shows only qualifying sets rather than a pass or fail verdict, open rows keep their progress bar, and done rows keep the set beside the date.

