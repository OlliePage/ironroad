# Detail screens in the game's own look: the bag casket, Collections, strength standards in the diaries

**Status:** Built, 22 December 2026 (roadmap node `sh-detail-screens`). The strength standards went into the diaries in October; the casket and Collections follow in December. What was built differs from this brief in three places, noted beside the checklist.

## Summary

Three screens still fall out of the game's stone-and-bronze look into stock iPhone styling. A casket tapped in the inventory should open on the loot-box screen with its lid-lifting reveal instead of a grey "Session drop" sheet. The Log's Collections tab, which today is two links over an empty panel, should open straight onto the item collection with Pets beneath it. And the five strength standards should stop being a separate grey block under the diaries and become ordinary tasks inside the Barbell and Calisthenics diaries' Easy, Medium, Hard and Elite tiers, as Ollie ruled on 4 October. This is audit card PC6 (a "punchcard" in the audit plan: one root-cause fix with a guard test and proof captures). The loot-box screen and reveal already exist, because they shipped for the after-workout path in PRs #310 and #307 (TestFlight build 3573), so this card only brings the inventory path onto them. It waits for nothing unbuilt; the strength-standards half is the largest part, and its tier placement is recorded in the 7 October implementation scope below.

## What the player sees today

All captures are in `design/reviews/2026-10-03-app-audit/before/`. The canvas is https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES, with artboards "Tapping a casket" (the Casket board), "Collections" and "Strength standards".

- **F30**, "A casket opens a stock iOS 'Session drop' sheet." Capture `22-inventory-casket-menu.jpg`. Today a casket in the inventory is opened straight away with no confirmation (`Apps/iOS/PhoneInventoryScreen.swift:366-372`, `use(_:)` calls `clueScrolls.openCasket`), and the answer is shown in `PhoneWorkoutDropResultSheet` (`Apps/iOS/PhoneAdventureLogScreen.swift:1904-1990`), presented as a `.sheet` at `PhoneInventoryScreen.swift:134-136` with the clue casket's eyebrow "CLUE CASKET". The sheet uses a system navigation title "Session drop" and system fonts.
- **F33**, "Opening from the inventory has no reveal; it arrives already open." Same capture. The after-workout screen (`PhoneWorkoutOutcomeScreen.swift:171-201`, using `PhoneSealedRewardView`) shows a sealed chest, waits for a tap, lifts the lid and raises the items. The bag path never shows a sealed chest at all.
- **F45**, "A whole tab spent on two links over an empty panel." Capture `27-log-collections.jpg`. The Log has a third tab, COLLECTIONS (`PhoneLogTab`, `Apps/iOS/PhoneLogLiftsSection.swift:8`; `Apps/iOS/PhoneAdventureLogScreen.swift:210-260`), whose content is `collectionLinks`: two `NavigationLink` rows, ITEM COLLECTION and PETS. The whole thing sits inside `if let itemLog, let pets`, so it renders nothing if either store is absent, and the tab itself is hidden in that case (`:215`).
- **F47**, "Strength standards in stock iOS style under the pixel diaries." Capture `19-challenges-scrolled.jpg`. `PhoneAchievementsScreen` (`Apps/iOS/PhoneDiaryViews.swift:128-215`) lists the diaries, then appends `PhoneStrengthStandardsView` (`Apps/iOS/PhoneStrengthStandardsView.swift`, 163 lines) with system fonts, `Label(systemImage:)` and a dense rules paragraph (lines 57-71).

The canvas notes for these boards read, in Ollie's wording: "Loot box screen shipped, bag sheet remains" (Casket); "A whole tab spent on two links" (Collections); "folding into the diaries (your ruling) not started" (Standards).

## Ollie's decisions

