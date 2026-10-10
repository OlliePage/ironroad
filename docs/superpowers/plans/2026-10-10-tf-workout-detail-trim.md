# Workout result sheet carries too much: open on the level-up cards, fold the XP list away

Status: proposed; no implementation or device verification claimed.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 9932471a (origin/master, 10 Oct 2026).
Roadmap node: `tf-workout-detail-trim` (area outcomes, feeds `go-prod-ready`; depends on `tf-workout-muscle-memory-per-skill`).

Related PRs:
- #167 (merged 25 Sep) put the "MUSCLE MEMORY ×2" text tag on the per-skill XP rows. This plan folds those rows away (closed by default) and, once #362 merges, marks the boosted level-up card with its green edge instead.
- #309 (merged 4 Oct) and #351 (merged 7 Oct) trimmed the Adventure Log workout detail. Neither touched this sheet: `git log 40b5e6a3..origin/master -- Apps/iOS/PhoneWorkoutOutcomeScreen.swift` is empty.
- Companion plan `docs/superpowers/plans/2026-10-10-tf-workout-muscle-memory-per-skill.md` (node `tf-workout-muscle-memory-per-skill`) builds the shared muscle-memory border. This plan reuses it, so it lands second.
- Settled decision being revised: `docs/product/2026-09-19-power-and-workout-rewards.md:35-36` ("The receipt leads with skill level-up cards ... then whole-number workout XP by skill"). Ollie's 9 and 10 October answers change the second half for level-up results.

## Evidence

Submission marker and content hash:
- `testflight:local-apple:6817876444:ACmvECFvYGLGMxUk_Kx2q8w` evidence_sha256 `2765b91d209b9932574d8e5e44e5154c9b565594d4546fc4098589924b8bfd4d`

Affected build, device, date, surface: build 3581 (about master 40b5e6a3), iPhone on iOS 27.0.1, 9 Oct 2026 about 14:12 UK. The surface is the full-screen workout result sheet, the one with "Close" at the top left that opens after a workout or from "View result" in the Log.

Observed symptom: the tester says the top and the bottom of this page are not needed and it carries too much information, and asks for the bottom to be cut from the XP breakdown down. The screenshot is scrolled part-way down. "Close" shows at the top left with no "Skip", so the reveal has finished. It shows level-up cards (two cut off at the top, then Hamstrings 36→37 +1 LEVEL, Glutes 39→41 +2 LEVELS and Core 30→32 +2 LEVELS), then the heading "WORKOUT XP BY SKILL" with rows Chest +11,271 XP, Back +24,887 XP, Shoulders +10,228 XP, Biceps +1,264 XP, Triceps +5,143 XP and Forearms +1,264 XP, continuing off-screen.

Reproduction: reported only; not reproduced (plan phase).
Coverage limitations: the screenshot hides everything above the level-up cards and below Forearms. What "the top" means is therefore taken from the code layout below; Ollie wants to see it rendered before choosing (W1).

## Investigation

Verified source (`Apps/iOS/PhoneWorkoutOutcomeScreen.swift` at 9932471a unless stated):
- The sheet is a full-screen cover opened from `Apps/iOS/PhoneRootScreen.swift:486`, and "Close" is the cancellation toolbar item at `:111`. The Log's "View result" button (`Apps/iOS/PhoneAdventureLogScreen.swift:790-803`) opens the same sheet through the outcome inbox.
- `canonical(_:)` (`:242-293`) lays the page out from top to bottom:
  1. The headline card, `presentationHeader` (`:249-251`). An earlier Ollie decision leaves it off a level-up result, so it was absent from this screen.
  2. The Kinetics line (`:252-262`): a coin, "+N Kinetics forged" or "Forge progress saved", and "N Kinetics in your pouch".
  3. Three totals tiles, `outcomeTotals` (`:266`, body `:449-472`): WORKOUT XP, TOTAL LEVEL before and after, and POWER LEVEL before and after.
  4. The Hevy lift counts, `PhoneLiftCountsPanel` (`:269-272`; `Apps/iOS/PhoneLiftCountsPanel.swift:20-48`): an optional milestone banner and a "COUNTS" box. It appears for Hevy workouts only and hides when empty.
  5. The "SKILLS GROWN" level-up cards, `levelRewards` (`:276`, heading `:530`). These are the cards in the screenshot.
  6. The "WORKOUT XP BY SKILL" rows, `skillAwards` (`:278`, heading `:484`, rows `:490-516`), carrying the muscle-memory text tag (`:501-503`, view `:706-728`).
  7. `finalFacts` (`:283`, body `:560-582`): a collapsed "Workout details" section, then the workout title and time.
  8. The action buttons, `outcomeActions` (`:286`): "Continue to reward" or the stored action, plus "Next". The reward screen is reached only through these, so they stay.
