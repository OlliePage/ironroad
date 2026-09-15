# Workout-only first slice — implementation programme

> **Superseded shell policy — September 9:** Ollie clarified that this is a
> tighter loop in the same app. The alternate Workouts/Journey roots and
> mode preference below are historical and must not be restored. Preserve
> the reliable services in the accepted top/bottom stone shell. Current
> contract and verification: [single-app work order](2026-09-09-unified-phone-workout-loop.md).

> **For agentic workers:** execute one bounded work order at a time, using
> implementer and independent reviewer subagents. Follow TDD for behaviour,
> checkpoint with commits, and keep the punch-card evidence current. Never edit
> another agent's worktree or share a Swift/Xcode build directory between agents.

**Goal:** Hevy → Fly → persistent XP → Stats → OSRS-style congratulations, without
requiring game rendering or a phone Energy attestation.
**Binding contract:** [workout-only product decision](../../product/2026-09-08-workout-only-first-slice.md).
**Scope baseline:** [8 September audit](../../roadmap/2026-09-08-hevy-levels-mini-app.md).
**Tech stack:** existing Swift 6, Hummingbird, GRDB, SwiftUI, URLSession and APNs;
no new service or third-party dependency.

## Archival PR and implementation PRs

Ollie explicitly asked to save the plan on master before implementation. This PR
therefore archives the accepted contract, work orders, review findings and punch
cards as documentation. It is not a Foundry builder dispatch on the archival
branch. After its review and merge, implementations start from the merged master
in isolated task branches. This is the deliberate exception to the usual
plan-and-code-on-one-branch workflow; no builder is asked to chase a moving draft.

The already-approved direction settles immediate neutral Energy and the narrower
phone-first ship order. No further architecture approval is required to implement
the bounded W1/W2 work orders. Later work orders must resolve their own concrete
interfaces before dispatch; a punch card is not a licence to improvise scoring.

## Sequence and safe concurrency

```mermaid
flowchart TD
    A[Archive plan on master] --> W1[W1 Immediate outcomes]
    A --> W2[W2 Reliable inbox]
    A --> R[S1-R Review repairs]
    R --> S1[S1 Finish replay and corrections]
    S1 --> S2[S2 Strength and body mass]
    R --> W6[W6 Bootstrap and missed workouts]
    W2 --> W3[W3 Workout root and refresh]
    W1 --> V[W7 Integrated QA]
    S2 --> V
    S1 --> V
    W6 --> V
    W3 --> V
    V --> D[W8 Phone/Fly release proof]
    D --> P[W9 APNs proof]
```

The **first implementation wave is W1 and W2**, independently buildable against
current master. S1-R is archived as the next scoring card; its seven findings
must be fixed before the existing branch is accepted. W3 can follow W2 using its
committed inbox revision seam. Final release still waits for reviewed S1/S2; a
green W1/W2 branch is not a completed mini-app.

**2026-09-09 continuation:** W1 and W2 are merged in PRs #55 and #56. W3,
S1-R/W4 and W6 are now being implemented in isolated worktrees. W6 discovers
IDs through the existing ingest interface and can build alongside S1; its
late-arrival scoring gate still requires reviewed S1, now also an explicit W7
roadmap dependency. Its full work order is
[`2026-09-09-workout-import-recovery.md`](2026-09-09-workout-import-recovery.md).
Migration reservations now allocate S1 repair v34, W6 v35 and the final-level
notification amendment v36, moving unstarted F1 to v37+ while preserving the
older v23–v32 assignments, including S2 v25.

Each implementation PR has one coherent deliverable. For a later PR with an
unmerged prerequisite, add a `[Wave N]` title and an explicit `Depends on:
OlliePage/ironroad#<number>` line naming the actual prerequisite. Do not use invented
PR numbers or build against an absent interface. W1 and W2 need no wave tag once
the archive is merged. Only the coordinator merges/publishes roadmap snapshots;
agents commit their own claimed/released graph with their work and hand it back.

## Mini-task checklist

### W0 — durable plan and claims

- [x] Review the product contract and all links/work-order prerequisites. Independent
  source review confirmed W1/W2 can start on master; 45 local links passed. The
  remaining F1 migration reservation was corrected to v34+, and the W1 award
  key now matches the database’s existing global `(workout_id, kind)` constraint.
- [x] Commit graph and both generated pages; publish only those three files to
  master via the roadmap script. Preserve concurrent nodes by reconciling latest
  master before publishing. The Claude Artifact tool is unavailable in this session;
  record that limitation instead of claiming its preview was refreshed.
