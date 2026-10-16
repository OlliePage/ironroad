# Selected lift artwork qualification

Scope: only the twelve exact AD-045 selections. No production activation, rollout, welcome-art change, physical Watch acceptance or links/QR work is included.

## Recorded test boundary

Root's `approved12-core-red-quiescence-20261016.json` records the actual tests-first run: three tests, two expected failures for missing selected coverage/gaps, held-neighbour test passed; lifecycle CLEANED with no cleanup errors. `ApprovedHeldLiftArtworkTests.swift` remains byte-identical to that RED input. The earlier infrastructure attempt did not run tests and is not product RED.

Source/art checks and native/runtime checks are recorded separately below. A pending box is not a pass. Root appends actual exact-head evidence before merge.

- [x] Exact owner selections and merged Git master/prompt hashes pinned in the new manifest.
- [x] Existing deterministic cleaner only; 12 RGBA64 exports, hard alpha and SHA256 verified; source contact sheet independently inspected.
- [x] Core GREEN, catalogue parity and exact shrinking fixture-gap tests in the full host run.
- [x] Full host/source scans at the required integration checkpoint: 4,176 tests in 494 suites passed.
- [ ] Both Phone/Watch native builds, actual bundled assets, iOS ExercisePictureTests (all mapped assets and unknown/nil fallback).
- [ ] Installed app real workout rows and detail navigation: all 12 on Phone and Watch; actual-size clipping/alpha/optical-scale review.
- [ ] Real Phone Log and valid lifting skill detail/navigation for Wrist Roller and Seated Calf Raise.

## Isolated installed-app fixtures

Both platforms use `--ironroad-selected-art ID`, accepting only these exact built-ins: BB792A36, 115CC72C, 86B00DDE, D3095577, 0E4523F4, F51D9080, B3B1D947, 062AB91A, 7DA843A3, 50C613D0, BE3615CF, F3717B0E. Unknown/missing IDs are rejected. Payload names/types follow `qa/fixtures/exercise-templates.json`; sample figures are unscored and labelled artwork review. No account history, reward or artwork selection is changed.

Phone: add `--ironroad-diaries-review-lifts`. The selected-art flag makes launch isolated (no stored credentials, live root refresh or WatchConnectivity). The existing review route presents the shipping PhoneWorkoutDetailScreen with an injected immutable request. Optional `--ironroad-selected-art-surface workout` is the default. Capture the actual exercise row and tap `phone.workout.exercise.0` for its real detail page. The wrapper adds no image rendition or replacement component.

Only IDs 0E4523F4 and 062AB91A accept surfaces `log` and `skill`. The Log surface uses shipping PhoneLogLiftsSection and record navigation. The skill surface uses shipping PhoneSkillDetailScreen, an optional defaulted lift request, existing ledger request, and optional defaulted pause-store injection with its existing clientProvider returning nil. Default production construction is preserved. RefreshSkills is injected as a no-op; the two exact fixture skills are forearms and calves, never arbitrary assignments. Record navigation uses the existing review-history path with sample sessions. Ten full_body templates are deliberately refused on these lifting surfaces because the real server maps no lifting-list skill for them.

The Phone proof's isolated defaults suite has no stored secrets. Its fictional `.invalid` read configuration is never saved; configured reads use injected payloads, no write key exists, and the pause provider is nil. The normal unselected diary review fixture remains unchanged.

Watch: add `--watch-master-proof receipt` and leave surface `workout`. Existing WatchMasterProof settings/hub remain isolated fixtures; its receipt request uses a matching selected-workout ID. Capture the actual 26pt exercise row and tap `watch.workout.exercise.0` for its 34pt hero and sample set. Normal receipt fixture is unchanged without the selected-art flag.

## Evidence, resources and remaining gates

Before any compiler, root reviews and freezes project/source/catalogue/test/release/fixture hashes. Use resource-specific leases and assessed aggregate capacity, retaining the 30GiB native base plus actual peak-growth reserve. DerivedData/packages/results stay in owned external scratch; unavoidable owned simulator data is recorded and cleaned by the native owner.

