# Train 10: Your own exercise

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An exercise that is in no list can be made in Ironroad, logged, and paid to the muscles its player chose.

**After it, a player can** name an exercise, tap the muscles it works with the main one first, say whether it is counted in kg and
reps, reps or time, and use it at once in a routine or in a workout under way. They can correct it or remove it later. iPhone and
iPad.

**Architecture:** Own exercises live in their own table, one player's rows only, and never in `exercise_template`, which is
shared, refilled from Hevy and swept by an account erase. The one place slice 1 left for `own-` IDs turns a row into a
`HevyExerciseTemplate`, and today's fallback in `MuscleGroupAttribution` then pays the main muscle in full and the others 0.33. No
scoring rule or version changes. A re-scoring never looks an own exercise up: it keeps the split the workout was paid with.

**Links:** [design, "Making a routine", "Not in the list?"](../specs/2026-12-27-train-in-ironroad-design.md),
[programme](2026-12-27-train-0-programme.md), [Train 09](2026-12-27-train-09-your-own-routines.md), board
`design/concepts/train/08-making-a-routine.png`, frames 3 and 6.

**Roadmap nodes,** one for each pull request, in a chain (`releaseExemption` as on the other Train nodes): `in-train-resplit`
(depends on `sh-train-routines`; released `done`, because only the operator ever runs it), `in-train-own-exercise` (released
`dark`, switched off by "no screen uses it until `sh-train-own-exercise`"), then `sh-train-own-exercise`.

**Pull requests:** (1) tasks 1 and 2, the re-scoring that no longer refuses an account. (2) tasks 3 to 5, the server. (3) tasks 6
and 7, the page. One release after all three. Slice 11b may be built beside this one.

## Checked against the code, 28 December 2026
Slices 1, 4, 5 and 9 were read on master at 853bd0eba. What had moved, and what is built instead:

- **One branch and one pull request,** `claude/sh-train-own-exercise`, with the three parts as commits in their order.
- **The prefix** is `PlayerExerciseTemplates.ownPrefix`, in the server alone. `OwnExerciseID` in Core takes it over, because `HevyKit`
  and the app need it too, and the server's own constant goes.
- **Looking up:** the scorer, the forecast and `TrainService` all go through `ServerStores.playerTemplates`. It has a second way in,
  `knownTemplates`, for pages that are only read; both ask `own:`. So `own:` is given in that one property, not in
  `ServerComposition`.
- **Readers of `exercise_template`** are the nine this plan named, with slice 5's `SQLiteTrainExerciseStore`. None is new.
- **Names:** a title is parsed for a short name, a movement and a mark ("Zercher Carry (Barbell)" gives "BB") in `TrainService.figures`
  and in `TrainExerciseListing.init`, and `LiftKit.of` looks for "barbell" in it. An own exercise takes no part in any of them.
- **The list:** there is no `PadTrainExerciseList.swift`. `ExerciseListScreen` draws the iPhone's rows and the iPad's cards, and
  `ExerciseListPresentation` in `app/sources/Shared/Orchestration/` has what it says. Slice 9 added `isRoutine` there and no new `Choice`.
- **Migration 100,** `v100-own-exercise`; 99 is the routines'. **Routes:** 104 today, 106 after.
- **The Linux gate** needs Docker, which was off. It is run when the branches are joined.

