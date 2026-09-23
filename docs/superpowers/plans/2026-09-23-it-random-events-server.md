# it-random-events-server: lifting visitors in the Hevy score commit

**Node:** `it-random-events-server` (size M). **Branch:** `claude/it-random-events-server`.
**Design:** [random events](../../product/2026-09-14-random-events.md), sections
*How an event runs*, *The ladders*, *Rewards*, *Relation to existing rules* and
*Implementation road*. Built on the design's defaults, which `RandomEventRules`
already carries; no number is changed or inlined.

## Goal

After a scored Hevy workout the server may be visited by the Quarryman or the
Ironbelly, the two visitors it can judge itself. The visit is drawn, judged and
paid inside the workout's own score transaction, exactly beside the clue-scroll
judge, and an arrival notification is queued through the existing push outbox.
`GET /events` reports a live lifting visitor. Everything sits behind a new
server flag, `LIFTING_VISITORS_ENABLED`, which defaults to off, because the
phone still shows only the Roadwarden and one visit may be live at a time: a
lifting visitor switched on today would be invisible and would also block the
Roadwarden. The flag stays off until `it-random-events-ui` ships.

## What already exists (surveyed, verified)

- `Sources/IronroadCore/RandomEvents.swift`: the six visitors, ladders, the
  generator (`RandomEventGenerator.arrives` / `generate`), the lifting judge
  (`RandomEventSession.from(workout:)`, `RandomEventJudge`).
- `Sources/IronroadPersistence/SQLiteRandomEventStore.swift` (migration v39):
  `random_event`, `random_event_capability`, `random_event_reward`; the
  Roadwarden draw inside the derived-award commit; `GET /events`,
  `POST /events/capability`, `POST /events/:id/complete`.
- The clue-scroll judge and issue step inside `SQLiteWorkoutScoreStore.commitScore`.
- The push outbox: each notification kind owns an event table and a delivery
  table, and `SQLiteProgressionNotificationOutbox` chains them for the worker.

## Design lines implemented

1. **Arrival.** After each scored Hevy workout, one draw from the stream
   `event:<workoutID>` with the user's seed; no visitor while another is live
   (`maximumLiveEvents` 1) or within `minimumDaysBetweenArrivals` (5) of the
   last arrival of *any* visitor, Roadwarden included. The arrival instant is
   the commit's server time, as the Roadwarden's is the award's receipt time.
2. **Theme.** Only the `serverTrace` path is offered, so only the Quarryman and
   the Ironbelly can be drawn. Levels are current levels after the workout;
   trained skills, and whether a held Core effort was seen, come from scored
   sets in the last `historyDays` (90); body mass is the dated resolver's
   value at the arrival instant; owned cosmetics come from the bag (worn
   copies included).
3. **Judging.** Every live lifting visitor is judged against the workout's
   set trace *before* the draw, so a visitor never completes on the workout
   that summoned it. A workout counts only when it started at or after the
   arrival and ended before the departure; a late-delivered workout from
   inside the window still counts, as a late Roadwarden proof does.
4. **Reward.** On completion the lamp and, when offered and still unowned, the
   cosmetic go into the bag, with one `random_event_reward` row each naming
   the completing workout. The row is marked completed in the same
   transaction.
5. **Push.** A lifting arrival writes one immutable arrival notice and, when
   pushes are enabled and the player's *Bonus events* preference is on, one
   delivery per enabled device, through the existing outbox worker.
6. **World state never replays** (decision 4). Arrival, judging and grants run
   only in the first score commit, which a retried ingest never reaches
   (`claimAward` throws first). Hevy edits and deletions go through
   `replaceWorkout` and replay, which never touch visitors.

## [ASSUMPTION]s

- **Rewards through `random_event_reward` and the bag, not `session_drop`.**
  The design says the lamp is granted "through the completing session's drop
  bundle". The Roadwarden code already chose a dedicated ledger because a
  `session_drop` row for that workout may already exist and be opened, and its
  `(user, workout, item)` key cannot hold a second opening state. Lifting
  visitors use the same ledger and grant straight into the bag, so both paths
  pay identically and ordinary loot is never disturbed.
- **Lifting visitors arrive only after a Hevy workout.** The derived-award draw
  stays the Roadwarden's own, unchanged. Widening it is a one-line context
  change once `it-random-events-health` unifies the two draws; doing it now
  would change the Roadwarden's odds whenever both flags are on.
- **A new notification category, `IRONROAD_VISITOR_ARRIVAL_V1`, with action
  `VIEW_VISITOR`.** No existing category describes an arrival. The push's
  title is the visitor's name and its body the arrival line (both already
  scanned at the strict tier); the action title is "View visitor". The phone
  and Watch receive only the minimum compile-level handling: the phone routes
  the stored action to the Quests panel and the Watch to its results list.
  Registering the category's button, and opening the arrival cutscene from
  the tap, belong to `it-random-events-ui`.
