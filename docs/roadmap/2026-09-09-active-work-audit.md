# Active-work audit — 9 September 2026

Audit baseline: master `9ee1dc46dc21c8406c7cd8c8f16f1c43d795383d`; checked at 2026-09-09T08:31:18+00:00.

The published baseline contained **18 active nodes**, representing **eight development branches and two operator tasks**, rather than eighteen agents. One other local session was observed running the workout workstream: its tests ran in the body-mass worktree and its scoring branch advanced during this audit. An open application or a saved worktree is not evidence of a running worker. Paused means this audit released the saved checkpoint from the active queue; it does not mean the work was completed or abandoned.

Six of the original scoring/body-mass nodes remain active across two branches. Nine saved checkpoints are paused. Two manual tasks are blocked. The existing scroll node is being finished in this cleanup; once merged, the original 18 consist of six active, nine paused, two blocked and one completed node. This cleanup claims no new game node. During the audit the other workout session added `in-unopened-drop-replay` in master commit `6bd9394`; the three-way reconciliation preserved that addition. The current page therefore has seven active nodes across three branches: the original scoring/body-mass pair and the new `codex/replay-unopened-drops` helper. Six current nodes are from the original eighteen.

## All 18 original claims

| Node | Audited disposition | Preserved branch / next step |
|---|---|---|
| `in-scoring-version` | active | `codex/scoring-replay-repairs` — codex/scoring-replay-repairs — S1-R and W4: continue preserved S1 implementation, repair ingestion/replay agreement and finish correction triggers before release |
| `in-projection` | active | `codex/scoring-replay-repairs` — codex/scoring-replay-repairs — S1-R: unify raw stream, frozen rows, pending awards and chronological materialization; complete actual correction triggers |
| `in-strength-term` | active | `codex/workout-body-mass` — codex/workout-body-mass — Enable and verify the literal strength term with dated provider inputs and honest shared-scorer calibration |
| `in-backfill` | paused | `codex/workout-import-recovery` — Bootstrap backend is committed in draft PR #57 with macOS evidence. Await reviewed chronological replay and integrated release gates; resume this branch for review, not a fresh import implementation. |
| `in-missed-workout-recovery` | paused | `codex/workout-import-recovery` — Durable discovery, pagination/restart recovery and duplicate-delivery checks are committed in draft PR #57. Await the reviewed S1 correction/replay integration before release. |
| `pr-level-multiplier` | active | `codex/scoring-replay-repairs` — codex/scoring-replay-repairs — S1-R: apply stamped level multiplier consistently at ingestion and replay, preserving pre-P economic awards |
| `pr-weigh-ins` | active | `codex/workout-body-mass` — codex/workout-body-mass — Build dated body-mass average, atomic reading/replay and authenticated routes alongside S1 receipt repair |
| `nt-apple-setup` | blocked | `master` — Ollie: create the APNs token-auth key in the Apple portal and stage APNS_TEAM_ID, APNS_KEY_ID and APNS_PRIVATE_KEY_BASE64. Read-only Fly metadata on 2026-09-09 confirms all three are absent. |
| `nt-decay-warnings` | paused | `n1-digest` — Reviewed pure fold is preserved on n1-digest. Resume tasks 2–5: copy, reserved v32 migration, persistence and wiring, after the existing workout workstream. |
| `it-scroll-rules` | branch (verified; merging) | `g6-collections` — codex/tech-tree-queue-cleanup — Review preserved G6 scroll implementation, complete migration and expiry-copy checks, and finish the existing scroll node before starting other work |
| `wd-move-points-projection` | active | `codex/scoring-replay-repairs` — codex/scoring-replay-repairs — S1-R: read replayed base awards before P, preserve world spend and sale history through corrections |
| `ch-body-script` | paused | `codex/avatar-body-source` — Accepted rounded-v4 sculpt is saved in draft PR #52. Resume the production body freeze after independent muscle channels, UV/material/face work and posed/equipment/live-camera acceptance; source approval did not complete those gates. |
| `ch-animation` | paused | `codex/avatar-body-source` — Four source clips and selected pose checks are saved in draft PR #52. Resume the remaining 17-clip contract, foot contact, camp endpoints and production-body integration. |
| `pl-physical-devices` | blocked | `master` — Ollie: reconnect the paired Watch and exercise Keychain, HealthKit background delivery and WatchConnectivity on the physical devices. PR #49 proves phone installation/launch, but explicitly leaves the latest Watch installation and behavioural proof unconfirmed. |
| `sh-workout-mini-app` | paused | `codex/workout-mini-app` — W3 phone-root and source-status checkpoints are committed. The work order still owes coordinator review and full integrated gates. Await the scoring/body-mass continuation, then resume review and release this existing branch. |
| `qa-workout-slice-e2e` | paused | `codex/workout-slice-integration` — An integration checkout already combines the components and receipt work. Final acceptance waits for the active scoring and body-mass repairs; resume fixtures/phone/Linux acceptance there when those inputs settle. |
| `ch-body-uv-seams` | paused | `codex/avatar-body-source` — The 74-fixture seam proof is saved in draft PR #52. Contract clarification and exporter/loader/normal propagation still need to be settled and implemented; no gate relaxation is approved. |
| `ch-muscle-growth` | paused | `codex/avatar-body-source` — Ollie accepted source sculpt 8b7c7c08, preserved in draft PR #52. Production channels/identity/import/runtime, mixed poses, garments and real map/fight evidence remain. Resume from that accepted source, not a new sculpt. |

