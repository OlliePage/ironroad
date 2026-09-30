# Approved curtain integration

Owner approval: native v7, “Yeah that looks great”, followed by “Okay let's build it properly and implement it”. AD-037 and celestial material provenance retain the approval separately from physical-device qualification.

## Behaviour

Settings → Atrophy uses the root-owned pause store. A confirmed pause takes effect immediately and leaves Settings open. Its curtain event waits until the player returns to the world and the shell panel has completely disappeared; both leaves finish closing, then the placard begins its entrance after 0.5 seconds. Confirmed Resume opens the curtains. Failed Resume keeps the last-known pause visible with an error. Navigation remains available. Cache restoration, account changes, expiry, Reduce Motion, Low Power and background restoration do not replay the ceremony. Workout imports, rewards and backend pause rules are unchanged.

The approved v7 artwork, fold mathematics and Metal shader are unchanged from commit `2434114400e31fafb803a09156880e063a48d278`. The later visibility gate changes when motion begins, preserving the approved fold geometry, timing and placard delay. Rejected burgundy and pinprick runtime assets are removed; byte-verified original masters remain in the task archive.

## Original integration verification (before the sequencing follow-up)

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

## Settings-return sequencing follow-up

Owner requested that the whole close be visible on returning to the main world, rather than starting behind Settings. Settings now stays open after a successful Pause. The root retains panel visibility until `PhoneShellOverlay` calls its guarded dismissal completion, including its 0.45-second reveal animation. Only then does the curtain consume the confirmed user event and start the unchanged close. Moving between shell panels keeps the event waiting.

The store retains its last successful mutation UUID across refreshes and failed undo attempts. Each renderer consumes that UUID once; account changes and lifecycle invalidation still clear it. Pausing then successfully resuming before leaving Settings produces no curtain or invisible opening tap shield. Restoration, Reduce Motion, Low Power and inactive-scene settling retain their prior behaviour.

The regression tests failed against the old behaviour: the shell immediately dismissed Settings; the store cleared its successful UUID on refresh/failed undo; and the component actually rendered cloth while its world was hidden. The component fixture deliberately keeps the underlying world in the accessibility tree, so this checks rendering rather than mistaking accessibility hiding for deferral. Red receipts are `pause-tests-deferred-red.xcresult` and `pause-tests-deferred-policy-red.xcresult`, with matching logs in task scratch. The updated Debug native build passed (`native-build-deferred-green.log`). The focused interaction results and simulator limitations are recorded below.

Independent review of the visibility handoff, UUID lifetime, rapid navigation and cancelled pause found no remaining source blocker. No artwork, fold projection, animation duration or placard-delay change was made.

The first follow-up run passed all 10 store tests and all 6 component tests, including actual deferred rendering and on/off cancellation. Its failed-Resume shell test also passed. Largest text hit a simulator accessibility-query timeout; the round-trip check exposed an additional handoff gap: world controls were accessibility-visible at logical panel dismissal while the panel's touch shield remained through the closing animation. Both world accessibility and hit testing now wait for the same completion as the curtain. The round-trip test waits for Resume's real availability after closing Skills. This was independently reviewed and the native rebuild passed (`native-build-deferred-handoff.log`). The earlier green-attempt result bundle did not finish writing metadata after test completion, so individual passes are evidenced by `logs/native-tests-deferred-green.log`, not claimed as a successful whole-bundle run. All earlier logs and incomplete receipts are retained.


## Review-video entrance correction

The owner identified that the review MP4 jumped from an open doorway to curtains already covering most of the world. Frame-by-frame comparison located a timestamp defect in the original native recording: after source frame 84 (1.545 seconds), 16 stale doorway-only frames carried future timestamps up to 2.833333 seconds; frame 101 returned to 1.583333 seconds. The original review conversion discarded early motion frames to satisfy that non-monotonic timeline.

The original raw capture does contain progressive entry from both side edges on both closes. A corrected encoding excludes only stale source frames 85–100 (zero curtain coverage at the outside edges), preserving every source animation frame and its timestamp before 60-fps conversion. Remaining input and output timestamps are monotonic. Early output frames show about 2.9%, 6.0%, 8.9% and 12.0% blue coverage at 1.83, 1.90, 1.97 and 2.03 seconds respectively; the doorway banners contribute approximately 1.1% even before cloth appears. The largest sampled coverage increase per frame during the first close is 3.1 percentage points. Visual inspection confirms narrow cloth enters at the outer edges.

Corrected preview: task archive `curtain-preview-v7-timestamps-corrected.mp4` (2,182,664 bytes). Adjacent `preview-repair-v7.json` records source/output hashes, filter and measured evidence. Both original files are retained. This is a repaired encoding of the original capture, not a recapture or physical-device frame-pacing qualification. No renderer, artwork or fold timing was changed in response to the damaged video.


The isolated round-trip retries exposed an XCTest hit-point issue after dismissing Skills: the live screenshot showed the panel gone and Resume fully visible, but `isHittable` remained false. A diagnostic coordinate tap at Resume's centre successfully opened and removed the curtain; the only remaining assertion failure was the previously captured `isHittable` result. The final regression test therefore waits for the overlay to leave the accessibility tree and for Resume to reappear after the root dismissal gate, sends a real coordinate touch, and checks both curtain removal and the Settings toggle returning off. This preserves the end-to-end behavioural checks without treating a simulator hit-point report as a product failure. No speculative shell or curtain change was made for that diagnostic. The explicit live screenshot also established that the earlier test recording's final Skills frame was stale.

Diagnostic receipts: `pause-tests-deferred-roundtrip-isolated.xcresult`, `pause-tests-deferred-roundtrip-diagnostic.xcresult`, and `pause-tests-deferred-touch.xcresult`; matching logs and bounded screenshot/hierarchy exports are retained in task scratch. The final test rebuild passed (`native-build-deferred-final.log`).

Final standard-text round trip passed in `pause-tests-deferred-final.xcresult` with runner exit 0: Settings remained open after confirmation; returning exposed the full close; Skills opened and closed; a real Resume touch removed the curtain; reopening Settings confirmed Pause off. A subsequent test-only refinement changes the immediate Resume existence assertion to a bounded existence wait at the same handoff; production sources are unchanged.

Largest-text shell test also passed (38.355 seconds, zero failures) in `pause-tests-deferred-largest-final.xcresult`, covering reachable placard and Resume followed by curtain removal. Across bounded runs, the follow-up has passing evidence for all 10 store, 6 component and 3 shell paths. Failed/incomplete retries remain documented; this is not a claim of a single clean aggregate run. The new follow-up was Debug-built; Release evidence belongs to the original integration baseline above.

Merge `4b1633a7` reconciles current master: unrelated lamp recovery and strength-standard stores/routes, regenerated Xcode project, and generated roadmap pages. The curtain/store/shader implementation is unchanged by the merge. A fresh Debug build-for-testing on that merged source and the final bounded-existence test refinement passed (`native-build-deferred-merged.log`, exit 0). Project-generation check (5 tests), art validation and diff whitespace checks passed after the merge.
