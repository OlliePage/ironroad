# Live decay warning markers

Continue `nt-decay-warnings` in PR #114 under the existing autonomous implementation authorization. Keep the same isolated SSD worktree and preserve the parent #106 stack; preserve the approved Power/receipt work when integrating current master.

## Contract

A capability-gated skills read returns a coherent read-only canonical current snapshot and its 48-hour level-drop forecast. It shares the digest projection, stamped scoring versions, annual pauses and legacy semantics. It never writes XP, weekly receipts or deliveries. `DECAY_DIGEST_ENABLED=false` keeps the new read path off. Old requests retain their existing response and materialized totals.

The optional wire forecast has schema 1, generatedAt, forecastAt=generatedAt+172800, validUntil=generatedAt+300, and ordered valid dropping-skill rows. Empty rows are valid. Warned current XP/level must match the same skills response. Use the endpoint's existing Date coding. The five-minute validity is a conservative freshness bound, not a prediction of when the level drops.

Updated skills clients opt in with `X-Ironroad-Decay-Forecast: 1`. Phone and Watch show a small explicit risk marker with accessible registered wording. Do not set decayDaysRemaining, invent a countdown, infer active decay from old loss, or reuse historical weekly receipts. Cached/offline results carry no warnings. A timer clears visible warnings at expiry; refresh/failure, account/config change and pause/XP invalidation clear them promptly. Refresh restores only a validated fresh forecast. Upcoming risk is distinct from active-now decay.

## Work and evidence

1. Core validated optional contract, compatibility and malformed/timestamp/baseline tests.
2. Persistence read-only coherent snapshot, shared forecast reader and isolation/pause/version/no-write tests.
3. Native client validation, freshness lifecycle, marker/accessibility and cache/scope tests.
4. Router opt-in/auth/scoped/coherent fallback tests and composition wiring; root integration.
5. Full portable suite, available native compilation, independent review, PR update and roadmap evidence. Do not activate/deploy/install devices. Keep native/Linux integration holds accurate.

## Storage

September 21 SSD UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851 verified writable; 775 GiB free external, 29 GiB internal. Reuse this task's external 2.7 GiB Swift build and external cache; new logs use marker-prefixed names in its existing scratch receipt. Native build cache may peak 25 GiB based on measured prior run; no platform download/install.

## September 21 checkpoint

All five implementation slices are complete. Portable verification passed 2,383 tests in 281 suites; Watch build-for-testing passed. Scoped independent API/persistence and client reviews found no concrete blocker. iOS compilation, native execution/visual acceptance, pinned Linux and migration rehearsal remain pending. See the operations record for logs and exact holds.

Parent #106 now integrates master `9b4e5d3a` at `06396d17`; this continuation integrates that parent and passes 2,393 portable tests in 283 suites. All master roadmap nodes are preserved.
