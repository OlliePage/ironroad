# Plan: the "Your routines" sheet folds its folders and finds past sessions to plan again

Status: proposed; no implementation or device verification claimed.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: origin/master 9932471a.
Roadmap nodes: `tf-planner-folders` (Part A, size S) and `tf-planner-repeat` (Part B, size M), both in
area `progression`, depending on `pr-xp-forecast-on` and feeding `go-progression`.

Two independent TestFlight reports about the same sheet ("Add to <day> / Your routines", opened from Plan
your week with Add to day or Add another). Each part can ship on its own; if both are built, land Part A
first so Part B's "Past sessions" group reuses its fold behaviour.

Related PRs: #301 (merged, built the planner, routine library, saved plans and this sheet); #305 (merged,
first Xcode build and board captures); #316 (merged, switched the XP Forecast on); #113 and #187 (merged,
one activity scorer for Hevy and Health); #118 (merged, Health awards named in skill history); #230
(merged, training history). No open PR or plan covers either change.

Settled decisions this respects: no provider names on screen, so other sources such as Apple Workouts can
be added later without new copy (`docs/product/2026-10-04-xp-forecast-hevy-routines-brief.md:43-45`);
planning never awards XP, spends Energy or touches history (same brief, acceptance 5, line 207); no
accessibility work in Ironroad (CLAUDE.md, 4 Oct 2026); player-visible changes add a line to
`Apps/Shared/releases.json`.

---

## Part A: routine folders can be folded (`tf-planner-folders`)

### Evidence
Submission marker and content hash:
- `testflight:local-apple:6817876444:AL6H81qo-RGryiN2ba4kL4w`, evidence_sha256
  `0e951e3e47ecd9e0fefedcf2018cd526d9ee26df34fb648dd39b1d1640b020eb`

Affected build, device, date, surface: build 3574 (about master dee1d3a8), iPhone (iPhone18,1), iOS 27.0.1,
5 October 2026; the "Add to Monday 5 / Your routines" sheet.

Observed symptom: the tester asks for Hevy routine folders to be collapsible. The screenshot shows the
sheet's SELECTED / THIS WEEK tally, the search field with the last refresh time, then one folder heading (a
folder icon and the folder's name) followed by its seven routines, which fill the screen down to the Add
button. The heading has no chevron and does nothing when tapped.

Reproduction: reported; confirmed by reading the source, not by running the app.

Coverage limitations: the screenshot shows a single folder; behaviour with several folders and with the
"No folder" group is taken from the source.

### Investigation
- `Apps/iOS/XPForecast/XPForecastPlanScreen.swift:421-434`: each folder is a static `HStack` (icon and
  title, lines 427-430) followed unconditionally by every matching routine row (line 431). There is no
  open or folded state in `XPForecastRoutinePicker` (lines 276-517) or in `XPForecastPhoneStore`.
- Search (`:375-384`, filter at `:422-424`) matches routine titles and hides folders with no match.
- Folder order and identity come from `HevyRoutineLibrary` (`Sources/HevyKit/HevyRoutines.swift:296-340`):
  Hevy's own order, then routines in no folder last under "No folder" with `folderID == nil`. The payload
  `XPForecastRoutineFolderPayload` (`Sources/IronroadCore/XPForecastPayloads.swift:762-772`) carries
  `folderID: Int?`, which gives a stable key (titles can repeat).
- `XPForecastPhoneStore` already takes an injectable `UserDefaults` (`XPForecastPhoneStore.swift:78-82`), and
  its tests use a fresh suite each (`AppsTests/iOS/XPForecastPhoneStoreTests.swift`).
- The board capture test taps routine `r-hills` and the detail chevron of `r-legs-a` straight after the
  sheet opens (`Tests/iOSUITests/IronroadXPForecastCaptureTests.swift:43-49`); with folders starting
  folded it must open their folder first.

### Expected behaviour (Ollie's decisions, 10 October 2026)
- Folders start folded. With one folder, as in the screenshot, the player sees one heading and taps it to
  open it, so the folded heading must clearly say what is inside: the routine count ("7 routines") and,
  when any are ticked, how many ("2 ticked"), in the figure colour.
- A player's fold choice persists across sheet openings and app relaunches (Ollie confirmed, 10 October
  2026): every folder starts folded the first time, and any folder he opens stays open next time,
  including after a relaunch, until he folds it again.