## Constraints
- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and
  timings from `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict.
- IDs: `own-` and a lowercase UUID, made on the device so a repeat is safe.
- Name 1 to 60 characters after trimming. One main muscle and 0 to 5 others, all from `Skill.lifting`, no muscle twice. Five is
  the most any exercise in the built-in table has (counted 27 December 2026), so an own exercise cannot be set to pay every
  muscle.
- 200 exercises a player that are not removed. `PUT` body at most 4 KiB.
- What it counts is fixed once made, because past sets were typed in it. Name and muscles can change, for later workouts only.
- Removed means hidden. The row stays while the account does, so a workout, routine or draft that names it still works.
- "Reps" pays full body weight a rep and "Time" pays a body-weight hold, as built-in exercises of those types do.
- The page needs the server's answer before the exercise joins anything. No workout can then hold an ID the server has never seen.

## Pictures to draw first
Drawn while the server is built, on the canvas first so that they join the contract: each is pinned and added to `contract.json`
under slice 10 with its device and what must be there, and its name to `--ironroad-train-state`, before task 6 builds it. They pass
the art checklist and are sent to Ollie as they are made; the work does not stop for an answer.

- **iPhone:** the page before anything is chosen, with ADD waiting; typing a name; five others chosen and the rest dimmed; no
  signal; the same page opened to correct an exercise, with SAVE and Remove; an own exercise's row in the exercise list; Undo
  after Remove.
- **iPad:** the page beside a workout under way, and in one column (beside a routine is drawn: `PadRoutineOwn`).

## Review focus
1. A later re-scoring refuses the whole account because one template is missing from the shared cache. (Task 2)
2. An own ID reaches Hevy's cache, which reads all of Hevy's list again for every ID it does not know, and throws while Hevy is
   down. (Task 4, `ownIDsNeverReachHevy`)
3. An own exercise that cannot be found when a workout is scored. Today `WorkoutAdapter` skips a missing template and the workout
   commits as scored, so its XP is lost for good. It must wait instead. (Task 4, `unknownOwnExerciseWaits`)
4. One named like a barbell chest lift takes the Ironbound Barbell's boost, or passes a diary task or a strength standard. (Task
   4)
5. It is removed, or its muscles are changed, in the middle of a workout that uses it. (Tasks 3 and 5)

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `RoutineOwn`.
- **iPad screens this slice builds:** `PadRoutineOwn`.
- **Lines that fall due now on screens already built:** `PadRoutine` (make-your-own-tile); `RoutinePick` (make-own-row).
- [x] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 10. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built. (In the contract, not on the canvas.)

## Files
New: `game/sources/IronroadCore/Train/OwnExerciseID.swift`, `OwnExercise.swift` · `game/sources/HevyKit/OwnExerciseTemplate.swift` ·
`game/sources/IronroadPersistence/SQLiteOwnExerciseStore.swift` · `game/sources/IronroadServer/OwnExerciseStore.swift`, `OwnExerciseRoutes.swift` ·
`app/sources/Shared/Train/SkillsAPIClient+OwnExercises.swift` ·
`app/sources/iOS/Train/OwnExercisePage.swift` · `app/sources/Shared/Orchestration/OwnExerciseForm.swift` · the tests each task names.

Changed: `SQLiteLiftingReattribution.swift`, `EquipmentExerciseTags.swift`, `SQLiteLiftRecordsStore.swift` (`readTemplates`),
`ScoringWorkoutProcessor.swift` (one check), slice 1's `PlayerExerciseTemplates` and `TrainService`, `Database.swift`,
`AccountTableManifest.swift`, `ServerStores.swift`, `SQLiteStoreSet.swift`, `WebhookRouter.swift`, slice 5's
`TrainExerciseList.swift`, `TrainExerciseStore.swift`, `SQLiteTrainExerciseStore.swift`, `ExerciseListScreen.swift` and
`ExerciseListCopy.swift`, `LiftKit.swift`, `TrainExerciseListStore.swift`, `UndoStrip.swift`, `TrainPlace.swift`, `docs/operations/production-runbook.md`, `releases.json`,
the guard tests in task 5.

`N` is the node in hand and `S` is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/$N`. `PKG <pattern>` is
`./tools/scripts/test.sh --scratch-path "$S/spm" --cache-path "$S/cache" --filter '<pattern>'`; no match also exits 0, so read the
count. The Linux gate is `./tools/scripts/linux-migration-gate.sh --work-dir "$S/linux"`. After adding a file under `app/sources/`, run
`tools/scripts/regenerate-project.sh`. Swift is written short, as Train 01's "Reading the Swift below" explains.

