# The October TestFlight reports — 22 December 2026

The app and the server have not changed since `fd9a3b75`, apart from the day and
the server number on the newest entry of the release log. What ran on this Mac:

| Suite | Result |
|---|---|
| Package tests, `./scripts/test.sh`, at `01aeab03`, the last commit that changes the server or the shared code, and again at `514d52a8`, as merged | All 5,032 passed both times |
| iPhone tests inside the app, at `fd9a3b75` | 1,096 tests: 1,094 passed, one is skipped and one was checked by hand, both below |
| iPhone tests that tap through the app: 66 at `fd9a3b75`, 96 at `36d638b0` | The 66 have passed, six of them on a second run (below). The 96 are running. All must pass before the TestFlight upload |
| Watch tests, at `2e7488de`; the six files changed since belong to the iPhone app and its tests | All 238 passed |

Later commits change the release scripts, three classes of iPhone tests that
tap through the app, documents, pictures and the roadmap. The server went live as
v38 on 23 December; the [release record](../operations/2026-12-23-october-fixes-release.md)
has the rehearsal, the deploy and the checks after it. Nothing here was tried on a
real phone or Watch.

## Player-visible change and boundary

| Report | What the build does now | Proved by |
|---|---|---|
| 15 Oct: a cardio result shows no levels | The result shows what the activity raised, however late it was settled. Results already stored are put right as they are read. | `ActivitySettlementTests`, `WorkoutOutcomeTests`, `PhoneOutcomeProgressionPresentationTests` |
| 18 Oct: a rosette, and nothing says which lift | The workout's page names each new best at the top, custom exercises included. | `PersonalBestTests`, `SQLitePersonalBestTests`, `PhonePersonalBestPresentationTests` |
| 18 Oct: a finished workout leaves its day unmarked on the forecast | The day is marked done with what it earned, and the phone reads the forecast again when a workout lands. | `XPForecastServiceTests`, `XPForecastPhoneStoreTests`, `IronroadXPForecastCaptureTests` |
| 18 Oct: Apple Health workouts show no detail or basis for their XP | The page lists what was measured, then the sum behind the XP. | `ActivityXPBasisTests`, `ActivityReceiptTests`, `PhoneActivityReceiptPresentationTests` |
| 20 Oct: tapping an achievement should show a set that would earn it | A half-height sheet with an example to step. It can only show something that earns the task. | `DiaryGuideTests`, `IronroadDiariesPolishTests` |
| 18 Oct: only the Power level-up notification arrived | Any push that arrives restores the ones that did not. | `LevelUpNoticeListTests`, `LevelUpNotificationServiceTests` |
| 19 Oct: the lamp above the chest is tiny | Lamps are drawn in proportion to the chest. | `PhoneDiaryRewardChestLayoutTests` |

Causes, choices and limits are in the
[plan](../superpowers/plans/2026-12-22-tf-october-reports.md). The rest of the
release is in the
[joint-release page](../operations/2026-12-22-joint-release.md).

## Native evidence

- iPhone tests ran on iPhone 18 Pro simulators with iOS 27.2, Watch tests on
  watchOS 27.0, all built with Xcode 27.3 in debug, in the early hours of
  23 December.
- The skipped test inside the app is an upload to a practice server with its own
  certificate. It runs on its own before the TestFlight upload. The one checked by hand reads the
  repository's source files, which a simulator on this Mac cannot (below). Its
  question, whether anything but `HealthKitWorkoutClient.swift` reads heart
  rates, was put to the same commit with `git grep`: nothing else does.
- Six tests that tap through the app failed at first. None needed a change to the
  app, and all six passed at `36d638b0`. Two read the screen before this slow Mac
  had caught up, two timed out while SwiftUI prepared a page (see the end), one
  counted on a simulator that no other test had used, and one had passed every
  step when the Mac took over a minute to close the app.
- This Mac was slowed throughout: macOS reported a heat emergency, the fan read
  0 rpm, and the processor ran at 0.8 GHz where an M4 reaches about 4.4. Times
  measured on it are long. Read them as comparisons.