- **The arrival push obeys the *Bonus events* preference**, the reserved
  switch in Settings that no push used yet, and is cancelled if that switch is
  turned off before delivery (the decay digest's precedent).
- **Turning the flag off freezes lifting visitors.** No draw, no judging; a
  visitor already live stays live until it departs and still counts towards
  "one at a time".
- **Arrival requires a workout from the last `historyDays`,** the Roadwarden's
  own guard, so an imported old workout cannot summon a visitor.

## Files

| File | Change |
|---|---|
| `Sources/IronroadServer/ServerConfiguration.swift` | `LIFTING_VISITORS_ENABLED`, parsed like `DECAY_DIGEST_ENABLED` |
| `Sources/ironroad-server/Entrypoint.swift`, `Sources/IronroadQA/QAServerConfiguration.swift`, `Sources/ironroad-qa-server/Entrypoint.swift` | pass the flag |
| `Sources/IronroadPersistence/SQLiteStoreSet.swift` | thread flag and rules to the score store and event store |
| `Sources/IronroadPersistence/SQLiteStores.swift` | two stored properties, two init parameters, one call beside the clue-scroll judge |
| `Sources/IronroadPersistence/SQLiteRandomEventStore.swift` | lifting judge and draw, arrival notice and deliveries, v49 tables, `GET /events` visibility, per-visitor cosmetic ownership |
| `Sources/IronroadPersistence/SQLiteNotificationOutbox.swift`, `SQLiteProgressionNotificationOutbox.swift` | the `visitorArrival` kind in the worker's chain |
| `Sources/IronroadPersistence/Database.swift` | register `v49-visitor-arrival-push` |
| `Sources/IronroadCore/WorkoutOutcomePresentation.swift`, `RandomEventPayloads.swift`, `DisplayCopyRegistry.swift` | category, action, arrival copy |
| `Apps/iOS/PhoneOutcomeBanner.swift`, `Apps/iOS/PhoneRootScreen.swift`, `Apps/watchOS/IronroadWatchApp.swift` | compile-level handling of the new cases |
| `README.md` | the flag's row |

## Tests (each can fail for a real bug)

- `SQLiteLiftingVisitorTests` (new, persistence):
  - flag off with certain-arrival rules leaves every table identical to a
    store built without visitor parameters, and the visitor tables empty;
  - a scored workout summons a lifting visitor; one-live and five-day gates;
    the Roadwarden's live visit blocks a lifting arrival;
  - the Quarryman and the Ironbelly complete from the set trace, pay lamp and
    cosmetic into the bag once, never on the summoning workout, never from a
    workout outside the window, never a second cosmetic;
  - `GET /events` shows the live lifting visitor with the flag on, not with it
    off, and reports its own cosmetic's ownership;
  - production path through `ScoringWorkoutProcessor`: Hevy edits of the
    completing and summoning workouts neither re-roll nor re-judge nor
    re-grant, and an edit that would now satisfy a live visitor does not
    complete it;
  - arrival push: one delivery per enabled device, claimable by the outbox
    with the visitor category; none with pushes or *Bonus events* off; a later
    opt-out cancels it.
- `ServerConfigurationTests`: flag default, accepted values, refusal.
- `MigrationLedgerTests`: the v49 identifier.
- `APNsPushProviderTests`: the new category keeps the plain wire.
- Core presentation validation for the new category.

## Steps

- [x] Claim the node and open the draft PR with this plan (#148).
- [x] Configuration flag and its tests.
- [x] Core category, action and arrival copy, with tests; the three app switches.
- [x] v49 migration and ledger test.
- [x] Flag-off identity test, then store/score-store wiring.
- [x] Arrival draw with tests.
- [x] Lifting judge and grant with tests.
- [x] `GET /events` visibility and cosmetic ownership with tests.
- [x] Arrival notice, deliveries and outbox kind with tests.
- [x] Replay test on the production path.
- [x] README row; targeted suites; full Swift suite; iOS and Watch builds.
- [x] Mark the PR ready; claim stays active for review.

## Outcome (2026-09-23)

Built as planned. `OutcomeSourceMigrationTests` migrated to head and compared
every table, so the new v49 tables failed it; this branch pinned it to v42,
and `it-lamps` made the same fix on master first, so the merge takes master's
copy. Master's v45 and v48 register before v49.
The flag-off identity tests normalise three things that differ between two
identical runs of master itself: `kinetics_policy.enabled_at` (the migration's
wall clock), `recovery_energy_xp_outcome.challenge` (a random identifier) and
the key order of `projection_run.levels_changed_json`.
