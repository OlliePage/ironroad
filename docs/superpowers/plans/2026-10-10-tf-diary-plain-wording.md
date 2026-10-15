# Achievement diary strength tasks say "Reach an estimated one-rep max of 1.5 × body mass"; they should read in plain English a first-day gym-goer understands

Status: implemented on the branch 10 Oct 2026; simulator captures taken; not yet deployed or published. Wording approved by Ollie on 10 Oct 2026 (decisions below).
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: origin/master 9932471a.
Roadmap node: `tf-diary-plain-wording` (area items, feeds `go-collections`).
Related PRs:
- #332 (merged 7 Oct, after build 3581) folded the five strength standards into diary tiers. It kept the existing "Reach an estimated one-rep max …" wording and added four more tasks in the same style (`barbell.medium.standard-bench-100pc`, `barbell.medium.standard-squat-150pc`, `barbell.hard.standard-deadlift-200pc`, `barbell.elite.standard-overhead-100pc`; its fifth, a calisthenics pull-up task, does not use the phrase). So master now has **more** affected rows than the build the tester saw, not fewer. Its release order also says a published content catalogue overrides the built-in list; that governs how this fix reaches players.
- #125 (merged) built the content pipeline this fix must go through. #227 (merged) built the progress bars whose line this fix rewords. #250 (merged) strength standards, superseded by #332.
- No open PR or plan rewords diary tasks.

## Evidence
Submission marker and content hash: `testflight:local-apple:6817876444:ACEXLVh38TwfuzQv5-NA9Ng`, evidence_sha256 `95711a312817df00af591ccf66d47fb1504578c1f0324ee17013e8b8b1ef80a3`.
Affected build, device, date, surface: build 3581 (≈ 40b5e6a3), iPhone18_1, iOS 27.0.1, 8 Oct 2026 15:30 BST; Challenges → Achievements → Barbell diary.
Observed symptom: the tester says every strength achievement says "reach", the phrasing is odd, and the wording should be simplified so someone on their first day in the gym understands it, with no jargon. Screenshot: the Hard tier row "Reach an estimated one-rep max of 1.5 × body mass on the bench press." with the grey sub-line "Estimated from a working set of two to twelve repetitions, against your body mass that day." and a progress bar captioned "best 0.94 of 1.5 × body mass"; reward Greater Lamp; then the Elite header "0 of 6 tasks" and "Reach a barbell total of 6.5 × body mass." with the same sub-line and "3.47 of 6.5 × body mass".
Reproduction: reported; the strings are confirmed verbatim in master's content file. Not run on a device.
Coverage limitations: the live server's published content version could not be read without the publishing key and production access; see Hypotheses.