- While a search is typed, folders containing matches show those matches whatever their fold state; when
  the search is cleared, each folder returns to its remembered state.
- Ticked routines in a folded folder stay ticked and Add still adds them.

### Implementation note (Part A)
The folding rules live in `Sources/IronroadCore/XPForecastFolderFolding.swift` so they are unit-tested
without a simulator (`Tests/IronroadCoreTests/XPForecastFolderFoldingTests.swift`); the store keeps one
instance per player, keyed `ironroad.xpForecast.openFolders.<scope>`. The store tests in the plan are
therefore SwiftPM tests on that type rather than app-hosted tests. The UI test
(`testRoutineFoldersFoldAndSearchRevealsMatches`) and the recaptured board are written and compile, but
are pending a simulator run, so they stay unticked (the capture-test edit is made and compiles; the recapture is what remains).

### Change steps
- [x] Store: add `expandedFolderKeys: Set<String>` to `XPForecastPhoneStore`, persisted in the injected
      `defaults` under one key, with `folderKey(_:)` returning `"f<folderID>"`, or `"none"` for the No
      folder group, plus `isExpanded(_:)` and `toggleFolder(_:)`. Unknown keys are pruned when a library
      loads, so a deleted folder leaves nothing behind.
- [x] Picker: replace the static heading at `XPForecastPlanScreen.swift:427-430` with a plain `Button` the
      full width of the list, at least 44 pt tall. It shows a chevron (pointing right when folded, down when
      open), the folder icon and title, and on the trailing edge the routine count and, if any, the ticked
      count. Use the fonts and colours this row already uses (house face). Add
      `.accessibilityIdentifier("phone.forecast.picker.folder.<key>")` only: no VoiceOver labels, traits,
      Dynamic Type or Reduce Motion variants.
- [x] Picker: draw a folder's rows only when it is open or `search` is non-empty; animate the fold with a
      short ease consistent with the sheet's existing animation.
- [x] Store tests (fail today): a new store shows every folder folded; toggling opens one; a second store
      on the same defaults remembers it; the No folder group has its own key; a folder missing from a
      reloaded library is pruned.
- [x] UI test (fails today): after the sheet opens a routine id is not visible; tapping its folder heading
      shows it; tapping again hides it; typing part of a routine's title shows it inside a folded folder,
      and clearing the search hides it again.
- [x] Update `IronroadXPForecastCaptureTests.testFirstUseAndPlanningADay` to tap the folder heading before
      `r-hills` and `r-legs-a`; recapture the picker board so it shows the folded heading.
- [x] Add one line to `Apps/Shared/releases.json` under that day's London date, for example "Routine
      folders in the planner now fold away; tap a folder to open it."

### Acceptance
The new store and UI tests fail on master and pass on the branch; `./scripts/test.sh` is green. On a
simulator with one folder, several folders and a No folder group: every folder starts folded with clear
counts; tapping opens and folds; a ticked count shows on folded headings; Add adds routines ticked inside
folded folders; an opened folder stays open after closing the sheet and relaunching; a search reveals
matches in folded folders and the fold returns when the search is cleared.

---

## Part B: plan a past session again (`tf-planner-repeat`)

### Evidence
Submission marker and content hash:
- `testflight:local-apple:6817876444:AIhY_lmPUK5kDjv7w1H_fgs`, evidence_sha256
  `729f7e30c6d9332f172bba3d23e49a64ebf320e5a962d7297670090d3eae0e9f`

Affected build, device, date, surface: build 3574, iPhone (iPhone18,1), iOS 27.0.1, 5 October 2026; the same
sheet.

Observed symptom: the tester wants this planning sheet to also search the history of sessions already done,
so one can be repeated; their example is a recorded swim they would choose to do again. The screenshot is
the same sheet as Part A: tally, "Search routines" field, one folder of Hevy routines, Add. Nothing on it
refers to past sessions.

Reproduction: reported; confirmed by reading the source.

Coverage limitations: no real swim data was inspected. Whether the tester's swims carry distance (Apple
Watch pool and open-water swims normally do) or were scored by heart rate is unknown.

### Investigation
- Search filters routine titles only (`XPForecastPlanScreen.swift:379`, `:421-432`).
- A plan can only come from a Hevy routine: `XPForecastPlanCreateRequest` takes `routineID` alone
  (`XPForecastPayloads.swift:692-704`); `XPForecastPlanRecord` keeps `routineID` and a `HevyRoutine`
  snapshot (`Sources/IronroadServer/XPForecastService.swift:36-58`); `createPlan` refuses an id not in the
  cached library (`:279-300`); the table column is `routine_id TEXT NOT NULL`
  (`Sources/IronroadPersistence/Database.swift:2373-2380`, migration v66).
