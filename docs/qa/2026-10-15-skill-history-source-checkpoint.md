# Skill history source checkpoint — 15 October 2026

Node `sh-skill-page-history`, branch `claude/sh-skill-page-history`; initial clean claim e5f9d08c, based on96cc53ce. Root owns graph, current-main integration, PR/readiness/push/merge. No deployment, TestFlight or physical-device proof.

## Behaviour and accounting

- Three standing boxes follow the existing canonical peak and cumulative decay, plus a read-only canonical grace end. Peak is level(earned + granted), excluding decay and memory; the schema has no achievement date. Owner approved the actual captured `At peak` / `N levels below` captions on 15 October 2026; the wording gate is satisfied.
- Memory uses permanent level below known peak, with `Double XP to peak`; temporary fight boosts/drains do not change this standing. Only the detail hero's permanent below-peak number receives the decay colour; existing fight colours remain authoritative for temporary changes.
- `/skills` forwards an optional grace map from the existing coherent forecast read. Modern replay observes its actual last-fed scoring version and calls `SkillDecay.graceEndInstant`; legacy uses its existing earned-event MAX anchor. Both reuse effective Settings pause intervals and the annual cap. This adds no schema, writes or progression rules.
- Missing peak/decay/date fields on old-server payloads stay unknown through cache encode/decode. Explicit null grace date is distinct: the current server knows the skill has never been fed. The unconfigured seed stays unknown; synthetic preview peak/zero-decay values are explicit and have no invented last-fed clock.
- Twelve server buckets follow the diaries' ISO Monday weeks in Europe/London, including DST. Current incomplete week plus eleven preceding weeks, oldest first, zero-filled. Query spans all earned rows independently of ledger award limit/cursor/exercise rows.
- The chart reports **current canonical earned training XP**, including stamped Bonus once and canonical Energy projection. Grants, decay and the separate muscle-memory bonus are excluded. Frozen receipt rows/correction dates are not repurposed as the weekly aggregate, and no receipt is changed.
- SwiftUI Path draws the line, square markers, faint fill, dashed midline and latest-point highlight. A tap selects that week's formatted XP/date. No chart framework, recommendations, new art or accessibility features.

## Final qualification — passed

Current qualified source/claim: `1a46c27dbd4b0d92b3a1ad602b7d5c054ef24122`.
Signed app/server build source: `4bb58268e0d856ffc7e6c27bbf0b8bd328f2d827`.
All 1,271 checked Swift/project/package hashes match. The app bundle's release resource predates the current `Server v37` label; all other release JSON fields match. This is scoped binary reuse, not a claim that the entire bundle equals the latest checkout.

Run root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-skill-page-history`.

| Gate | Verified result |
| --- | --- |
| Full host | **4,166 tests / 492 suites, exit 0**. Root ran `scripts/test.sh --build-system native ... --skip-build` against the warm qualified 4bb host binary, after verifying host source/test/package bytes unchanged; fresh brand/isolation/source scans passed. Exact receipts: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-final-three-20261015/pr327-final-full-host.{json,log}`. |
| Affected integrated host | **99 tests / 16 suites, exit 0**, standing/weekly/ledger/decay/payload/house-number (`integrated-4bb58268-affected-host.{json,log}`). |
| Generic native build for testing | **Signed arm64 BFT exit 0**, `TEST BUILD SUCCEEDED` (`integrated-4bb58268-native-signed.{json,log}`); jobs 2, cache NO. This build includes the final footer-ID correction. |
| Weekly actual shell selector | **1 test / 0 failures / 0 skips, exit 0**, exactly once. `IronroadUITests/IronroadSkillHistoryAcceptanceTests/testWeeklyTapAndFourStandingStatesThroughTheRealSkillPage`: Safe / At peak / None, Decaying / Active, no training, exact 1,320 → 110 → 0 → 1,320 and week-label return (`final-1a46c27d-weekly.{json,log}`). |
| Pause actual shell selector | **1 test / 0 failures / 0 skips, exit 0**, exactly once. `IronroadUITests/IronroadSkillHistoryAcceptanceTests/testPauseStateThroughSettingsAndRealSkillPage`: real Settings pause save, Paused state, exact 1,320 and pause restored off (`final-1a46c27d-pause.{json,log}`). |
| Owner caption review | Direct owner reply **“Approve these captions”** approved actual native `At peak` / changing `N levels below` frames; recorded at 71e77f86. No remaining caption gate. |
| Art provenance | Final capture additions validated by `tools/art/validate_art.py`, exit 0 (`final-capture-art-validation.log`); no gameplay art assets changed. |

`final-runtime-summary-1a46c27d.json` binds the two successful raw bundles, source reuse, full-host receipt/log hashes and fixture limits. No rebuild or helper retry occurred in the final admitted runtime attempt.

## Captures and scope

Twelve exact full-frame images and individual SHA/source provenance are committed under `design/reviews/2026-10-03-app-audit/after/skill-history/manifest.json` (14,753,455 bytes, within the 20 MB copy budget).