## Investigation and proposed change
Verified source (origin/master 9932471a):
- The task title and grey sub-line are content rows, `diary_task.text` and `diary_task.detail` in `content/ironroad-content.sqlite`; `Sources/IronroadCore/Content/BuiltInContent.swift:612-866` is the generated copy `tools/content/content.py check` rewrites from it (docs/operations/content.md). Never hand-edit the Swift file.
- The live server reads the latest published `content_version` row, else the built-in list (`Sources/IronroadServer/DiaryCatalogueSource.swift:4-9`). If a version has ever been published, editing the repo alone changes nothing on players' phones until `content.py publish` sends the new file to the live server.
- The progress caption is not content. It is written by the server's judge, `Sources/IronroadCore/Diaries/DiaryJudge.swift`: `loadForRepetitions` :327-330 ("best 0.62 of 0.75 × body mass for 5", "× body mass added"), `estimatedMax` :356 ("best 0.94 of 1.5 × body mass"), `estimatedTotal` :382 (completion summary "Squat 1.62 + … = 5.03 × body mass") and :391 ("3.47 of 6.5 × body mass"), plus "Needs a recorded body mass" at :323, :353, :387. The phone only prints the payload (`Apps/iOS/PhoneDiaryViews.swift:465-476`), so changing these needs a server deploy, not an app release.
- The judge's rule (`Sources/IronroadCore/Diaries/DiaryModel.swift:316-317`, `DiaryJudge.swift:333-340`): an estimate needs a warm-up-free set of 2 to 12 reps (2 to 10 for the four #332 "standard" tasks), worked out with the Epley formula; a single rep never counts (the spec's injury rule). This matters for wording: "Bench press 1.5 × your body weight" on its own is misleading, because lifting it once does not tick the task. Two reps at the target always ticks it (Epley at 2 reps gives 1.067 × the weight lifted), so "… for two reps" is an honest, sufficient instruction.
- Copy rules: diary strings register at the `record` tier (`Sources/IronroadCore/DisplayCopyPolicy.swift`, `Contexts.record`), which may name lifts, loads and rep counts but still bans schedule words at every tier: "gym", "workout(s)", "session(s)", "train(ing)", "routine", "programme", "daily", "weekly", "a week". The proposed copy avoids all of them; `DisplayCopyRegistryTests.everyRegisteredStringPasses` enforces it.
- The app already calls the measurement "Body weight" in Settings (`Apps/iOS/SettingsScreen.swift:157`, `Apps/iOS/PhoneBodyMassScreen.swift:14`) and release notes; only the diaries say "body mass".
- Tests pinning today's strings: `Tests/IronroadCoreTests/DiaryJudgeLiftTests.swift:148,167,183,209,212,317`; samples in `Sources/IronroadCore/Diaries/DiaryCopy.swift:267-273` (`recordStrings`); the debug-only celebration review samples in `Apps/iOS/PhoneDiaryCelebrationReviewScreen.swift:159-197`; `Tests/IronroadContentTests/BuiltInContentTests.swift:39` uses its own sample text and needs no change.

