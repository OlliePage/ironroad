# Immediate Energy scoring qualification — 5 October 2026

This records the source qualification for Energy Tasks 7–9, PR #341.
Production remains `immediateNeutral`; this is not multiplier enablement.

Under `energyEvidence`, new workouts finish scoring in the initial transaction
from an eligible cached phone reading, or provisionally at full XP when no
reading exists. The immutable history sidecars record initial contributions
and later ordinary changes. Older pending workouts retain their existing
attestation and timeout path. The phone labels estimated and provisional
receipts, and neutral production scoring emits account/workout-scoped shadow
estimates without changing XP.

## Evidence

- Task 7: 883 persistence tests, focused atomicity/account-isolation/history
  checks and the deterministic duplicate-retry regression passed.
- Task 8: 46 signed focused app tests passed. Cached and provisional receipt
  screenshots were inspected; shared Watch code compiled. This is not paired
  Watch or physical-phone acceptance.
- Task 9: 228 release-tooling Python tests and 23 immediate-outcome tests passed.
  The rehearsal preserves the policy in `fly.toml`, disables the check sweep,
  and records pending counts separately before and after boot.
- Disposable HTTPS QA: the real app uploaded its snapshot through Settings,
  then a normal QA send produced a matching visible cached tier in
  **20.674244 wall seconds**, below the 30-second target. Owner, workout and
  snapshot-row identity matched; no pending outcome remained. The supported
  QA clock offset makes this a cached-receipt proof, not phone-confirmation or
  production-workout evidence.
- Full integrated native gate: **3,724 tests in 435 suites passed** after
  repairing three obsolete pending-state fixtures. Historical pending cases
  retain real timeout/attestation stores, persisted-clock/restart assertions,
  zero pending progression and no prematurely published receipt. The modern
  live-fetch/fixture comparison still uses both real processors and nonzero XP.

The whole-slice review found no production-code blocker. Its three fixture
repairs and new Python connection cleanup passed the scoped re-review at
`0f4b8858`; all findings are addressed. Existing unrelated test-harness warnings remain.

## Release boundary and retained evidence

The exact Linux image and production-snapshot migration/boot rehearsal remain
required before deployment. The rollout table additionally requires a real
snapshot from Ollie's phone before this stage deploys, then five distinct real
shadow workouts (at least four with snapshots under 24 hours old) before the
following release stage. Corrections, floors, immutable-history readers and
monitoring are Tasks 10–13; the switch remains Task 14. Source implementation
can continue while these production observations are outstanding.

Reports and review packets are retained under the `en-immediate` worktree's
`.superpowers/sdd/2026-10-05-en-multiplier-on/` directory. Test/QA evidence is
under `MacOffload/Development/Scratch/ironroad/en-multiplier-on/`, principally
`immediate-task7`, `task8` and `task9`; final gate log is
`task9/logs/finalfix-full-package.log`. Release evidence uses
`continuation/release-slice3`. Keep small receipts for at least 90 days and
preserve unresolved evidence. Only each run's disposable simulator was
removed; other tasks' storage was not touched.
