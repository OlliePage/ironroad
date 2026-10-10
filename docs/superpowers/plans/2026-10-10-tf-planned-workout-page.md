# A planned workout with unweighted sets lists one ingest error per set → one in-game notice that names the exercises still to weigh and lets the player weigh them

Status: plan only; Ollie's answers of 10 Oct 2026 folded in; no implementation or device verification claimed. Roadmap node: `tf-planned-workout-page`.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 9932471a (origin/master, 10 Oct 2026).
Related PRs: #301 and #305 (merged) built the XP Forecast planner and screens; #316 (merged) switched it on. No open PR touches `Apps/iOS/XPForecast/` or `RoutinePlanAdapter.swift` (checked #283, #331, #335 and the open backlog list). Sibling plan from the same triage: `docs/superpowers/plans/2026-10-10-tf-planned-workout-breakdown-button.md`, on its own branch and draft PR (Home's repeated "XP breakdown" buttons); independent, may ship separately.
Constraint: Ollie decided on 10 Oct 2026 not to change the XP formula. Nothing below alters scoring; it changes what a plan shows and which inputs a plan can carry.

## Evidence

Submission markers and content hashes:
- `testflight:local-apple:6817876444:AK2G0YyNj0xQqLt_KmPjIa8`, evidence_sha256 `679db9e4c3d5cdd3151c1461fb65bfc8db6e105dc79f5aad17203373518558f1` (build 3574, 5 Oct 2026 06:33 UTC)
- `testflight:local-apple:6817876444:ACV92pwu2YDrDAa0j2OyszI`, evidence_sha256 `d20adda90709dfee35d6fc6ec03e606675aabd5d6108ad13c6648d9e4934a984` (build 3579, 6 Oct 2026 06:30 UTC)

Affected build, device, date, surface: builds 3574 and 3579, iPhone (iPhone18,1), iOS 27.0.1; Home → XP Forecast → a planned day → "XP breakdown" (the planned-session screen, `phone.forecast.session`).

Observed symptom: the tester says the page needs redesigning when these warnings appear, and that the "logging" is out of keeping with the game and pulls the player out of the experience. Both screenshots show the planned session "Day 1: Upper (Strength)" with an estimate of about 20,664 XP and Kinetics +5, then a solid wall of small orange text filling the visible screen: "Bench Press (Barbell): No positive weight was logged for a weighted exercise." four times, the same sentence three times for Overhead Press (Barbell), three times for Chest Supported Incline Row (Dumbbell), and continuing with Single Arm Lateral Raise (Cable). The level-up tiles and exercise list are pushed below the fold. The Home card for the same day (screenshot S06) says "6 not estimated".

Reproduction: reported twice on two builds; not reproduced on a device or simulator in this phase (plan only). The code path below produces exactly this output for any Hevy routine whose weighted sets have no weight filled in.

Coverage limitations: the full-resolution screenshots were not inspected beyond the downscaled copies; the routine's real Hevy payload was not read, so "the routine has no weights" is inferred from the message and code, not observed [ASSUMPTION]. Builds 3574 and 3579 match master for every file cited except cosmetic font changes in the session screen between 3574 and master.

## Investigation and proposed change