- 4 October 2026, on strength standards: "strength standards should be folded into the easy/hard/elite etc achievement diaries. they should not be kept separate or made known as being separate"
- 4 October 2026, on fragments: "pass on fragments for now. not a priority piece of work". Fragment names (F32) stay parked; do not touch them here. (Fragment artwork already shipped in #308 for F31.)
- 3 October 2026, on rejected ideas: no "fragment-unlocked grid styles", and no tabs inside the inventory. Collections must not become inventory tabs.
- 3 October 2026: Old School RuneScape conventions are intended. An OSRS clue casket is opened with a plain Open; the reveal on top is the shipped loot-box animation.
- Concept feedback and the show-don't-tell rule apply: few words, illustrated frames.

## What to build

**1. A casket opened from the inventory uses the loot-box screen (F30, F33).**

Tapping Open on a casket presents the loot-box reward screen with the casket still sealed, tapping the chest plays the existing reveal, and the items rise out of the opening. Nothing opens until that tap, so the "Open" in the menu and the reveal are one gesture [ASSUMPTION: the menu's Open leads to the sealed chest and the player taps once more; if Ollie wants a single tap, the screen can begin opening on arrival].

Technical approach, all reusing what shipped:

- `PhoneSealedRewardView` (`Apps/iOS/PhoneSealedRewardView.swift:41`) already takes a `SealedRewardReveal` (`Apps/Shared/Orchestration/SealedRewardReveal.swift:9`), whose `Casket` enum has both `.loot` and `.clue`; `SealedRewardRevealCopy.heading` already says "CLUE CASKET" for `.clue` (`:106-109`). Build the reveal with `SealedRewardReveal(reward: .sealed(dropID: workoutID, clueCasket: true))`, where `workoutID` comes from the bag entry's `.casket(workoutID)` kind (`Apps/iOS/PhoneClueScrollStore.swift:85`).
- The state machine (`beginOpening`, `finish`, `fail`) and the open call already exist for the after-workout screen: `openReward(of:)` in `Apps/iOS/PhoneWorkoutOutcomeScreen.swift:358-390` shows the exact sequence (begin, request, finish or fail, haptic only when the server just opened it, then refresh the item log for "new entry" banners). Extract that sequence so both screens share it rather than copying it.
- `PhoneClueScrollStore.openCasket` (`:84-113`) currently opens the drop, marks the bag entry opened and publishes `openedCasket`. Split it so the screen drives the open and the store only reconciles the bag once the answer arrives, keeping its existing guards (scope identity, `generation`, `openingIDs`, missing write key message).
- Present the screen without a system sheet. The repository already has an in-panel precedent: `PhoneClueScrollParchment` is drawn as an `.overlay` in `PhoneInventoryScreen.swift:128-132`. Replace the `.sheet(item: $clueScrolls.openedCasket)` at `:134-136` the same way. The Log row's drop sheet at `PhoneAdventureLogScreen.swift:164-169` is the same stock sheet; move it onto the same screen in this card so `PhoneWorkoutDropResultSheet` can be deleted [ASSUMPTION: Ollie wants the Log's past-drop rows to look the same as the bag; the register only names the bag path].
- Keep `PhoneDropCasketIcon` (`PhoneAdventureLogScreen.swift:1875-1900`) for rows that show a past drop as a still lit casket.

**2. Collections is a real screen (F45).**

The COLLECTIONS tab opens directly onto the item collection (the "5 / 69 collected" screen the audit marked as working) with a Pets section below it, each section drawn in the game's own frame. Neither section depends on the other store being present: if the pet store is missing, items still show, and the reverse. The two link rows and their SF Symbol icons disappear (the pixel-icon half is in draft PR #317).

- The item collection is `PhoneItemLogScreen` (`Apps/iOS/PhoneItemLogScreen.swift`); Pets is `PhonePetsScreen`. Both are currently pushed with `NavigationLink` and `phoneShellNavigationDepth(firstPush)`. Compose them as two sections of one scrolling screen, or the item collection with a "Pets" header row that scrolls to the second section; the concept board shows the former [ASSUMPTION: read the Collections board before choosing].
- `PhoneItemLogScreen` also shows its entry detail in a `.sheet` with `.presentationDetents([.medium])` (`:36-39`). That is another stock sheet inside the same screen; give it the in-panel treatment as well.
- Reference implementation: closed PR #286 has `LogCollectionsPresentation` (in `Apps/Shared/Orchestration/LogLiftsPresentation.swift:134` on its branch) and `InFrameDetail` in `Apps/iOS/WorldMap/PhoneShellNavigationDepth.swift:113-152`, with `Tests/IronroadAppOrchestrationTests/LogCollectionsPresentationTests.swift` and `Tests/IronroadCoreTests/PresentationScanTests.swift`. `/Users/olliepage/Developer/ironroad/.claude/state/audit-branch-comparison.md` judged the Collections work good, the generic overlay medium-risk, and the scan's line-content allowlist (which fails on stale entries) the better design. Port by reading, since that branch was written against an older master.
- Existing UI test to update: `testCollectionsAndPetsBelongToLogAndReturnToTheirSection` (`Tests/iOSUITests/IronroadUISmokeTests.swift:142-166`), which currently expects the two link buttons.

**3. Strength standards fold into the diaries (F47).**

**Implementation scope, 7 October:** the owner requested issue 10 be completed after a benchmark review. Only this strength-diary section is being implemented in this pass; the casket and Collections sections remain planned. Source-backed comparisons inform the placement below, but these are Ironroad game tiers, not claims of an official fitness classification.

| New diary task | Tier |
|---|---|
| Bench press: 1.0 × body mass estimated maximum | Barbell Medium |
| Back squat: 1.5 × body mass estimated maximum | Barbell Medium |
| Deadlift: 2.0 × body mass estimated maximum | Barbell Hard |
| Overhead press: 1.0 × body mass estimated maximum | Barbell Elite |
| Ten strict unweighted pull-ups in one set | Calisthenics Hard |

The review uses [Strength Level's methodology](https://strengthlevel.com/about) and movement-specific bodyweight tables, cross-checked against [Kilgore's published standards](https://lonkilgore.com/journal/V7/Strength_Standard_Tables-Copyright-2023.pdf). These five milestones are not equally demanding. Existing tasks, tier IDs and reward rows remain unchanged; this is not a full rebalance or personalised normative scoring rollout. The new estimated-max tasks use an explicit 2–10 repetition limit; existing diary estimates retain their current range. Preserve strict variants and canonical exercise identity. Already-claimed rewards stay claimed, without a second payout.

Release sequence: deploy server support for the new content requirement, publish the updated content catalogue, then ship the app that removes the separate standards screen. Built-in content alone does not replace an established server's published content. This PR does not claim those live release steps occurred.


The "Strength standards" block, its refresh button and its explanatory paragraph go. The five standards become tasks in the existing diaries, shown in the diary page's tier lists with the same rows, bars, evidence lines and rewards as every other task, and with no mention that they were ever separate. The headline "N of 5 confirmed" counter is dropped.

The five standards are defined in `Sources/IronroadCore/StrengthStandards.swift:154-215`: Bodyweight bench (1.0 times body mass), Bodyweight overhead press (1.0), 1.5 times squat, 2 times deadlift, and Ten strict pull-ups. They are judged on an estimated one-rep max from a working set of at least two repetitions against the body mass on the day of the lift, with stale body mass greying out instead of awarding.

The diary engine can already express all five without new requirement kinds. `DiaryRequirement.estimatedMax(matcher, bodyMassRatio:)` is the same Epley estimate against body mass (`Sources/IronroadCore/Diaries/DiaryRequirement.swift`), and `repetitionsInSet` covers the pull-up. Diary tasks are rows in `content/ironroad-content.sqlite`, edited as described in `docs/operations/content.md` (the file is committed together with the regenerated `Sources/IronroadCore/Content/BuiltInContent.swift`). The existing Barbell diary already holds the neighbouring tasks, for example Medium "Squat your body mass for five repetitions in one set" and Hard "Reach an estimated one-rep max of 1.75 × body mass on the squat". Calisthenics holds Medium "Do five pull-ups in one set" and Hard "Do 15 pull-ups in one set".

Work:

- Add five rows to the `diary_task` table (Barbell for the four lifts, Calisthenics for the pull-up), with wording in the diary style ("Reach an estimated one-rep max of 1.5 × body mass on the squat."), and keep the strict-variant matchers from `StrengthStandardsRegistry` (for example, the strict pull-up excludes kipping, assisted, weighted and chin-ups) so a task never ticks on a lift the standard rejected.
- Use the researched game-tier placements recorded above. Preserve existing claimed-tier receipts when new tasks join a tier, and cover historical completion, later completion and duplicate reward requests with persistence tests.
- Retire the screen: delete `PhoneStrengthStandardsView`, `PhoneStrengthStandardsStore` and their wiring in `PhoneAchievementsScreen` (`PhoneDiaryViews.swift:180`), `PhoneRootScreen.swift:47,163`, `PhoneDiaryReviewScreen.swift:18`, and `PhoneStrengthStandardsPresentationTests.swift`. Keep the API compatibility cases in `AppsTests/iOS/PhoneStrengthStandardsTests.swift`, the server's `GET /strength-standards` route and `SQLiteStrengthStandardsStore` for older clients.
- The reference branch (#286) did the opposite of Ollie's ruling: `Apps/iOS/PhoneStrengthStandardsView.swift:1-30` there is a single "STRENGTH STANDARDS" entry row beside the diaries. The comparison file flagged this as a design change Ollie had not seen, and his 4 October ruling now rules it out. Port only its pixel-row styling ideas, not its entry point.
- The explanation that "No assessed lift yet" gave no reason when only dumbbell sets were logged (F48) belongs to `sh-energy-truth`; here, make sure the task's evidence or progress text can carry a reason line, so that node can fill it in.

## Out of scope

- Fragment names (F32), parked by Ollie.
- Fragment artwork, already shipped (#308), and catalogue pictures such as the barbell tile (F46, node `it-catalogue-drops-and-art`).
- Changing the loot-box animation or the after-workout flow, which are finished.
- Any accessibility work (CLAUDE.md): no VoiceOver labels or larger-text layouts; keep `.accessibilityIdentifier` only.
- A trophy room, inventory tabs, a Workshop tab, or a fragment-unlocked grid style (all rejected).
- Moving the other stock sheets in the app (the plan's allowlist covers them as they are reached).

## Depends on and blocks

- Depends on `sh-audit-punchcards` (merged) and on the shipped loot-box screen (#310, #307).
- Coordinate with draft PR #317 (house pixel font, F44's pixel icons for Collections rows) so the two do not rewrite the same Collections rows.
- Coordinate with `sh-energy-truth` (F48's dumbbell explanation) and PR #318, whose branch edits `PhoneStrengthStandardsView.swift:16` and `PhoneDiaryViews.swift` (copy only) before this card deletes them.
- `nt-celebrations` (designed, `docs/superpowers/specs/2026-10-03-celebrations-design.md`) places the casket inside the stone-and-bronze frame; this card is the bag-path half of that and should be reconciled with it, not duplicated.
- Blocks `qa-audit-closeout` for F30, F33, F45 and F47.

## References

- Register: `docs/product/2026-10-03-app-audit-register.json` (F30, F33, F45, F47; root R6; F47's font half sits with PC1).
- Plan card PC6, "An in-frame container for detail screens": `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md`. Guard: `PresentationScanTests` fails on a new `.sheet(` or `.fullScreenCover(` in player code outside a shrinking allowlist; a test checks Collections is never empty when a store is missing. Proof: recapture Collections, the standards and the casket.
- Product decisions: `docs/product/2026-09-22-collections-achievements-and-quests.md` (strength standards are achievements, beside the diaries), `docs/product/2026-09-22-diaries.md`, `docs/product/2026-09-28-diary-rebalance.md`, `docs/superpowers/specs/2026-09-22-diaries-design.md`, `docs/operations/content.md`, `docs/superpowers/plans/2026-09-05-strength-standards.md`, `ironroad-app-spec.md` (strength standards and collection log sections).
- Captures: `design/reviews/2026-10-03-app-audit/before/22-inventory-casket-menu.jpg`, `27-log-collections.jpg`, `28-item-collection.jpg`, `19-challenges-scrolled.jpg`, `10-diary-visit-2of3.jpg`; runbook `design/reviews/2026-10-03-app-audit/capture-runbook.md`.
- Canvas boards: "Tapping a casket" (`Casket.dc.html`), "Collections" (`Collections.dc.html`), "Strength standards" (`Standards.dc.html`) at https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES; local copies in the scratchpad project folder named in the shared writer context. Casket board frames, in words: the stock sheet, the cardboard-box fragment icon (now fixed), unclear fragment names (parked), and an already-open casket with no reveal. Collections board frames: chevrons outside the cards (fixed), outline icons, two rows over an empty panel, a missing barbell picture, and the "5 / 69 collected" screen marked as working. Standards board frames: stock iOS under the pixel diaries, "No assessed lift yet", and the diary list marked as clear and on-style.
- Reference implementation: closed PR #286, `origin/claude/eloquent-mccarthy-pzms2x`, files named above.
- Shipped loot-box files to reuse: `Apps/iOS/PhoneSealedRewardView.swift`, `Apps/Shared/Orchestration/SealedRewardReveal.swift`, `Apps/iOS/PhoneWorkoutOutcomeScreen.swift`, `Tests/IronroadAppOrchestrationTests/SealedRewardRevealTests.swift`.
- Roadmap: nodes `nt-reward-reveal`, `it-collection-log`, `pr-strength-standards`, and the paused `sh-in-frame-standards-collections` (folded into the punchcards plan).

## Acceptance and proof

- Tapping Open on an inventory casket shows a sealed chest in the game's frame; tapping it plays the lid-lifting reveal and the items rise; the result is added to the inventory once, and a repeat open does not double-credit. A missing write key shows the existing error copy.
- The Log's Collections tab shows the item collection and Pets in the game's look, with no link rows; with either store missing the other still shows.
- There is no "Strength standards" block, heading or "N of 5 confirmed" anywhere. The five standards appear as tasks in the Barbell and Calisthenics diary pages, retain strict movement identity, use the explicit 2–10 repetition estimate window above, and count towards tier progress.
- Guards (each fails if the problem returns): `PresentationScanTests` over `Apps/iOS` for `.sheet(` and `.fullScreenCover(` with a shrinking allowlist (this removes the casket sheet, the Log drop sheet and the item-log detail sheet from it); a unit test that a sealed clue casket reveal goes sealed, opening, opened through the shared sequence; a unit test that the collections presentation shows each section when the other store is missing; a diary-content test that every one of the five former standards has a task whose matcher rejects the variants `StrengthStandardsRegistry` rejects (kipping, assisted, sumo, and so on); a scan that no player-facing string contains "Strength standards".
- After captures, saved to `design/reviews/2026-10-03-app-audit/after/PC6/` using the capture runbook: the sealed casket, mid-reveal and settled; Collections with both sections; Barbell and Calisthenics diary pages showing the folded tasks.
- Release-log lines in `Apps/Shared/releases.json`, each 100 characters or fewer: "Caskets opened from your inventory now lift their lid with the loot-box reveal." and "Strength standards now count as tasks inside the achievement diaries."

## Remaining question outside this implementation

- Should the Log's past-drop sheet (the row in the workout log) also become the loot-box screen, or only the inventory? This brief assumes both.

## Checklist

- [x] Claim the node (`python3 tools/roadmap/claim.py sh-detail-screens "..."`) and check the state of #317, #318 and `nt-celebrations`.
- [x] Extract the shared open-and-reveal sequence from `PhoneWorkoutOutcomeScreen.openReward(of:)`; split `PhoneClueScrollStore.openCasket` so the screen drives it; test the clue-casket state machine. (`SealedRewardOpening`, `SealedRewardOpeningTests`. A failure now stands under the chest; there is no alert.)
- [x] Present the reward screen from the inventory and the Log in-panel; delete `PhoneWorkoutDropResultSheet` and its two `.sheet` calls. (Leaving while the chest opens keeps what was found and says nothing more.)
- [x] Rebuild Collections as one screen of two sections, independent of each other; move the item-log detail sheet in-panel; update the UI test. (Pets' detail moved in-panel too.)
- [x] Add five diary tasks to `content/ironroad-content.sqlite` and regenerate `BuiltInContent.swift`; claimed-tier regression tests added (execution recorded in the issue-10 QA receipt).
- [x] Remove the standards screen, store and wiring; retain the read API and its compatibility tests.
- [x] Add `PresentationScanTests` with a shrinking allowlist.
- [ ] Update the register statuses for F30, F33, F45, F47, with the captures below.
- [ ] Take the after captures into `design/reviews/2026-10-03-app-audit/after/PC6/`.
- [ ] Add the release-log lines, ship a TestFlight build, update the audit canvas, release the roadmap node.
