# Approved curtain integration

Owner approval: native v7, “Yeah that looks great”, followed by “Okay let's build it properly and implement it”. AD-037 and celestial material provenance retain the approval separately from physical-device qualification.

## Behaviour

Settings → Atrophy uses the root-owned pause store. A confirmed pause dismisses Settings and closes the curtains; both leaves finish, then the placard begins its entrance after 0.5 seconds. Confirmed Resume opens the curtains. Failed Resume keeps the last-known pause visible with an error. Navigation remains available. Cache restoration, account changes, expiry, Reduce Motion, Low Power and background restoration do not replay the ceremony. Workout imports, rewards and backend pause rules are unchanged.

The approved v7 renderer, shared fold mathematics and Metal shader are byte-for-byte unchanged from commit `2434114400e31fafb803a09156880e063a48d278`. Rejected burgundy and pinprick runtime assets are removed; byte-verified original masters remain in the task archive.

## Production-shell verification

The DEBUG-only `--ironroad-pause-curtain-shell-proof` route uses the actual Settings, store, root shell and curtain with an in-memory API. It independently disables live services, uses isolated defaults and a non-persistent credential writer, and never loads the owner's connection. Release builds contain neither the fake API nor its launch route.

Tested integration source: `8da2287a`. Merge `51e0ce4b` contains only independent lift-badge removal and release/roadmap updates; pause implementation and test sources are unchanged. A fresh Debug build-for-testing passed after that merge. The Release simulator build passed before the independent lift-row merge, with identical curtain and integration sources.

| Check | Observed result |
|---|---|
| Debug build-for-testing and Release simulator build | Passed with Xcode 27.0, build 27A266a and matching Metal compiler |
| Native pause store and launch isolation | 16 tests passed: 9 store tests and 7 avatar/launch-mode tests |
| Pure presentation policy | 7 focused tests passed |
| Shared fold mathematics | 8 numerical tests passed |
| Native curtain component | 4 UI tests passed on iOS 27: tap shield, navigation, large text/Reduce Motion, interruption/reversal |
| Full-shell pause/resume | Passed, including Settings dismissal, Skills navigation, removal of the curtain and Settings toggle returning off |
| Full-shell failed Resume | Passed: visible error, closed curtain, available navigation and Settings toggle still on |
| Full-shell largest text | Passed on an isolated retry: placard and Resume reachable, successful resume removes curtain |
| Art pipeline, project generation and generated roadmap | Passed; project generator's 5 tests also passed |

Native result bundles live under `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pause-curtains-20260928/`: `pause-tests-integration-xcode27.xcresult` contains the passing 16 unit tests; `pause-tests-ios27-curtain.xcresult` contains the passing 4 component tests; `pause-tests-ios27-shell-retry.xcresult` contains the two passing full-shell flows; `pause-tests-ios27-largest-retry.xcresult` is the passing largest-text run. These are mixed-result bundles, not whole-suite passes: retained failures and retries are explained below.

## Independent review and corrections

Architecture, product and data reviewers found no forced correctness defect in the scoped paths. Security review identified that a generic preview settings object could write canonical credentials through Settings → Save. The shell fixture now supplies isolated defaults and an explicit non-persistent profile writer; a native regression test and source re-review passed.

The first full-shell test tapped the centre of SwiftUI's wide switch accessibility row, leaving Pause off. Tapping the actual trailing switch resolved that failure; the two full-shell flows above passed without changing production pause behaviour. Xcode was replaced during qualification; licence acceptance and the matching Metal compiler were needed before builds could resume. The new simulator also had an accessibility initialisation timeout. A bounded restart recovered the standard-text runs. The first largest-text run timed out while querying Settings before any feature assertion; its isolated retry passed in 42.231 seconds after restarting the same simulator.

Design review inspected fresh confirmed-closed, resumed and failed-Resume captures. The navy woven material, two broad folds, natural centre parting, small linen placard, shell pillars and navigation match the approved composition. The expanded error card remains readable and Resume stays visible. Resumed capture has no residual curtain or placard. The largest-text capture preserves all placard text and the full Resume button, without overlap with the resource bar. Existing navigation labels truncate at that system text size; this PR does not change those labels or their layout.

## Evidence, storage and limits

Approved motion and masters: `/Volumes/2TB_SSD_Storage/MacOffload/Archives/ironroad/pause-curtains/2026-09-28/`. Fresh full-shell screenshots: task scratch `captures/integration/shell-retry-images/`, with names and test mapping in `manifest.json`. Build output measures 3.2 GiB and diagnostic captures 94.31 MiB. The adjacent `integration-storage-receipt.json` records ownership, exact external paths, budgets, OS-managed Metal exception and retention. No state-root copies, live API mutations or owner credential writes were performed.

Physical-device frame pacing, thermal cost and VoiceOver focus are not qualified by simulator checks. This work is prepared for PR review; it is not a merge, deployment or physical-phone installation.
