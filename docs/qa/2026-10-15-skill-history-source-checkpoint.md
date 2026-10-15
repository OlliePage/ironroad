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

## Qualification checkpoint

Run root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-skill-page-history`.
Root integrated current master at `6aff3d42739633e6507c46a0932daa996b18ab3f`.
Production pagination correction `9b565477eac7491ad7402235c015811dd2b1d825` was independently rereviewed and approved. The next checkpoint adds only the confirmed footer identifier/test query and evidence; root owns further main integration and final qualification.

| Gate | Observed result and source |
| --- | --- |
| Standing/date/account/pause contracts | 71 definitions / 11 suites across four runs, exit 0 (`standing-green.log`); caption refinement 6 / 2, exit 0 (`standing-copy-green.log`) |
| Weekly server | 17 / 3, exit 0 (`weekly-server/green-canonical.log`); final regression 45 / 7, exit 0 (`weekly-server/final-regression.log`) |
| Full host baseline | 6aff: 4,153 definitions / 490 suites, exit 1, one house-number scan issue. This is not a literal complete-suite pass on final source. |
| House-number correction | 01e74189: correct pixel-comma `numberText`; affected scan 4 / 1, exit 0. Host source/test/package hashes remain unchanged through later app-only changes (`host-source-stability-6aff-e23.json`). |
| Generic native build for testing | Initial 01e failed on Int-to-UInt64 seed conversion; 1694 correction and later unsigned builds passed. Signed ad-hoc simulator BFT on 3f714c26 passed, arm64/jobs 2/cache NO. Final footer-ID/test delta has syntax parse + diff check only; integrated native build remains root-owned. |
| Pagination runtime RED | 1694: 4 definitions, 2 failed definitions / 3 expected missing-weekly assertions. Failure/account-change guards passed; raw receipt `pagination-red.json`. |
| Pagination/cache runtime GREEN | 9b: all 4 pagination and 2 grid/cache definitions passed. The combined run exited 65 only because its separate render definition had OCR assertions; preserve that distinction. |
| Actual component rendering | 18645: 1 definition / 8 production-component renders across trained, decaying, paused and new states at 323 / 350 points passed, exit 0 (`component-ocr-green.json`). Injected models, separate from full shell. Numeric digits remain exact; OCR tolerance covers only observed separator/XP glyph variation. |
| Full-shell history | 9649: real signed app lifecycle and production server against disposable loopback SQLite fixtures. Safe / At peak / None, decaying / Active, new / no training and exact weekly 1,320 → 110 → 0 → 1,320 plus week-label return all passed. Five PNG attachments captured. The selector later failed at its pause gesture; no complete-selector pass claim. |
| Focused pause | 3f714c26: real Settings pause save, Chest `Paused` and exact `1320` assertions passed. Selector then exited 65 solely at `capture → reveal(This week)`: footer has an empty identifier, so ancestor scrolling cannot be scoped. Its final full video frame shows Paused / In Settings. |
| Other | Art validation passed; no art assets or XP/schema/rules/receipts changed. |

## Latest integrated qualification — capacity stop

Root normally integrated current master at exact clean `4bb58268e0d856ffc7e6c27bbf0b8bd328f2d827`, preserving owned history/standing/query source and release notes, then regenerated the project through the supported script with namespace retained.

- **Signed arm64 native build for testing passed**, exit 0, `TEST BUILD SUCCEEDED` (`verification/integrated-4bb58268-native-signed.{json,log}`). Generic compilation slot was released after that observed result. This includes the confirmed footer-ID correction; no runtime inference follows from compilation.
- **Affected host gate passed: 99 tests / 16 suites**, exit 0 (`verification/integrated-4bb58268-affected-host.{json,log}`). Covers standing, weekly XP, ledger, decay, payload and house-number gates on the warm external native SwiftPM backend, jobs 2. It freshly linked the local QA server; binary SHA/source provenance is `current-server-binary.json`. No complete host suite was rerun.
- **Runtime stopped before boot or UI execution.** The unchanged 30 GiB guard observed 29.8 GiB and entered `capacity_stop`; measured free space after host completion was 29.1 GiB. The existing phone remained Shutdown. Neither corrected UI selector was attempted on 4bb, and no new simulator was allocated. No runtime guard or budget was weakened.
- Eleven exact owned internal xcresult staging duplicates (329,033,155 bytes) were removed only after every external file was rehashed and matched; all immutable external raw bundles remain retained (`owned-staging-cleanup.json`). Capacity continued falling despite this verified cleanup, so no runtime retry was made. The guard process ended; no new QA server was started for this integrated attempt.
- `final-integrated-gate-state.json` records the passing compile/host gates, actual capacity stop and unrun UI. Root owns draft PR/push, capacity recovery/fresh admission, the one bounded two-selector run. This docs-only checkpoint changes no qualified Swift/project bytes.

## Confirmed harness correction and remaining gates

- The outer graph identifier propagated to every child in the actual UI hierarchy. At 9649 it moved to the existing heading, preserving individual week/date/total identifiers and all geometry.
- Final correction adds `phone.skill.training-week-current` to the existing `This week` Text; capture queries that ID. No new accessibility features or layout changes. The weekly selector no longer duplicates the pause tail; identical pause assertions remain in the focused selector.
- Root owns exactly one bounded integrated rerun of `IronroadUITests/IronroadSkillHistoryAcceptanceTests/testWeeklyTapAndFourStandingStatesThroughTheRealSkillPage` and `.../testPauseStateThroughSettingsAndRealSkillPage`. Both must exit green to clear the harness hold. No retry was run after the final footer correction.
- The owner Peak-caption review gate is satisfied: direct reply “Approve these captions” approved `At peak` and the changing `N levels below` caption on the actual native images. Final corrected UI selectors remain unrun under the capacity hold.
- Root owns latest-master integration, any shared-source conflict review, readiness/PR/push/merge and graph. No deploy, TestFlight, Watch or physical-device qualification occurred.

## Captures and provenance

Six full-frame files and SHA/source provenance are committed under `design/reviews/2026-10-03-app-audit/after/skill-history/manifest.json`.
`trained.png`, `decaying.png`, `new.png`, `week-first-110.png`, and `week-zero.png` are exact native XCTest PNG exports from 9649.
`paused-video-frame.png` is the unchanged full final-second frame extracted from the failed focused test's video on 3f714c26; it is not relabelled as a passing attachment.
These show actual shell rendering of an injected local database, not live account facts. The graph footer remains under the floating capsule in these captures; the corrected capture helper still needs the integrated rerun.

## Failed attempts retained

All RED, compilation, OCR and UI failures remain preserved. `ui-attempt-classification.json` distinguishes the hidden-scroll/hit-test failure, unsigned Keychain rejection, smoke-mode refresh suppression, outer-identifier propagation, capsule-obscured pause tap and the final empty-footer-ID failure. Two tiny host diagnostic mistakes (Bearer prefix and metadata JSON type assumption) were corrected without app changes.
The Keychain warning was resolved through Xcode's supported local ad-hoc Simulator signing and generated simulated entitlements. No security guard, global/private simulator preference, fake-data production route or real account provisioning was introduced.
The QA seed's initial optional workout headers lacked an exercise trace and correctly triggered reconciliation rejection; only those owned fixture headers were corrected to the existing supported legacy aggregate shape, with XP unchanged and the failure/recipe retained.

## Storage, processes and handoff

- Correct writable SSD UUID verified. Durable builds, dependencies, caches, TMPDIR, fixtures, captures and raw outputs are external. Signed BFT used explicit DerivedData/SourcePackages/PackageCache/module-cache paths, jobs 2, arm64, singlefile, driver batch count 2 and compilation cache NO.
- Allocated phone `5B73210B-302B-461D-BF20-9272971D4B76` occupied about 3.2 GiB internally. The 30 GiB capacity guard stayed active without tripping. `phone-handoff.json` records verified Shutdown exit 0 and transfer to root for approved rosette QA; no deletion or foreign-device action.
- Only the disposable loopback fixture's pause was restored through its supported API and GET-confirmed off. Exact owned QA server PID 35061 ended exit 0; the capacity guard ended with state `released`. Saved phone connection is only the disposable loopback profile, with no real account credentials. Root accepted the lease and owns later runtime.
- Eleven raw xcresult bundles total 329,033,155 bytes. Every file was rehashed externally and matched its held internal staging duplicate (`final-preservation-manifest.json`). Raw bundles were never queried; exports used bounded verified mutable inspection copies. Captures total 7,628,774 bytes, within the explicit 20 MB copy budget.
- Owned internal staging duplicates were subsequently removed with exact SHA proof in the latest integrated gate; external failed/raw output remains under root acceptance hold, review 29 October 2026. Small reports retain at least 90 days; failed evidence remains held. Private local setup codes may appear in automatic UI diagnostics. No age-based deletion or foreign cleanup occurred.

## Owner caption approval — 15 October 2026

Direct owner answer: **“Approve these captions”**, in reply to the actual native
`At peak` / `8 levels below` review question (the number changes with the gap).
Reviewed evidence is preserved in the committed [trained capture](../../design/reviews/2026-10-03-app-audit/after/skill-history/trained.png)
and [decaying capture](../../design/reviews/2026-10-03-app-audit/after/skill-history/decaying.png).
This clears the copy-selection gate. No Swift, project, data, XP or asset bytes
changed. The two corrected full-shell selectors still require fresh capacity
admission; physical devices, welcome artwork, deployment and TestFlight remain deferred.
