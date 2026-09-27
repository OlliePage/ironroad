# Roadwarden implementation checkpoint

## Status

**24 September continuation:** the native implementation merged in PR #101. Xcode and iOS/watchOS simulator runtimes are now available; the earlier toolchain blocker below is historical. The new finish/acceptance pass is on `Codex/roadwarden-completion`; see [its current evidence](../../design/reviews/2026-09-24-roadwarden-native/README.md). Staff continuity is now explicitly RIGHT hand throughout, LEFT farewell wave; the old transfer requirement is superseded. Live activation remains off.

The server, on-device proof coordinator, native encounter views and bag read path are implemented on `Codex/roadwarden-native`. **This is an unfinished, gated implementation checkpoint, not a production release.** Live activation remains off. Nothing was deployed or installed on a device.

The [implementation brief](../product/2026-09-15-roadwarden-implementation-brief.md) is preserved verbatim. The original art pack remains unchanged in the primary checkout. PR #93 remains open; its core rules were integrated locally at `fee550b` as this work's prerequisite. The remote PR was not merged.

## What changed

| Area | Implementation |
|---|---|
| Rules | Reuses PR #93's target ladders, arrival draw, cooldown, stretch, lamp grades and cosmetic probability. No live scoring or calibration numbers changed. |
| Server | Authenticated `/events`, `/events/capability` and `/events/{id}/complete`; migration v39; per-user records and actual reward receipts. Both server and device capability must permit arrivals. |
| Arrival | A recorded eligible Endurance derived award may issue Roadwarden. Only this visitor's supported Health path is exposed by the new integration. |
| Evidence | Health distance is read on device. Separate outings use maximum progress, not addition. A qualifying proof waits for its exact accepted derived award. No distance, duration or heart-rate measurements enter the completion request. |
| Completion | Stable event, award and reward transaction identities; accepted proof and inventory adjustment commit together. Repeated evidence and presentation actions never reroll or grant again. |
| Recovery | Protected account-scoped proof outbox, cached canonical visit, monotonic expiry, saved reveal stage and return destination. Completed rewards remain discoverable after expiry and relaunch. Permanent proof rejections retain their original bytes and status without blocking independent or replacement evidence; transient failures remain queued. |
| Phone | Arrival banner, encounter, challenge, parchment board, pending/verified distinction, stamp, casket, exact lamp name, optional boots and farewell. Native controls and system fonts. |
| Inventory | Canonical `/bag` stacks join existing equipment and Kinetics in the 28-slot arrangement. An overflow list retains detail and equipment actions beyond those slots. Worn copies are subtracted from Bag, with spare copies retained. Inspection consumes nothing. |
| Quiet state | Quests shows the quiet notice board; expired live notices disappear silently. No clue scroll is moved into Quests. The separate clue-scroll-in-Bag UI node remains unfinished upstream. |

## Reward storage decision

The design originally suggested `session_drop`. That table uniquely keys `(user_id, workout_id, item_id)` and owns its own opening state. Reusing an existing proof award's row could collide with an ordinary lamp or reopen an already-open bundle.

`random_event_reward` therefore records event-specific provenance and the completion transaction uses existing `bagAdjust` inventory logic. No synthetic workout is created; ordinary drop bundles and XP history are unchanged. A completion racing another late visit rechecks cosmetic ownership inside the transaction. Completed responses report what was actually granted, so an already-owned cosmetic does not receive a second reveal.

## Completion and expiry

The event's server-issued arrival/departure dates are authoritative. The proof's whole outing must start at or after arrival and end strictly before departure. A byte-stable qualifying proof may arrive late after an offline interval. This preserves an earned entitlement without extending the qualifying interval. New live visits may issue after expiry; their rewards remain independent.

The phone uses the server clock anchor plus elapsed monotonic time while running. A backwards clock across relaunch hides an uncertain active visit until refreshed. Completed events do not expire. The server checks user, source, formula version, timestamps and the accepted Endurance derived award; the actual distance judgement remains a trusted on-device attestation, following the existing derived-award trust boundary.

## Verification completed