Hypotheses:
- [ASSUMPTION] The live server has a published content version (PR #332's release order says to publish one). If so, the publish step is mandatory; if not, the server deploy alone carries the new built-in text. The plan does both, in that order, so it is right either way.
- Completion summaries already stored for ticked tasks keep their old wording; only new completions use the new summary. Titles and sub-lines of ticked tasks change, because they are read from the catalogue at render time.

Decisions (Ollie, 10 Oct 2026, all recommendations accepted):
- D1, title style: name the lift, the amount and the reps, e.g. "Bench press 1.5 × your body weight for two reps."
- D2, jargon: remove "estimated" and "one-rep max" everywhere a player reads them; the grey sub-line explains that lighter sets with more reps count too.
- D3, scope: "body mass" → "body weight" and "repetitions" → "reps" across all 39 diary tasks that measure against body weight (20 Barbell, 3 Calisthenics, 16 Dumbbell), their sub-lines, and the judge's progress, completion and missing-weigh-in lines.

Expected behaviour: each strength task tells the player, in ordinary words, what to lift and how many times; the sub-line explains the one wrinkle (lighter sets with more reps also count); the progress caption says how close they are in the same words; "body weight" replaces "body mass" to match Settings.

### Approved rewrite (full current → proposed table)

Sub-lines (one per task family, replacing the current detail text):

| Family | Current sub-line | Proposed sub-line |
|---|---|---|
| `estimated_max` (2–12 reps) | Estimated from a working set of two to twelve repetitions, against your body mass that day. | Lighter sets of up to 12 reps count too. Warm-ups don't count. |
| `estimated_max_with_rep_limit` (#332 "standard" tasks, 2–10 reps) | Use a working set of 2–10 repetitions and a recorded body mass. | Lighter sets of up to 10 reps count too. Standard barbell lift only; warm-ups don't count. |
| `estimated_total` | Estimated from a working set of two to twelve repetitions, against your body mass that day. | Add up your best squat, bench press and deadlift. Sets of 2 to 12 reps count. |
| `load_for_reps` (barbell medium) | Against your body mass on the day of the set. | Uses your body weight on the day. |

Barbell task titles:

| Task | Current | Proposed |
|---|---|---|
| `barbell.medium.overhead-press-50pc-x5` | Overhead press half your body mass for five repetitions in one set. | Overhead press half your body weight for five reps in one set. |
| `barbell.medium.bench-75pc-x5` | Bench press three quarters of your body mass for five repetitions in one set. | Bench press three quarters of your body weight for five reps in one set. |
| `barbell.medium.squat-100pc-x5` | Squat your body mass for five repetitions in one set. | Squat your body weight for five reps in one set. |
| `barbell.medium.deadlift-125pc-x5` | Deadlift 1.25 × your body mass for five repetitions in one set. | Deadlift 1.25 × your body weight for five reps in one set. |
| `barbell.medium.total-400pc` | Reach a barbell total of 4 × body mass: your best estimated squat, bench press and deadlift added together. | Squat, bench press and deadlift a combined 4 × your body weight. |
| `barbell.medium.standard-bench-100pc` | Reach an estimated one-rep max of your body mass on the bench press. | Bench press your body weight for two reps. |
| `barbell.medium.standard-squat-150pc` | Reach an estimated one-rep max of 1.5 × body mass on the squat. | Squat 1.5 × your body weight for two reps. |
| `barbell.hard.total-500pc` | Reach a barbell total of 5 × body mass. | Squat, bench press and deadlift a combined 5 × your body weight. |
| `barbell.hard.overhead-press-80pc` | Reach an estimated one-rep max of 0.8 × body mass on the overhead press. | Overhead press 0.8 × your body weight for two reps. |
| `barbell.hard.bench-125pc` | Reach an estimated one-rep max of 1.25 × body mass on the bench press. | Bench press 1.25 × your body weight for two reps. |
| `barbell.hard.squat-175pc` | Reach an estimated one-rep max of 1.75 × body mass on the squat. | Squat 1.75 × your body weight for two reps. |
| `barbell.hard.deadlift-225pc` | Reach an estimated one-rep max of 2.25 × body mass on the deadlift. | Deadlift 2.25 × your body weight for two reps. |
| `barbell.hard.bench-150pc` | Reach an estimated one-rep max of 1.5 × body mass on the bench press. | Bench press 1.5 × your body weight for two reps. |
| `barbell.hard.standard-deadlift-200pc` | Reach an estimated one-rep max of 2 × body mass on the deadlift. | Deadlift twice your body weight for two reps. |
| `barbell.elite.total-650pc` | Reach a barbell total of 6.5 × body mass. | Squat, bench press and deadlift a combined 6.5 × your body weight. |
| `barbell.elite.squat-225pc` | Reach an estimated one-rep max of 2.25 × body mass on the squat. | Squat 2.25 × your body weight for two reps. |
| `barbell.elite.deadlift-275pc` | Reach an estimated one-rep max of 2.75 × body mass on the deadlift. | Deadlift 2.75 × your body weight for two reps. |
| `barbell.elite.overhead-press-110pc` | Reach an estimated one-rep max of 1.1 × body mass on the overhead press. | Overhead press 1.1 × your body weight for two reps. |
| `barbell.elite.bench-175pc` | Reach an estimated one-rep max of 1.75 × body mass on the bench press. | Bench press 1.75 × your body weight for two reps. |
| `barbell.elite.standard-overhead-100pc` | Reach an estimated one-rep max of your body mass on the overhead press. | Overhead press your body weight for two reps. |

Progress and completion lines (server judge, `DiaryJudge.swift`):

| Where | Current example | Proposed example |
|---|---|---|
| `estimatedMax` progress :356 | best 0.94 of 1.5 × body mass | Best so far: 0.94 × your body weight (goal 1.5 ×) |
| `estimatedTotal` progress :391 | 3.47 of 6.5 × body mass | Combined so far: 3.47 × your body weight (goal 6.5 ×) |
| `estimatedTotal` completion :382 | Squat 1.62 + bench press 1.21 + deadlift 2.2 = 5.03 × body mass | Squat 1.62 + bench press 1.21 + deadlift 2.2 = 5.03 × your body weight |
| `loadForRepetitions` progress :330 | best 0.62 of 0.75 × body mass for 5 | Best so far: 0.62 × your body weight for 5 reps (goal 0.75 ×) |
| same, added load | best 0.2 of 0.25 × body mass added for 5 | Best so far: 0.2 × your body weight added for 5 reps (goal 0.25 ×) |
| missing weigh-in :323/:353/:387 | Needs a recorded body mass | Add your body weight in Settings to count this |

Other diaries ("body mass" → "body weight", "repetitions" → "reps"; approved under D3). Their shared sub-lines: calisthenics "Against your body mass on the day of the set." → "Uses your body weight on the day."; dumbbell "Hevy's weight for one dumbbell, against your body mass that day." → "The weight of one dumbbell, against your body weight on the day."

| Task | Current | Proposed |
|---|---|---|
| `calisthenics.medium.weighted-dip-25pc-x5` | Do five dips with a quarter of your body mass added. | Do five dips with a quarter of your body weight added. |
| `calisthenics.hard.weighted-pull-25pc-x5` | Do five pull-ups or chin-ups with a quarter of your body mass added. | Do five pull-ups or chin-ups with a quarter of your body weight added. |
| `calisthenics.elite.weighted-pull-50pc-x3` | Do three pull-ups or chin-ups with half your body mass added. | Do three pull-ups or chin-ups with half your body weight added. |
| `dumbbell.easy.shoulder-press-20pc-x8` | Dumbbell shoulder press 0.2 × your body mass in each hand for eight repetitions in one set. | Dumbbell shoulder press 0.2 × your body weight in each hand for eight reps in one set. |
| `dumbbell.medium.shoulder-press-25pc-x8` | Dumbbell shoulder press 0.25 × your body mass in each hand for eight repetitions in one set. | Dumbbell shoulder press 0.25 × your body weight in each hand for eight reps in one set. |
| `dumbbell.medium.bench-30pc-x8` | Dumbbell bench press 0.3 × your body mass in each hand for eight repetitions in one set. | Dumbbell bench press 0.3 × your body weight in each hand for eight reps in one set. |
| `dumbbell.medium.row-35pc-x10` | Row a dumbbell of 0.35 × your body mass for ten repetitions in one set. | Row a dumbbell of 0.35 × your body weight for ten reps in one set. |
| `dumbbell.medium.single-leg-25pc-x8` | Hold 0.25 × your body mass in each hand for eight repetitions of a single-leg squat or lunge. | Hold 0.25 × your body weight in each hand for eight reps of a single-leg squat or lunge. |
| `dumbbell.hard.shoulder-press-30pc-x8` | Dumbbell shoulder press 0.3 × your body mass in each hand for eight repetitions in one set. | Dumbbell shoulder press 0.3 × your body weight in each hand for eight reps in one set. |
| `dumbbell.hard.row-50pc-x10` | Row a dumbbell of 0.5 × your body mass for ten repetitions in one set. | Row a dumbbell of 0.5 × your body weight for ten reps in one set. |
| `dumbbell.hard.single-leg-35pc-x8` | Hold 0.35 × your body mass in each hand for eight repetitions of a single-leg squat or lunge. | Hold 0.35 × your body weight in each hand for eight reps of a single-leg squat or lunge. |
| `dumbbell.hard.bench-50pc-x8` | Dumbbell bench press half your body mass in each hand for eight repetitions in one set. | Dumbbell bench press half your body weight in each hand for eight reps in one set. |
| `dumbbell.elite.shoulder-press-40pc-x8` | Dumbbell shoulder press 0.4 × your body mass in each hand for eight repetitions in one set. | Dumbbell shoulder press 0.4 × your body weight in each hand for eight reps in one set. |
| `dumbbell.elite.row-75pc-x10` | Row a dumbbell of 0.75 × your body mass for ten repetitions in one set. | Row a dumbbell of 0.75 × your body weight for ten reps in one set. |
| `dumbbell.elite.single-leg-50pc-x8` | Hold half your body mass in each hand for eight repetitions of a single-leg squat or lunge. | Hold half your body weight in each hand for eight reps of a single-leg squat or lunge. |
| `dumbbell.elite.bench-60pc-x8` | Dumbbell bench press 0.6 × your body mass in each hand for eight repetitions in one set. | Dumbbell bench press 0.6 × your body weight in each hand for eight reps in one set. |

Change steps:
- [x] Roadmap node `tf-diary-plain-wording` claimed (planning). The implementer re-claims it for the build and works in an external SSD worktree.
- [x] Edit `diary_task.text` and `diary_task.detail` in `content/ironroad-content.sqlite` to the approved wording (sqlite3 UPDATEs by task id, or DataGrip). Do not change ids, check kinds, ratios or rep limits: ticks and claimed tiers are keyed by id and must be untouched.
- [x] Run `python3 tools/content/content.py check` (SSD scratch, per docs/operations/content.md); confirm "0 added, N changed, 0 removed" and that `BuiltInContent.swift` regenerated. Commit both files together.
- [x] Reword the judge's progress, completion and missing-weigh-in strings in `Sources/IronroadCore/Diaries/DiaryJudge.swift` (:323, :327-330, :353, :356, :382, :387, :391) to the approved forms.
- [x] Update the sample strings in `DiaryCopy.recordStrings()` (`Sources/IronroadCore/Diaries/DiaryCopy.swift:267-273`) and the debug review samples in `Apps/iOS/PhoneDiaryCelebrationReviewScreen.swift:159-197`.
- [x] Update `Tests/IronroadCoreTests/DiaryJudgeLiftTests.swift` expectations; add one test asserting no built-in diary task text or detail contains "Reach", "estimated", "one-rep max", "body mass" or "repetitions" among the 39 body-weight tasks (fails today).
- [x] Add a player-facing line to `Apps/Shared/releases.json` ("Strength achievements now say plainly what to lift, in your body weight.").
- [ ] Release: deploy the server (progress lines), then `content.py publish` to the local QA server, read the receipt, then to the live server (titles and sub-lines). Record both receipts in the PR.

Acceptance:
- The new no-jargon test and the updated `DiaryJudgeLiftTests` fail on master and pass after; `DisplayCopyRegistryTests.everyRegisteredStringPasses` and `BuiltInContentTests.committedFilesAgree` pass.
- Publish receipt lists only "changed" tasks (none added or removed) with the expected ids.
- On a phone against the live server: Barbell Hard shows "Bench press 1.5 × your body weight for two reps." with the new sub-line and "Best so far: … (goal 1.5 ×)"; Elite shows the combined-total wording; no row wraps past three lines on the smallest supported iPhone width; ticked tasks stay ticked and claimed tiers stay claimed.

Out of scope: other progress lines that say "repetitions" for tasks not measured against body weight (for example "best 8 of 15 repetitions", from `DiaryFormat.repetitions`) stay as they are, since D3 covers the 39 body-weight tasks.

Open questions: none. Wording is approved; the implementer may adjust only what the copy-policy scan or a three-line wrap check forces, and should record any such change in the PR.

## Implementation notes (10 Oct 2026)

- The real count is 36 body-weight tasks, not 39: 20 Barbell, 3 Calisthenics, 13 Dumbbell (the Dumbbell table above already lists 13). `content.py check` reported 0 added, 36 changed, 0 removed.
- Three tests outside the plan's list pinned old judge strings and were updated: `Tests/IronroadPersistenceTests/SQLiteDiaryStoreTests.swift` (missing weigh-in line). `docs/operations/content.md`'s worked examples and the `DisplayCopyPolicy` doc-comment example were updated to the new wording.
- The jargon test lives in `Tests/IronroadContentTests/BuiltInContentTests.swift` (`diaryTasksUsePlainWords`) and scans every task in the committed content file.
- A local QA server publish rehearsed the live release: master's catalogue as version 1, then this branch's as version 2, receipt "36 changed", nothing added or removed.
- No wording was adjusted from the approved table. A body-weight-ratio goal of exactly one reads "(goal 1 ×)".
