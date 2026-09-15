# Strength term and dated body mass — S2 work order

**Original date:** 2026-09-07. **Amended:** 2026-09-09 after the S1 repair review.
**Nodes:** `pr-weigh-ins`, `in-strength-term`; claimed on `codex/workout-body-mass`.
**Authority:** [grill decisions](../../product/2026-09-06-grill-session-decisions.md),
decisions 6, 27 and 35; [S1 repair contract](2026-09-08-s1-review-repair.md);
[workout-only product contract](../../product/2026-09-08-workout-only-first-slice.md).
**Dependency:** S1 shared scorer, provenance and causal writer API, integrated at
`8bf05dd` from checkpoint `02f0bd7`. S1 correction receipts and the remainder of
its release gates still belong to S1.

The user authorised parallel subagent implementation of the whole slice. The
S2 builder owns Core, the dated provider/store, migration v25, routes/composition,
calibration and this work order. Root owns QA/CLI, global documentation, roadmap,
PR integration and deployment gates. The phone builder owns W5 manual entry.
The earlier Sonnet/Opus and unavailable skill names are superseded by this
explicit assignment. Source review and runtime evidence remain separate gates.

## Contract

The approved v2 formula is unchanged:

```
e1RM = effectiveLoadKg * (1 + reps / 30)
S = (e1RM / datedBodyMassKg)^0.5
setXP = reps * 250 * I^2.5 * S * historicalModifiers * P
P = 1 + 9 * (levelBefore / 99)^2
```

Use the existing `WorkoutScoring.calculate` path for ingestion and replay. Set
the unreleased `ScoringVersion.v2.strengthExponent` to `0.5`; do not introduce a
second S calculation in the projection or change v1. S applies to lifting only;
warm-ups use their actual effective load. It belongs to base XP before P,
muscle memory and Energy, so Journey and unopened drop calculations retain the
S1 materialised-base contract. Derived awards do not take S.

For a workout at `t`, average **every valid reading** in `(t - 604800, t]`.
If none are in that interval, use the latest reading at or before `t`, however
old. Only if no earlier reading exists use the configured mass. A future reading
is never current before its `measuredAt`, even when accepted within the route's
five-minute clock allowance. Latest ties sort by `(measuredAt, readingID)`
descending; mean accumulation uses a fixed ordering independent of arrival.

The same dated value resolves raw Hevy bodyweight load and S. The v34 ingestion
mass/effective-load fields are audit provenance, not a v2 cache. New v1 provenance
retains its historical effective load; frozen legacy rows follow S1's refusal
and preservation rules. Strength standards use the same provider on the date of
the lift. A measured reading can be stale for badge verification without ceasing
to be the last-known scoring fallback.

**A reading can affect the entire causal suffix.** A day-10 reading may still
price a day-30 workout through last-known fallback, and changed bodyweight bests
and P can affect later workouts even after a newer reading arrives. Replay from
`measuredAt` with full earlier context. The original “at most a week” promise was
incorrect and must not be implemented or repeated.

Mass copy is neutral. Reject values outside finite inclusive 40–250 kg; never
clamp them. That range is the original named assumption, not a new calibration.
Assisted bodyweight can have S below one: at 80 kg, 10 reps at an effective
40 kg gives `sqrt(2/3) = 0.8164965809`; unassisted 80 kg gives
`sqrt(4/3) = 1.1547005384`. There is no special bodyweight rule.

## Transaction and storage

S2 owns additive **`v25-body-mass`**. S1 owns v23/v24/v34; W1 owns v33; W6 owns
v35; final-level notifications own v36 and accounts start at v37. Rehearse the path where v33 is already applied and
the newly registered earlier identifiers must run, on both Mac and Linux.

`body_mass_reading` is scoped by user, with a unique `(user_id, reading_id)`,
kilograms, measured/received timestamps, source and the original projection run
ID. The index is `(user_id, measured_at DESC, reading_id DESC)`. The run ID may
be null only inside the insertion transaction, before replay creates its audit;
no successful operation commits a reading without its original run ID. Use
portable CREATE TABLE constraints; validate finite/range/date values in Swift
at the route and writer boundaries.

`SQLiteBodyMassStore.record` owns a single writer transaction:

1. Validate the request and received time; detect the scoped existing ID.
2. Same ID and same kilograms/date/source returns the original run ID with
   current state, `duplicate: true`, `replayed: false`, without any mutation.
   A changed body returns conflict without a replay.
3. Capture effective Stats totals **before inserting the reading**.
4. Insert, then call S1's transaction-local
   `performReplay(anchor: measuredAt, reason: .weighIn, now: receivedAt, in: db,
   for: user, bodyMassResolver: datedResolver, beforeTotals: capturedTotals,
   causeKey: "body-mass:<source>:<readingID>")`.
5. Store that audit's run ID, build the state and commit together. Any failure
   rolls back the reading, audit, materialisations and correction notification.