## Branch and PR validation

All named development branches resolve locally or on origin. PR #52 is deliberately stacked on #50, and #50 on #48; merging these out of order would lose their declared prerequisites. The seven pre-existing `branch` nodes remain there: their evidence content is not on master. PR #57 is a draft with integrated gates still open. W3 and integration checkouts have committed implementation, but their work orders still owe review and integrated acceptance. No pre-existing dirty worktree was reset, removed or committed by this audit.

The old branch table still described deleted avatar and fight lines from 5 September, including a 54-commit fights branch that the 6 September handover says was retired. It is replaced with current Git/PR/worktree facts. Historical S1 and G6 branches remain explicitly preserved. Already-merged worktrees are labelled as such; unmerged commits after a merged PR are retained for content review.

Fly was read only for secret names. `APNS_TEAM_ID`, `APNS_KEY_ID`, and `APNS_PRIVATE_KEY_BASE64` are absent. No secrets, configuration, production data or device installation was changed. PR #49 records signed phone installation/launch but an unconfirmed Watch update.

## Lowest-hanging existing work: scroll rules

The implementation in `g6-collections` commit `3387e1f` was preserved and replayed onto current master. Review found three correctness gaps: migrated canonical copy still promised expiry; an older recovered workout could complete a future scroll; and the session-count template credited the issuing workout, finishing one workout early. Regression tests demonstrated all three failures before their fixes.

The v29 migration follows the already-merged v33 registration without renumbering either. Tests upgrade from both v22 and v33 and preserve every stored field other than the explicitly retired expiry and renamed template/canonical copy. Three incomplete legacy scrolls, a completed reward, and a second account survive the round trip. No capacity rule or movement-table implementation was added.

Final implementation gates:

- macOS: `./scripts/test.sh -j 4` — **1,845 tests in 207 suites passed**.
- Linux: the Dockerfile-pinned Swift **6.2.4 / Ubuntu Jammy** on arm64 — **1,845 tests in 207 suites passed**. The source was copied into the container filesystem after SwiftPM resource copying failed across the host mount; no product change or skipped test was used to mask that environment error.
- Both generic iOS Simulator and watchOS Simulator schemes: **BUILD SUCCEEDED**. These are compile gates, not device behaviour proof.
- Generated Xcode project check: **5 generator tests passed; project current**.
- Queue/status and concurrent-merge regressions: **5 tests passed**. The preserved publication implementation's existing offline suite in PR #48 also passed **15 tests**.
- Generated roadmap and whitespace checks pass. Browser checks cover grouped claims, all nine paused nodes, the pause-reason drawer, and desktop/mobile rendering.
- Source inspection finds no quest payload consumer under `Apps/`; the removed expiry/perished wire fields have no shipped Apple caller. `QuestRouteTests` and the complete suites verify the changed server contract.

The three newly discovered defects were demonstrated by failing tests: migrated-copy/older-workout checks recorded six expectation failures, then the session-count test recorded five. Both full suites subsequently passed. The original implementation's idempotency and legacy expiry/cap tests remain in the suite. No production deployment, database reset or account credential change is part of this cleanup.

 The original G6 plan points at a nonexistent `docs/product/ironroad-app-spec.md`; the corrected authority is the root `ironroad-app-spec.md`. The accepted decisions already removed most expiry language, but the screen brief, README and handover still needed correction.

## Publishing and ownership

The Claude Artifact tool is unavailable in this session. GitHub Pages is the verified publication target. Safe three-way roadmap publication is reused from pending PR #48, so another session’s node changes are preserved and conflicting updates fail for reconciliation. Only the graph and its two generated pages use the authorised direct-to-master route; code, template, tooling and this report travel through the cleanup PR.
