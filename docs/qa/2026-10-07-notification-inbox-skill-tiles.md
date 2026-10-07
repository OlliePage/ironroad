# Compact notification inbox: branch qualification

7 October 2026 · `nt-inbox-skill-tiles` · draft PR #352.

Verified implementation revision: `e0d07fc6` (test runs used identical source
contents before commit; subsequent changes are qualification/roadmap records).

## Result

Level-up history uses equally weighted skill tiles in Stats order. Each uses
canonical artwork and the receipt's exact before → after levels. Power has a
separate row with no muscle icon. Other notification kinds and missing-gain
items keep their stored copy. Opening, read/clear/Undo and account boundaries
use the existing inbox actions.

The panel measures up to eight receipts to fit short histories. Longer histories
use a lazy stack constrained to the actual available well, avoiding eager layout
of an unbounded archive. Header controls and Undo remain outside the scroll area.
No transport, Watch, banner, scoring or notification acknowledgement changes.

## Verification

- Xcode 27.0 (27A266a), simulator build and app-host tests.
- iPhone 17 Pro, iOS 27.0, 402 × 874 points: 17 presentation tests and 69 model,
  archive and inbox tests passed. The updated 300-entry end-of-history assertion
  also passed in a separate focused run after the full run.
- The existing Home/Log bell UI interaction test passed (one XCUITest).
- iPhone SE (3rd generation), iOS 26.5, 375 × 667 points: five layout tests
  passed, including the final 300-entry scrolling/Clear/Undo recheck.
- Red/green regression: the old view failed both recorded transition assertions
  (`1 → 4`, `1 → 2`); the new view passes.
- Fixtures cover eight and all fifteen skills, full jumps, single legacy skill,
  one/two-digit values, long names at a 320-point width, Power with skills,
  Power-only renderer, missing-gain fallback, neutral/correction rows, empty
  inbox, mixed history, and 300 retained notifications with Clear/Undo.
- All eight skills plus Power fit without scrolling on the reference phone;
  the panel occupies less than half its screen height. Smaller phone bounds and
  narrow-panel scrolling retain all names and rows. Native captures inspected.
- Canonical art validation, branding scan, release JSON shape/date/length checks
  and `git diff --check` passed. No new artwork or accessibility behaviours.

The Power-only renderer and missing-gain fallback are defensive cases: current
validated receipts cannot raise Power without a skill increase, or carry a
level-up category without a structured gain. These are exercised directly or
through an explicitly unvalidated in-memory test item, never production data.

## Review and evidence

Independent review found eager rendering of unbounded retained history. The
bounded measurement/lazy-history split resolves it; re-review found no further
significant source issues. A 300-entry test covers scrolling, Clear and Undo
across that layout boundary.

Early tests retained old final-level copy and inbox-close expectations; corrected
to the approved design and existing routing behaviour. Initial Home captures
caught animations; settled captures now use a retained archive without creating
an unrelated fresh banner. On the SE, OCR omitted a visibly correct `9`; the
long-history test now asserts reachability through the oldest receipt's footer.
Exact transition facts remain covered by dedicated model/rendering tests.

Private evidence reference: `ironroad-20261007-chat-01a1169e/native-verification`.
Synthetic native captures (no tester data):

- `reference-home.png`: SHA-256
  `c31929c5940a7d43cc50a156bd902a6040293b7b887087c1da8f24222ae281c8`.
- `small-home.png`: SHA-256
  `6361b86a0488bcfd0c21db2d718cc2ed0da16c9a3e72ba6801e41c154c9b3de7`.

Result bundles, exact commands, logs, capture manifests, source revision and
storage accounting are retained in the task's private receipt. The failed test
run's automatic simulator diagnostic collection was stopped after five minutes;
the test results and attachments were retained. Later runs disabled that optional
diagnostic collection, retaining normal test results and captures.

## Boundaries

Branch qualification only. No physical iPhone, APNs delivery, full repository
suite, merge, deployment or TestFlight-feedback deletion is claimed. The draft
PR remains the review boundary. The roadmap mirror is published; the separate
Claude artifact publishing tool is unavailable in this session.
