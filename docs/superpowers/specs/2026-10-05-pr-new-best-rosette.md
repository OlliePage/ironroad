# New-best rosette: a sheen across the workout row and a rosette kept only for personal bests

**Status:** Branch logic implemented and verified; production presentation OFF pending rosette approval and visual qualification. This draft PR tracks roadmap node `pr-personal-record-bonus`.

## Owner decisions applied on 15 October 2026

The metric is e1RM only and there is **no extra XP**. The first observation is a baseline; ties and an old effort repeated after rest earn no rosette. A current complete importer scan is required before claiming a best. Edits/deletions rebuild the read-time evidence, independent of `rolling_best`. Existing lift grouping and the lift page's 0.1 kg display precision apply. Same-timestamp sessions cannot establish an earlier baseline for one another.

The branch implementation uses the existing lift fold, with no schema or scoring writes. It exposes old/new estimates and best-set evidence in workout counts/detail and a legacy-default-false summary flag. Presentation and its account-scoped bounded sheen state are wired behind an explicit OFF gate. There is no approved rosette asset yet. The external blue/gold candidate is **not approved**; its DEBUG-only actual-size review cannot enable production or substitute for owner approval. See `docs/operations/2026-10-15-personal-best-implementation.md` for verification and remaining gates.

## Summary

When a workout contains a personal best, the player should see it. A sheen runs across that workout's row in the Adventure Log, then leaves a small rosette pinned to the row, and the rosette is given only for personal bests, so scrolling the Log shows at a glance which sessions set one. Inside the workout, the lift that set the best carries the same rosette with the new figure and the old one. Today nothing in the game says a best happened: the lift's record moves silently on the lift's own page. The rosette needs a "new best" fact that the server does not produce yet, and it is the visible half of the node whose other half (a possible XP bump for a best) is still undecided.

## What the player sees today

A personal best looks exactly like any other session. The Log's workout rows (`PhoneWorkoutRow`, `Apps/iOS/PhoneAdventureLogScreen.swift:437`) show the title, date, exercise count, duration, XP badge and per-skill tiles. A workout's detail screen lists its exercises (`PhoneExerciseRow`, `:1018`) as "N sets · M scored" with an XP badge. The lift page shows "best 79.3 kg" (the best estimated one-rep max, `LiftRecordCopy.best(kilograms:)`, `Sources/IronroadCore/LiftRecordCopy.swift:86`), which changes with no announcement.

This idea has no register finding; it came from Ollie's comment on the audit canvas on 3 October 2026. The canvas artboard is "After a workout: the new-best rosette" (https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES). The concept board (`ConceptNewBest.dc.html`, labelled "Not built yet / Designed only") has two phones:

- **Left phone, Adventure Log, WORKOUTS tab** (tabs WORKOUTS, LIFTS, COLLECTIONS): five workout rows titled "FULL BODY A" with dates and durations (Fri 29 Jan 1 hr 14 min, +226,857; Wed 27 Jan, +219,402; Mon 25 Jan, +214,118; Sat 23 Jan, +208,960; Thu 21 Jan, +203,377). The first row has a bright sheen band crossing it and a rosette in its corner. The third row (Mon 25 Jan) has a rosette and no sheen, to show the settled state. The other rows have neither. The concept plays the sheen on a loop; in the game it plays once when the row first appears with a new best, then stays still.
- **Right phone, the Fri 29 Jan workout's detail:** a card headed "FULL BODY A, Fri 29 Jan, 6 exercises, 1 hr 14 min" with "+226,857 XP". Under "LIFTS" the Bench Press row shows its picture, "82.5 kg × 6 · new best, was 79.3" and the rosette at its right. Lat Pulldown ("best 98 kg") and Goblet Squat ("best 58.8 kg") have no rosette. Under "SKILLS" there are four tiles (Chest +16,435, Back +95,440, Quads +23,520, Hamstrings +31,051).