## Tasks
### Task 1: Read this plan again against the code of that day
- [x] Recheck, and correct this page before writing code: (a) slice 1's `PlayerExerciseTemplates` and its empty `own:` place, and
  that the scorer, `XPForecastService.templatesFor` and the figures all go through it; (b) whether slice 1 already has the `own-`
  prefix as a constant: if so, use it in place of `OwnExerciseID`; (c) every reader of `exercise_template`, by `grep -rn
  'exercise_template' Sources`: at c83c17b7e they are the cache, collection log, diaries (two), lift records, strength standards,
  account export and erase, and the re-scoring, and slice 5 adds its list; a new reader needs a line in task 4; (d) slice 5's
  `TrainExerciseListing`, `TrainExerciseOrder` and `ExerciseListScreen.Choice` (slice 9 adds a case), and what slice 4 added to
  `readTemplates`; (e) that a Save whose scoring fails answers `pending` and `retryFailedWorkouts()` takes it later; (f) the next
  migration number (v99 if the order holds) and both pinned route counts (100 if it holds). Commit the corrections alone, then
  start the pictures.

### Task 2: One missing exercise never refuses the account
**Files:** `OwnExerciseID.swift`, `game/sources/IronroadPersistence/SQLiteLiftingReattribution.swift`,
`docs/operations/production-runbook.md`; `game/tests/IronroadPersistenceTests/LiftingReattributionTests.swift`.

**Consumes:** `reattributeLifting(operationID:now:dryRun:for:attribution:)`, which today throws `.refused` for the whole account
when `readCachedExerciseTemplates` lacks one ID. **Produces:** the same call, and `LiftingReattributionReport.templatesMissing:
[LiftingReattributionOffender]?`, optional so that a stored report still decodes; and

```swift
enum OwnExerciseID { static let prefix = "own-"; static func isOwn(_ templateID: String) -> Bool }      // IronroadCore/Train
```

- An exercise whose ID starts `own-` keeps its stored split without a lookup and is in no list. The muscles may have been changed
  since, and that is for later workouts only.
- Any other exercise missing from the cache keeps its stored split, is listed in `templatesMissing`, and the run goes on. The
  operator reads the list in the dry run, so an empty cache is still seen before anything is written.
- What still refuses, as now: an invalid or empty new split for a built-in exercise that was found, which is a fault in the table,
  and shares stored against an exercise with no template ID at all, which `WorkoutAdapter` never makes.
- The runbook's "Exit 65" paragraph (about line 252) says a missing template refuses. It now says: such exercises keep their old
  split and are listed in `templatesMissing`; refresh the cache and rehearse again before applying if the list is not empty.

- [x] Change `missingTemplateRefuses` to `missingTemplateKeepsItsSplit`: with "row" missing and "bench" re-split, the run
  succeeds, all three bench splits are the new one (the bench is in "first" twice), both row splits are unchanged, and
  `templatesMissing` names "first" and "second" at index 1. Add `ownExerciseKeepsItsSplit`: a stored `own-…` exercise with core
  1.0 and back 0.33 beside a re-split bench keeps both shares, and `templatesMissing` is empty. Add: a report stored without the
  new field decodes.
- [x] `PKG LiftingReattributionTests`: the first two fail with `refused`. Implement. Run again: `emptySplitRefuses` and
  `builtInStillRefusesBesideACustom` must pass unchanged. Commit, open pull request 1.

> **Built 28 December 2026, tasks 2 to 5.** The tests named here pass (257 in the suites this slice touches). They were written
> together with the code, so none was seen to fail first. `OwnExerciseConsumerTests` became one test, `consumers`, in
> `OwnExerciseScoringTests`. Not run: the Linux gate (Docker is off on that Mac) and the whole of `./tools/scripts/test.sh`.

### Task 3: The exercise and where it is kept
**Files:** `OwnExercise.swift`, `OwnExerciseTemplate.swift`, `SQLiteOwnExerciseStore.swift` and what registers it;
`game/tests/IronroadCoreTests/OwnExerciseTests.swift`, `game/tests/HevyKitTests/OwnExerciseTemplateTests.swift`,
`game/tests/IronroadPersistenceTests/SQLiteOwnExerciseStoreTests.swift`. **Produces:**