Verified source (at 9932471a):
- `Apps/iOS/XPForecast/XPForecastSessionScreen.swift:19-25` prints every entry of `session.coverage.notEstimated` as its own line, `"\(gap.exerciseTitle): \(gap.reason)"`, in the `lagging` orange, above the level tiles. There is no grouping, no cap and no action.
- `Sources/HevyKit/RoutinePlanAdapter.swift:127-138` feeds the planned routine through the same `WorkoutAdapter` that ingests real workouts and appends one `NotEstimated` per skipped **set** (it carries `sourceSetIndex`), so a four-set exercise yields four identical lines. This is why Bench Press appears four times, not once per exercise as earlier triage assumed.
- `Sources/HevyKit/HevyExerciseType.swift:80-84`: for a `weight_reps` exercise, a set with no weight, zero or a non-finite weight is `.unscorable(reason: IngestCopy.noPositiveWeightLogged.message)`.
- `Sources/IronroadCore/IngestCopy.swift:74-75`: that message is the ingest copy for a finished workout, "No positive weight was logged for a weighted exercise." Past tense, "logged", "positive" and "weighted exercise" are bookkeeping words written for the Adventure Log's explanation of a scored workout, not for a plan.
- `NotEstimated` (`Sources/IronroadCore/XPForecast.swift:64-77`) and its payload (`Sources/IronroadCore/XPForecastPayloads.swift:124-136`) carry only a display string; the client cannot tell "no weight planned" from "custom exercise" without matching text.
- Exercises whose every set lacks a weight never reach `adapted.exercises`, so they are missing from the session screen's EXERCISES list (`XPForecastSessionScreen.swift:53-74` iterates `session.exercises`) and the set editor (`XPForecastSetScreen`, same file :136-204) cannot open them. The player therefore cannot fix the gap in Iron Road at all; the only remedy is editing the routine in Hevy.
- Related inconsistency: the routine detail endpoint keeps only whole-exercise reasons (`Sources/IronroadServer/XPForecastService.swift:245`, `setIndex == nil`), so on the routine screen (`Apps/iOS/XPForecast/XPForecastRoutineScreen.swift:108-121`) an all-unweighted exercise shows neither an XP figure nor "Not estimated".
- The data needed to suggest a weight already exists: the server builds `previous` (the latest real sets per exercise template, `XPForecastService.swift:450-493`) and the set screen shows it in its PREVIOUS column (`XPForecastSessionScreen.swift:393-400`).
- Product contract, `docs/product/2026-10-04-xp-forecast-hevy-routines-brief.md:189` and `:206`: missing load must never silently become zero, a maximum or a made-up average; a partly scored routine must not look fully estimated; missing inputs and partial coverage must be visible; historical performance may be offered as a suggestion if its source and date are labelled and it is editable. `:136`: planning inputs such as intended weights are kept as overrides on the plan, never written back to Hevy.

Is the warning correct for a plan? The decision not to estimate is correct: a Hevy routine template often has no weights filled in, and guessing would break the brief. The wording and granularity are wrong: it describes a plan as if it were a logged workout, repeats per set, and gives the player nothing to do about it. The real meaning for the player is "these exercises have no weight planned yet, so the estimate leaves them out".

Hypotheses: none outstanding; the cause is confirmed in code.


Decisions (Ollie, 10 Oct 2026):
- When a planned exercise has no weight, the player gets an **empty** weight editor. No pre-fill from their last session. Whatever they enter is stored on the plan only and never written back to Hevy.
- The page shows **one compact notice under the XP total** naming each left-out exercise once, and the EXERCISES list shows those exercises with "No weight yet" in place of an XP figure.
- The notice speaks in the **game's voice with a short heading**. The wording below is a proposal for Ollie to approve before it ships.

Expected behaviour:
1. Under the XP total, the session screen shows at most one notice for everything the estimate leaves out. It names each exercise once, never once per set, and each name is tappable.
2. Reasons are grouped by kind. Exercises with no weight planned are listed together, and the rare cases (a custom exercise, no sets planned, an unrecognised set type) each get their own short line in the same notice.
3. Tapping an unweighted exercise, in the notice or in the EXERCISES list, opens the set editor with the planned sets and reps and empty weights. Saving stores overrides on the plan only. Once every set has a weight, the exercise joins the estimate and leaves the notice. An exercise with some sets weighed stays in the notice until the rest are.
4. The level tiles stay visible without scrolling on an iPhone 17-class screen, however many exercises are missing weights.
5. The scoring stays as it is. The XP total still leaves out any set without a weight.

Proposed wording, for Ollie's approval:
- Heading (small caps, house label style): **UNWEIGHED**
- Body, plural: "6 lifts carry no weight yet, so they earn nothing in this forecast. Name the weight to count them." Singular: "1 lift carries no weight yet, so it earns nothing in this forecast. Name the weight to count it."
- Exercise rows: the exercise name, then a gold "Add weight ›".
- In the EXERCISES list, in place of the XP figure: "No weight yet".
- Other kinds, one line each under the same heading: custom exercise → "Not yet known to the road"; no sets planned → "No sets planned"; unrecognised set type → "A set type the road doesn't know".
- Alternative headings, if UNWEIGHED doesn't suit: **UNCOUNTED**, **BARE BAR**.

