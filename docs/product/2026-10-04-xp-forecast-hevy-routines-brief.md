# XP forecast and Hevy routine planner: implementation brief

Status: brief saved 4 October 2026. Roadmap node `pr-xp-forecast`.
Design: the "Ironroad XP Forecast" canvas, page "Power forecast flow"
(https://claude.ai/artifact/7n5zbB6sY8BsK8JX9oWm3k). It is private until
shared from the canvas's Share menu.

## Notes before implementation

- **No accessibility work.** Per `CLAUDE.md` (Ollie, 4 October 2026), this
  feature carries none: only `.accessibilityIdentifier` for UI tests.
- **No existing planner.** At the time of saving, the repository had no
  planning implementation, branch or open PR to extend. The design canvas
  above is the "supplied planning design".
- **Design decisions so far** (from comments on the canvas):
  - The feature is called "XP Forecast" everywhere it appears.
  - Power level leads; skill levels follow.
  - Day tiles show one icon: the skill that gains the most XP from that session.
  - Copy stays generic ("XP breakdown", not "workout"), because a planned
    session can be a run, a meditation or prayer as well as lifting.
  - Players do not see how the forecast is worked out.
  - Screens use the app's real chrome, fonts and art.
- **Scoring change agreed with Ollie** (roadmap node `pr-presession-best`):
  today's engine (`Sources/IronroadCore/LiftingXP.swift`) scores every
  working set against the best e1RM reached by the end of the exercise, so
  a rep or 2.5 kg more on any set that sets a new best lowers the session
  total (bench press 4 × 8 at 80 kg: −99 XP for one more rep, −163 XP for
  2.5 kg more). Scoring each set against the best reached before it does not
  fix this (−99 XP on the first working set, +40 XP only on the last).
  Agreed rule: score today's sets against the best from before the session,
  capped at intensity 1; a new best is recorded at once and becomes the
  yardstick from the next session. Exercises with no history keep using
  the session best. More reps or weight then always earns more (+92 XP and
  +59 XP in the same example). The engine change, and whether stored
  sessions are re-scored, is its own node; the forecast must use the same
  rule as the engine.

## Screen decisions from design review (4 October 2026)

The canvas page "Power forecast flow" is the build target. Each board is a
click-through screen; the decisions below come from Ollie's comments on it.

- **Naming.** No provider names on screen: "Add to day", "Add another",
  "Your routines". Hevy stays behind the scenes, so other sources (Apple
  Workouts, an in-app library) can be added later without new copy.
- **Home keeps everything it shows today** (`Apps/iOS/PhoneHomeScreen.swift`)
  and gains XP Forecast as an extra block. Order: Your progress, XP
  Forecast, Energy, Recent progress, Latest workout.
  - With no plan, Your progress keeps the suggested routes, without the
    "Suggested routes · any one" caption or the "All routes & how it
    works" link; the wiki tab covers explanations. XP Forecast shows a
    "Set up" teaser.
  - With a plan, Your progress replaces the routes with when Power next
    levels ("36 on Thursday", with its bar) and the next workout that
    levels skills ("Next · Monday: Push A +4 levels ›").
  - The XP Forecast block folds to one line (header on first use; a
    summary row of levels, Kinetics and total level once planned). The
    open or closed state is remembered per player.
  - Recent progress tiles put the skill name on its own row so long names
    never overlap the level.
- **Week strip.** Pages by calendar week (Monday to Sunday) with ‹ and ›,
  a week label ("This week · 5–11 Oct") and a small outlined house button
  that returns to today and dims when already there. The same control
  appears on the planning screens and the Month view. Gold border marks
  today only; a tapped day uses a bronze fill.
- **Day panel.** Day name on its own line, routine name below it, truncated
  with an ellipsis, never wrapped. Estimates use "≈" in a dashed gold box.
- **Actuals replace the plan.** Once a day is done it shows only what was
  earned (solid green box, actual levels), never the planned figure beside
  it. Totals read "so far › by Sunday" (for example Levels 7 › 11). A
  missed day becomes a plain past day; the forecast for the rest of the
  week, and the Power level-up date, move with it.
- **A missed day says so (29 December 2026,
  [No soft landings](2026-12-28-no-soft-landings.md)).** This replaces "a
  plain past day" above. The day is marked missed in amber, with a cross and
  the name of what was planned, in the week, the month and the planner, and
  stays so. A session settles only a plan of its own day, by the rule for
  today's plan below, except that a workout which names its plan settles it
  though midnight came before the workout's end. Doing the session a day late
  leaves the day missed. A done day that missed another session shows both. A
  week that has ended says how much of its plan was done: "3 of 5 sessions".
  The notice the next morning says what was missed, a Sunday's too, and a day
  with its own session says it in that session's notice.
- **Today's plan (22 December 2026).** A plan belongs to its day, not to the
  18:00 the app files it under, so today's plan stays ahead until the local
  day ends. A gym workout finished that day settles all of the day's plans,
  except one added or moved to that day after it. A later change to a plan's
  sets does not put it ahead again. What only Health recorded settles a plan for
  that activity and no other, whether it repeats a past session or is a Hevy
  routine of nothing else: a swim settles a planned swim, and a walk does not
  cancel an evening in the gym. A Hevy routine of general cardio alone waits
  for a gym workout or the end of the day: boxing, climbing, stretching and a
  football match all count as that one kind here. A day
  with a session still ahead is not done: it shows what was earned first,
  then that session as planned. A workout that earned nothing still makes
  its day done, with its title and 0 XP. Plans are not matched to workouts:
  completion matching stays out of scope. Nudges still leave out a session
  whose time has passed.
- **Another week's totals (22 December 2026).** The `plan` and `rest` figures
  run from now to the end of the week asked for, so for a later week they also
  hold the sessions before it. The XP and Kinetics shown for a week are its own
  sessions', and its Power starts where that week starts. A week that has ended
  stays as it ended: it has no plan to compare with a rest, but says how much of
  its plan was done (29 December 2026), and the pencil on it
  plans this week. Sessions that could not be estimated show "Not estimated",
  for a week as for a day, never "≈ 0".
- **Any day can be planned.** Tapping today or any future day, empty or
  full, opens it with "Add to day" or "Add another". Past days cannot be
  planned. Month view marks free future days with a dashed outline and a
  "Free" legend entry.
- **Month view** pages month by month with the same house button and ends
  with a card: Power and total level at the end of that month if the plan
  holds, and the next round-number Power milestone ("≈ Power 40 · Dec").
  Beyond about three months show the milestone date only.
- **Progress bars.** Earned progress green, planned gain a plain muted
  gold fill; no stripes or dotted outlines.
- **Workout screen.** Level tiles show the level reached, a small gold
  "+n" for levels gained in that workout, and "43 in 2 workouts" for the
  next level, counted in repeats of the same workout.
- **Set-by-set screen** shows the exercise, its XP and the sets, with no
  skill tiles. The reset control is labelled "Reset" and goes back to the
  routine's own sets, whatever has been saved for that plan before.
- **A routine that changed in Hevy (24 December 2026).** A plan keeps the copy
  of the routine it was made from. Its card on the Plan your week page says so
  when the routine has changed since, and "Update" takes the new version in.
  The plan's set changes stay with an exercise that still has as many sets of
  the same types, warm-ups included, wherever it now stands in the routine and
  whatever the routine's weights and reps are now. An exercise that comes twice
  has to match both times. The others are dropped, because they would land on
  the wrong set. Until its forecast has been read again, the session's page
  shows no sets to change.
- **Rep ranges** are estimated from the bottom of the range, shown as one
  number.

## Implementation status (4 October 2026)

The work is split into four roadmap nodes, built in order:

1. `pr-xp-forecast`: the forecast engine (`Sources/IronroadCore/XPForecast.swift`,
   `XPForecastCalendar.swift`) and the Hevy routine and folder reads with the
   routine-to-plan adapter (`Sources/HevyKit/HevyRoutines.swift`,
   `RoutinePlanAdapter.swift`). Tested on Linux under Swift 6.2.4.
2. `pr-xp-forecast-api`: the server's library cache, saved plans and forecast
   endpoint, scoped to the resolved user.
3. `pr-xp-forecast-screens`: the "Power forecast flow" screens, behind a flag.
4. `pr-xp-forecast-nudges`: board 8, notifications and the Watch. The server
   decides and queues the four nudges behind `IRONROAD_XP_FORECAST_NUDGES`;
   a tap opens the forecast screen the nudge names, and the Watch shows the
   Today card. Nudges ride the level-ups notification switch.

How the engine meets the brief: the forecast appends planned sessions to a
copy of the replayed projection, so both scenarios come from the same state
and the same final instant, sessions carry state forward in chronological
order, and decay pauses, equipment boosts, body mass and muscle memory apply
as they do for real workouts. Energy is a labelled assumption per session
(today's tier, or normal when unknown). Kinetics forge per award from the
same credited XP the outcome finaliser uses. Live verification against an
authenticated Hevy account is still outstanding: the session had no key, and
the fixtures follow the documented schema.

## The brief

Implement Hevy routines and XP forecasts in Iron Road's workout planner

I want users to see their saved Hevy routines in Iron Road, add them to the future-workout planning feature we are designing, and understand how choosing a routine affects their projected skill XP. Pair this brief with the supplied planning-page design. Implement the feature through a reviewable PR; do not deploy or merge it as part of this task.

### Start with the existing work

Read HANDOVER.md, AGENTS.md, the current visual authority and the supplied design. Inspect the existing planning implementation, its branch and any relevant open PR before changing code. Extend that feature and reuse its navigation, date selection, persistence and components. Do not create a competing planner or invent a replacement visual direction. If the design or branch is missing, ask for its location while continuing independent API and scoring work. Do not overwrite another agent's work.

Follow the current repository roadmap, claim, worktree, verification and PR rules. On the SSD machine, use the verified 2 TB SSD and current global storage policy; resolve older conflicting paths before writes. Choose a fitting roadmap node or create one through the supported tooling. Keep this feature independently reviewable; explicitly document any dependency on the design/planner PR.

### What the player should be able to do

- Browse their saved Hevy routines, organised into their existing folders, including routines without a folder.
- Open a routine and see ordered exercises, sets, weights, reps or rep ranges, rest periods, supersets and relevant notes. Use existing exercise art and fallback rules.
- Select a routine and a future training time through the supplied planner, then save, reschedule or remove that planned session using its established persistence model.
- See estimated XP per skill and for the session, with understandable assumptions and explicit gaps where some exercises cannot be scored.
- Compare the plan with no further training over the same period: XP earned, Atrophy losses, resulting XP/levels and the difference between scenarios.
- Change planning inputs, such as intended weights or reps, without altering the saved routine in Hevy. Keep these as overrides on the planned session and make their origin clear.

Scheduling a workout must not award XP, spend Energy, reset Atrophy or imply that the workout happened. Completing a real workout continues through the existing ingestion and reconciliation paths.

### Verified API starting point

The official API was inspected on 4 October 2026. Recheck it before implementation:

- Documentation: https://api.hevyapp.com/docs/
- Official Swagger schema embedded in: https://api.hevyapp.com/docs/swagger-ui-init.js
- GET /v1/routines lists routines; GET /v1/routines/{routineId} reads one.
- GET /v1/routine_folders lists folders; GET /v1/routine_folders/{folderId} reads one.
- Both list endpoints use page and pageSize, return page_count, and document a maximum pageSize of 10.
- Authentication uses the api-key header. Public API access currently requires Hevy Pro.

Routine reads expose identifiers, folder membership, timestamps, ordered exercises and sets, including exercise template IDs, supersets, rest, notes, weight, reps/rep ranges, distance and duration. Fields can be absent or null. The schema's rest_seconds field declares a string but shows a numeric example: verify real payloads and decode supported variants deliberately.

No authenticated library was fetched during the investigation: HEVY_API_KEY was unavailable in the local environment and .env. Documentation verification is not proof of this account's data. If an authorised credential is available, perform bounded GET-only verification without printing credentials or retaining unnecessary private payloads. Otherwise use sanitised fixtures and report live verification as outstanding.

### API and app integration

Extend Sources/HevyKit/HevyClient.swift and the HevyKit models with routine/folder reads. Reuse the existing transport, authentication and retry conventions. Preserve ordering and stable IDs, traverse all pages, and handle malformed or unknown fields without inventing training values.

Fetch through Iron Road's authenticated backend. Keep the Hevy key server-side. Inspect Sources/IronroadServer/CurrentUser.swift and use the existing user resolver; scope library caches, plans and forecasts to the resolved user and connection. The inspected deployment uses a single-owner resolver, so do not claim this work supplies multi-user Hevy onboarding. Do not accept arbitrary client user IDs or reuse one account's library for another.

Reuse planner storage where it exists. Otherwise propose the smallest persistent plan model that supports the supplied design: a stable plan ID, routine ID and source revision, routine snapshot, planned instant and display timezone, and explicit overrides. Keep planned entries distinguishable from completed workouts. A later Hevy edit must not silently rewrite a saved plan: surface that a newer version is available and let the user refresh deliberately. A deleted source routine should leave the saved snapshot usable with clear provenance.

Provide refresh and cached-library behaviour with a last-updated time. Do not depend on workout webhooks for routine changes: the inspected public schema lists workout events, but no routine event feed. Handle empty libraries, expired credentials/Pro access, offline use, throttling, partial pagination failure and stale responses. Never present an incomplete fetch as a complete empty library. Clear or partition sensitive state when the connection changes.

### Forecast calculations

Inspect and reuse these current implementation points; follow moved equivalents if the branch has changed:

- Sources/HevyKit/WorkoutAdapter.swift, HevyActivityAdapter.swift and HevyExerciseType.swift for exercise interpretation and supported inputs.
- Sources/IronroadCore/WorkoutScoring.swift and ScoringVersion.swift for lifting, progression and muscle-memory rules.
- Sources/IronroadCore/Projection.swift and SkillDecay.swift for replay and time-based Atrophy.
- Sources/IronroadCore/RecoveryEnergy.swift and RecoveryEnergyXP.swift for Energy semantics.
- Sources/IronroadCore/SkillDecayForecast.swift for the existing warning contract. It is a fixed-horizon warning payload; do not stretch it into a general planner response and break existing clients.
- Sources/IronroadServer/ScoringWorkoutProcessor.swift for production orchestration and the distinction between pre-Energy and credited XP.

Build a pure forecast service around the production calculation functions. Do not duplicate formulas in SwiftUI or run hypothetical workouts through a mutating ingest path. Return estimates with the scoring version, source routine revision, state timestamp, training time, comparison horizon and assumptions needed to explain or invalidate them.

Evaluate both scenarios from the same authoritative player-state snapshot and at the same final instant. The baseline assumes no additional training; the planned scenario includes the selected future sessions. Apply time-based decay, progression and muscle memory in their actual chronological order. Multiple planned sessions must carry projected state forward rather than independently calculating each from today's totals. Honour decay pauses, relevant equipment effects, body-mass rules and the existing definition of a qualifying skill feed.

Keep these quantities distinct:

- Estimated workout XP credited under the chosen assumptions.
- Atrophy deducted over the forecast period.
- Net change from now to the comparison horizon in each scenario.
- Difference between the two resulting scenarios. Do not label this entire difference as workout XP.

Low Energy reduces new XP earnings; it does not subtract previously earned XP. Apply Energy at the correct pre-workout instant. Future sleep, activity, duration and intensity are uncertain: use explicit scenarios or labelled assumptions and never treat missing evidence as a guaranteed zero or an authoritative neutral outcome. Show an Energy-cost estimate only when supported by sufficient inputs. A forecast must never enter the real Energy ledger or its finalisation queues.

When a plan gives a rep range (for example 8–10), estimate from the bottom of the range and show one number, never a range (Ollie, 4 October 2026). Missing load/reps must not silently become zero, a maximum, or a made-up average. If historical performance is offered as a suggestion, label its source/date and make it editable. Do not promise precise estimates for failure sets. Mark unsupported and custom exercises as unestimated, respecting production eligibility. For cardio or timed work, use the actual activity-scoring path when sufficient inputs exist; otherwise show the missing-input reason. A partially scored routine must not look fully estimated.

For example, comparing a saved leg routine tomorrow with no training through the same end-of-week instant should reveal the routine's estimated skill gains and any continuing decay elsewhere. Moving it to another day must recalculate the timing-dependent outcome. Use computed fixture values in tests and previews; do not invent XP figures for production UI.

### Design and scope

The supplied planning design controls layout and interaction. Integrate loading, empty, stale, error, unsupported-exercise and forecast states into that design. Preserve Iron Road's existing typography, art, UK English and parent-oriented Back navigation. Make estimates visually distinguishable from awarded XP without filling the screen with technical details.

This feature reads Hevy and stores planning intent in Iron Road. Hevy routine creation/editing, workout logging, automatic completion matching, notifications, new account onboarding and Watch expansion are outside scope unless the supplied design explicitly requires them. Do not predict random loot or change game balance. If the existing planner already handles completion reconciliation, reuse it without duplicating awards.

### Acceptance and delivery

Prove the following with focused tests and relevant app verification:

1. Every page of a foldered/unfoldered library is represented once, in stable order, with correct exercise/set detail and tolerant decoding of documented nulls and verified wire variants.
2. Plans survive restart, retain source provenance and overrides, reschedule correctly across timezone/DST boundaries, and respond clearly to source edits/deletion.
3. Forecasts match production calculations for equivalent supported inputs, including bodyweight/assisted exercises, set kinds, equipment, muscle memory and Energy boundaries.
4. Baseline and planned outcomes share a horizon; decay pauses, grace boundaries and sequential plans behave correctly. Missing inputs and partial coverage are visible.
5. Browsing, refreshing, forecasting and saving/removing plans leave XP, Energy, last-fed timestamps, workout history, inventory and notifications unchanged. Assert this against real storage boundaries, not just mocked functions.
6. User/connection changes cannot leak library, plan or forecast data; obsolete asynchronous results cannot overwrite a newer selection or account.
7. The supplied design works on iPhone with loading/error states and correct Back behaviour. Keep existing clients compatible with backend changes.

Run the repository's required gates with explicit external build/cache paths. Add the player-facing release note if the feature becomes visible, and validate art when applicable. Obtain an independent review of account isolation, forecast parity and absence of ledger mutation. Fix findings, push the feature branch and open a PR linked to any planner dependency. Stop before merge or deployment.

Deliver a concise summary, changed-file map, verification evidence, UI captures, assumptions and remaining qualification gaps. State separately what was tested with fixtures, checked against live Hevy, built, exercised in the simulator and verified on a device. If design integration or authorised live access is unavailable, report that exact gap and complete the independent work without claiming the feature is fully qualified.