```swift
struct OwnExercise: Identifiable {
    static let maximumOthers = 5
    enum Counted: String { case weightAndRepetitions, repetitions, time }
    id: String; name: String; main: Skill; others: [Skill]; counted: Counted
    func validated() throws -> OwnExercise }                       // name trimmed; OwnExerciseError.invalid(field)
extension OwnExercise { var template: HevyExerciseTemplate { get } }                 // HevyKit
struct KeptOwnExercise { exercise: OwnExercise; madeAt: Date }
enum OwnExerciseSaving { case saved(OwnExercise), countedIsFixed, tooMany }
protocol OwnExerciseStore: Sendable {
    func listed(for user: UserID) async throws -> [KeptOwnExercise]
    func templates(ids: [String], for user: UserID) async throws -> [String: HevyExerciseTemplate]      // slice 1's `Own`; removed too
    func save(_ exercise: OwnExercise, at: Date, for user: UserID) async throws -> OwnExerciseSaving    // brings a removed one back
    func remove(id: String, at: Date, for user: UserID) async throws -> Bool }
```
```sql
CREATE TABLE own_exercise(user_id TEXT NOT NULL REFERENCES account(user_id), own_id TEXT NOT NULL, name TEXT NOT NULL,
  main_skill TEXT NOT NULL, other_skills_json TEXT NOT NULL, counted TEXT NOT NULL,
  created_at DOUBLE NOT NULL, updated_at DOUBLE NOT NULL, removed_at DOUBLE, PRIMARY KEY(user_id, own_id));
```

- The column is `own_id`, not `exercise_id`: `AccountTableManifestTests.exerciseReferenceColumns` takes any column whose name
  holds `exercise_id` or `template_id` for a pointer into Hevy's list.
- `template` has `isCustom: false`, so that `scoring(under:)` pays every set; `true` would pay weighted sets only. Types:
  `weight_reps`, `reps_only`, `duration`. Groups: chest, shoulders, biceps, triceps, forearms, quadriceps, hamstrings, glutes and
  calves by name, back as `lats`, core as `abdominals`.
- The last save wins between two devices. A correction to a name is not worth a conflict screen.

- [x] Failing tests. `everyMuscleComesBack`: for each of the 11 in `Skill.lifting` as main, attribution is that skill at 1.0; core
  with back and biceps is 1.0, 0.33, 0.33 and nothing unmapped. `everySetScores`: `.everySet` for all three types under v9.
  Validation: 0 and 61 characters, a sixth other, main among the others, endurance as main, a bad ID, all refused. Store: one
  player's rows are not another's; saving twice makes one row; changing `counted` is `.countedIsFixed`; the 201st is `.tooMany`; a
  removed one is not listed but `templates` still answers; export and erase include the table.
- [x] Add `.account("own_exercise")` and the migration `v100-own-exercise`, or the next free number at merge. `PKG
  'OwnExercise|MigrationLedgerTests|AccountTableManifestTests|MultiUserScopingTests'`, then the Linux gate. Commit.

### Task 4: Every place that looks an exercise up
**Files:** `ServerStores.swift`, `ScoringWorkoutProcessor.swift`, `EquipmentExerciseTags.swift`, `LiftKit.swift`,
`SQLiteLiftRecordsStore.swift`; `game/tests/IronroadPersistenceTests/OwnExerciseScoringTests.swift`, which has the consumers' test too.

| Place | What it does with an own exercise |
|---|---|
| `PlayerExerciseTemplates` | Its `own:` is given `OwnExerciseStore.templates`. `own-` IDs come from the store; only the rest go to Hevy's cache. One not found is left out of the answer, never thrown, so the planner says "not estimated" for it and keeps the rest |
| Scoring a workout | One not found throws `ScoringWorkoutProcessorError.ownExerciseMissing(workoutID:templateID:)` (new) before anything is written. Save answers "pending", the stored workout stays, and the retry takes it later |
| Re-scoring and replay | Never looks it up (task 2). Replay already reads stored shares |
| Lift records | `readTemplates` adds the player's own, removed ones too, with `isCustom: true`, so they have history and records as Hevy's custom ones do. One named exactly like a single Hevy lift shares that lift's records, as Hevy's custom ones do today |
| Equipment boost | `taggedExerciseIDs` leaves out `own-` IDs |
| Collection log, diaries, strength standards | Left out. They read `exercise_template`, where it is not; the diary's join finds no type and `DiaryLiftMatcher` refuses it. No code, one test |