- Forecasting a plan uses `RoutinePlanAdapter.plannedSession` (`Sources/HevyKit/RoutinePlanAdapter.swift`),
  which turns the routine into a `HevyWorkout` and runs the adapters ingest uses: `WorkoutAdapter` for
  lifting, and `HevyActivityAdapter` with `ActivityScoring.score` for cardio (`:100-130`). The engine's
  `XPForecast.PlannedSession` already accepts `activities` priced by `ActivityScoring.score`
  (`Sources/IronroadCore/XPForecast.swift:141-215`), and `moved(to:)` exists "for reschedules and repeats".
- Past Hevy workouts are stored set by set: `workout_log`, `workout_exercise` (title, `template_id`) and
  `workout_set` (type, weight, reps, distance, duration) (`Database.swift:135-180`). `GET /workouts`
  (`WebhookRouter.swift:348`) lists them, Hevy only. These rows hold everything a `HevyRoutine` snapshot
  needs, so a past workout can be planned through the unchanged adapter.
- Apple Health workouts (the swim) are read and scored on the phone (`HealthKitWorkoutClient`,
  `CardioAwardStore`). Only a summary leaves the phone, `HealthActivitySubmission`
  (`Sources/IronroadCore/HealthActivities.swift:17-48`): activity type, start and end, active seconds,
  distance, average power, scoring method and one figure derived from heart rate, never raw samples
  (decision 16). It arrives at `POST /activities/health` and is kept as an `ActivityRecord`
  (`Sources/IronroadCore/ActivityAwards.swift:33-75`) in the `activity` and `activity_record` tables
  (`Database.swift:2145-2200`). `ActivityRecord.evidence()` rebuilds the exact input the scorer takes, and
  swimming is a scored type (`Sources/IronroadCore/ActivityScoring.swift:8`). No endpoint lists Health
  activities as sessions today.
- So the engine can estimate a repeated session with no new scoring. A swim scored by heart rate reuses its
  own recorded heart-rate figure, because the samples never reach the server; the plan must say so.
- Activity estimates only run when the plan day's scoring version has activity rules
  (`RoutinePlanAdapter.swift:109`); the same gate applies here.

### Expected behaviour (Ollie's decisions, 10 October 2026)
- Sources: both past Hevy workouts and Apple Health activities.
- Presentation: a "Past sessions" group below the routine folders in the same list, matched by the same
  search box (placeholder "Search routines and past sessions"). The group folds like a routine folder
  once Part A lands.
- Which sessions: the latest of each distinct session from the last 90 days. A Hevy workout is distinct by
  title; a Health activity by its activity type (one "Swimming", the most recent). An activity that is
  part of a Hevy workout is listed only as that workout.
