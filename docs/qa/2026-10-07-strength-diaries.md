# Strength standards in diary tiers — issue 10

Implementation node: `ui-strength-diary`, part of draft PR #332 (`sh-detail-screens`). The casket and Collections portions of that PR remain planned. User requested benchmark research, then instructed this chat to fold the standards into the diaries. No merge or live deployment is included in this implementation step.

## Behaviour

- Retire the separate iPhone strength standards section, its view/store and root wiring. Preserve the read API/server endpoint for compatibility.
- Add five ordinary diary tasks: bodyweight bench and 1.5× squat in Barbell Medium; 2× deadlift in Barbell Hard; bodyweight overhead press in Barbell Elite; ten strict unweighted pull-ups in Calisthenics Hard.
- Preserve all existing tasks, movement rules, tier IDs and rewards. Dedicated movement rules retain the standalone standards' strict variants.
- New maximum-estimate tasks use an explicit 2–10 repetition window. Existing estimated tasks retain 2–12. A legacy standalone result from more than ten reps may not complete its new task until a qualifying set exists; the retired display had no separate reward receipt. Existing diary claims must remain intact.
- Historical workout evidence is rejudged against the catalogue; previously claimed rewards must not pay again. New historical task completions may appear once; existing tier push receipts remain authoritative.

## Basis for placement

These are game difficulty choices, not official fitness categories. [Strength Level](https://strengthlevel.com/about) provides bodyweight-specific reference bands; [Kilgore](https://lonkilgore.com/journal/V7/Strength_Standard_Tables-Copyright-2023.pdf) provides a coaching cross-check. The four barbell goals are estimated maximum ratios; the pull-up goal counts actual strict unweighted repetitions. No personalised percentile model or broad rebalance is introduced.

The original TestFlight report is `testflight:local-apple:6817876444:ADCSeUTpEDSCqi5KWb9wc14`, build 3574. Canonical evidence SHA-256: `2680fd9de7756b7d9f22e4111845621f1dac6fce86cacb475f483205ddc43b97`. Raw evidence and the benchmark report remain private in the owning TestFlight scratch run.

## Verification

Independent source review found no outstanding actionable findings. It verified all five placements, canonical identity, rep bounds, body-mass freshness and retained claim identities. SQLite comparison confirms all original 32 movements, 162 tasks, 39 rewards and eight diaries remain unchanged, with exactly five movements and five tasks added. The focused core run passes 86 tests across seven suites, including strict pull-ups with nil/zero, positive, negative and nonfinite weight. Art validation passes.

Native build-for-testing passed. The isolated iPhone 17 Pro / iOS 27 run passed 28 app tests (diary store, diary celebrations, standards API compatibility) and three UI tests (five new rows, no standalone standards block, Achievements return navigation). All five row captures were visually inspected; complete rows remain inside the page. Project regeneration is reproducible and its five script tests pass.

The first full-suite build exposed a Swift Testing macro/key-path assertion compilation error in the new persistence test. Replacing the key-path predicate with an explicit closure preserves the assertion; the full-suite rerun passed 3,811 tests across nine test products with zero failures (exit 0). The retained-claim, history, tier-push and published-content regressions all pass. Expected coverage: catalogue/export parity, strict movement matching, threshold boundaries, rep window, claimed-tier migration, historical evidence, persisted catalogue boot, no duplicate rewards/pushes, ordinary diary task rendering and absence of the old section.

## Release sequence and limits

1. Deploy server support for the new content requirement.
2. Publish the updated checked content catalogue through the supported publishing workflow; an existing published catalogue takes priority over BuiltInContent.
3. Verify live diary responses expose the five task IDs, then ship the app removing the separate section.

This document does not claim those steps occurred. Physical-device verification and live content publication are separate from isolated simulator proof. Feedback remains open until merge and appropriate release qualification.

## Storage

Existing plan worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/sh-detail-screens`. Owned build/evidence scratch: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ui-strength-diary`. SSD UUID verified before writes; initially about 297 GiB external and 77 GiB internal free. Dedicated temporary simulator `0D7D8538-3A2D-4BE3-8EAF-957AA5478F97` uses OS-managed internal storage under standing permission. Retain unique captures/results externally; clean only this run's temporary simulator after verification.

## Simulator evidence

Five captures and SHA-256 provenance are under `design/reviews/2026-10-03-app-audit/after/PC6/strength-diaries/`. They use the existing full-shell review fixture, real catalogue/judge and sample workout evidence, not a production account. The bench, squat, deadlift and pull-up screenshots show historical completion; the overhead-press row shows an unmet target, rep-window detail and ordinary progress.

Native result bundle: `ui-strength-diary/native-tests.xcresult` in the scratch root above. All 122 files (9,276,463 bytes) were hash-verified after transfer from `/tmp/ironroad-strength-diaries-20261007.xcresult`; that owned temporary original was removed. The dedicated simulator used approximately 2.1 GiB of internal storage before the run and is removed after captures; no other simulator is touched.

Roadmap child `ui-strength-diary` is qualified on branch. Parent `sh-detail-screens` remains active for the unimplemented casket and Collections work. The legacy Claude artifact publisher is unavailable in this session; the supported Pages mirror is published through the repository script.

## Unticked copy refinement

User approved replacing the verbose ignored-evidence block with “Unticked · Swipe right to restore” and hiding the repeated task detail in this state. The existing presentation regression failed on both old text and detail, then passed after the change. All 14 focused presentation/copy tests pass; the iOS build passes. The updated app is installed in the retained review simulator D19470F3-252D-4642-B6AB-724EB15BF5A0. Live inspection confirms the concise row and absent duplicate explanation; `unticked-copy.png` and its hash preserve the result. Completion/strike/restore logic is unchanged. Full-suite evidence above covers the preceding implementation; this wording follow-up uses focused verification.

## Merge qualification

User explicitly authorised conflict resolution and merge. Only release notes and roadmap files conflicted with master; all release notes were preserved and the graph was merged using the canonical three-way tool, then regenerated. Independent review found no lost source or roadmap state. The remaining casket/Collections parent node is returned to Designed; only the strength-diary child is completed by this implementation. Combined iOS build passed; full-suite result recorded below when complete.

The first combined full-suite run exposed an existing typography-scan mismatch from merged PR #352. Its notification source was byte-identical to master. Two legacy body/timestamp allowlist sites were relocated with explicit reasons; three stale entries were removed. New unread/transition text uses existing house-font styles, and the existing chevron is sized as an image. No notification layout or receipt logic changed. Independent review confirmed no expanded exceptions. Focused scan and native notification rendering results are recorded after verification.

Final merge qualification: 3811 Swift tests passed (exit 0), typography scan 6/6 passed, and build-for-testing passed. Native notification tests: 16/17 passed initially; one full-window OCR assertion missed a visibly rendered digit. The unchanged isolated test passed on retry. Captured transition pixels were inspected and correct. No assertion was weakened. Xcode's own post-test diagnostic collector for this run was stopped after assertions completed to allow result finalisation; the initial result remains recorded as failed.
