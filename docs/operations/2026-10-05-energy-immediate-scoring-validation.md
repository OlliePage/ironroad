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

After merge, the native production-snapshot migration and both exact Linux
image boots passed on 5 October at 20:43 UTC. The source was
`fdd931f22eff9daed1565da5a7cc535da3773c67`, already contained in master by
PR #341's merge `29ae4fe89e911909db6edf6dbddd634ddb34cd21`. The immutable image
digest is `sha256:7e61b0f16518f7211ed99a16cc34a139064c47dc6367fdf5d86369012fbd5e73`
and its tag is `registry.fly.io/ironroad:rehearsed-fdd931f22eff`.
Both boots used `immediateNeutral`, retained all protected data, passed
integrity/foreign-key checks and shut down cleanly. Pending rows were zero
both before and after boot. This image has **not been deployed**.

Snapshot `vs_5PbmaMzQ1xxPUR02Ag5j`, taken at 20:15:19 UTC, contains zero
Energy snapshots and zero pending outcomes for the owner. Its isolated
rehearsal machine `80e9d4dc150e28` is stopped; volume
`vol_r68lw5xnp7pl3yp4` and the local evidence remain retained for this rollout.
The first image pull returned not found; a subsequent manifest read found the
published tag, and resuming the saved rehearsal verified it without a rebuild.
The registry login was removed and the idle local Docker VM stopped afterward.

The rollout table still requires a real
snapshot from Ollie's phone before this stage deploys, then five distinct real
shadow workouts (at least four with snapshots under 24 hours old) before the
following release stage. Corrections, floors, immutable-history readers and
monitoring are Tasks 10–13; the switch remains Task 14. Source implementation
can continue while these production observations are outstanding.
A fresh production snapshot and the recorded rehearsal's pre-deploy check
are required when the phone gate clears; the existing snapshot must not be
treated as fresh indefinitely. Keep the later schema migration unmerged until
the preceding stage is deployed and its rollout gate has passed.

Reports and review packets are retained under the `en-immediate` worktree's
`.superpowers/sdd/2026-10-05-en-multiplier-on/` directory. Test/QA evidence is
under `MacOffload/Development/Scratch/ironroad/en-multiplier-on/`, principally
`immediate-task7`, `task8` and `task9`; final gate log is
`task9/logs/finalfix-full-package.log`. Release evidence uses
`continuation/release-slice3`. Keep small receipts for at least 90 days and
preserve unresolved evidence. Only each run's disposable simulator was
removed; other tasks' storage was not touched.