- From 02:15 its simulators could no longer read the external drive the build is
  on. The last iPhone runs therefore started from the app and test runner as
  installed in a simulator, checked byte for byte against the build. The
  debugger's references were then taken out of those copies; all code and data
  still equal the build.
- The iPhone runs used the complete app, shader effects included. Apple's Metal
  toolchain was installed on this Mac for them, on 23 December.
- Every fix was first seen failing: either its test ran against the code before
  the fix, or the fault was planted again in a throwaway copy and the test had
  to catch it.
- The server also ran with practice data: 46 entries, then a weigh-in, a ride, a
  late run, a deletion and a planned evening session. Forecast days matched the
  Log to the unit, and every shut loot box was offered on an entry. Reading the
  Log took 0.52 to 0.72 seconds of processor time on the slowed Mac, against 7.18
  before. That was at `93577c35`; no commit after it changes what the server does.
- A cloud session ran the same server code on Linux on 23 December (`01aeab03`,
  Swift 6.2.4, SQLite 3.37.2). All nine test modules, the Release build and
  `scripts/linux-migration-gate.sh` pass. The server that is live today also
  starts on a practice database the new one has upgraded, and gives later
  workouts the same XP.

## Original native captures

| Picture | What it shows |
|---|---|
| [A result](captures/2026-12-22-october-testflight-reports/result-levels-per-skill.jpg) | The levels each skill gained, then its total before and after. |
| [New best](captures/2026-12-22-october-testflight-reports/new-best-on-the-workout-page.jpg) | The lift, the set and the estimated one-rep max before and after, above everything else on the page. |
| [New best, custom exercise](captures/2026-12-22-october-testflight-reports/new-best-custom-exercise.jpg) | The same card for a lift that earns no XP. |
| [The lift's history](captures/2026-12-22-october-testflight-reports/new-best-in-the-lift-history.jpg) | The rosette marks the entry that set the best. |
| [Home, a finished day](captures/2026-12-22-october-testflight-reports/forecast-today-finished.jpg) | Today is marked done with the XP it earned. |
| [Plan your week, a finished day](captures/2026-12-22-october-testflight-reports/plan-today-finished.jpg) | Today is done, and another session can still be added. |
| [A refused set change](captures/2026-12-22-october-testflight-reports/set-change-not-saved.jpg) | An alert says that the change may not have been saved. |
| [An Apple Health ride](captures/2026-12-22-october-testflight-reports/health-ride-and-its-sum.jpg) | Time, distance and speed, then the sum behind the XP, line by line. |
| [The Log](captures/2026-12-22-october-testflight-reports/log-rows-from-apple-health.jpg) | Each row names the app that recorded it, in full. |
| [A loot box in the Log](captures/2026-12-22-october-testflight-reports/loot-box-waiting-in-the-log.jpg) | The row says that one is waiting, and not what is in it. |
| [An achievement](captures/2026-12-22-october-testflight-reports/achievement-sheet.jpg) | A set that would earn it, with the exercises that count. |
| [The same sheet, stepped](captures/2026-12-22-october-testflight-reports/achievement-sheet-stepped.jpg) | One number changed by hand; the others moved with it, so the set still counts. |

Practice data; the ride repeats the figures the October report asked about. Each
picture was looked at. The
[provenance](captures/2026-12-22-october-testflight-reports/provenance.json)
records the run, the test, the simulator and the hash of each picture and of
its original. They are scaled down and saved as JPEG; nothing else was edited.

## What was not checked

- **Everything the tests that tap through the app cover**, until they have all run.
- **A new best, a lost fight and the phone's own uploads against a practice
  server.** Those runs come before the TestFlight upload.
- **A real phone, a real Watch and Apple's push service.**
- **The app on a player's own data.** The rehearsal ran the server on a copy of it,
  but no app was connected to that copy.
- How long the forecast's set page and Settings' Connection page take to settle on
  a phone. After either opens, SwiftUI redraws it until it has prepared the page's
  types in the background. On this busy, slowed Mac that took minutes; the app
  itself starts no redraw.

## Resources and retained evidence

Results, logs and the runs that had to fail are in
`/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/tf-october-reports/`
on the Mac that ran them, in `results/`, `logs/` and `evidence/`. They are not
in Git.
