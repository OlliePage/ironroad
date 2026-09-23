# Workout log: the session's unopened drop on its row

> **For agentic workers:** steps use checkbox (`- [ ]`) syntax for tracking.

**Roadmap node:** `sh-workout-log` ("Workout log screen", size M).

**Goal:** Every workout in the phone's log that rolled a session drop shows
that drop, unopened, on its own row. Tapping it opens the drop on the server,
credits the bag, and shows what was inside. The rest of the log (newest first,
XP earned, per-skill split, Energy multiplier) already exists and keeps its
current look.

## What the design asks for, and what already exists

`ironroad-app-spec.md` §Screens:

- "**Workout log.** Reverse-chronological sessions, each with total XP earned.
  Expand for the per-skill breakdown and any multiplier that applied."
  Already shipped as the Journey/Log tab: `Apps/iOS/PhoneAdventureLogScreen.swift`
  and `PhoneAdventureLogViewModel.swift`. Rows are sorted newest first
  (`apply(_:)`), each row carries the XP badge (`PhoneXPBadge`), the per-skill
  tiles (`PhoneAttributionGrid`) and, where the workout paid Energy, the tier
  and its multiplier (`PhoneWorkoutXPContext`, e.g. `FRESH LEGS · 1.10× XP`).
  The detail screen repeats the split. Nothing here changes.
- "Drops are opened, not revealed. A session's drop sits unopened on its row
  until you tap it." Missing: the app has no drop client at all.

Server side is complete (`it-drop-table`): `GET /drops` lists up to
`SessionDropConstants.maximumBundlesListed` (100) workouts that rolled at least
one session drop, newest first, each `pending` (Energy not final; items
withheld), `unopened` or `opened`. `POST /drops/{workoutID}/open` credits the
bag once and answers `duplicate: true` with the same items on a repeat; `409
drops_pending` while Energy is not final; `404 unknown_workout`. Both routes
encode dates as RFC 3339 (`APIJSONCoding`). The drop's `workoutID` is the same
id `/workouts` gives the log row (both are `workout_log.workout_id` / the Health
award id).

## Design

- **Client.** `SkillsAPIClient.drops()` (read key) and `openDrop(workoutID:)`
  (app write key, no body), both through `sendAPI` so RFC 3339 dates decode.
  The file is shared with the Watch and its complication extension; both only
  gain two methods.
- **Projection (pure, SwiftPM-tested).** `Apps/Shared/Orchestration/WorkoutLogDrops.swift`:
  keeps only `unopened` bundles, keyed by workout id; rejects a malformed
  listing (duplicate workout ids, an unopened bundle with no items, a
  non-positive quantity) rather than guessing; validates an open response
  against the requested workout; removes a drop once opened.
- **View model.** `PhoneAdventureLogViewModel` reads `/drops` beside
  `/workouts` in the same refresh, under the same generation and account-scope
  guards. A failed drop read never fails the log and keeps the last known
  drops. `openDrop(workoutID:)` mirrors `removeWorkout`: write key required,
  one open per workout at a time, it retires any in-flight refresh so an older
  listing cannot put the casket back, and a scope change clears everything.
- **Screen.** The row's card surface moves from `PhoneWorkoutRow` to a wrapper
  so the drop control can sit inside the same card as a sibling of the
  navigation link (a button nested inside a link label is unreliable). Rows
  without a drop look exactly as before. The control is a strip in the Energy
  strip's language: the existing casket art (`RoadwardenCasketBase` +
  `RoadwardenCasketLid`), `SESSION DROP` / `Unopened`, and an `OPEN` button in
  the log's `TRY AGAIN` style. It never names the contents. The result is a
  plain sheet listing each item with the bag's existing art
  (`PhoneBagItemArt`), name and quantity, and "Added to your bag." After a
  successful open the root refreshes the bag.

## Tests (each can fail for a real bug)

- `Tests/IronroadAppOrchestrationTests/WorkoutLogDropsTests.swift`: only
  unopened bundles surface, keyed to their workout; pending and opened never
  show; malformed listings throw; a response for another workout or with a
  bad quantity is rejected; `markOpened` removes the drop.
- `AppsTests/Shared/SessionDropClientTests.swift`: `GET /drops` uses the read
  key and decodes the server's RFC 3339 JSON; `POST /drops/<id>/open` uses the
  write key, sends no body and decodes; no write key means no request; 409 and
  404 stay distinguishable.
- `AppsTests/iOS/WorkoutLogDropTests.swift`: a refresh attaches the drop to
  the right row; a failed drop read keeps the log and last drops; opening
  removes the casket and presents the items; a failed open keeps the casket and
  explains why; a listing read before the open cannot restore the casket; a
  scope change clears drops; the rendered row shows the casket strip and never
  the item name; the result sheet renders the items.
- `Tests/iOSUITests/IronroadWorkoutDropTests.swift` (added during the build):
  a real tap on the strip inside its List row opens the drop rather than the
  workout, the strip then leaves the row, and the rest of the row still opens
  the workout. It runs against a DEBUG-only launch, `--ironroad-demo-drop-log`,
  which shows the log with fixed demo data and no server.

## [ASSUMPTION]s

1. Matching happens on the phone by workout id; no server change.
2. A plain result sheet, not the push-reveal casket sequence; `nt-reward-reveal`
   owns the richer reveal later.
3. "Multiplier" is the Energy tier multiplier the rows already show; no other
   multiplier is applied to workouts today.
4. Rows older than the server's 100-bundle listing show no drop.
5. Opened drops show nothing on the row afterwards (the items live in the bag),
   and `pending` bundles show nothing, since the server withholds them until
   Energy is final.
6. The closed Roadwarden casket art stands in as the generic unopened-drop icon;
   no new art.

## Steps

- [x] Plan, draft PR.
- [x] `WorkoutLogDrops` projection: failing tests, then implementation.
- [x] `SkillsAPIClient.drops()` / `openDrop(workoutID:)`: failing tests, then implementation.
- [x] View model drop state, refresh and open flow: failing tests, then implementation.
- [x] Row strip, result sheet, root bag refresh; rendering tests.
- [x] Regenerate the Xcode project; full Swift suite; iOS and Watch builds; iOS unit tests on the assigned simulator; screenshot.
- [x] PR ready for review (claim stays active).
