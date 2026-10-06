# Energy activation release — 6 October 2026

**Server v30 is deployed with Energy enabled.** At 07:42 BST, the serving machine and authenticated `/sync` both reported `energyEvidence`. Existing skill totals remained unchanged (15 skills, total level 389); no pending Energy challenges were returned. First-real-workout receipt/card/log acceptance remains unobserved, separate from this confirmed activation.

## Source, authority and review

- Correction-stage PR #343 merged as `66dc807ad216168fc7b0e43d855407f4ece555d8`.
- Activation PR #346 merged as `675fff6ebd229db8b9839372eeb2f2a6e3ae0eb4`; the exact rehearsed source was its ancestor `04a9932218464759994a41653d4b09ccfc4b1398`.
- Full native gate: 3,790 tests in 441 suites across nine targets passed. Rehearsal tooling: 35 passed. Independent activation spec/quality review passed with no findings; the correction implementation had already passed whole-branch and scoped-fix review.
- Owner instruction “merged, turn it on” superseded the five-real-shadow-workout and final-phone-build/day timing gates. These observations were waived, not claimed passed. Backup, exact-image rehearsal, pending-outcome, authentication and live readback checks remained in force. No synthetic workout or Health data was written to production.

## Rehearsal and deployment

Rehearsal `en1006on` used completed production snapshot `vs_NXnv7eo5jLLXt0Jp6ZOKv`, created at 06:24:29 UTC with 14-day retention. The isolated copy had zero pending outcomes and one owner snapshot from 21:48:10 UTC on 5 October. Native migration passed through `v71-energy-checks`, with integrity/foreign keys and protected XP/game records unchanged.

Both boots of the exact Linux image passed with `energyEvidence`, zero pending outcomes before and after boot, clean shutdown and no changed protected tables. The first registry pull returned not found after a successful push; a manifest read verified availability and the saved run resumed against the same tag, without rebuilding or deploying an untested image.

- Image: `registry.fly.io/ironroad:rehearsed-04a993221846`.
- Digest: `sha256:d35a65188f121b8c1edfd4fa290144da1be5c518b23927c60a0d535463258694`.
- Serving machine: `7811d23eb2e278`, `lhr`; canonical volume `vol_re1edo289g9k26l4`.
- Pre-deploy check passed within the snapshot's 30-minute freshness limit. Deployment targeted only that serving machine. Post-deploy check passed at 06:42:31 UTC, matching the boot-tested digest and migration registration. Other machines retained their images and stopped state.
- Docker registry credentials were logged out and the external-disk Colima VM stopped before deployment.

Runtime readback confirmed `energyEvidence`; unset check settings retain the validated defaults: checks enabled, automatic sweep every 300 seconds. Public liveness and protected app routes return 200; missing credentials still return 401. `/sync` reports the enabled policy. The new Energy health signals both report OK; snapshot age was approximately 16 minutes and original provisional scores zero. A newer phone snapshot had therefore arrived after the copied backup.

The overall health report remains 503 because of **six pre-existing unscored workouts**, plus a warning for **one pre-existing dead-letter push**. Before/after reads show these same counts; activation is not a claim of globally clear operational health. No new Energy alert was observed.

## Phone release

TestFlight run `20261006T064303Z-bf352417` uploaded build 3580 from merged source `cd91749bc408c3665210d2850479027f3a36e347`. Its 3,790 native tests passed, the archive/export succeeded, and all six bundles passed the signed-package audit, including production push entitlements. Apple processing is pending; availability and physical installation are not yet claimed.

Archive SHA-256: `ce3274908bc7ccb511b70a9dcbd9928bd99ec40353c8dddc8adf27adf9562a91`. IPA SHA-256: `ef80823b3d95ee5e0c301476c6630c20bf2ec09aa476c0d2f718c5de63b48e02`. The release run holds the upload state, package audit and logs; no duplicate upload was attempted.

## Evidence, retention and next check

Private evidence root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/continuation/release-energy-on`. It contains the rehearsal state and logs, exact boot proof, backup metadata, deployment/pre-post checks, runtime flags, redacted API readbacks and storage receipt. Small reports/logs are retained at least 90 days.

Isolated machine `82d10edf720378` is stopped, with volume `vol_vwnkmo2gdp10579v`; these and the private production-copy evidence remain on acceptance hold. Shared build caches and the two owned worktrees remain until app release/canary closeout. Root controller owns the next action: observe the first natural post-activation workout, compare its receipt tier and Home card with the cached-scoring log, and review scoped resource cleanup. No monitoring automation was created.

The documented rollback controls remain: neutral policy for new scores, checks disabled for later adjustments, or a schema/scoring-compatible image rollback. A policy change does not rewrite saved historical outcomes.
