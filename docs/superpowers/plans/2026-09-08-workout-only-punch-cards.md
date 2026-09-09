# Workout-only slice — punch cards

**Contract:** [product](../../product/2026-09-08-workout-only-first-slice.md).
**Coordinator plan:** [sequence and gates](2026-09-08-workout-only-first-slice.md).

Tick a card only with its named evidence. Update this tracked file in the task PR
and after merge; keep detailed checkpoints in the task work order too. PR links
are filled when PRs exist. “Designed” is not “implemented”, and “merged” is not
“live”. Every task claims its own roadmap node before editing work files.

| Card | Size | Readiness / prerequisite | Roadmap | Completion evidence |
|---|---|---|---|---|
| W0 Plan archive | S | Ready now | `qa-hevy-loop-plan` | Merged plan PR and content verified on master |
| W1 Immediate outcomes | M | Full work order; W0 | `en-workout-only-xp` | Reviewed PR, policy/migration/atomicity and Stats agreement tests |
| W2 Reliable inbox | M | Full work order; W0 | `nt-inbox-recovery` | Reviewed PR, race/receipt/queue tests and signed phone simulator evidence |
| S1-R Replay repairs | L | Review findings archived; refine shared S2 input schema before dispatch | `in-scoring-version`, `in-projection` | Seven reviewed regression fixes, original task-4 rereview |
| W4 Finish S1 | L | S1-R | Existing S1 nodes | Live call sites for replay/corrections, QA affordance and complete S1 acceptance |
| W5 Strength/body mass | M | W4; existing S2 plan reviewed against repaired inputs | `in-strength-term`, `pr-weigh-ins` | New-version fixture, dated average/correction tests and phone input |
| W3 Workout services | M | W2 merged | `sh-workout-mini-app`, `sh-unified-phone-app` | Shared refresh/offline progress in the existing app shell; alternate root withdrawn |
| W6 Import recovery | M | Source discovery builds against existing ingest; integrated release requires W4 | `in-backfill`, `in-missed-workout-recovery` | Bootstrap, withheld webhook, pagination/restart and delayed chronology proof |
| W7 Integrated QA | M | W1, W2, W3, W4, W5, W6 | `qa-workout-slice-e2e` | Real fixture through router/SQLite/phone; failures, corrections and duplicates |
| W8 Phone release | M | W7; release-window operations | `pl-workout-slice-release` | Actual Fly migration/image and signed physical-phone workout proof |
| W9 Lock-screen delivery | S | W8; APNs provisioning | `nt-apple-setup`, `nt-closed-app-proof` | Physical iPhone delivery; existing phone+Watch gate stays incomplete until Watch proof |

## W0 — preserve and start

- [x] Archive all linked contracts/work orders/review findings through one doc-only PR.
- [x] Merge that PR and verify the actual contents on master, not only ancestry.
- [x] Start W1 and W2 from that master in independent worktrees, with reviewers.