Change steps:
- [ ] Core: give `XPForecast.NotEstimated` (`Sources/IronroadCore/XPForecast.swift:64`) a stable reason kind, for example the `IngestCopy` case plus a planner-only `noSetsPlanned`. Add it to `XPForecastNotEstimatedPayload` (`Sources/IronroadCore/XPForecastPayloads.swift:124`) as an optional field, so an older app reading a newer server, or the reverse, still decodes.
- [ ] Core: add planner copy for each kind (the approved wording above), kept apart from `IngestCopy`, so the Adventure Log's wording for finished workouts does not change.
- [ ] HevyKit: in `RoutinePlanAdapter.plannedSession` (`Sources/HevyKit/RoutinePlanAdapter.swift:127-179`), collapse per-set gaps into one entry per exercise and kind, keeping the affected set indices as a list. Update `missingWeight` in `Tests/HevyKitTests/HevyRoutineTests.swift:222-236` to expect the grouped entry and its kind.
- [ ] Server and core: make an exercise with no estimable sets editable from a plan. Give it a scoring-context entry carrying its template id, planned reps, set kinds, empty weights and skill attribution, so `XPForecastSetScreen` (`Apps/iOS/XPForecast/XPForecastSessionScreen.swift:136`) can open it. Prove that unweighted sets still score nothing, using the existing engine unchanged.
- [ ] iOS set editor: when a set's weight is empty, show "— kg" and open the weight field first. Do not pre-fill from PREVIOUS (Ollie's decision). Saving goes through the existing `saveOverrides` path (`XPForecastSessionScreen.swift:366-389`).
- [ ] iOS session screen: replace `XPForecastSessionScreen.swift:19-25` with one notice component in `Apps/iOS/XPForecast/XPForecastComponents.swift`, styled from `docs/art/visual-standard.md` and the house face, placed under the XP total. List unweighted exercises in the EXERCISES section with "No weight yet", linked to the editor.
- [ ] Server: in the routine detail (`Sources/IronroadServer/XPForecastService.swift:245`), treat an exercise whose every set was skipped as not estimated, so the routine screen (`Apps/iOS/XPForecast/XPForecastRoutineScreen.swift:108-121`) agrees with the session screen.
- [ ] Demo fixtures: add a session with several unweighted multi-set exercises to `Apps/iOS/XPForecast/DemoFixtures/mid`, and a capture step in `Tests/iOSUITests/IronroadXPForecastCaptureTests.swift` that opens it.
- [ ] Add one line to `Apps/Shared/releases.json` under that day's London date, for example "Planned workouts show one note for lifts with no weight, and you can add the weight there."
- [ ] No accessibility additions (CLAUDE.md, 4 Oct 2026). Keep only `.accessibilityIdentifier`.
- [ ] Release the roadmap node `tf-planned-workout-page` to `branch` when tests pass, and to `merged` after teardown.

Acceptance:
- A HevyKit test with three exercises of three or four unweighted sets each fails today, because it produces ten entries. It passes with one entry per exercise, each carrying the no-weight kind.
- A payload test decodes an older payload that has no kind field.
- A test proves an unweighted exercise appears in the scoring context with empty weights, adds 0 XP until a weight override is saved, and afterwards adds exactly what the existing engine computes for those sets.
- Simulator captures of the session screen with the `mid` demo, at iPhone 17 and small-iPhone sizes, show one notice, no per-set repetition and the level tiles visible on the larger screen. Tapping a listed exercise opens an editor with empty weights. Saving a weight for every set removes the exercise from the notice and raises the total.
- A routine-screen capture shows an all-unweighted exercise as "Not estimated".
- `./scripts/test.sh` and `python3 tools/art/validate_art.py` pass.

Open questions:
- Ollie still needs to approve the notice wording and heading above, or replace them. The implementer can build with the proposed copy and change only the strings once he decides.
