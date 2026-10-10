# Workout result sheet carries too much: trim it to the level-up cards

Status: proposed; no implementation or device verification claimed.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 9932471a (origin/master, 10 Oct 2026).
Roadmap node: `tf-workout-detail-trim` (area outcomes, feeds `go-prod-ready`; depends on `tf-workout-muscle-memory-per-skill`).

Related PRs:
- #167 (merged 25 Sep) put the "MUSCLE MEMORY ×2" text tag on the per-skill XP rows. This plan removes those rows from level-up results and replaces the tag there with the green border built in the companion plan.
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

- W1, which part of the top goes: undecided. Ollie wants to see renders first. The options are (a) remove the Kinetics line and the totals tiles but keep the Hevy counts, (b) remove everything above the level-up cards, or (c) remove only the totals tiles.
- W2: keep the per-skill XP list only for results with no level-ups. Level-up results lose it.
- W3: move the muscle-memory mark onto the matching level-up card. Following M1 in the companion plan, the mark is the same green border used in the Log, with no "MUSCLE MEMORY ×2" text.

Expected behaviour: a level-up result shows the level-up cards (a boosted skill's card has a green edge), the details and the Continue/Next buttons, with the top trimmed as Ollie picks in W1. A result with no level-ups keeps its headline card and the per-skill XP list.

## Change steps

- [ ] 1. W1 renders: produce simulator captures of a five-skill level-up result under options (a), (b) and (c), plus today's layout, and give them to Ollie to choose from. The captures come from uncommitted changes and are not part of this branch.
- [ ] 2. Record Ollie's W1 choice in this plan, then remove those top items from `canonical(_:)` (`:249-272`). If the totals tiles go, ask whether POWER LEVEL should stay visible somewhere, since the Power headline is a settled 19 Sep feature.
- [ ] 3. W2: show `skillAwards` (`:277-279`) only when the result has no level-up rows (when `levelRewards` would render nothing). Keep its "SKILL XP" heading for that case.
- [ ] 4. W3: once `tf-workout-muscle-memory-per-skill` has merged, apply its shared `muscleMemoryEdge` modifier to a "SKILLS GROWN" card when the matching `WorkoutOutcomeSkillAward.muscleMemoryBonusXP > 0`. On a no-level result, apply the same edge to the boosted skill's row in the "SKILL XP" list instead of the text capsule.
- [ ] 5. Delete `PhoneMuscleMemoryTag` (`:706-728`) once nothing on the phone uses it. The Watch keeps its own tag (`AppsTests/watchOS/WatchOutcomeReducerTests.swift:1382-1398`); this plan changes the phone only.
- [ ] 6. Leave `finalFacts` and `outcomeActions` in place. Never remove Continue or Next.
- [ ] 7. Rewrite `AppsTests/iOS/PhoneOutcomePresentationTests.swift:90-145`: a level-up fixture where Chest is boosted and Triceps is not must show no "WORKOUT XP BY SKILL" text and a green edge on the Chest card only. A no-level fixture must still show the per-skill list.
- [ ] 8. Update `docs/product/2026-09-19-power-and-workout-rewards.md:35-40` to record the new order as Ollie's 9 and 10 Oct decision.
- [ ] 9. Add a player-facing line to `Apps/Shared/releases.json`, for example "The workout result is shorter: level-ups first, with muscle memory marked on the skill it boosted."
- [ ] 10. No accessibility additions (repo rule of 4 Oct 2026). Keep the existing `.accessibilityIdentifier` values.

## Acceptance

- The level-up fixture test from step 7 fails today, because the "WORKOUT XP BY SKILL" heading is present, and passes after the change.
- A no-level result still shows its headline card and per-skill XP.
- Continue to reward and Next still work, and the reward screen still opens.
- Simulator capture of the chosen W1 layout for a five-skill level-up on an iPhone-sized screen, with the cards and the buttons visible after one short scroll at most.

## Open questions

- W1: which top items go, (a), (b) or (c). Ollie decides from the step 1 renders.
