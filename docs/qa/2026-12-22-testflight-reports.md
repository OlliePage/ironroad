# Seven open TestFlight reports, builds 3604 and 3605

Written 22 December 2026 for sessions that cannot reach App Store Connect. Node:
`qa-testflight-reports-20261222`. Nothing here is fixed, and nobody has replied to a tester.

App Store Connect holds seven reports, sent between 15 and 20 October. None is older than build
3604 and none is from build 3606. There are no crash reports, so no section has crash frames.
Times are UK time. Testers' names, email addresses, lift weights and screenshots are left out.

| # | Report | Build | Covered by | Fix belongs in | Work left that needs no Mac |
|---|---|---|---|---|---|
| 1 | A ride's result sheet shows no XP or level change | 3604 | `tf-activity-result-levels` | Server | All of it |
| 2 | Only the Power level-up notification arrived | 3605 | Draft [#425](https://github.com/OlliePage/ironroad/pull/425) | Server and app | None |
| 3 | A personal-best ribbon with nothing to explain it | 3605 | `tf-new-best-where`. Half is merged but not deployed | Server deploy, then app | None: the server half is done |
| 4 | A finished workout is not marked done on the XP Forecast | 3605 | `tf-forecast-day-done` | App | Can be written, not run |
| 5 | Apple Health workouts show no detail, and the XP looks too high | 3605 | `sh-cardio-workout-details` | Server, shared code, app | Duration, and sending the other figures |
| 6 | The diary chest lamp is too small | 3605 | Draft [#424](https://github.com/OlliePage/ironroad/pull/424) | App | None |
| 7 | Tap a diary task to see what would achieve it | 3605 | `tf-diary-task-examples` | Server, shared code, app | Sending the target numbers |

## Read this first

- **All seven are taken.** Reports 2 and 6 have draft fixes. Reports 1, 3, 4, 5 and 7 were new when
  they were read. Ollie's Mac session "IronRoad tech tree and TestFlight feedback" claimed all five at
  08:31 on 22 December, on `claude/tf-october-reports`. No fix was built when this was written, and
  that branch was not on GitHub. Leave them to it unless Ollie splits the work.
- **No server fix can go live yet.** Master has not compiled on Linux since 15 October. The repair
  is in draft [#426](https://github.com/OlliePage/ironroad/pull/426). The last recorded server
  deploy is v37, at 16:16 on 15 October.
- **The causes come from reading the code.** Nothing was compiled or run for this write-up, and the
  production database was not read.

## 1. A ride's result sheet shows no XP or level change

- **Sent:** 15 October 2026, 16:19, from build 3604
- **Device:** iPhone 17 Pro, iOS 27.0.1
- **Covered by:** `tf-activity-result-levels`, claimed 22 December. New when read
- **Report ID:** `testflight:local-apple:6817876444:AFEMwaOHdM1VBOnaR4F4-Ps`

> This is broken. Xp breakdown shows 0 xp and 0 levels by skill on the dropdown box

**Screenshot.** The result sheet for a Cycling workout. "Workout XP by skill" shows Quads +10,010,
Glutes +11,905 and Endurance +16,544. Below it, "Recorded skill changes" shows no change for any of
them: Quads level 44 → 44 and 58,014 → 58,014 (0), and the same pattern for Glutes (49) and
Endurance (34). It also lists Conditioning and Prayer, which the ride did not train, as (−0).

**Screen.** `progressionFacts` in `Apps/iOS/PhoneWorkoutOutcomeScreen.swift:605`. It prints what the
server stored, so the app is not at fault.

**Cause.** `Sources/IronroadPersistence/SQLiteActivitySettlement.swift:116` reads the "before" totals
when a ride settles. This ride ended at 13:55 and reached the server while settling still waited up to
six hours. Its XP was credited on arrival. Server v37 went live at 16:16 and settled the ride on
start-up, so "before" already included it.

The ride really raised 16 levels: Quads 42 to 44, Glutes 48 to 49, Endurance 21 to 34. That is worked
back from the XP, and it matches the +16 shown for that Thursday in report 4. Level-up notices use
the same stored figures (`Sources/IronroadCore/LevelUpNotificationContent.swift:26`), so none would
have been sent.

**What is left.** A new ride now settles before its XP is credited, so it should be right. One path
is still wrong: answering "Separate" to "Same activity?"
(`Sources/IronroadPersistence/SQLiteActivityIdentity.swift:320`) credits the XP first and leaves the
settling to the five-minute sweep. No persistence test checks the before and after figures of a
Health ride. The receipt already stored for this ride will stay wrong.

**Fix belongs in** the server. The (−0) is a small app tidy-up in `signedXP`, line 652 of the same
screen.

**Reproduce.** In a persistence test, call `resolveActivity` with `settleImmediately: false`, then
`performReplay`, then `settleActivity`, and read the outcome's `progression`: before equals after. In
the app, answer "Separate" and open the new activity's result a few minutes later.

## 2. Only the Power level-up notification arrived

- **Sent:** 18 October 2026, 18:59, from build 3605
- **Device:** iPhone 17 Pro, iOS 27.0.1
- **Covered by:** draft [#425](https://github.com/OlliePage/ironroad/pull/425), `nt-level-up-push-siblings`
- **Report ID:** `testflight:local-apple:6817876444:ABXrEBNLKji3HFLZ4sjrolo`

> I just had this workout but the only push notification I got was the power level up. Usually I get
> the individual push notifications for each skill

**Screenshot.** Not opened for this write-up. #425 says it shows the six skills the workout raised.

**State.** #425 calls its cause likely, not proven: the phone was briefly unreachable and Apple kept
only the last notification. It needs a server deploy and a new iPhone build, and it does not cover
the Watch.

## 3. A personal-best ribbon with nothing to explain it

- **Sent:** 18 October 2026, 19:00, from build 3605
- **Device:** iPhone 17 Pro, iOS 27.0.1
- **Covered by:** `tf-new-best-where`, claimed 22 December. New when read
- **Report ID:** `testflight:local-apple:6817876444:AIZjV8b3r-r8BlxdV2yd91o`

> I got a blue ribbon on this day which means Personal Best , but I can’t see where as it’s not on
> the screens in this , or on a skill or workout clearly

**Screenshot.** One Log row, cropped: "Day 1: Upper (Strength)", Sunday 18 October 2026 at 17:59,
7 exercises, 1 hr 24 min, +104,209 XP, with a blue rosette.

**Screens.** The Log row (`Apps/iOS/PhoneAdventureLogScreen.swift:502`) and the workout page
(`:1179`, drawn by `Apps/iOS/PhoneNewBestRosette.swift`).

**Cause.** The live server never sends the record to the workout page. The Log list marks any workout
with a new best (`Sources/IronroadServer/WebhookRouter.swift:371`), but the page drops it when the
server calls the workout a preserved original (`:432`). Server v37 calls every workout scored under
the current Energy rules a preserved original, so the row has a rosette and the page has nothing.

**Already fixed on master.** Commit `87470f32` (PR #411) treats an unchanged workout as current. It
was written at 18:14 on 15 October, two hours after v37 went live, and no later deploy is recorded.
It is also the commit that stopped the server compiling on Linux, so it cannot go live without #426.

**What is left after a deploy.**

- The workout page will show one small line (11 pt) under the exercise: "New best · X → Y kg
  estimated 1RM". The result sheet and the skill page still say nothing.
- A workout edited in Hevy can still have a rosette on its row and nothing on its page, because the
  list does not check for a preserved original.

**Fix belongs in** a server deploy first. Naming the lift on the row, the result sheet and the skill
page is app work. The row's payload carries only a yes or no
(`Sources/IronroadCore/WorkoutPayloads.swift:159`), so naming the lift there needs shared code too.

**Reproduce.** On v37, open any recent workout whose Log row has a rosette: no exercise has a "New
best" line. For the leftover case, edit a set of that workout in Hevy, then compare the row with the
page.

## 4. A finished workout is not marked done on the XP Forecast

- **Sent:** 18 October 2026, 19:02, from build 3605
- **Device:** iPhone 17 Pro, iOS 27.0.1
- **Covered by:** `tf-forecast-day-done`, claimed 22 December. New when read
- **Report ID:** `testflight:local-apple:6817876444:AIafGcDmOSeFexvAc3Bvalg`

> I just did a push workout and completed it, but it’s not showing as done on this day on the xp
> forecast here

**Screenshot.** Home, XP Forecast, week of 12 to 18 October. Tuesday, Wednesday and Thursday are green
(+12, +22, +16). Sunday is selected and still shows its plan: "Day 5: Pull (Size)", ≈0, "Not
estimated".

**Screen.** `Apps/iOS/XPForecast/XPForecastHomeBlock.swift` and `XPForecastPhoneStore.swift` beside it.

**Cause.** Nothing fetches the week again after a workout. The block fetches only when it has no week
yet (`XPForecastHomeBlock.swift:23`), and pull to refresh on Home does not touch the forecast
(`Apps/iOS/PhoneRootScreen.swift:1146`). The app had been open since about 17:05 and the workout ended
at 17:59.

The different routine is not the cause. The server marks a day done when any workout earns XP on it
(`Sources/IronroadServer/XPForecastService.swift:572`). "Not estimated" is separate too: it means none
of the routine's exercises could be scored, and the report does not show why.

**Fix belongs in** the app. A session without a Mac can write the change and a test in
`AppsTests/iOS/XPForecastPhoneStoreTests.swift`, but can run neither.

**Watch for, not reported.** The server drops a plan once its time has passed
(`XPForecastService.swift:678`), and the app plans a coming day for 18:00. Once the week refreshes
properly, today's plan would disappear at 18:00, before an evening workout.

**Reproduce.** Leave Home open with the forecast showing, finish a workout, then pull to refresh: the
day stays planned. Page to the next week and back: it turns done.

## 5. Apple Health workouts show no detail, and the XP looks too high

- **Sent:** 18 October 2026, 22:40, from build 3605
- **Device:** iPhone 17 Pro, iOS 27.0.1
- **Covered by:** `sh-cardio-workout-details`, claimed 22 December in place of an unbuilt claim from
  16 September. New when read
- **Report ID:** `testflight:local-apple:6817876444:AAHalMbPTzR9rAeIB3Rdxrw`

> There is no detail in these apple health workouts when there should be. And 38k xp for 15 minutes is
> overkill. It needs to show much more detail than this and the basis for its xp

**Screenshot.** The Log page for the ride in report 1: Cycling, Thursday 15 October 2026 at 13:55,
+38,459 XP. The activity card says "Scored from distance and time against this activity's reference
pace." There is no duration, distance or speed. Endurance reads +16,544 at the top and +16,267 in the
card, with nothing visible to explain the difference, which is most likely the muscle memory bonus.

**Screens.** The page header (`Apps/iOS/PhoneAdventureLogScreen.swift:843`) and the activity card
(`Apps/iOS/PhoneActivityReceiptView.swift`).

### The missing detail

- **Duration needs only the server.** The header already prints a duration when it is given a start
  time. The server stores the ride's start, but `readFrozenWorkout`
  (`Sources/IronroadPersistence/SQLiteEnergyHistoryReaders.swift:171`) takes it from the workout's
  Energy cost, which a Health ride never has. The ride's own `activity_record` row has the window.
  Build 3605 can already show it.
- **Distance, moving time and power are stored but not sent.** They are in `activity_record`
  (`Sources/IronroadPersistence/Database.swift:2172`). `ActivityReceiptPayload`
  (`Sources/IronroadCore/ActivityReceipts.swift:96`) needs new optional fields, then the app has to
  show them. `speedFactor` is already sent and never shown.
- **Heart rate and calories are not stored on the server.**

This also bears on question 46 in #426's `docs/product/2026-12-22-questions-for-ollie.md`, which asks
whether receipts are enough for cardio. This report says they are not.

### The XP

The three figures work back to about 11,580 base XP at levels 42, 48 and 21. Cycling pays 210 base
XP a minute at 25 km/h, so the ride's time and speed must fit together like this:

| Moving time | Average speed | Distance |
|---|---|---|
| 15 min | 61 km/h | 15.3 km |
| 30 min | 34 km/h | 16.9 km |
| 55 min | 25 km/h | 22.9 km |

Fifteen minutes at 25 km/h would have paid about 10,400 XP. So either the ride was longer than 15
minutes, or its distance or time was recorded wrongly. Its `active_seconds` and `distance_metres`, or
the ride in Apple Fitness, will show which.

Speed counts twice in the rule (`Sources/IronroadCore/ActivityScoring.swift:133`): once through the
distance, with no limit, and once through a factor limited to 1.5. Rides up to 75 km/h are accepted,
so a wrong distance can pay up to 4.5 times the normal rate. The rates are Ollie's decision, so do not
change them from this report alone.

**Fix belongs in** the server for duration, the server and shared code for the other figures, and the
app to show them.

**Reproduce.** Open any Apple Health ride from the Log. In a persistence test, score one Hevy workout
under the Energy rules, import a Health ride, then read `workout(id:)` for it: `startedAt` is nil.

## 6. The diary chest lamp is too small

- **Sent:** 19 October 2026, 21:00, from build 3605
- **Device:** iPhone 17 Pro, iOS 27.0.1
- **Covered by:** draft [#424](https://github.com/OlliePage/ironroad/pull/424), `tf-diary-lamp-size`
- **Report ID:** `testflight:local-apple:6817876444:AFrvb8FWdXUA-oBzBh2wm9A`

> Lamp looks tiny and out of proportion to the rest of the frame

**Screenshot.** Not opened for this write-up. #424 says it shows a Lesser Lamp above the open chest.

**State.** App only. #424 records one UI test that also fails without its change:
`PhoneDiaryCelebrationUITests/testOpeningTheChestEndsOnContinue`.

## 7. Tap a diary task to see what would achieve it

- **Sent:** 20 October 2026, 06:15, from build 3605
- **Device:** iPhone 17 Pro, iOS 27.0.1
- **Covered by:** `tf-diary-task-examples`, claimed 22 December. New when read
- **Report ID:** `testflight:local-apple:6817876444:AKSrT0o4n0Z_iKlVtxNlBf0`

> If I press on these rows, I’d like to see what it means for me. What an exercise or set with reps
> might look like to achieve that item. Use the same UI as the xp forecaster that the user can adjust
> reps or sets with, but where it just shows reps and sets and exercises that would qualify for this
> achievement. With that row clickable to a half leaf fold, we can also clear the current workings
> underneath the augment title

**Screenshot.** Challenges, Achievements, a strength diary's Medium tier with 3 of 8 tasks done. The
unticked task in full view has a grey line ("Uses your body weight on the day."), a progress bar and
a "Best so far" line under its title. Those three are most likely the "workings" the tester wants
cleared.

**Screens and code to reuse.**

- The row: `DiaryTaskContentView` in `Apps/iOS/PhoneDiaryViews.swift:439`.
- The set editor: `XPForecastSetScreen` in `Apps/iOS/XPForecast/XPForecastSessionScreen.swift:147`.
- The half-height sheet: `.presentationDetents([.medium])`, as in `Apps/iOS/PhoneItemLogScreen.swift:38`.

**What the app is missing.** `DiaryTaskPayload` (`Sources/IronroadCore/Diaries/DiaryPayloads.swift:68`)
already lists the exercises that count, in `advancingTemplateIDs`. It does not send the target: the
body-weight ratio, the reps, and the body weight used. The rule is in
`Sources/IronroadCore/Diaries/DiaryJudge.swift:312`.

**Fix belongs in** shared code and the server first, then the app. Not every task is a lift: some ask
for distance, time, climb or weeks in a row. Ollie needs to say what the sheet shows for those.

**Reproduce.** Tap any unticked task: nothing opens.

## The three open points

- **Does Sleep recovery still switch itself off after an update?** (`tf-sleep-setting-survives-update`)
  The reports do not say. None of the seven mentions it.
- **Do workout notifications arrive?** (`nt-push-registration-recovery`) Partly. Report 2 is the only
  evidence: on 18 October the Power notification arrived and the others did not. That phone was
  registered at the time, so this points to delivery rather than registration.
- **Are the Log tabs still blurred?** (`tf-log-tabs-blur`) The reports do not say. Nobody mentions it,
  and none of the five screenshots opened shows the tab row. The fix (PR #359) merged on 10 October,
  before build 3604 was made.

## If Ollie splits the work: the parts that need no Mac

In order of value for the effort:

1. **Report 5, duration.** Send the start time for Health rides. Build 3605 can already show it.
2. **Report 1.** Correct the "Separate" path, and add the missing test of before and after figures.
3. **Report 5, other figures.** Add distance, moving time and power to the receipt.
4. **Report 7.** Add the target numbers to the diary task.
5. **Report 4.** Write the refresh and its test for a Mac session to run.

Report 3's server half is done and needs only a deploy.

## How these were collected

The cloud session that wrote this has neither the `testflight-feedback` skill nor an App Store Connect
sign-in. The reports come from the log of the Mac session named above, which fetched them read-only at
08:16 on 22 December. It asked for every screenshot and crash report and got seven and none, matching
the seven unopened reports counted on 29 November. Five screenshots were opened for this write-up.
None is committed.
