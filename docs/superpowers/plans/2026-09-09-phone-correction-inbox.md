# [Size M] Mixed workout and correction inbox — phone work order

**State:** phone implementation complete on `codex/workout-mini-app`, active node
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
| [x] | Workout A visible, correction B arrives through poll/push in either order | One queue entry, one revision per ID, retain A until dismissal | `correctionSharesWorkoutQueueAndRevision` |
| [x] | Correction-only launch or capped backlog | Existing launch and page policy use mixed items/counts | `correctionOnlyLaunch`, `correctionBacklogRefillsAfterRender` (24 unseen, page 20, refill after render) |
| [x] | Render correction; first receipt fails; reconstruct process | Persist before POST and retry same ID without another render | `correctionReceiptPersistsBeforePostAndAcrossRestart` uses real scoped files and production HTTP client |
| [x] | Held correction fetch/seen crosses scope change | No old content, revision or retry retirement reaches new scope | `heldCorrectionFetchRejectsReplacementScope`, `heldCorrectionReceiptPreservesBothScopes` |
| [x] | A constructed correction view first mounts after scope changes | Reject its captured old render identity | `testConstructedCorrectionCannotAcknowledgeAReplacementScope` |
| [x] | Actual correction detail and banner mounted | Stored neutral copy and signed changes visible immediately, no celebration/raw award; captured render acknowledges | `testCorrectionDetailShowsStoredSignedFactsWithoutReveal`, `testCorrectionBannerRendersAndAcknowledgesStoredCopy`, `testCorrectionOnlyInboxRendersItsCanonicalRow` |
| [x] | A stable accepted workout ID is returned as a correction | Preserve the canonical item kind; do not confirm the wrong-kind seen reply | `wrongKindCannotReplaceOrRetireCanonicalWorkout` |
| [ ] | Stored correction View levels | Both roots open/preserve Stats; a real reachable action remains covered | Shared production union button and both root callbacks are wired; explicit configured correction action remains W7 acceptance with W5 |

## Mini tasks

### 1. Shared strict union

- [x] Add meaningful failing response fixtures through existing production
  client paths: new list/detail currently rejected and no correction fallback.
- [x] Add the two union methods, compatibility wrappers and strict list/raw
  decoders; run old/new shared transport suites and schema 2 controls.
- [x] Commit the stable Shared checkpoint and send its names/SHA to root for Watch.

### 2. One mixed inbox

- [x] Add RED for mixed queue/correction-only launch and direct scope/durable
  regression variants using the real Shared HTTP client.
- [x] Extend canonical storage, presentation and receipt acceptance without a
  second scheduler or receipt document. Preserve all W2/schema 2 ownership tests.

### 3. Neutral correction presentation

- [x] Add hosted RED against the actual detail/banner and mixed inbox rows.
- [x] Render stored correction facts without workout reward/reveal components;
  wire captured render identity, phone category and both stored-action callers.
- [x] Regenerate project, run signed focused tests and export/inspect screenshots.

### 4. Handoff

- [x] Record exact RED/GREEN evidence below; root coordinates independent review.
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
- Inbox RED `/tmp/ironroad-correction-inbox-red.log`: 2 tests failed with 4
  issues because mixed arrivals lost the correction revision and a sole
  correction did not open. Hosted RED
  `/tmp/ironroad-correction-presentation-red.log`: queue tests green, 2 of 3
  hosted tests failed with 7 assertions for absent correction detail facts/
  acknowledgement and the correction-only row. The banner control passed.
- Phone GREEN `/tmp/ironroad-correction-phone-green.log`: **67 Swift tests / 4
  suites and 17 hosted XCTest cases**. This includes all existing W2/schema 2
  inbox and presentation regressions and notification coordinator controls.
  Bundle: `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_10-14-00-+0100.xcresult`.
- Exported/inspected `/tmp/ironroad-correction-attachments/D7452306-9BA2-4979-B8C1-F9D6AF683998.png`
  (neutral immediate detail with stored explanation, Chest 3→2 and −91 XP,
  dated Stats snapshot and visible View levels) and
  `/tmp/ironroad-correction-attachments/A4A8F89E-B0F1-478E-B729-C1A2540556D6.png`
  (the real correction-only inbox row). Visual review prompted the correction
  row title to use the same neutral cream as its detail/banner.
- Captured-render/transport GREEN
  `/tmp/ironroad-correction-captured-render-green.log`: **15 Swift tests / 3
  suites and 4 hosted XCTest cases**; the constructed old correction cannot
  acknowledge a replacement scope, and the current correction still can.
- The final neutral row adjustment passed all 4 actual correction presentation
  tests in `/tmp/ironroad-correction-final-visual-green.log`.
  Bundle: `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_10-18-56-+0100.xcresult`.
  Final row screenshot exported/inspected:
  `/tmp/ironroad-correction-final-attachments/05FE8D53-3038-4699-B670-8C1854B280BA.png`;
  matching detail: `/tmp/ironroad-correction-final-attachments/FE71762A-5F5E-4285-8D80-8458E552F48C.png`.
- Root owns Watch, explicit configured correction action acceptance and release. The
  subsequent W5 manual-entry work order uses the independently stable body-mass
  route with APIJSONCoding RFC3339 string dates; `/sync`'s numeric date codec does
  not apply to body mass or outcome receipts.
