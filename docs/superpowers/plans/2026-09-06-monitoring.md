# Monitoring — Implementation Plan

> **For agentic workers:** one implementer builds this on the current branch, proved by
> `./scripts/test.sh` inside the running Swift 6.2.4 container. A second, independent reviewer
> reads the result adversarially before it is committed. Steps use checkbox syntax; tick them in
> the commit that completes them. Nothing here touches `Apps/`.

**Date:** 2026-09-06
**Roadmap node:** `pl-monitoring` (claimed on `claude/fight-screen-xcode-gates-b45tnt`).
**Policy:** `docs/operations/production-runbook.md` §9 *Monitoring and alert policy* and
*Capacity thresholds* (warn at 70 % filesystem use, act at 85 %). The node's summary: "No alert is
wired: a silent Hevy failure would still go a fortnight unnoticed, which is the one failure the
spec forbids." Depends on `pl-fly` (live).
**Architect:** this document is the design. Decisions Ollie may want to overturn are marked
**Assumption** and must be repeated in the commit message.

## Goal

One authenticated report, `GET /health/report`, that evaluates every signal the runbook tells the
operator to check by hand, against named thresholds, and answers `503` when any signal is
critical — so the external monitor the runbook already prescribes for `/health` can page on the
real failures, a silent Hevy feed first among them. The bare `/health` stays as it is for Fly's
own check. No paging service is built: the report is what a monitor pages on.

## Decisions

1. **Signals and thresholds.** `MonitoringThresholds` (named, `.default`, `validate()`), each
   signal reporting `ok`, `warn` or `critical` with its measured value:

   | Signal | Measured from | warn | critical |
   |---|---|---:|---:|
   | `webhookSilence` | now − `MAX(ingest.since)` for this user restricted to `state = 'completed'` (fixer pass H1: `since` is rewritten by every state transition, including the retry sweep's own reclaim, so an unrestricted `MAX` lets one permanently failing workout pin this at "seconds ago" forever), in days; `null` and `ok` when no workout has ever completed | **5** days | **10** days |
   | `failedIngests` | count of `ingest.state = 'failed'` | **1** | **5** |
   | `staleInFlight` | count of `ingest.state = 'inFlight'` older than `staleInFlightSeconds` (**3,600**) | **1** | **5** |
   | `overdueEnergy` | count of `recovery_energy_xp_outcome.status = 'pending'` with `deadline_at <= now − overdueGraceSeconds` (**3,600**: the sweep should have finalised them; fixer pass L7 made the comparison inclusive, matching every other window filter here) | **1** | **10** |
   | `reconciliationStale` | now − `reconciliation_cursor.last_pass_at` in hours, when the service is configured (interval > 0 **and** the service is actually built — fixer pass M3); falls back to the process's own start time when no pass has ever completed, so a reconciliation subsystem that has never once succeeded does not read `ok` forever; `ok` with `null` when not configured | **2 ×** the configured interval | **4 ×** |
   | `unscoredWorkouts` | count of `workout_revision.kind = 'unscored'` rows still unscored right now — no matching `xp_award` (fixer pass H2: `observed_at` is written once and never refreshed, so an age window against it let a permanently unscored workout age out to `ok`) | **1** | **3** |
   | `deadLetterPushes` | count of `push_delivery.state = 'dead_letter'` created in the last `deadLetterWindowDays` (**7**) | **1** | **5** |
   | `filesystemUse` | percentage used of the volume holding `databasePath` (`FileManager.attributesOfFileSystem(forPath:)`); `ok` with `null` and a note when this deployment supplies no closure (fixer pass L5), `critical` with the closure's own error in the note when it throws (fixer pass L8) | **70** | **85** |
   | `archiveCount` | files under `archiveDirectory`; unmeasured/erroring the same way `filesystemUse` is | **1,000** | **5,000** |

   **Assumption:** every number except the two filesystem percentages, which are the runbook's.
   The status of the whole report is the worst signal.
2. **The route.** `GET /health/report` (read key; `401` without it; never cached). Body
   `MonitoringReportPayload {status, checkedAt, signals: [{id, status, value?, unit, warnAt,
   criticalAt, note?}]}` through the API JSON envelope. HTTP `200` for `ok` and `warn`, `503`
   for `critical` (**Assumption**: a monitor pages on the status code; `warn` is for the weekly
   read). A store error makes the report `critical` with the error's kind in `note`, never a
   crash and never a bare `500`.
3. **A pure evaluator.** `MonitoringEvaluator.evaluate(measurements:thresholds:now:)` in
   `IronroadServer` is a pure function over a `MonitoringMeasurements` value; `SQLiteMonitoringStore`
   gathers the measurements (one read transaction, every query user-scoped where the table has
   `user_id`; the outbox and filesystem are deployment-wide by their nature). The evaluator is
   what the tests pin; the store's queries are pinned separately with seeded rows.
4. **Logging.** The route logs nothing on `ok`; at `warn` it logs once per signal per
   `warnLogIntervalSeconds` (**21,600**) at warning; at `critical` every call at error with the
   signal ids — so the log drain, when there is one, sees the same line the monitor does.
5. **Configuration.** Thresholds are code-configured (`ServerSettings.monitoringThresholds`,
   validated at composition); no env vars (**Assumption**: nine numbers are a file, not a
   deployment flag). The reconciliation interval comes from the existing setting.
6. **The runbook.** §9 gains the route as the first line: "External monitor: `GET /health/report`
   with the read key every five minutes; page on `503`, review `warn` weekly", and the by-hand
   checks it replaces are marked as covered by it. The bare `/health` line stays.

## Tasks

### Task 1 — Evaluator and payloads
- [x] `Sources/IronroadServer/Monitoring.swift`: `MonitoringThresholds`, `MonitoringSignalID`,
      `MonitoringMeasurements`, `MonitoringSignalStatus`, `MonitoringReportPayload`/`MonitoringSignalPayload`
      (in `IronroadCore` if the phone might ever read it; otherwise beside the service, the
      reconciliation payloads' precedent), `MonitoringEvaluator.evaluate`, `MonitoringStore` protocol.
- [x] Tests (`MonitoringEvaluatorTests`): every signal at ok, at the warn boundary, at the critical
      boundary; the worst signal wins; null measurements; `validate()` refuses warn ≥ critical and
      non-positive windows.

### Task 2 — Store
- [x] `SQLiteMonitoringStore: MonitoringStore` (`measure(at:for:)`), one read transaction, plus the
      filesystem and archive measurements through injected closures so tests need no real volume.
- [x] Tests (`SQLiteMonitoringStoreTests`): each measurement from seeded rows (an old ingest row, a
      failed one, a stale in-flight one, an overdue pending outcome, a stale cursor, an unscored
      revision, a dead-letter push, none of the above); user scoping.

### Task 3 — Route, composition, docs
- [x] `GET /health/report` per Decisions 2 and 4; optional `monitoring:` in `WebhookRouter.build`
      (`503 monitoring_unavailable` when nil); `ServerSettings.monitoringThresholds` validated in
      `build`; `SQLiteStoreSet`/`ServerStores`/`Entrypoint` wiring. `MonitoringRouteTests` for 200,
      503, 401, the store-error path, and the log cadence (LogRecorder pattern).
- [x] README route paragraph; runbook §9 per Decision 6; HANDOVER *Platform* paragraph with the
      assumptions.

## Verification

`./scripts/test.sh -j 3` green; no migration (this plan adds no table); nothing under
`Tests/IronroadCoreTests` changes unless the payloads land in core.