`ProjectionBodyMassResolver` is synchronous and receives the active GRDB
`Database`. It must never call an async provider or re-enter the database actor.
The public async provider wraps this same reader for ingestion and standards.
All causal writers receive the same resolver. A missing configured value and
no prior reading fail the required v2 input explicitly; do not fabricate mass.

Every new reading creates an audit even when no workout follows. `replayed`
means the run visited a suffix entry, not that a displayed level changed.
Cancelled transactions must not late-write. S1 owns signed correction receipts;
terminal v1 receipts remain immutable.

## Stable wire contract

All dates use the existing ISO8601 API codec. Body size limit: 2 KiB. POST accepts
exactly these four keys, rejecting unknown/duplicate keys and malformed dates:

```
POST /body-mass     Authorization: <raw APP_WRITE_API_KEY>
{"readingID":"mass-<lowercase UUID>","kilograms":82.4,
 "measuredAt":"2026-09-09T07:10:00Z","source":"manual"}
```

`BodyMassSource` is Codable: `manual`, `healthkit`. The backend accepts both;
HealthKit import is deferred. The timestamp must be finite and no later than
server time plus 300 seconds. The reading ID follows the exact lowercase UUID
grammar with the `mass-` prefix, without whitespace/control characters.

`BodyMassReceiptPayload` has `schemaVersion: 1`, the original submitted
`readingID`, `kilograms`, `measuredAt`, `source`, plus `duplicate`, `replayed`,
`projectionRunID: Int64`, and `state: BodyMassStatePayload`.

```
GET /body-mass      Authorization: <raw READ_API_KEY>
```

`BodyMassStatePayload` has `schemaVersion: 1`, `asOf` (this request's server
time), `averageKilograms`, `latest` (nullable), `windowDays: 7`, and `source`
(`measured` or `configured`). `latest` contains `readingID`, `kilograms`,
`measuredAt`, and the reading source. It is the latest raw eligible reading,
not an invented measurement of the mean. Preserve its date in the UI.

Errors: 400 `body_mass_invalid` with a stable validation `reason`; 409
`body_mass_conflict`; 413 `payload_too_large`; 401 `unauthorized`; 503 for an
unconfigured key/store or failed operation. No mass values or credentials in
error/log messages. Guard order matches the existing derived-award route.

The QA command and W5 phone client use this exact payload and retain the same
reading ID across retries. Root owns `ironroad-qa weigh-in`; W5 owns a usable
manual entry flow and saved-state feedback. The earlier HealthKit-only Task 6
does not satisfy W5.

## Calibration: calculate before promising

The formula takes precedence over rounded examples. The real shared scorer for
three sets of 8 at 32 kg, body mass 80 kg, fresh rolling best and level 1 gives
`I = 1 / (1 + 8/30)`, `S = sqrt((32*(1+8/30))/80)`, and
**2367.3102604681 XP, level 14**. The old 16–18 example incorrectly fixed I at
one. At the same reps/intensity, e1RM ratios 2 and 1/3 differ by
`sqrt(6) = 2.4494897428`, not 2.6. Do not change constants to match either prose
number.

Run an early actual `Projection.replay` probe. Pin the original 5 sets,
intensity 0.84, neutral Energy and 1.4 hits/week generalist or 3 specialist.
**Fixture interpretation:** starting **e1RM** of 0.4× body mass, rising
geometrically to 1.5× by two years, then flat; constant body mass 80 kg.
This trajectory is a disclosed model assumption. It differs from S1's historical
100 kg best and 1% weekly fixture, whose absolute load did not matter before S.
Record actual 80/90/95/99 dates and compare the original targets (1.1±0.15,
2.5±0.3, 3.6, 5.0±0.5 years; specialist 2.3±0.3) as historical estimates.
The [September 9 owner decision](../../operations/2026-09-09-xp-calibration-deferred.md)
retains the current formula and defers pacing calibration, so the mismatch no
longer blocks this slice. Keep both real-fold tests running as exact regression
checks for the retained formula. Do not retune scale/coefficient/reps, widen the
old target tolerances or suppress execution to claim calibration.

## Mini tasks

### 1. Pure contract and early formula probe

- [x] Amend this work order with the reviewed causal, wire and ownership rules.
- [x] Runtime RED using the existing shared v2 scorer, not a missing-type build
  error: exact first-session XP, relative strength, assisted/unassisted load,
  actual warm-up load, required mass and unchanged v1.
- [x] Core reading types, exact ID/range/date validation, stable averaging and
  payload round trips; boundary, future, tie and shuffled-order cases.
- [x] Enable the approved exponent in v2 and record RED→GREEN counts.
- [x] Run the actual long-horizon probe and archive achieved milestones before
  claiming calibration. Report any target conflict to root.

### 2. Dated provider and atomic reading store

- [x] v25 migration and ledger expectations; fresh and already-v33 upgrade on Mac.
- [x] Scoped deterministic dated reader: seven-day mean, indefinite fallback,
  configured only when no prior reading; same-date tie and second-user tests.