- On a result with no level-ups, the headline card shows and the same list is titled "SKILL XP". It is then the only per-skill information on the sheet.
- `AppsTests/iOS/PhoneOutcomePresentationTests.swift:90-145` reads the rendered pixels to check that the muscle-memory text tag appears on the boosted skill's row only. It must be rewritten.

## Ollie's decisions (10 Oct 2026)

Ollie saw renders of today's sheet and of three ways to trim the top (run-dir captures `01`–`06`), then decided:

- W1: remove everything above the level-up cards. That means the Kinetics line, the three totals tiles (WORKOUT XP, TOTAL LEVEL, POWER LEVEL) and the lift counts box with its milestone banner. He added that the lift counts box "was never approved", so it goes everywhere, including the Adventure Log workout detail.
- W2: keep the per-skill XP list, but behind a fold that starts closed. Both folds on the sheet ("Workout XP by skill" and the existing "Workout details") use the same look as Home's XP Forecast dropdown: the stone rail with a dark bevel, a game-font title and a rotating chevron. No new style.
- W2a (10 Oct, later): when a workout raised no levels, the "Workout XP by skill" fold starts open, because the list is then the whole result; with level-ups it starts closed.
- W3: the muscle-memory mark moves onto the matching level-up card as the green edge from PR #362 (`muscleMemoryEdge`). #362 merged on 10 Oct and the edge is now on this branch; the text tag is gone.
- Kept: the headline card on a result with no level-ups, the Workout details content (recorded skill changes and the Kinetics wallet), the title and time, and the Continue/Next buttons.
- Server side stays: the lift counts route and store (`Sources/IronroadServer/WebhookRouter.swift:580`, `SQLiteLiftRecordsStore.workoutCounts`, `LiftRecords.workoutCounts`) and `LiftRecordCopy` are untouched. Only the app stops asking for counts.

Expected behaviour: a level-up result opens on "SKILLS GROWN" and the cards, followed by the closed "WORKOUT XP BY SKILL" fold, the closed "WORKOUT DETAILS" fold, the title and time, and the button. A result with no level-ups shows its headline card, the XP fold already open, and the closed Workout details fold. The Log workout detail no longer shows a counts box.

## Change steps

- [x] 1. W1 renders: today's sheet and options a, b and c, plus the proposed fold closed and open (run dir `captures/result-sheet/01`–`06`). Ollie chose b with the fold.
- [x] 2. Extract Home's XP Forecast fold look into shared phone pieces (`PhoneFoldChevron`, `phoneFoldSurface(seed:)`, `PhoneFoldSection`) and switch Home's block to them, so it renders exactly as before.
- [x] 3. In `canonical(_:)`, remove the Kinetics line, `outcomeTotals` (with `factTile`) and the lift counts panel.
- [x] 4. Put `skillAwards` inside a `PhoneFoldSection` titled "WORKOUT XP BY SKILL" (closed by default; `xpBySkillExpandedInitially` for tests), and move "Workout details" to the same component.
- [x] 5. Delete `Apps/iOS/PhoneLiftCountsPanel.swift`, its use in the Log workout detail (`PhoneAdventureLogScreen.swift:637-639`), the app call `SkillsAPIClient.workoutCounts` and the five `typography-allowlist.txt` lines for that file; regenerate the Xcode project.
- [x] 6. Update every test that expected the removed parts (POWER LEVEL tile, Kinetics line, open XP list) to expect the new layout, and add the fold tests below.
- [x] 7. W3, after #362 merged: `muscleMemoryEdge` (green, 2 pt, `IronroadStyle.progress`) marks the boosted skill's level-up card, and its row in the XP list; `PhoneMuscleMemoryTag` and its typography-allowlist line are removed. Test: `testMuscleMemoryEdgeMarksOnlyTheBoostedSkillsCard` (failed first with no green on Chest's card).
- [x] 8. Update `docs/product/2026-09-19-power-and-workout-rewards.md` with the new receipt order.
- [x] 9. Add a line to `Apps/Shared/releases.json`.
- [x] 10. No accessibility additions (repo rule of 4 Oct 2026); keep `.accessibilityIdentifier` values.

## Acceptance

- [x] A level-up result shows "skills grown" and the fold titles, and no "power level", "workout xp" tile, "kinetics forged" or per-skill XP figure while the fold is closed. This test fails before the change.
- [x] The same result with the fold opened shows every per-skill XP row.
- [x] A result with no level-ups shows its headline card with the XP fold open.
- [x] The Log workout detail never asks for or shows lift counts (the component no longer exists; build proves it).
- [x] `./scripts/test.sh` passes; the iPhone app builds; the outcome presentation suites pass on iPhone 17 Pro, iOS 27.0.
- [x] Captures on iPhone 17 Pro: result sheet with the fold closed and open, and the Log workout detail.

## Open questions

None. W1, W2 and W3 are settled and implemented.
