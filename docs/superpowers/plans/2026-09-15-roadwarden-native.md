# Roadwarden native encounter implementation plan

**Goal:** Implement the supplied Roadwarden phone encounter with durable, automatically verified rewards and reviewable native evidence.

**Spec:** `docs/product/2026-09-15-roadwarden-implementation-brief.md`, plus the supplied art pack. This is the user's implementation brief and authorisation to proceed.

**Architecture:** Reuse PR #93's pure rules by integrating its branch locally; do not merge that PR remotely. Keep server entitlement, protected on-device proof and presentation receipts separate. Default live capability off until qualification. Native overlays retain the underlying phone destination.

**Tech stack:** Swift, SwiftUI, HealthKit, Hummingbird, GRDB; existing system fonts and supplied PNGs.

## Constraints and rulings

- Rule numbers remain in RandomEventRules; Greater and 8 km are fixtures only.
- Raw Health distances, durations and samples stay on device. The authenticated proof references a recorded derived award.
- Only accepted completion grants items, atomically and once. Presentation never grants or consumes items.
- Preserve Watch contracts, other scoring changes and existing account data.
- No deployment or merge. Open the implementation PR with prerequisite and qualification limits stated.
- Xcode source type-checking works, but its iOS destination/platform setup is incomplete. Native execution is blocked; see the qualification report.
- Claude Artifact publishing has no callable tool in this session. The supported roadmap page mirror is published through existing HTTPS access.

## 1. Foundation and server transaction

- [x] Inspect master and PR #93; integrate its source dependency and preserve both handover entries.
- [x] First prove GET /events fails without the new route, then implement a disabled-by-default capability boundary.
- [x] Add user-scoped event persistence, generation from legitimate derived awards, immutable completion receipts and atomic event-specific reward receipts and bag grants (session_drop has conflicting ownership semantics; see the checkpoint report).
- [x] Verify pre-arrival rejection, expiry, duplicate/altered claims, cosmetic ownership, cross-user isolation and reward persistence after reopen.

## 2. On-device evidence and durable presentation

- [x] Extend Health observations with distance without changing the transmitted cardio award.
- [x] Judge separate eligible outings using max progress, never addition; stage a byte-stable completion claim only after a corresponding derived award exists.
- [x] Persist pending proof and reveal stage by account/event; recover after interruption and reject stale connection responses.
- [x] Verify 5.2/7.1/8.4 km semantics, offline retry, pending versus accepted proof and closure at reward boundaries.

## 3. Native presentation and assets

- [x] Add portable presentation policy tests for safe arrival, completion prerequisites, standard/rare/already-owned rewards and presentation-only Skip.
- [x] Build native encounter, parchment notice, casket, lamp, optional boots and farewell views. Quiet Quests replaces the locked placeholder.
- [ ] Arrival overlays retain destinations and defer around blocking flows in source. Verify actual focus/scroll restoration and native modal interruption on device.
- [x] Prepare separately named derivatives with provenance, dimensions and pivots; retain source PNGs untouched. Record any remaining rig work explicitly.
- [x] Dynamic Type uses scrollable native copy and reachable 44-point actions; reduced motion substitutes stable poses/dissolves and inactive scenes stop movement.

## 4. Qualification and handoff

- [x] Run portable suite, focused server/phone tests and vocabulary/exercise-name checks.
- [ ] Run iPhone/Watch compilation and native presentation tests when Xcode is available; capture actual native flow and compare with supplied references.
- [x] Independent review; fix findings and verify again where changes warrant it.
- [ ] Update evidence and roadmap to the state actually proven, push branch and open PR. Leave PR open.

## Artifact receipt

Owner: this Roadwarden implementation task. Unique work stays in this worktree.
Build scratch: `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-native/swift-build`; created 2026-09-15 after UUID/writable/free-space verification; excluded with Time Machine's supported control. Rebuildable compiler cache only, no user state copied. Hold until verification; review for cleanup after accepted completion.
Asset inputs: eight individually selected Roadwarden/shared PNGs, maximum 40 MB; no whole-folder or user-state clone. Final derivatives and their provenance are durable deliverables.

## Checkpoint evidence

See [the qualification report](../../operations/2026-09-15-roadwarden-native.md). Remaining unchecked native and art gates prevent a production-ready claim.
