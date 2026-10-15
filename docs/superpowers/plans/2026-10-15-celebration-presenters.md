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
- Controller owns graph, pushes, PRs and merge. Native compiler/simulator lane is serial.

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
- [ ] Run focused native GREEN and export actual component captures at narrow/wide widths. Inspect images before handing off.

### Task 3: Watch plate and delivery evidence

Files: modify `Apps/watchOS/{WatchLevelUpDialog,WatchLevelUpNotification}.swift`; add focused Watch rendering checks; update current spec, release note and compact qualification receipt.

- [x] Render a shared parchment/bronze medium plate using existing subject icons, house font and supplied canonical copy. Outcome uses its real final level; notifications retain supplied frozen title/body. Preserve native action and haptic boundaries.
- [ ] Build Phone with embedded Watch and Watch test target; run focused tests and export small/wide real production components under the serial lane. No physical device work.
- [ ] Run art, release-note, accessibility-removal and graph freshness checks. Complete host gate once source is stable.
- [ ] Record tested source, logs, actual passing counts, captures and limitations. Controller reviews and handles PR/merge; mark no physical or release proof.