- Earlier `trained.png`, `decaying.png`, `new.png` and `paused-video-frame.png` preserve actual standing-state evidence and the owner's approved captions. The paused image is explicitly the full final-second video frame from the earlier failed capture-helper run, not a relabelled passing attachment. Its original video hash remains in the manifest.
- New `trained-chart.png`, `decaying-chart.png`, `new-chart.png`, `paused-chart.png`, `week-first-110-verified.png` and `week-zero-verified.png` are exact PNG exports from the final passing tests. They show the full chart/footer; scrolling places most standing/hero content above the viewport. They complement, rather than replace, the retained standing-state frames.
- All six final frames were viewed directly. The selected 110 / zero week and week labels change correctly, twelve points remain, and the empty series is flat. Old image hashes were checked unchanged.
- These are the actual signed production app shell and production server implementation using a disposable loopback SQLite history fixture. They do not prove live account facts, Watch, physical devices, welcome artwork, deployment or TestFlight.

## Focused and historical evidence retained

| Evidence | Result / correction |
| --- | --- |
| Standing/date/pause/account contracts | 71 definitions / 11 suites across four runs passed; post-caption refinement 6 / 2 passed. Seven scoring versions, capped Settings pauses, account/no-write and unknown-cache metadata covered (`standing-green.log`, `standing-copy-green.log`). |
| Weekly server | Focused 17 / 3 and final 45 / 7 passed (`weekly-server/green-canonical.log`, `weekly-server/final-regression.log`). Thirteen weeks / over 100 exercise rows, zero fill, DST, cursor independence, real Bonus/Energy accounting and unchanged frozen original JSON. |
| Pagination blocker | Actual runtime RED on 1694: 4 definitions, 2 failed / 3 missing-weekly assertions. Fixed `response.weeklyXP ?? current.weeklyXP` at 9b565477; all 4 pagination and 2 grid/cache native definitions passed and independent rereview approved. |
| Production component renders | 1 definition / 8 renders passed on 18645 at 323 / 350 points, four states (`component-ocr-green.json`). Injected models, separately labelled. Numeric digits remain exact; tolerance only covers observed OCR separator/XP glyph variation. |
| Earlier host baseline | 6aff ran 4,153 definitions / 490 suites with one house-number scan issue. 01e pixel-comma correction passed its 4-definition scan; the final literal full-host green above supersedes this partial gate. |

All failed RED/build/OCR/UI logs and raw bundles remain retained; none is reclassified as a pass. `ui-attempt-classification.json` records hidden-scroll/hit-test failures, unsigned Keychain rejection, smoke-mode refresh suppression, outer-identifier propagation, capsule-obscured pause gestures and the empty-footer-ID failure. The latter was corrected with an identifier on the existing `This week` Text; only the two final selectors were then run once.

The Keychain guard was preserved: Xcode's supported ad-hoc Simulator signing supplied its normal generated simulated entitlements. No security bypass, private/global simulator preference or production fake-data route was introduced. The initial seed's optional workout headers correctly triggered reconciliation rejection; only those owned fixture headers were corrected to the existing supported legacy aggregate shape, with XP unchanged and its recipe/failure retained.

## Storage and runtime handoff

- Correct writable SSD UUID verified. Builds, caches, fixture DB, per-process TMPDIR, captures and durable raw results are external. The existing phone's data occupied about 3.2 GiB internally; no new simulator or foreign device was touched.
- An earlier integrated attempt correctly stopped **before boot/UI** at the unchanged 30 GiB guard (29.8 GiB trigger / 29.1 GiB after host completion). Its failed admission is preserved in `final-integrated-gate-state.json`. Root subsequently recovered capacity and explicitly admitted the final run at over 93 GiB free; the 30 GiB guard and 8 GiB allocation budget were unchanged.
- Both final raw xcresults were copied externally and every file's SHA matched before removing only their exact owned internal staging duplicates (10,159,303 bytes; `final-raw-preservation-cleanup-1a46c27d.json`). Earlier eleven duplicates were likewise removed with exact proof (`owned-staging-cleanup.json`). All thirteen immutable external raw bundles remain preserved; `xcresulttool` queried only bounded SHA-verified mutable inspection copies.
- After success, fixture pause was GET-confirmed off, the exact final local QA server exited 0, the capacity guard ended `released`, and phone `5B73210B-302B-461D-BF20-9272971D4B76` was verified Shutdown before its lease transferred to root / #411. Receipt: `final-phone-handoff-1a46c27d.json`. Root accepted the lease; this worker has no runtime ownership or active process and makes no later assertion about root's phone state.
- Failed/private local diagnostic evidence remains held through at least 29 October 2026 / root acceptance; small reports retain at least 90 days. No external raw, foreign data or phone was deleted. Automatic failed UI diagnostics may contain disposable local setup codes.

Root owns independent final review, graph release, PR/push/merge and resource teardown. Runtime, caption and full-host acceptance gates are now satisfied; physical devices, welcome, deployment and TestFlight remain deferred.