- [x] Failing `OwnExerciseScoringTests`, on the real store: `paysWhatItSays`: 3 sets of 60 kg × 8 with main core, others back and
  biceps pay every skill, to 0.001, what a Hevy exercise with the same muscle tags and no row in the attribution table pays at the
  same body mass and totals; for a player with nothing yet, core, back and biceps stand as 1 to 0.33 to 0.33 (skills that differ
  in level pay differently after that, as for every lift); "reps" pays as a built-in `reps_only` and "time" as a built-in
  `duration`; preview equals saved XP to 0.01 for all three. `ownIDsNeverReachHevy`: the refresh closure is called 0 times for an
  own exercise alone, and scoring works with Hevy down. `unknownOwnExerciseWaits`: with its row taken out of the table, Save is
  pending with no award, chest or Energy debit; with the row put back, `retryFailedWorkouts()` pays it once.
  `changedMusclesLeaveThePast`: change main from core to back, then `rescore` and `reattributeLifting` leave the old workout's XP
  as it was, and the next workout pays back.
- [x] Failing `OwnExerciseConsumerTests`: one named "Bench Press (Barbell)" with chest as main takes no equipment boost, is not in
  the collection log, ticks no diary task and meets no strength standard; another player's records never show it; its own second
  workout holds a new best at 65 kg × 8 after 60 kg × 8, with Hevy's history import complete.
- [x] See them fail, implement, run `PKG
  'OwnExercise(Scoring|Consumer)Tests|CustomTemplate|UnreviewedCustomTests|ExerciseTemplateCacheTests'`. The last three suites
  must pass unchanged. Commit.

### Task 5: Routes and the list
**Files:** `OwnExerciseRoutes.swift`, `WebhookRouter.swift`, `TrainExerciseList.swift`, `SQLiteTrainExerciseStore.swift`,
`TrainService.swift`, `SkillsAPIClient+OwnExercises.swift`; `game/tests/IronroadCoreTests/TrainExerciseListTests.swift`,
`game/tests/IronroadServerTests/OwnExerciseRouteTests.swift`. **Produces:**

```
PUT    /train/exercises/:exerciseID
       {"schemaVersion":1,"exercise":{"id":"own-…","name":"…","main":"core","others":["back","biceps"],"counted":"weightAndRepetitions"}}
       200 the same shape | 400 exercise_invalid | 409 counted_is_fixed | 409 too_many_exercises | 413
DELETE /train/exercises/:exerciseID   204 | 404 exercise_not_found
Both: 503 service_unavailable while `lift` is off or the store is missing, then 403 logging_unavailable if not the owner
```

- Both `.appWrite`, ordinary cost, shut to a Watch. The path ID must equal the body's. Undo after Remove is the same `PUT`.
- `TrainExerciseListing` gains `madeAt: Date?`, set on own exercises only, so it also tells which rows have a pencil. `mainSkills`
  is the one main muscle and `otherSkills` the others in the player's order. `TrainExerciseOrder` reads `last?.at ?? madeAt`
  wherever it reads "done before", so a new one is at the top.
- `GET /train/figures` answers an own ID like any other, removed or not. A routine's page and START show an own exercise's name as
  it is now, not as it was when it joined the routine.
- The client gains `saveOwnExercise(_:)` and `removeOwnExercise(id:)`, with named errors for the two 409s.

- [x] Failing tests: each status; a second player gets 403 and stores nothing; the list has it first, then below an
  exercise done later; figures give shares core 1.0, back 0.33, biceps 0.33; START of a routine holding a removed one still has
  its figures; a renamed one shows its new name at START; a workout holding it, saved after it was removed, is scored.
- [x] Both pinned counts go up by 2 (104 to 106). Add both routes to `UnconfiguredWriteRouteTests` and the store to `OperatorSummaryTests`.
  Privacy audit and policy: names of own exercises are kept. Run `./tools/scripts/test.sh` whole, with the same two paths. Commit, open
  pull request 2.