For every capture record exact source/build head, asset SHA256, device/OS, launch arguments, selected ID, surface and screenshot SHA256. All twelve must be seen in actual installed Phone/Watch workout rows. Representative valid Log/skill cases must include navigation; use actual identifiers and normal app geometry. Inspect equipment/support/limb survival, alpha fringe, clipping and equal optical scale. Native source contact sheets and BFT/bundle checks cannot close runtime gates.

The current Watch UI bootstrap issue remains an explicit infrastructure hold until a distinct admitted attempt reaches and passes product assertions. Physical Watch checks stay deferred. No preview-only substitution clears a real app gate. Root reassessed the evidence cap from the actual full Phone17Pro PNG: 2,756,601 bytes at 1206×2622, with its exact path/hash in the art manifest. Keep all 32 Phone and 24 Watch full original screenshots, without cropping/resizing. Native evidence cap is 128MiB (Phone112MiB + Watch16MiB), derivative/provenance4MiB, aggregate132MiB. The existing 48GiB temporary native admission is unchanged. Preserve exact source masters in Git without further copies.


## Runtime tests and bounded export

`Tests/iOSUITests/IronroadApprovedLiftArtworkAcceptanceTests.swift` defines three real app UI tests: twelve workout rows plus twelve actual exercise-detail navigations/captures; the two legitimate Log rows and record navigations; the two legitimate skill rows and record navigations. Every PNG is the unmodified full XCUIScreen capture with SHA256, actual pixel size, selected ID, surface, exact launch arguments and cumulative byte metadata. The Phone cap is 112MiB. Test methods must run without parallel test workers; the project adapter independently enforces the aggregate quota across processes.

The Watch test draft remains external under the node Scratch `watch-ui-tests-draft/`, pending root review of the separately qualified Watch UI test target. It requires all twelve shipping 26pt rows and actual navigation to their 34pt detail heroes, twenty-four full captures, capped16MiB. No Watch test target or scheme was introduced on this branch.

The frozen lifecycle core limits each evidence exporter callback to64MiB. Keep it unchanged: Phone-A exports only the first six workout row/detail pairs plus both Log/record pairs (16 PNGs, max56MiB); Phone-B exports only the last six workout pairs plus both skill/record pairs (16 PNGs, max56MiB); Watch exports its exact24 names (max16MiB). Copy only those fixed selected names from private budgeted staging; never bulk-copy all output and filter afterward. Root's project adapter verifies cumulative unique native exported bytes (PNG plus provenance metadata)<=128MiB and records actual measured export bytes. The art manifest pins the complete partition. These are prepared tests and budget bounds, not execution results.

Independent source review corrected the Farmers Walk fixture semantics: a sample carried weight is retained, while `isWeightAndReps` is true only for `weight_reps`, matching the actual server rule. Short-distance weighted carries do not claim a weight-and-repetitions payload. The original v1 source freeze remains preserved; v2 binds this correction, native tests, project generation and budget revision.

## Executed host and source qualification

The integrated full host run `9813f585-c674-4029-8b37-a5ac7a96b5ee` passed all 4,176 tests in 494 suites on 16 October, including all three unchanged tests-first artwork tests. Runtime was 472.562 seconds; test execution was 34.082 seconds. The exact source diff and every untracked input were unchanged. The common lifecycle ended CLEANED, primary exit 0, zero cleanup/evidence errors; the owned process group stopped and all four disposable paths were deleted. The bounded host log SHA256 is `495ed255455729b6fe36c6528cd5322be472d35d325c4f31702fde4f37dd4d27`.

The separate protocol-qualified source run passed five generator tests, art validation, two byte-identical normalised project generations and whitespace checks, preserving all 1,873 frozen source/project/catalogue hashes after every step. All five owned process groups stopped and four paths were deleted with zero lifecycle errors. Native builds, actual bundled images and all Phone/Watch runtime captures remain pending. These host/source passes do not close those gates.