- [x] Atomic record/replay/run-ID response; same-body retry, changed-body 409,
  concurrent duplicate, failure rollback and writer cancellation proof.
- [x] Full causal suffix: a reading changes a day-30 fallback, later bests/P,
  and arrival order converges; no old v1 receipt mutation.
- [ ] New after-history/future reading audits without being treated as current.

### 3. Production composition and routes

- [x] One dated reader for ingestion, all replay writers and standards.
- [x] Real bodyweight ingestion/replay agrees on effective load and S; standards
  read the dated mean rather than current raw/configured mass.
- [x] Strict POST and authenticated GET; composed SQLite tests for wire,
  duplicates/conflict, finite timestamp, size, source and configuration failures.
- [x] Deliver stable public initialisers to W5 and root's QA command.

### 4. Review and integration

- [ ] Focused and full Swift suite; migration portability and Linux runtime.
- [ ] Independent source review; resolve material findings with regressions.
- [ ] Root integrates global docs, QA/CLI, roadmap evidence and PR; re-run
  integration gates. No production reset or deployment implied by this card.

## HANDOFF NOTES

2026-09-09: meaningful shared-scorer RED ran six tests / one suite with eight
issues (`/tmp/ironroad-s2-strength-red.log`): without S, the actual first session
gave 3325.783802349246 XP and level 17; required mass, strength ratios and warm-up
load also failed. With the approved exponent, the combined Core/probe run
executed 21 tests / four suites, with exactly one issue
(`/tmp/ironroad-s2-core-calibration-probe.log`). Strength, body-mass and registry
suites passed. The actual generalist reached 80/90/95/99 at
**1.4246575342 / 2.5342465753 / 3.4794520548 / 4.5616438356 years**;
specialist 99 was **2.4100456621 years**. Generalist 80 misses the old
1.1±0.15-year target. This was reported to root as an explicit calibration claim
gap at that checkpoint; no constants or tolerances were changed. The later
[owner decision](../../operations/2026-09-09-xp-calibration-deferred.md) retains the
formula and defers pacing calibration without rewriting this failed-run evidence.

The schema-2 S1 receipt checkpoint is integrated at `cfd23ad`. A full package
run executed 1937 tests / 222 suites and exposed 32 issues, classified in
`/tmp/ironroad-s2-full-compatibility-issues.log`: S2 missing-mass/expected-strength
fixtures, S1 schema-2/derived compatibility issues assigned to S1, the calibration
gap above, and the empty-suffix case below. The old P-only calibration is now
explicitly historical, under a private no-S version ID; its original targets and
fixture remain intact. The actual S2 level-80 assertion failed visibly in that
run; the later decision replaces obsolete pacing gates with current-formula
regression assertions, keeping the actual fold and its disclosed fixture.

After S2 fixture corrections, the bounded gate passed **112 tests / 18 suites**
(`/tmp/ironroad-s2-bounded-green.log`). It covers strict route/auth/size errors,
the actual composed reading mean → webhook → Stats/schema-2 receipt path for
weighted and bodyweight work, dated standards, durable restart, duplicate/run-ID,
changed replay rollback, cancellation inside the writer, deterministic averaging,
full causal suffix and order convergence, and Mac migration upgrade/portability.
The original endpoint runtime RED had 404s before the routes existed. Early
causal-fixture failures were corrected as fixture assumptions: synthetic users
need notification preferences, and purely unassisted bodyweight cancels mass in
S. The final causal fixture includes fixed-load sets and a 50 kg corrected
reading to cross a level/P boundary; this changes no calibration input or rule.

**Still failing upstream:** a reading after all workouts must not adapt unknown
legacy history. `afterHistoryReadingDoesNotAdaptUnchangedLegacyRows` reproduced
`missingHistoricalAdaptation` with a zero-workout suffix
(`/tmp/ironroad-s2-no-suffix-red.log`, six tests / three suites, one issue).
Noether owns the shared `performReplay` zero-suffix audit fix. That one test is
explicitly excluded from the bounded green gate; it is not waived for release.
S1 correction notification integration and full Mac/Linux gates remain owed.
S2 uses isolated scratch `/tmp/ironroad-s2-body-mass-build` with one build job.
HealthKit remains deferred; manual W5 plus W8 live evidence still gate the slice.

## Rejected designs

- At-most-week replay: contradicted by persistent last-known fallback and
  downstream best/P causality.
- A current body-mass snapshot on `workout_log`: stale after backdated readings.
  v34 audit provenance is retained for a different, historical purpose.
- A second S implementation inside the projection or `LiftingXP.calculate`:
  ingestion and replay already share the versioned scorer.
- Separate reading and async replay transactions: could acknowledge an input
  without its correction, or capture the wrong before totals.
- Raw measurements instead of the seven-day mean, clamping rejected readings,
  or silently retuning the scoring formula to match rounded examples.