The rosette is new pixel art drawn for the concept; the 82.5 kg lift, the older dates and their XP are illustrative, while the other lifts' bests and the skill XP are the sample player's real figures. The side note says it keeps to "your own history only, with no comparison to anyone else".

## Ollie's decisions

- 3 October 2026, canvas comment: "a glisten across the row like a sheen that runs across the workout row and then leaves a rossette on that row that gets attributed only to PBs".
- 3 October 2026 rulings: rewards must look special, and "a coloured border is not a design"; Old School RuneScape conventions are intended.
- 10 September 2026 (`docs/product/2026-09-10-personal-record-xp-bonus.md`): a new personal best should receive an XP bump, calculated from Hevy's recorded history because Hevy's public API exposes no record marker. The bump's size is not decided; the concept itself says "any XP bump isn't settled yet".
- 4 October 2026, with PR #291 (scoring version 7): sets are scored against the best from before the session, so "a new best counts from the next session". A rosette for the session that set the best is consistent with that.
- Repository rule: no accessibility work in Ironroad; fixed text sizes; there is no Reduce Motion variant to build.

## What to build

### Scope in plain language

1. The server decides, for each workout, which lifts set a new personal best, and says so in the workout's data.
2. The Log's workout row plays a one-off sheen and then shows a rosette when any lift in that workout set a best. A workout with no best is unchanged.
3. The workout detail marks the lift that set the best with the rosette and the line "new best, was X" (new figure and old figure in kilograms).
4. The rosette appears only for a personal best, never for anything else (a milestone, a high XP total, a diary).
5. Nothing is celebrated on incomplete history (see below), and nothing is sent to the player as a push or notification for this.

### Where the "best" lives today, and why it is not enough

There are three different things that look like a best, and only one of them is right for this feature.

