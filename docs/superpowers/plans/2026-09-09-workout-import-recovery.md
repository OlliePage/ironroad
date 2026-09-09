# [Size M] Durable workout discovery and recovery — W6

**Date:** 2026-09-09. **State:** backend checkpoint passes macOS; client and
integrated scoring/release gates remain open. Not deployed.
**Contract:** [workout slice](../../product/2026-09-08-workout-only-first-slice.md).
**Nodes:** `in-backfill`, `in-missed-workout-recovery`.
**Architecture:** discover source IDs, persist them, and submit them through the
existing ingest claim/processor. S1 owns chronological scoring and edit/delete
corrections. This service neither calculates XP nor implements another replay.

Discovery can be built against the existing `WorkoutProcessor.process(workoutID:)`
interface while S1 completes. Its integrated late-delivery acceptance still
requires reviewed S1. W7 explicitly depends on `in-projection`; this refines the
older W6 build-order edge without weakening the release requirement.

## Source, persistence and composition

- Read the existing `HevyClient.workouts(page:pageSize:)`. The
  [official API](https://api.hevyapp.com/docs/) caps a workout page at ten; it does
  not specify workout-list ordering. Compare actual end dates, never assume the
  first item is newest. Decode this endpoint strictly: required page, page count
  and workout array; malformed input cannot become an empty successful page.
- `WorkoutImportConstants` names the five-minute cadence, fourteen-day bootstrap
  lookback, page size ten, twenty pages per pass and at most four source jobs in
  flight. Queue handoff checks current owned ingest counts and uses SQL LIMIT;
  a long source list cannot launch an unbounded set of detached scoring tasks.
  Tests inject smaller caps and a clock; no real delays or Hevy account are needed.
- Migration **v35-workout-import-recovery** adds connection/scan state and a
  discovered-ID queue, both scoped by `UserID`. S1 owns v34, S2 retains v25, and
  final-level notifications own v36 and the unstarted F1 reservation is v37+.
  No applied migration is rewritten.
- The connection boundary is written once when the configured import service
  first starts for that user. Restart, app-key repair and another source scan do
  not change it. Existing deployments establish the boundary at their first
  import-enabled boot; no earlier connection time is inferred.
- Bootstrap selects one maximum `(endedAt, workoutID)` in the inclusive window
  `[connectedAt - 14 days, connectedAt]`, after **two matching completed observed
  scans**, followed by a fresh canonical candidate read. A rolling digest includes
  each page's pagination and sorted ID/end-date facts. Candidate, digest and
  next-page progress survive restart. Two matching empty scans complete without
  a selection. Selection, durable enqueue and completion are one transaction.
  This is the newest candidate from stable observed scans; the upstream API
  does not offer an atomic snapshot under arbitrary concurrent source mutation.
- Workouts ending at or after the connection boundary are ongoing discoveries.
  Newly created, deliberately backdated workouts before that boundary remain
  outside this import policy after bootstrap; editing an already scored workout
  uses S1's separate correction path.
- Every accepted page commits eligible IDs and candidate/page progress together.
  Source decoding, validation, cancellation or transaction failure leaves that
  page retryable. Queued identity is `(userID, workoutID)`; no XP is written here.
- A pass resumes its persisted deep page, with a bounded page count. When resuming
  below page one it also checks page one for new arrivals if the budget can still
  advance the deep cursor; a one-page budget cannot starve that cursor. A shrinking source
  page count restarts the scan safely. A completed scan restarts at page one on
  the next tick. There is no advancing timestamp watermark: shifted pages and
  delayed source visibility remain discoverable on a subsequent complete scan.
- Bootstrap candidates retained over a multi-pass scan are revalidated before
  committing selection, including disappearance and changed end date. An invalid
  candidate restarts bootstrap selection without marking it complete.
- The queue drains by end time then ID through
  `WebhookIngestService.submitDiscoveredWorkout(workoutID:)`. This factors the
  existing ledger claim/runner boundary and never steals a live in-flight row.
  Accepted/duplicate submission marks handoff, while retaining the queue row so
  later scans do not schedule it again. A crash before that mark retries the same
  ID; a submitted row whose ingest entry is missing is recoverable. The ordinary ingest startup recovery and
  failed-workout retry service retain ownership after the ledger accepts it.
- `WorkoutImportService` coalesces manual/periodic passes, starts at boot, and
  cancels owned reads on shutdown. Cancellation must not become a source error or
  commit a late page. Source/network failures retain queue and scan progress.
- `ServerComposition` accepts optional source-list and candidate-read closures.
  Production supplies the existing Hevy client; QA supplies `FixtureStash` only.
  The configured import interval is positive by default; zero disables it. The
  authenticated sync route truthfully reports an unconfigured/disabled service.
  `IRONROAD_IMPORT_INTERVAL_SECONDS` defaults to 300 in production; valid values
  are zero or 30–86,400. QA defaults to zero for deterministic fixture staging,
  retains the manual trigger, and may opt into the same periodic service.

## Read contract and QA

`GET /sync` uses the existing read credential and current-user resolver. A
schema-version-1 `WorkoutSyncPayload` contains configuration, immutable
connection date, bootstrap completion/selected ID, last source contact, last
completed source scan, last successful ingest, pending/failed counts, remaining
source-page work and a bounded public error code with shared generic message text. Counts include live
webhook ingest as well as source-discovered work, without counting one ID twice.
Source contact, a complete source scan and successful scoring are separate facts.
Raw upstream bodies, credentials and private exception descriptions are not copy.

The phone's W3 read timestamp remains a server-read timestamp. A small subsequent
W6 client integration displays `/sync`'s upstream facts and joins its existing
refresh loop; it creates neither another timer nor another credential store.

QA gains a fixture-backed source-list closure and an isolated `/dev/sync` trigger
that awaits one coalesced pass. It uses the existing webhook secret, exists only
in the QA executable and never constructs a Hevy client. Production absence is
an executed route test. W7 stashes real fixtures, withholds the webhook, triggers
source recovery and proves exactly one award, canonical outcome and current Stats.

## State and write acceptance matrix

Every checked row must cite actual passing tests in the handoff.

| Done | Trigger / live state | Required outcome | Write identity / failure proof |
|---|---|---|---|
| [x] | Strict source page missing fields, malformed items or inconsistent page metadata | Failure before any cursor/candidate/queue change | Hevy decoder + service/store regression |
| [x] | First connection, then restart or key repair | One unchanged connection boundary | User primary key, insert-if-absent |
| [x] | Unordered pages contain several recent old workouts | Only newest eligible pre-connection ID bootstraps | Two matching completed scan digests and fresh canonical candidate |
| [x] | No recent workout / exact fourteen-day boundary / future workout | Empty bootstrap or exact eligible selection; future waits | Fixed injected connection/clock boundary tests |
| [x] | Bootstrap candidate disappears or changes while scanning; source offsets move | Revalidate/reselect, no false completion | Canonical candidate checks and mixed-scan digest regression |
| [x] | Bootstrap queue write fails or process restarts before completion | Candidate/page retained; no second selection or lost enqueue | Injected transaction rollback and reopened database |
| [x] | New post-connection workout, webhook withheld | Durable discovery reaches ordinary processor | One `(user, ID)` queue row and existing ingest claim |
| [x] | Webhook races catch-up / retry after accepted response is lost | One original award and event | Real composed router/store/runner, duplicate receipt |
| [x] | Old live in-flight ingest row appears in catch-up | Discovery never steals it | Controlled long-running processor/clock |
| [x] | Queue submit fails / process dies before queue retirement | Pending ID retries; accepted ingest is recovered normally | Reopen and duplicate submission regression |
| [x] | Bounded page cap, source error, restart | Deep scan resumes without skipping unqueued work | Cursor and queue transaction, no zero-test filters |
| [x] | New page-one arrival during deep scan / offset shift / shrinking page count | New arrival visible promptly; repeated complete scan recovers shifted item | Mutable paged-source fixture |
| [x] | Concurrent manual/periodic passes or cancellation | One pass; no late write or false success/error | Held fetch and shutdown regression |
| [x] | Second user and foreign queue/ingest rows | No cross-user candidate, count, receipt or status | SQLite and authenticated-route scoping tests |
| [x] | Source check succeeds but scoring fails | Distinct source time, processing failure and last success | `/sync` payload from actual stores |
| [x] | Unconfigured / unauthorized status read | Truthful disabled state or existing API error shape; this route has no query inputs | Route/auth matrix |
| [x] | New older workout arrives after a newer award | Chronological Stats agree with replay | Integrated S1+W6 real fixture, release prerequisite |
| [x] | Edited/deleted scored source workout | S1 correction path applies once; discovery gives no new award | Integrated S1 revision/deduplication proof |
| [x] | QA source scan and manual trigger | Fixture only; production route absent | Composed QA/production tests |
| [x] | Phone reads sync during offline/error/recovery | Upstream and server-read status remain distinct | W3 refresh integration + rendered test |

## Mini tasks

- [x] Strict workouts response decoder: meaningful malformed-page red/green.
  `/tmp/ironroad-w6-hevy-decoder-red.log`: eight tests executed, seventeen failed
  assertions. `/tmp/ironroad-w6-hevy-decoder-green.log`: all seventy HevyKit tests
  across twelve suites passed. Root source review confirmed only workouts uses
  the strict decoder; valid empty shrunken pages retain their explicit metadata.
- [x] Core sync payload and server discovery contracts; additive v35 state/queue.
- [x] Atomic page/bootstrap/queue store tests, including restart and user scoping.
- [x] Common discovered-ID ingest boundary and coalesced source service tests.
- [x] Production/QA configuration, router, fixture-list and trigger wiring.
- [x] Client sync read integrated into the existing W3 refresh and status surface.
- [x] Merge reviewed S1, verify delayed chronology, duplicate and correction paths.
- [x] **RUNBOOK DELTA:** connection boundary, one bootstrap, ongoing scan/retry,
  disabled mode, `/sync` semantics, source failures, QA commands and migration IDs
  in production/QA runbooks; repeat the delta in the PR completion description.
- [ ] Required full macOS/Linux tests, production image, Apple compile/runtime,
  generated project and independent review; release nodes only with evidence.

Focused gates use `./scripts/test.sh --jobs 1 --filter <actual suite type>`;
counts must be nonzero and new behavioral guards must have failed first. Final
gates follow the programme, once per final affected integrated source. Migrations
must run against fresh, legacy-v22 and already-v33 databases on Linux as well as
macOS. Hosted GitHub Actions remains off.

## HANDOFF NOTES

- Worktree `/Users/ollie/Developer/fitscape-workout-import-recovery`, branch
  `codex/workout-import-recovery`; root owns integration and publication.
- Claims `61727af` / `c219c80` published; S1 owns v34 and W6 owns v35.
- Reviewed source uses `/v1/workouts` with `page`/`pageSize` and `page_count`.
  The generic Hevy page decoder previously swallowed array errors; the endpoint
  now needs an explicit strict decoder before a scan can complete bootstrap.
- Persistence regressions are real SQLite tests: `SQLiteWorkoutImportStoreTests`
  covers reopen, unchanged connection boundary, inclusive/excluded dates, two
  empty scans, candidate compare-and-swap, page/bootstrap rollback, bounded and
  orphaned handoff, source/scoring status, cancellation and user isolation.
  `WorkoutImportMigrationTests` upgrades actual v22 and v33 databases without
  inferring a connection date or changing existing awards/claims. The scoped
  ingest tests reject another user's globally colliding workout ID.
- Meaningful RED logs: `/tmp/ironroad-w6-ledger-scope-red.log` (20 tests,
  17 issues), `/tmp/ironroad-w6-handoff-status-red.log` (18 tests, eight issues)
  and `/tmp/ironroad-w6-service-first-red.log` (12 tests, three issues in the
  one-page-budget progress guard). The first two repairs prevent cross-user
  recovery and a permanently stale handoff error after an accepted submission's
  acknowledgement is lost. The last reserves capacity for the durable cursor.
- `/tmp/ironroad-w6-persistence-final-green.log`: 44 tests/five suites pass.
  `/tmp/ironroad-w6-integration-green.log`: 202 tests/25 suites pass, including
  configuration validation, disabled/read authentication, shared ingest,
  fixture-only QA and production `/dev/sync` absence.
- `/tmp/ironroad-w6-full-macos.log`: the full package gate passes 1,890
  tests/212 suites. A subsequent test-only extension adds a disappeared
  canonical candidate and a first-award webhook/discovery race;
  `/tmp/ironroad-w6-final-race-candidate-green.log` passes all 15 selected
  tests/two suites, including both parameter cases. The composed QA test
  `withheldWebhook(racingWebhook:)` proves one award, one canonical outcome,
  positive workout XP and exactly matching current Stats with or without the
  webhook, then repeats delivery without another award.
- `WorkoutImportServiceTests` additionally executes source-outage queue drain,
  shutdown while an uncancellable read is held, coalesced callers with a
  cancelled waiter, changed/disappeared bootstrap candidates, shrinking pages,
  new head arrivals during a deep scan, restart between bounded passes, source
  job limits and a live ingest claim older than five minutes that cannot be
  stolen. No zero-test filter is used as evidence.
- `/tmp/ironroad-w6-offset-shift-green.log`: all fourteen service tests pass,
  including two `sourceOffsetShift(bootstrapping:)` cases added after the full
  package gate. A workout moves from an unread page onto an already-read page:
  ongoing import finds it on the next complete scan; bootstrap rejects the
  mixed scan and waits for two matching complete scans before selecting it.
- Phone status integration is in `codex/workout-mini-app`, extending its
  existing refresh coordinator. S1 chronological and revision composition,
  Linux/migration, production image and integrated Apple gates remain required;
  neither these tests nor the checked backend cells claim deployment.
- Integrated W7 now proves the checked late/revision/phone rows: `278fdc0` adds
  real captured late-discovery equivalence under dated mass; full macOS/Linux
  each execute 2,048/235 with only the separate level-80 calibration failure.
  The signed phone suite includes source offline/recovery states, and actual
  configured import/delete returns Stats 15 → 151 → 15 with stable receipt IDs.
  See W7 for exact artifacts. The full-release checkbox remains open for the
  calibration decision and newly requested notification channel qualification.