- Each row shows the title (the workout's title, or the activity name such as "Swimming"), when it was
  done ("Sat 3 Oct"), a short measure (exercise count, or distance and duration) and the same XP estimate
  badge routines show. Ticking one and pressing Add plans it on the chosen day like a routine. The saved
  plan keeps its own copy, appears in Plan your week with XP breakdown and Remove, and is labelled
  "Repeats your session from <date>."

### Implementation note (Part B)
Ollie's decisions of 10 October 2026 refine three steps below. The plan kind is a single new
`pastSession` (`XPForecastPlanKind`: `routine`, `pastSession`); whether it repeats a workout or an
activity is carried by the saved copy. Past sessions are served by their own read-only endpoint,
`GET /forecast/past-sessions` (with `GET /forecast/past-sessions/{id}` for a past workout's ›), rather
than inside the routine library payload, so the library response is unchanged. The phone keeps a
second picked set (`pickedPastSessionIDs`) beside `pickedRoutineIDs` instead of one keyed set; the
behaviour is the same. Every API change is additive: an older app never calls the new endpoint and
decodes the new plan fields as unknown keys (past-session plans keep `routineID` filled with the
past session's id); this app treats a 404 from an older server as "no past sessions" and hides the
group, and a past-session plan is only ever requested after the new endpoint has listed it. The
server and the app can therefore be deployed in either order. The demo gains a `repeat` scenario
(Wednesday 7 October, a pool swim recorded on Saturday 3) that switches to `repeat-planned` after Add.

### Change steps
- [ ] Core payloads: add `XPForecastPlanSourceKind` (`routine`, `pastWorkout`, `pastActivity`).
      `XPForecastPlanCreateRequest` gains an optional `pastSessionID`; exactly one of `routineID` and
      `pastSessionID` is required, and the old request shape decodes unchanged. `XPForecastPlanPayload`
      gains `kind` and `sourceDate`; its `routineID` stays populated for routine plans so existing clients
      keep decoding.
- [ ] Server record: `XPForecastPlanRecord` gains `kind` and an optional activity snapshot (type, active
      and elapsed seconds, distance, power, heart-rate base XP, method, source date) next to the existing
      `HevyRoutine` snapshot. Existing `body_json` rows decode as `routine`. Store the past session id in
      `routine_id` (no schema change). Past-session plans are never `newerAvailable` or `deleted` against
      the routine library.
- [ ] Server history read: a store method returning the player's past sessions from the last 90 days,
      scoped to the account like `recentWorkouts`: non-deleted Hevy workouts with their exercises and sets,
      and Health activities whose `activity` has no Hevy record (de-duplicated by `activity_id`; pending
      and separated records excluded). Keep the latest of each distinct title (workouts) or activity type
      (Health activities).
- [ ] Builders: `HevyRoutine(pastWorkout:)` from stored exercises and sets (template id, set type, weight,
      reps, distance, duration; no rep ranges, so no range assumption); and a planned-session builder for
      an activity snapshot using `ActivityScoring.score` at the plan day's scoring version. When the
      method was `heartRateFallback`, add an assumption: "Repeats the heart-rate effort of your session on
      <date>." Evidence the scorer refuses becomes "not estimated" with the scorer's own copy.
- [ ] API: return past sessions with per-session estimates beside the routine library (in
      `libraryPayload`, `XPForecastService.swift:518-560`, computed exactly as routine estimates are), and
      accept `pastSessionID` in plan creation. Read-only apart from the plan row: no XP, Energy, decay or
      history table is written.
- [ ] Phone store: load past sessions with the library; generalise `pickedRoutineIDs` to picked items of
      either kind (keyed `routine:<id>` / `past:<id>`); `addPicked` sends `pastSessionID` for past items;
      `pickedEstimate` includes them.
- [ ] Picker UI: a "Past sessions" group under the folders, reusing `row(_:)` styling with the date line;
      search matches title and activity name; an empty state "No past sessions in the last 90 days" shown
      only when the group would otherwise be empty and no search is typed. The detail chevron opens
      `XPForecastRoutineScreen` read-only for a past Hevy workout and is omitted for a Health activity in
      this first cut. Identifiers only, no accessibility work.
- [ ] Plan your week (`XPForecastPlanScreen.swift:198-202`): for a past-session plan show "Repeats your
      session from <date>." in place of the routine-changed copy.
- [ ] Demo fixtures (`Apps/iOS/XPForecast/DemoFixtures`): add one past Hevy workout and one Health swim so
      captures and UI tests have data.
- [ ] Service tests (fail today, `Tests/IronroadPersistenceTests/XPForecastServiceTests.swift`): a stored
      Health swim with distance and active time is listed, plans onto a future day, and forecasts the base
      XP `ActivityScoring.score` gives its evidence; a heart-rate swim carries the assumption; a past Hevy
      workout forecasts the same as an identical routine; only the latest of two same-titled workouts is
      listed; sessions older than 90 days and activities inside a Hevy workout are not listed separately;
      planning leaves every XP, Energy and history table unchanged; an old `body_json` row still decodes.
- [ ] Phone tests: the store picks and adds a past session; a UI test types "swim", ticks the swim, adds it
      and sees it on the day.
- [ ] Add one line to `Apps/Shared/releases.json` under that day's London date, for example "When adding to
      a day, search your past sessions and plan one again." This needs a server deploy, so that day's entry
      carries the "Server vN" label at release.

### Acceptance
The tests above fail on master and pass on the branch; `./scripts/test.sh` is green. On a simulator with the
demo history: typing "swim" in the sheet lists the swim with an estimate under Past sessions; ticking it and
pressing Add puts it on the chosen day with an XP breakdown and the "Repeats your session" line; no XP,
Energy or history changes until a real session is recorded. After the server deploy, the same on a device
against real history.