- [x] Open a doc-only archival plan PR, check the exact file set, merge it, fetch
  master, and verify the plan files' contents on the merge commit.
  [PR #54](https://github.com/OlliePage/ironroad/pull/54) merged as `93fa92b`;
  all ten contract/plan documents matched byte-for-byte on master.
- [x] Create isolated implementation worktrees from that master. Claim W1 and W2
  before code edits. Start the first wave with explicit non-overlapping ownership.

### W1 — immediate canonical workout outcomes

Use [the full W1 work order](2026-09-08-immediate-workout-outcomes.md).

- [x] Add failing policy/configuration and migration compatibility tests.
- [x] Add the persisted policy and actual server/QA composition wiring, with
  evidence mode as compatibility default and immediate mode available explicitly.
- [x] Finalise immediate neutral XP in the score transaction through the existing
  terminal writer. Cover injected failures and retried initial score.
- [x] Reconcile canonical outcome levels/awards with effective Stats, while
  preserving the distinct Energy base-trace contract and historical outcomes.
- [x] Run the work order's gates, update its runbook delta, obtain independent
  review, and open the implementation PR with real evidence.

[PR #55](https://github.com/OlliePage/ironroad/pull/55) merged as `67a24f5`.
Both macOS and pinned Linux full suites passed 1,838 tests in 207 suites; all
W1 compile/image gates and independent source review passed. The implementation
and runbook contents were verified on master; production remains unchanged.

### W2 — reliable outcome inbox and seen receipts

Use [the full W2 work order](2026-09-08-reliable-phone-outcome-inbox.md).

- [x] Write failing tests for two events, push/list overlap, request/configuration
  races, missing clients and failed seen requests.
- [x] Add scoped pending-receipt persistence and generation-guarded API operations.
- [x] Queue canonical discoveries without replacing visible content; preserve
  launch/backlog rules and explicit historical opens.
- [x] Wire accepted new outcomes to an actual current-root Stats refresh, resetting
  reveal state for a different event. W2 must function before W3 exists.
- [x] Run package and signed simulator tests, check the generated project and
  render/inspect the affected presentation; obtain independent review and PR.

[PR #56](https://github.com/OlliePage/ironroad/pull/56) has final source evidence
at `a95fb8c`: 157 Swift tests, 11 hosted presentation tests and 18 UI tests passed,
including a configured real workout through the disposable HTTPS QA server.
The stored action kept Stats open and displayed the canonical total level, 15 → 96;
the server then confirmed its seen receipt. Two unrelated fight cases were skipped.
The package suite, signed Watch tests and compile/project gates passed; see the
work order for revisions and result bundles. Physical VoiceOver traversal joins
the W8 operator proof. W3 still supplies the independent workout root.

### Subsequent mini tasks

Use the [punch-card queue](2026-09-08-workout-only-punch-cards.md). W3–W6 now have
implemented, reviewed work orders and are integrated on
`codex/workout-slice-integration`. [W7](2026-09-09-workout-slice-integration.md)
records the remaining combined qualification: full server/platform gates, the
actual phone form/receipt loop, copied-database rehearsal and release artifacts.
Ollie's September 9 [decision](../../operations/2026-09-09-xp-calibration-deferred.md)
retains the current formula and defers pacing calibration. The historical level-80
estimate no longer blocks the slice; final current-formula regression and full
qualification still apply. W8/W9 retain deployment and physical-phone/VoiceOver
proof. Ollie's September 9
[notification amendment](2026-09-09-level-up-notification-channels.md) now requires
Watch and push, with native artwork sized for each channel. Their implementation
runs in parallel against the existing delivery and canonical receipt boundaries.

## Required release gates

Run once on each final integrated code revision, with no unexplained failures or
zero-test filters. New behaviour tests must fail when that behaviour is removed.

```sh
./scripts/test.sh
scripts/regenerate-project.sh --check
swift build -c release --product ironroad-server
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' test
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
docker build -t ironroad-server:local .
git diff --check
```

Use isolated simulator UUIDs and DerivedData paths when parallel sessions share
this Mac; record the resolved UUID/runtime and exact invocation as evidence.
Normally signed tests are required for Keychain; unsigned builds only prove
compilation. Run migrations on Linux and rehearse on a production-shaped copy per
the production runbook. An unavailable Docker runtime is an unrun gate, not a pass.
Hosted Actions stays off. Notification layouts reuse the bundled skill artwork;
game rendering and new character art remain outside this programme.

## Self-review and evidence rules

- The binding product states map to W1/W2/W3/S1/S2/W6/W7; the final physical proof
  is W8, with W9 separately proving push. One packet cannot mark the whole release done.
- Every state write has a stable source/event/revision identity and a failure
  recovery test in its work order. UI tests assert rendered behaviour and routing,
  not merely construction of a model or presence of a string constant.
- The real `full-body-a` fixture and template data in the assessment pin the
  baseline three-skill arithmetic. S1/S2 pin the new-version input/body-mass vector;
  v1 synthetic two-skill figures are not substituted for it.
- Scope changes propagate to product contract, task checklist, tests, visible
  copy, runbooks and roadmap evidence before release.
- **RUNBOOK DELTA:** W1 updates server policy/migration instructions; W2 records
  receipt/cache recovery where operator-visible; W6 records bootstrap/catch-up;
  W8 records actual deployed versions and the amended phone-first proof.

## HANDOFF NOTES

- Phase (2026-09-09): archive merged in PR #54 (`93fa92b`), W1 merged in PR #55
  (`67a24f5`); both content checks passed on master. W2 PR #56 completed its
  implementation, independent source review and final platform/QA gates at
  `a95fb8c`, including the stored-action routing regression. Follow the roadmap
  node for the verified merge state. W3 and S1-R are the next independent cards;
  W8 retains physical-device, VoiceOver and deployment proof.
- Coordinator: this session. First implementers: separate server W1 and phone W2
  agents, each reviewed by an agent that did not implement that task.
- Source review: S1 task 4 has seven blocking findings in
  [S1-R](2026-09-08-s1-review-repair.md); source inspection only, no new test pass claimed.
- Tests before this programme: existing component filters passed 81 tests/7 suites
  and 97 tests/8 suites; see assessment. They are not the new acceptance tests.
- Live evidence at assessment: Hevy latest 4 September; Fly workout list empty;
  total level 15; push disabled. Recheck before operation, not before each code edit.
- Production operations are later W8/W9 actions. User authorised the archive
  merge and starting development, not a production reset or secret change.