- **The scoring best** (`rolling_best` table, columns `peak`, `reference_value`, `last_observation`, created in `Sources/IronroadPersistence/Database.swift:71` and rebuilt at `:569`; read and written in `Sources/IronroadPersistence/SQLiteStores.swift:1256` and `:1283`, and replayed in `SQLiteProjectionStore.swift:261`). Type `LiftingXP.RollingBest` (`Sources/IronroadCore/LiftingXP.swift:140`). PR #291 (scoring version 7, commit `c2150e61f`) scores every working set against `RollingBest.value(at:)` as it stood before the session (`previousBest` in `LiftingXP.calculate`), intensity capped at 1. This value decays with time and has a floor at 85 per cent of the peak (`rollingBestFloorFraction`, `LiftingXP.swift:171`). The product doc forbids using it as an all-time record: "A rest period must not make an old performance count as a new lifetime best", and a record backfill "must not alter" its fields.
- **The lift page's best** (`bestEstimatedOneRepMaxKilograms` in `LiftRecordPayload`, `Sources/IronroadCore/LiftRecordPayloads.swift:119`). It is folded at read time, never stored, from every working-set observation of a lift, scored workouts and the counting-only Hevy history importer alike (`LiftRecords`, `Sources/IronroadCore/LiftRecords.swift:1-12`; the running maximum is at `:296-312`; an estimate is `weight × (1 + reps/30)`, or the weight itself at one repetition). This is never decayed, which is what a personal best should be, and it is the figure the player already sees ("best 79.3 kg"). The concept's "was 79.3" is this figure.
- **A real record store** (the node's own work, "a separate PB history store"). It does not exist yet.

The recommended route, `[ASSUMPTION]` until the builder confirms it against the code: derive the flag at read time with the same fold `LiftRecords` already runs, by walking a lift's observations oldest-first and marking the workout in which the running maximum rose strictly. This reuses the existing observation source and needs no new table. It is only trustworthy once the history importer has finished, because a lift whose earlier sessions have not been counted yet would look like it set a first-ever best. The `LiftHistoryStatusPayload.state` (`LiftRecordPayloads.swift:167`, values `waiting`, `counting`, `complete`, `failed`, `disabled`) already says whether that has happened, so: no rosette unless the state is `complete`, and the first-ever observation of a lift is a baseline, not a best (product doc, "Record baseline"). If the builder instead needs the all-time record to survive edits and deletions independently of the read path, the node's own plan (E7 in `docs/superpowers/plans/2026-09-10-equipment-led-progression.md:158-170`) specifies a separate store keyed by user, template and metric; build that instead and note the choice in the PR.

### Does the app receive a "new best" signal today?

No. A search of `Sources` and `Apps` for new best, personal best and record flags finds none. `WorkoutSummaryPayload` and `WorkoutExercisePayload` (`Sources/IronroadCore/WorkoutPayloads.swift:159` and `:73`) carry no such field. The one existing per-workout lift read is `GET /workouts/{workoutID}/counts` (`Sources/IronroadServer/WebhookRouter.swift:554`, `WorkoutLiftCountLinePayload` at `LiftRecordPayloads.swift:197`), which gives sessions, repetitions and milestones per lift. It is the natural place to add `newBest: NewBestPayload?` per line (key, new e1RM, previous e1RM, the best set's weight and reps). The Log's row needs only a boolean, so also add `hasNewBest: Bool` (optional on the wire, default false, so older apps decode) to `WorkoutSummaryPayload`, which means the list endpoint (`GET /workouts`) has to compute it for every row it returns; keep that cheap by computing it from the same fold, once per request, rather than once per row. Do not rely on the XP outcome screen: no "new best" exists in `WorkoutOutcome` either.

### App side

- Rosette art: the concept's rosette is a pixel-art drawing that is not in the repo. Generate or draw it through the art pipeline and the quality gate (`docs/art/visual-standard.md`, `design/style/approved-visuals.json`; check each drawing against the four-point art checklist before Ollie sees it, and send him images, not HTML). It must match the house look and use the equal-drawn-area icon rule enforced by test.
- Add a `PhoneNewBestRosette` view and a sheen modifier in `Apps/iOS/`, used by `PhoneWorkoutRow` (`:437`) and `PhoneExerciseRow` (`:1018`). The sheen is a diagonal highlight band swept once across the row. `Apps/iOS/RewardLightView.swift` already has a shimmer technique to reuse for the look and its blur settings.
- The sheen plays once per row appearance in a session. Remember which workouts have played it (a small stored set of workout ids, per connection) so the Log does not re-play every row on every visit; a settled rosette is always shown.
- Show the "new best, was X" line using whole kilograms formatted like the lift page (`LiftRecordCopy.best`). Check that the unit is e1RM for the comparison and decide, with the concept's own example in mind, how the line reads: the concept shows "82.5 kg × 6" (the set) next to "was 79.3" (an earlier e1RM), which compares unlike things. See the open question.

## Out of scope

- The XP bump for a personal best itself (the rest of the node: metric contract, 0/5/10 per cent calibration, loot interaction, record store, scoring-trace stamping). The rosette must not wait on it and must not imply it.
- A push notification, inbox card or level-up style notice for a best.
- A trophy room or all-time shelf (rejected 4 October 2026).
- Comparison with other players.
- Watch UI (the concept covers the phone Log only; `[ASSUMPTION]` Watch is a later follow-up).
- Changing any scored XP or the scoring best (`rolling_best`).

## Depends on and blocks

- Depends on `pr-presession-best` (merged, PR #291): its rule means a session that sets a best is scored against the old best, so the rosette and the XP agree about which session "set" it.
- Depends on the lift-history importer (`LiftHistoryState`, node `sh-lift-history`, live): the rosette must wait for `complete`.
- Is part of `pr-personal-record-bonus` and must be built consistently with its product doc and plan E7; it does not block that node's XP work and is not blocked by it.
- Blocks nothing known.

## References

- Concept board: `ConceptNewBest.dc.html` ("After a workout: the new-best rosette"), https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES.
- Product doc: `docs/product/2026-09-10-personal-record-xp-bonus.md` (record baseline, metric definitions, regression cells, handoff notes).
- Plan: `docs/superpowers/plans/2026-09-10-equipment-led-progression.md`, section E7 at lines 158-170; lift records plans `docs/superpowers/plans/2026-09-27-sh-skill-records.md` and `2026-09-28-canonical-lift-records.md`.
- PR #291 (scoring version 7), commit `c2150e61f`; `HANDOVER.md` lines 100-110.
- Code: `Sources/IronroadCore/LiftingXP.swift`, `LiftRecords.swift`, `LiftRecordPayloads.swift`, `WorkoutPayloads.swift`; `Sources/IronroadServer/WebhookRouter.swift` (`/workouts` at `:343`, `/workouts/:workoutID` at `:391`, counts at `:554`); `Apps/iOS/PhoneAdventureLogScreen.swift`; `Apps/iOS/RewardLightView.swift`.
- Art rules: `docs/art/visual-standard.md`, `design/style/approved-visuals.json`.
- Reference branch (closed PR #286): nothing to port; the audit cards do not cover this.

## Acceptance and proof

- A workout whose bench press e1RM exceeds every earlier session (and the lift's history is complete) shows a sheen then a rosette on its Log row and the rosette plus "new best, was X" on that exercise in the detail.
- A tied session, a lower session, a first-ever observation of a lift, and a session after a long rest (when the decaying scoring best has fallen) never show a rosette. A repeat of an old performance after a break must not count.
- Assisted and timed exercises do not get a weight best (product doc, "Metric definitions"); decide which metric each type uses and test one weighted, one bodyweight and one assisted example.
- While the history importer is not `complete`, no rosette is shown anywhere.
- Server tests on the fold: strictly increasing maximum, ties, duplicates and a deleted or edited workout rebuilding the flags. A decode test with the new optional fields absent. A guard test that the flag is computed from observations and never from `rolling_best`.
- Scoring is unchanged: scored XP for a fixture workout is byte-identical before and after.
- After captures, in `design/reviews/2026-10-03-app-audit/after/new-best/`: the Log with a sheen mid-sweep (a frame capture), the Log settled with two rosettes among plain rows, and the workout detail with the lift's rosette. Review side by side with the concept frames, not the text of this brief.
- Release-log line (`Apps/Shared/releases.json`): "Workouts that set a personal best now wear a rosette in your Adventure Log." (77 characters)

## Open questions for Ollie

- Which measure counts as a "best"? The lift page's best is the estimated one-rep max (weight and reps combined), so a heavier set at fewer reps, or the same weight for more reps, can both raise it. The concept's example ("82.5 kg × 6, was 79.3") shows a set beside an estimate. Should the line read as the estimated max ("new best 99 kg, was 79.3") or show the set?
- Should only the lift page's best count, or also rep records at a fixed weight (as Hevy awards)? The product doc says exact Hevy parity is not promised.
- Should the XP bump (still undecided) ship with this, or the rosette alone first?

## Checklist

- [ ] Re-read the product doc and plan E7; confirm the read-time fold route or choose the separate record store, and write the choice into the PR description.
- [ ] Server: compute the per-lift new-best fact from observations (never from `rolling_best`), gated on `LiftHistoryState.complete`; add optional `newBest` to the counts lines and `hasNewBest` to the workout summary.
- [ ] Server tests: strict increase, ties, first observation, long rest, assisted/timed, incomplete history, edit/delete; scoring byte-identical.
- [ ] Rosette art through the quality gate, sent to Ollie as an image for approval.
- [ ] App: `PhoneNewBestRosette` and the one-off sheen on `PhoneWorkoutRow` and `PhoneExerciseRow`; remember played workouts.
- [ ] Guard tests green; `./scripts/test.sh` passes.
- [ ] Take the three after captures and save them under `design/reviews/2026-10-03-app-audit/after/new-best/`.
- [ ] Add the release-log line to `Apps/Shared/releases.json`.
- [ ] Ship in its own TestFlight build (`make update`).
- [ ] Update the canvas artboard "After a workout: the new-best rosette" and, when the rosette is in, record the evidence on node `pr-personal-record-bonus` (the node stays open for the XP bump).