| Check | Result |
|---|---|
| Full portable Swift suite | 2,214 tests in 257 suites passed on the Command Line Tools Swift 6.2.3 toolchain. |
| Event server, persistence, Health proof and migration | 17 focused tests passed; includes duplicate proof, unsupported proof, expiry, late retry and already-worn cosmetic. |
| Presentation policy | Five tests passed: safe arrival, unverified reward guard, standard/rare sequence and 5.2/7.1/8.4 km display semantics. |
| Phone coordinator/bag host checks | Actual coordinator and persistence compiled with Swift 6 using small platform dependency stand-ins; offline recovery, cancellation, identity switching, delayed proof and five permanent/transient rejection scenarios passed. Nine focused portable Bag/Health tests also passed. This is not native HealthKit execution. |
| iPhone source | Full application Swift source type-checked against the actual iPhoneOS 26.5 SDK in Swift 6 mode. This does not prove linking, asset compilation, installation or rendering. |
| Player copy | 142 literal strings from the new presentation/store surfaces scanned against prohibited whole words and 464 captured exercise names; zero matches. Core-generated visitor copy is covered by the existing PR #93 tests. |
| Assets | All 12 delivered PNG paths and SHA-256 hashes verified against the derivative manifest. Seven runtime candidates and five review-only layer candidates. |
| Independent review | Final bounded source re-review reports no remaining actionable findings. Expired proof retry, account isolation, canceled refresh replacement, overflow actions and rejected-proof isolation were corrected; worn inventory projection was also reviewed. |

Local logs are retained in this worktree's `.claude/state/roadwarden-*.log`, `phone-host-checks.log`, `roadwarden-copy-scan.json` and `roadwarden-independent-review.md`. They are qualification evidence, not runtime input.

## Outstanding acceptance gates

1. **Native build and execution:** Xcode's licence is now accepted, but `xcodebuild` cannot find an eligible iOS destination because its iOS platform/runtime installation is incomplete. Only WatchOS 26.5 runtime is registered. Internal free space measured 17–19 GiB during this run; the repository's below-20-GiB rule prevented installing the large missing platform. Build scratch is on the verified external SSD.
2. **No native recording or screenshots yet:** the required film and direct comparison with the sixteen supplied references have not been produced. Native presentation tests were added but not executed. Nothing in this report substitutes an art-pack animatic or host test for the requested native recording.
3. **Animation production work:** the runtime character is a cleaned full cutout. Cloak/arm, painted-through background and foreground candidates exist but are not yet registered into a production rig. Staff plant, cloak follow-through, layered parallax and the explicit farewell staff transfer still need assembly. The casket base/lid are separated, but their hinge/contact registration remains provisional. See the [asset handoff](../../design/reviews/2026-09-15-roadwarden/assets.md).
4. **Asset export:** assign explicit sRGB profiles, produce optically checked 48/96/144-pixel item derivatives and check memory/performance. Current source-sized phone candidates have no embedded ICC profiles.
5. **Physical/visual accessibility:** execute the added native tests and verify narrow phones, maximum Dynamic Type, VoiceOver focus, retained scroll position, safe areas, Reduce Motion and background interruption. Source type-checking does not establish these results.
6. **Linux/container gate:** pinned Linux Swift 6.2.4 and the production Docker image remain unqualified on this change. The installed Docker client had no usable daemon; no production service was restarted to obtain one.
7. **Activation:** retain the default server gate until native, asset, proof and inventory acceptance are complete. Any later deployment/device install is separate from this checkpoint.

## Continuation

Keep this worktree and its isolated branch. First complete the iOS platform setup once internal storage reserve permits it, then run the generated project's iPhone/Watch build gates and `PhoneRoadwardenPresentationTests`, `PhoneRandomEventStoreTests`, `PhoneBagStoreTests` and the cardio acceptance tests. Capture all encounter branches through the actual native views. Assemble and verify the layer rig against the supplied art references before calling the feature production-ready. Re-run the pinned Linux/container gates, update the evidence and roadmap, and leave the PR open for user review.

## Retention receipt

Owner: this Roadwarden task, 2026-09-15. Worktree: `/Users/olliepage/Developer/ironroad/.claude/worktrees/roadwarden-native`.

Rebuildable artifacts are under `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-native`: Swift build 2.5 GiB, Xcode dependency checkout 745 MiB, native type-check modules/cache 102 MiB, pinned XcodeGen 18 MiB at measurement. Volume UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` was verified writable with about 969 GiB free before creation. Swift/Xcode scratch directories were excluded using supported Time Machine controls; the unique worktree was not excluded.

No production database, credentials or agent state were copied. Synthetic host fixtures and their temporary executable were removed by their owning phone subtask after checks. Final artwork and five unique review candidates are durable PR deliverables, not disposable cache. Retain failed qualification scratch until the missing native gate is resolved; review cleanup at continuation and no later than 2026-09-29. Durable evidence remains with this PR for at least 90 days. No other task's artifacts were removed.
