# [Size M] Mixed workout and correction inbox — phone work order

**State:** implementation starting on `codex/workout-mini-app`, active node
`sh-workout-mini-app`. Root integrated the stable correction API and S2 at
`1e94b5b`; current Stats receipt consumer is `63dfd1c`.
**Owner:** phone agent owns Shared/iOS consumers, matching app tests and this
work order. Root owns Watch, backend, programme/roadmap and integration gates.

## Contract and production wiring

- `WorkoutOutcomeClient.inboxItem(eventID:)` and `markItemSeen(eventID:)` return
  Core `ProgressionInboxItem`. GET and POST paths and raw read/notification keys
  are unchanged. Detail responses remain raw workout or correction documents;
  the correction's required `kind` is the discriminator. Keep typed `outcome`
  and `markSeen` compatibility wrappers. No fallback after malformed new data.
- Extend `WorkoutOutcomeListPayload` with authoritative `items`. A legacy page
  without `items` wraps its `outcomes`; a new page uses `items`, verifies the
  legacy `outcomes` field is that same selected page's workout subset, and checks
  global `(finalizedAt,id)` order, uniqueness, unseen count and `hasMore` against
  the mixed page. Reject unknown/mixed union keys. Reuse strict schema 1/2 workout
  decoding and add exact correction/row key validation before Core validation.
- `PhoneWorkoutOutcomeAPI` adds the two union methods with defaults wrapping its
  old typed methods, so existing workout fakes remain useful. The real client
  implements the union. `PhoneOutcomeInbox` holds canonical mixed items in its
  existing scoped generation, queue, launch/backlog, render and durable receipt
  machinery. Its workout `outcomes` view remains a compatibility projection.
  A correction is accepted once, advances `canonicalRevision`, and reaches both
  existing roots' Stats refresh behavior. Counts include correction-only pages.
- Banner/detail enums add correction content while retaining workout cases.
  Render intent contains the actual union value and captured connection identity.
  Both types use the same stable receipt ID persistence and retry, including
  relaunch, a missing key and held old-scope completion. No envelope can mark
  either type seen. Never replace a stable ID with another item kind.
- `PhoneOutcomeBanner` uses neutral correction styling and stored copy/icon/action.
  `PhoneWorkoutOutcomeScreen` shows a correction's stored explanation, signed
  before/after skill levels and XP, and dated update immediately; no reveal chain,
  Skip, raw workout award, reward or Energy section. The existing inbox screen
  renders mixed rows and counts. Both `PhoneRootScreen` and
  `PhoneWorkoutRootScreen` route the union's stored View levels action to open
  Stats, preserving an already-open destination.
- Register `IRONROAD_CORRECTION_V1` with the existing View levels action in the
  phone notification category set. No permission prompt, token registration,
  source timer, credential store or backend write path is added.

## State/write matrix

| Done | Input | Required result | Proof to add |
|---|---|---|---|
| [x] | Legacy page, mixed new page and correction-only page | Absent-only legacy fallback; mixed counts/order are authoritative | `readsMixedAndCorrectionOnlyPages` plus existing legacy transport tests |
| [x] | Valid raw correction detail/seen | Exact facts and scoped credentials preserved | `readsAndAcknowledgesRawCorrection` |
| [x] | Invalid discriminator/opposite payload/unknown keys/invalid correction row/mismatched legacy subset | Reject the response, never silently use legacy outcomes | `rejectsMalformedUnionRatherThanFallback` (10 variants), `rejectsInvalidCorrectionOnEveryPath` (10 × 3 paths) |
| [ ] | Workout A visible, correction B arrives through poll/push in either order | One queue entry, one revision per ID, retain A until dismissal | Mixed queue regression |
| [ ] | Correction-only launch or capped backlog | Existing launch and page policy use mixed items/counts | Launch/backlog regression |
| [ ] | Render correction; first receipt fails; reconstruct process | Persist before POST and retry same ID without another render | Durable real-file regression |
| [ ] | Held correction fetch/render/seen crosses scope change | No old content, revision or retry retirement reaches new scope | Scoped regression |
| [ ] | Actual correction detail and banner mounted | Stored neutral copy and signed changes visible immediately, no celebration/raw award; captured render acknowledges | Hosted presentation proof |
| [ ] | Stored correction View levels | Both roots open/preserve Stats; a real reachable action remains covered | Existing routing controls plus correction action proof |

## Mini tasks

### 1. Shared strict union

- [x] Add meaningful failing response fixtures through existing production
  client paths: new list/detail currently rejected and no correction fallback.
- [x] Add the two union methods, compatibility wrappers and strict list/raw
  decoders; run old/new shared transport suites and schema 2 controls.
- [x] Commit the stable Shared checkpoint and send its names/SHA to root for Watch.

### 2. One mixed inbox

- [ ] Add RED for mixed queue, correction-only launch and scope/durable retry.
- [ ] Extend canonical storage, presentation and receipt acceptance without a
  second scheduler or receipt document. Preserve all W2/schema 2 ownership tests.

### 3. Neutral correction presentation

- [ ] Add hosted RED against the actual detail/banner and mixed inbox rows.
- [ ] Render stored correction facts without workout reward/reveal components;
  wire captured render identity, phone category and both stored-action callers.
- [ ] Regenerate project, run signed focused tests and export/inspect screenshots.

### 4. Handoff

- [ ] Record exact RED/GREEN evidence and independent review findings below.
- [ ] Root runs full integrated phone/Watch/configured QA before branch release.
  Physical VoiceOver/live-loop W8 and physical APNs W9 remain separate proof.

## Gate

Use only simulator `9C448242-A4D0-4C57-BF38-EC74FB857CB0`, DD
`/tmp/ironroad-w3-derived-data`, jobs 2, `-parallel-testing-enabled NO` and
`-maximum-concurrent-test-simulator-destinations 1`. Do not merge source during a
build. Select `WorkoutOutcomeClientTests`, `WorkoutOutcomeProgressionClientTests`,
new correction client/inbox/presentation suites, `PhoneOutcomeInboxTests`,
`PhoneOutcomeProgressionInboxTests`, `PhoneOutcomePresentationTests`,
`PhoneOutcomeProgressionPresentationTests` and affected notification coordinator
tests. Check `scripts/regenerate-project.sh --check` after the coherent commit.

## HANDOFF NOTES

- Shared RED `/tmp/ironroad-correction-client-red.log`: valid mixed pages and
  raw correction detail failed with malformed responses; 2 failures in 4 tests.
  Shared GREEN `/tmp/ironroad-correction-client-green.log`: **15 Swift tests in
  3 suites**, including the existing workout/schema 2 transport controls. The
  new Core category also required the existing banner's exhaustive switch to
  use its neutral surface; actual correction presentation is still pending.
- Inbox/presentation implementation and runtime evidence remain pending. Root
  owns Watch and release. The
  subsequent W5 manual-entry work order uses the independently stable body-mass
  route with APIJSONCoding RFC3339 string dates; `/sync`'s numeric date codec does
  not apply to body mass or outcome receipts.
