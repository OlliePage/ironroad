# Weekly decay digest continuation

Resume `nt-decay-warnings` and the preserved September 8 plan from `origin/n1-digest` (98bfcf1b). User authorized autonomous implementation. This branch stacks on PR #106; code already on that parent is not part of the digest delta.

## Binding behavior

Decision 23 and spec Notifications: at most one counted push per rolling seven days, with named skill/level detail in the inbox. Predict actual level drops within the next 48 hours, assuming no new sessions. Respect current scoring versions and effective decay pauses; never materialize forecast XP. Persist one immutable receipt and reuse existing outbox leases, retries, expiry and registration ownership.

## Rulings on the preserved plan

- Ruling: use canonical current/future projections instead of the old grace-window approximation. The prior pure fold becomes silent after nightly decay catches up and ignores versioned rules and pauses. The spec's 48-hour warning takes precedence over the old three-day assumption. Cost: replace obsolete fold tests with actual forecast assertions.
- Ruling: use an additive v41 digest event/delivery schema after checking the migration head. The current correction/level-notice outbox already shares delivery machinery; an additive table avoids rebuilding workout rows without duplicating retry logic. Do not execute the old v32 rebuild.
- Ruling: count distinct skills whose forecast level is lower, not levels lost. Detail rows retain current and forecast XP and levels in Skill order. No skill names in push copy.
- Ruling: feature emission defaults OFF. Compatible phone/Watch decoding and rendering ship in this branch; do not activate until native/platform qualification and coordinated device rollout. Existing clients receive no new kind while disabled.
- Ruling: preserve immutable inbox receipts even when the decay-warning preference is off; no deliveries are created, and queued digest pushes are canceled at claim time if the preference has since been disabled.
- Ruling: creation frequency is persisted per account, survives restarts/clock jumps and is serialized with the receipt and fan-out in one transaction. Failure cannot leave a partial digest. No catch-up barrage.

## Implementation slices

1. Core: validated forecast, payload and counted content; extend progression inbox union; copy registry; contract tests.
2. Persistence: canonical forecast reader, additive migration, atomic weekly store, shared outbox kind and scoped inbox persistence; migration/idempotency/preference/paused/versioned forecast regressions.
3. Runtime and clients: optional store wired after decay, configuration gate default false, QA clock sweep, API read/seen handling, strict client decode, phone/Watch details and banner handling; service/API/QA regressions.
4. Verification: full portable Swift suite, independent review, targeted mutation checks, roadmap branch evidence, Linux/native qualification explicitly recorded. Push stacked PR with current limits, never deploy or mutate production.

## Storage

Approved SSD UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851 verified; about 805 GiB external and 33 GiB internal free at start. New worktree is external; reserve 6 GiB for isolated build/cache/temp output. Existing dependencies may be read from the prior task's external Swift cache using supported cache configuration. No production data or live agent-state copies.

## September 20 scope audit

The digest slice does not complete the live tile-marker promise inherited from `pr-decay`. Keep this node active and the PR draft; the operation record names the next read-only live-forecast slice and qualification gates. Do not set `branch` merely because the digest's portable tests pass. Parent PR #106 remains open, and the newer Power presentation on master needs an integration pass before merge.
