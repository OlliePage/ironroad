# Common-drop routing implementation

Goal: use the approved small toast for confirmed Common-only workout loot,
preserving the complete ordinary receipt and the existing casket otherwise.

Spec: `docs/superpowers/specs/2026-10-18-common-drop-routing-design.md`.
Swift orchestration supplies policy; SwiftUI consumes it in the existing
Phone outcome flow. Root implements; independent reviewers audit source and
actual visual evidence. Owner already authorised continuous execution.

## Review focus

- Sealed content cannot determine a rarity early.
- Common plus unknown or non-common retains the casket; clues take precedence.
- A valid duplicate response keeps its receipt but never celebrates again.
- Account changes/backgrounding and delayed responses cannot replay notices.
- Expired toast leaves every item, quantity, NEW badge and exit accessible.

## 1. Pure policy and notices

- [x] Add RED tests in `Tests/IronroadAppOrchestrationTests/OpenedDropCelebrationTests.swift`.
- [ ] Run focused host tests through the existing lifecycle adapter; preserve
  the expected missing-policy RED and clean disposable builds on exit.
- [x] Create `Apps/Shared/Orchestration/OpenedDropCelebration.swift`:
  `size(for: OpenedWorkoutDrop, casket: SealedRewardReveal.Casket) -> CelebrationSize`.
  Only a nonempty valid bundle of the five explicit Common IDs is Small.
- [x] Add `SmallCelebrationNotice.commonDrop(reveal:configurationVersion:)`;
  it accepts only a fresh validated `.opened` Common bundle, with stable ID.
- [x] Prove focused GREEN, including all five individual IDs, mixed pairs,
  unknown IDs, empty/invalid quantities, clue override, duplicate and lifetime.

## 2. Actual Phone flow

- [x] Add native RED tests for real OPEN, classification and no early opening.
- [x] Add ordinary `PhoneCommonDropReceipt` next to the existing sealed view;
  preserve existing item identifiers, NEW evidence and TAKE ALL.
- [x] Wire the validated open in `PhoneWorkoutOutcomeScreen`: choose Small
  feedback / transient toast / ordinary receipt, otherwise existing Medium.
  Keep request identity checks and idempotent server opening untouched.
- [x] Apply the same explicit policy to Adventure Log / reused bag drop-result
  sheet, preserving request-owner checks, actual quantities and exit semantics.
- [x] Defer ordinary casket animation until the successful classification;
  failures retain retry and never show a Common toast.
- [x] Verify actual expiry, background/duplicate/account-change suppression,
  complete receipts, actual retry, TAKE ALL and mixed/unknown/clue caskets.
  Fresh Medium clocks start at classification; obsolete/inactive replies never
  replay either haptic or toast when the player returns to the screen.

## 3. Qualification and delivery

- [x] Regenerate project twice byte-equally; run art/whitespace/source gates.
- [x] Pass complete host suite and signed generic Phone/Watch builds.
- [x] Pass native tests and original narrow/normal Phone captures; independently
  review all originals and the final source. Add player release note.
- [x] Freeze inputs throughout each pipeline. Use existing common lifecycle,
  fresh measured aggregate admission, private UUID/paths/stores/groups and
  bounded useful evidence. Every terminal path cleans owned disposable bulk.
- [ ] Update QA and roadmap truthfully, push and create a scoped PR linked
  to tracking #313, then merge only its verified exact head after all gates.
- [ ] Reconcile leases, retire eligible source worktree and retain small
  useful evidence for at least 90 days. Tracking #313 remains unfinished for
  its separately held character/return scenes. Never activate or upload.

Current evidence: initial RED combined missing APIs with corrected test-macro errors;
corrected RED2 stopped on resources before tests. First complete host run passed
the eight new policy tests but failed one workout-title line-limit scan; fixed.
Source/generator/art and 26 bounded capture-contract tests passed. The corrected
full host run passed all4,188tests/495suites on9963aeb9 with unchanged inputs and
CLEANED0. Earlier native UI5/11 exposed receipt selectors, fixture observation
and a transient art-size warning; these were corrected. Final clean6606787d
passed both signed catalogue builds, unit41declarations/42runs and actualUI11/11,
with zero runtime warnings. All19 original captures passed root and independent
visual review with documented scroll-viewport/component-only limitations.
All2265 frozen inputs and957 host-target inputs remained unchanged; every
owned disposable native resource was cleaned with zero errors. No qualified
functional RED is claimed; that unchecked historical step is not a pending
request to rerun an obsolete failure. Delivery/retirement remain separately gated.