**Evidence / PR:** [PR #54](https://github.com/OlliePage/ironroad/pull/54), merged
`93fa92b`; ten documents verified byte-for-byte on master. W1/W2 claimed in
`5261061` / `74680a1` and published to master before their code edits.

## W1 — immediate outcomes

[Dispatchable work order](2026-09-08-immediate-workout-outcomes.md).

- [x] Configuration and persisted policy, preserving existing behaviour by default.
- [x] Atomic neutral finalisation with no phone call; rollback and retry proof.
- [x] Canonical receipt and effective Stats agree, including muscle memory/decay.
- [x] Full gates, migration evidence, runbook delta and independent review.

**Evidence / PR:** [PR #55](https://github.com/OlliePage/ironroad/pull/55), merged
as `67a24f5`; 25 implementation/runbook files verified against tested source
`c25e830` on master. Full macOS and Linux suites each passed 1,838 tests in 207
suites; server/QA builds, Apple compile gates, project check and production Docker
image passed. Independent source review found no blocker. No deployment claimed.

## W2 — reliable inbox

[Dispatchable work order](2026-09-08-reliable-phone-outcome-inbox.md).

- [x] Scoped request generations and persisted rendered/seen retry state.
- [x] Unified discovery queue, launch/backlog rules and duplicate suppression.
- [x] Current-root Stats refresh and reveal reset wired in production views.
- [x] Signed simulator tests/visual proof, regression gates and independent review.

**Evidence / PR:** [PR #56](https://github.com/OlliePage/ironroad/pull/56), final
source `a95fb8c`. Full signed iOS evidence: 157 Swift tests, 11 hosted presentation
tests and 18 UI tests passed; two unrelated fight cases skipped. The configured
workout test ran through the real local QA server, tapped Skip and stored View
levels, verified Stats total level 15 → 96 and the server's seen receipt. Both
rendered screens were inspected. Package 1,838/207, signed Watch 12/2 and compile/
project gates passed with revision details in the work order. Independent review
found no blocker. Physical VoiceOver traversal remains W8 operator evidence.

## S1-R / W4 — repair, then finish the existing projection branch

[Seven findings and controller rulings](2026-09-08-s1-review-repair.md);
[existing S1 plan](2026-09-07-scoring-version-and-projection.md).

- [x] Review and pin one scoring-input/output contract shared with S2: raw values,
  effective-load inputs, absolute muscle attribution, stamped version, historical
  modifiers, pre-P base awards and final progression awards.
- [x] Prove real ingestion == unchanged replay for v1 and the release version.
- [x] Repair bodyweight, pending awards, frozen coordinates, stale bests, grants/
  modifiers and Move Points using the seven regressions in S1-R.
- [x] Finish S1's remaining production triggers: Hevy edit/delete, correction
  outcome, replay QA affordance and explicitly named historical rescore.
- [ ] Run full gates and independent review before releasing existing S1 nodes.

**Evidence / PR:** integrated through repair checkpoint `1a9a66c`, retaining the
original S1 fold. The [repair work order](2026-09-08-s1-review-repair.md) records
behavioral regressions, neutral correction/read/seen/outbox transactions, named
rescore rollback, played-world preservation and independent reviews. The added
late-discovery proof is `278fdc0`. Full macOS ran 2,048/235 with only the separate
S2 level-80 estimate failing; pinned Linux test portability and final Apple
qualification are recorded in [W7](2026-09-09-workout-slice-integration.md).

## W5 — approved lifting formula and body mass

[Existing S2 plan](2026-09-07-strength-term-and-body-mass.md).

- [x] Reconcile its schema/version assumptions with S1-R before code changes.
- [x] Apply the approved strength term with dated body-mass inputs and seven-day
  average/last-known fallback. Persist what replay needs; use the same load resolver.
- [x] Supply the phone weigh-in entry/readback required for a maintained input.
- [x] Pin a real fixture's prior levels, mass, base XP, P, S and attributed results;
  prove an ordinary replay and version upgrade cannot silently change history.
- [x] Prove a corrected weigh-in's full affected scoring suffix and correction
  explanation, including later bests/P and duplicate original-audit identity.

**Evidence / PR:** backend `b1944f9`, integrated dated-nightly and correction
delivery repairs, and phone `52a0af3`. See the S2 plan and
[manual phone work order](2026-09-09-phone-manual-body-mass.md): 33 focused model,
client, persistence and coordinator tests, six rendered states plus existing
presentation controls, and independent source review. Root's configured signed
phone test confirms real Settings Save and server readback of manual 82.4 kg in
`/tmp/ironroad-w7-phone-captured-green2.xcresult`. On September 9, Ollie
[accepted the current formula and deferred pacing calibration](../../operations/2026-09-09-xp-calibration-deferred.md).
The earlier level-80 mismatch remains recorded; it no longer blocks the slice.
Current-formula regression tests remain active, with no formula change or widened
historical target tolerance.

## W3 — reliable workout services inside Ironroad

**September 9 correction:** the alternate Workouts/Journey shell was a
misinterpretation. Preserve the services and the existing app; current call sites
and acceptance are in the [single-app work order](2026-09-09-unified-phone-workout-loop.md).

- [x] Connection-scoped saved Stats/history/source snapshots with honest timestamps.
- [x] One foreground coordinator: launch/resume/configuration, 15-second active
  cadence, 30/60-second failure backoff, coalesced manual refresh and cancellation.
- [x] Canonical arrival and body-mass changes force a post-arrival progress read.
- [x] Existing outcome inbox, setup/Keychain and server identities are reused.
- [x] Qualify those same services within `PhoneRootScreen`, retaining the accepted
  eight tabs, stone rails/pillars, stateful overlays and game/gear/Energy access.
  No persisted mode switch, isolated root or duplicate Home history cache.
- [x] Rendered/offline/connection/notification-denial regressions and the real
  configured single-app loop pass; release `sh-unified-phone-app` with evidence.

**Evidence / PR:** [W3 work order](2026-09-09-workout-mini-app.md),
[source status](2026-09-09-workout-source-status.md) and
[correction inbox](2026-09-09-phone-correction-inbox.md) record source/tests and
independent reviews. The existing W2 inbox and connection store are reused.
The [single-app work order](2026-09-09-unified-phone-workout-loop.md) records
current production source `11f2fa7`: **115 affected phone tests pass** (94 model/
hosted + 21 native), with 12 QA runner controls. Test-only `cbe85bd` passes the
exact configured HTTPS case once, with zero skips/failures: captured workout,
Stats 15 → 151 → 15, separate skill notices, saved canonical result reopening,
manual 82.4 kg and unseen 0. These are branch proofs; W8 remains live release work.

## W6 — one backfill and reliable catch-up

**Files:** `WorkoutReconciliationService`, `WebhookIngestService`, `ServerComposition`,
scoped ingest/reconciliation persistence and the isolated QA fixture seam.

- [x] Persist connection time and one-time bootstrap completion. Select only the
  newest workout with end time within fourteen days of connection; no eligible
  workout completes bootstrap without an award. Retrying bootstrap is a no-op.
- [x] Discover missing post-connection workouts periodically, every five
  minutes, and submit their IDs through the same durable ingest boundary.
- [x] Persist cursor/page progress only after discovered work is durably queued;
  bounded pages, upstream failures and restart cannot skip unseen entries.
- [x] Treat unchanged scored IDs as duplicates; changed/deleted source revisions
  use S1's correction path. Late new workouts take chronological replay.
- [x] Expose last source check, pending/failed processing and successful import
  status through an authenticated, versioned read contract for the phone's truthful
  sync state. A successful `/skills` request alone is not upstream sync success.
- [x] Capture real fixture responses; withhold delivery, fail one page, race a
  webhook and restart the rig. Prove one award, recoverable backlog and no old-history
  import outside the bootstrap rule.

**Evidence / PR:** [draft PR #57](https://github.com/OlliePage/ironroad/pull/57),
source `3bcc7b7`; [W6 work order](2026-09-09-workout-import-recovery.md) records
bootstrap, durable pagination/restart and withheld/racing-webhook tests. Independent
review found no blocker. The composed S1/S2 late-discovery proof (`278fdc0`) now
compares actual Stats, set XP, bests and dated mass in both arrival orders and
preserves original receipts across repeats. W7 qualifies the integrated release;
the actual Hevy developer setting is verified during W8, not inferred from QA.

## W7 / W8 — useful and proven

- [ ] Add a repeatable QA acceptance script using the real captured training
  fixtures and production router/store composition. Cover start/resume/offline,
  missed/duplicate/late/corrected workouts, zero XP and several skill transitions.
- [ ] Run all programme gates and Linux migration rehearsal. Match Stats with the
  canonical receipt at its transaction, retaining raw trace/progression distinction.
- [ ] Update both operations runbooks and record actual schema/formula/policy
  versions plus rollback behaviour. No hosted Actions run is introduced.
- [ ] **OPERATOR TODO:** snapshot the live volume, verify credentials/subscription,
  deploy the reviewed revision, install signed phone build and finish one actual
  Hevy workout with IronRoad closed. Record IDs, before/after payloads and screenshots.
- [ ] Repeat the delivery: same totals, no duplicate event. Open with notifications
  denied: the result remains discoverable. Mark only the phone-first milestone live.
- [ ] **OPERATOR TODO (from W2):** on the signed physical phone, traverse the
  level-up banner, final workout facts, Skip and stored View levels action with
  VoiceOver. Record focus order, spoken XP/levels and successful Stats navigation.
  Simulator accessibility identifiers and touch tests do not prove this traversal.

**Evidence / PR:** pending. **Release:** not authorised by the planning merge.

## W9 — native notification follow-on

**September 9 amendment:** this is now required for the requested multi-device
notification experience. [Channel work order](2026-09-09-level-up-notification-channels.md).

- [ ] Carry the stored skill icon in level-up push metadata without changing
  original alert text, event identity or the delivery/receipt boundaries.
- [ ] Render compact phone banners/inbox, iOS thumbnail/expanded notification and
  Watch parchment/long-look surfaces, with actual size and fallback evidence.
- [ ] Verify existing APNs App ID/key/topic/environment and phone registration.
- [ ] Enable delivery under the push runbook; retain durable inbox fallback.
- [ ] Capture real closed-phone notification, tap to canonical result, and
  duplicate-delivery behaviour. A simulator payload does not prove APNs transport.
- [ ] Record physical Watch artwork, route and delivery proof before marking the
  requested notification experience live.

**Evidence / PR:** pending. HealthKit cardio/prayer, widgets, live tracking, art,
loot, maps and fights remain their existing later roadmap work, not hidden subtasks.

## HANDOFF NOTES

- Last checkpoint (2026-09-09): W0 and W1 merged; W2 implementation and final
  platform/QA evidence complete in PR #56. The roadmap carries its verified merge
  state. W3 and S1-R are the next independent work orders to refine.
- W1 and W2 started from the verified W0 archive in isolated worktrees. Their
  implementation ownership was separate; the coordinator integrated shared
  programme evidence and roadmap state.
- Future agents read the contract and their card's full work order before claiming.
- Preserve this queue on master; update status/evidence through reviewed task PRs.