### Task 6: The page
**Files:** `app/sources/iOS/Train/OwnExercisePage.swift`, `ExerciseListScreen.swift`, `OwnExerciseForm.swift`, `ExerciseListCopy.swift`;
`game/tests/IronroadAppOrchestrationTests/OwnExerciseFormTests.swift`, `app/tests/iOS/OwnExercisePageTests.swift`.

**Produces:** a pure `OwnExerciseForm { name: String; muscles: [Skill]; counted: OwnExercise.Counted; mutating func tap(_ skill:
Skill); var exercise: OwnExercise? }`.

- "Make your own / If yours is not here" stands last in the list, whether it was opened by New routine, Add, Swap or a workout
  under way. A search with no match shows it alone, and the page opens with the searched words as the name.
  A muscle already lit in the list is already the main one, as on the board.
- The first muscle tapped is the main one, with the bright border. Tapping the main one again removes it and the next in order
  takes its place. After five others the rest are dimmed.
- ADD wakes when there is a name and a main muscle. It saves, then does what tapping a row would have done there: chosen with the
  next number, added at once (the iPad beside a routine), or swapped in. With no signal the page stays as filled in: "That needs a
  signal. Nothing here is lost."
- A pencil on an own row in the list opens the same page with SAVE and Remove. "What do you count?" then shows its answer and
  cannot be tapped. Remove shows Undo for 6 seconds and says nothing about past workouts, which keep it.
- It has no picture, so the plain weight icon stands for it. For the bar and the rest scene its kit is unknown: typed weight,
  clear road. Its name is the player's: never in capitals, two lines, never cut.
- [ ] Failing tests: core, back, biceps gives core as main; tapping core again gives back as main with biceps; a seventh muscle is
  refused; a name of spaces gives nil; the longest name wraps whole at 375 points; no signal keeps the form. Implement, run
  `python3 tools/scripts/app_check.py`, photograph beside `RoutineOwn`, `PadRoutineOwn` and the new pictures, mend. Commit.

> **28 December 2026, tasks 6 and 7.** The app tests pass, all but the longest name at 375 points, which nobody has tested. Every
> screen was photographed beside its board. On the joined app and a practice server the journey made an exercise with the server
> stopped and started, did two sets of it and was paid Core 657, Back 255 and Biceps 227. There the test stopped, because it did
> not open the chest it had won. It is mended and has not run since: still to be seen are the exercise after the app is closed,
> and Remove and Undo on a real server. No journey ran on an iPad.

### Task 7: Whole way through, and release
- [ ] Screen test `IronroadTrainOwnExerciseTests` on the practice server, on an iPhone 17 Pro and an iPad: make one from New
  routine, START, log two sets, finish, and find the main muscle's XP on the result; make another in the middle of a workout;
  remove the first and see that the routine still starts. Close the app after ADD and reopen: the exercise is in the list.
- [ ] Do the steps in "The contract for this slice", with the states drawn for "Pictures to draw first" among them. It takes in
  `make-your-own-tile` on `PadRoutine` and `make-own-row` on `RoutinePick`.
- [ ] Release note, one review of the branch, full screen tests once, then the programme's "Done, for every slice".

## Server, storage and release notes
One migration (`own_exercise`, plain `CREATE`), two routes, no new switch: `lift` in `IRONROAD_TRAIN_PARTS` governs them. Server
first, then the app. `releases.json`: "Can't find an exercise? Make your own in Train and choose the muscles it works."

Going back to an older server: scored workouts stay, because replay reads stored shares. One saved but not yet scored would find
its own exercise missing and, on a server without task 4, be committed with nothing for it. So before going back, check that no
logged workout is waiting. Put that line in the release record.

The rehearsal, on the copy of the live data: a dry run of the re-attribution before and after logging one own exercise. Neither
may refuse, and both must give the same `templatesMissing`. Anything in it is an old exercise the cache no longer has: say so in
the release record.

## Hands-on list
Nothing that only a real device can show.

## Left for later
A picture for an own exercise, its kit (which would load the drawn bar), added or assisted body weight, distance, body-weight
shares below one for band work, and turning one of Hevy's unreviewed custom exercises into an own one.
