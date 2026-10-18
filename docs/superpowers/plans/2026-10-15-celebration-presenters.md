# Approved celebration presenters implementation plan

> For agentic workers: use superpowers:executing-plans. The controller approved this plan and owns graph publication, integration and final review.

**Goal:** Deliver approved 01 small notices, 03 framed caskets and 08 Watch plates using real accepted game values.

**Architecture:** Pure ephemeral notice lifecycle and adaptive casket geometry live in app orchestration. Existing mutation owners alone emit equip notices; the ritual reads its confirmed result. Views add native materials around existing canonical icons, casket rig and receipt actions.

**Tech stack:** Swift, Swift Testing, SwiftUI, existing Ironroad assets and RuneScape-UF.

**Spec:** `docs/superpowers/specs/2026-10-03-celebrations-design.md`, with the owner's 15 October approval of 01/03/08. Foundations #404, banner #410 and rosette #411 are existing work, not part of this implementation.

## Global constraints

- No speculative XP, new awards, consumption or acknowledgement changes.
- Current-account accepted mutation responses must actually equip the requested item.
- Lesser/Standard XP comes from a non-duplicate confirmed `LampRitualOutcome`; never its empty-ID prediction.
- Sound and existing haptics remain under their existing owners; add only the missing small bag-wear tap.
- No accessibility additions except test identifiers; no new raster artwork.
- Welcome/character scenes, real-game activation and physical Watch acceptance remain deferred.
- Controller owns graph, pushes, PRs and merge. Native work uses the shared lifecycle, measured capacity/reservations and per-run ownership/leases; no blanket serial lane.

## Review focus

- Accepted HTTP response without the requested equipped item must not celebrate.
- Account changes or backgrounding clear transient notices; retired expiry cannot hide a newer event.
- Read/replay, duplicate lamp receipts and predicted lamp outcomes never announce new XP.
- Zero, one and twelve casket items remain visible at narrow widths; no item appears before the server result.
- Watch Power and long skill/notification copy keep real subject, final level and native dismissal.

### Task 1: Pure notice and layout contracts

Files: create `Apps/Shared/Orchestration/SmallCelebrationPresentation.swift`, `Apps/Shared/Orchestration/RewardCasketLayout.swift` and `Tests/IronroadAppOrchestrationTests/CelebrationPresentationTests.swift`.

- [x] Write tests first for current-version presentation, duplicate rejection, ID-scoped expiry/reset; `SmallCelebrationNotice.lamp(outcome:configurationVersion:)` rejects predicted/duplicate/higher-grade/zero results and formats exact XP; layout tests sweep item counts 0...12 and widths 180/264/342, checking all item centres fit.
- [x] Run the focused host test with node-owned external scratch/cache and jobs 2; preserve RED log.
- [x] Implement the tested pure interfaces, then rerun GREEN.

### Task 2: Native confirmed notices and framed casket

Files: modify `Apps/iOS/{PhoneEquipmentViewModel,PhoneBagStore,PhoneRootScreen,PhoneSealedRewardView}.swift`, `Apps/iOS/LampRitual/PhoneLampRitualScreen.swift`, existing equipment/bag/celebration tests. Create `Apps/iOS/PhoneSmallCelebrationToast.swift` and shared native metal frame.

- [x] Add native tests before integration: accepted real equip emits notice, accepted no-op/refusal/stale responses do not; bag wear follows matching returned slot and no read/unequip replay; existing haptic fixture must return actual equipped state.
- [x] Run native RED checkpoint under the controller's serial lease, recording missing integration API failures.
- [x] Emit `lastSmallCelebration` only after existing ownership/configuration/payload guards; reject unchanged equipment. Add the missing one small bag-wear tap with injected feedback.
- [x] Draw a slim stone pill under the root top rail; observe current notices, expire after two seconds, clear on configuration/scene change. The ritual shows its exact confirmed result after its existing reveal, once per request.
- [x] Add bronze/stone frame around the existing casket and use tested geometry for every awarded item. Keep its approved rig, actual response items, retry, replay and TAKE ALL behaviour.
- [x] The independent Phone slice passed its native/visual gates and merged in #417; workout XP notice merged separately in #419. Their evidence is not Watch acceptance.

### Task 3: Watch plate and delivery evidence

Files: modify `Apps/watchOS/{WatchLevelUpDialog,WatchLevelUpNotification}.swift`; add focused Watch rendering checks; update current spec, release note and compact qualification receipt.

- [x] Render a shared parchment/bronze medium plate using existing subject icons, house font and supplied canonical copy. Outcome uses its real final level; notifications retain supplied frozen title/body. Preserve native action and haptic boundaries.
- [x] At `69c6fe31`, native cfac8bf8 passed the Watch component target with four original 162/198pt plates and a signed generic arm64 Simulator Phone build with embedded Watch. Root+peer reviewed the originals; no physical claim.
- [x] At `69c6fe31`, generator5/art/two byte-equal generations/diff passed; host c280 passed 4,180 tests/494 suites. Canonical162 d1869ee3 and198 7d67f59d passed real scrolling/action→Skills/dismissal with reviewed originals.
- [x] At `f9048e15`, native notification runs `21a87916` (162pt) and `33c2d3ea` (198pt) passed actual scrolling, frozen level-61 copy and the native app-icon default response to the canonical receipt. Root and independent reviewers passed all six originals; failed attempts remain failed.
- [x] The release note and removal of inherited accessibility variants passed the qualified host scan; those inputs are unchanged. The graph is released to branch and rebuilt. Current native floors are 76/60 GiB internally and 130/110 GiB externally; terminal cleanup passed.
- [x] Record tested revisions, actual passing counts, limitations and 16 original captures with hashes in the qualification note. Final exact-head review, push and merge remain controller operations; no physical or release proof is claimed.
