# Tapping a workout's skill tile does nothing → it opens a page listing the exercises that earned that skill's XP

Status: implemented 12 Oct 2026 on this branch (commits 2bebfdf1, e977fa38, 50b56bde, 6b293b85). Core tests 12/12 and the UI test pass on iPhone 17 Pro iOS 27.0 in the simulator; side-by-side review against the mock-ups done (`design/concepts/workout-skill-breakdown/2026-10-12/build/`). Not yet checked on a device; Ollie's TestFlight hand check is outstanding.
Roadmap node: `tf-skill-tile-breakdown` (area shell, size M, depends on `tf-workout-muscle-memory-per-skill`, feeds `go-game-loop`), claimed 12 Oct 2026.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: f53df493 (origin/master).
Related PRs:
- No earlier plan or fix for this request. `gh pr list --state all --search` for "skill split", "xp source", "contributed", "xp attribution", "muscle split" found only neighbouring work, none of which makes a tile tappable.
- #362 (MERGED, "Log muscle memory as one total line → green edge on the skill tile it boosted"): put the bonus into the tile figure (`WorkoutSkillTileFigure`) and drew the green edge. This plan builds on it: the new page has to add up to that same figure.
- #367 (MERGED, activity-receipt demo places receipts under their exercises): the demo fixture this plan's UI test uses.

## Evidence
Submission marker and content hash: `testflight:local-apple:6817876444:AIaa4SfyJVXvKN9-iKyEMcI`, evidence_sha256 `b49a946d505b0af7ff796473eb116a937234bc6c1a34a10fd8d088642fbb2b05`. The hash covers sha256 of canonical JSON (sorted keys, no spaces) of app ID, submission ID, build version, comment, created date, device model, OS version and the sorted attachment SHA-256s. It excludes retrieval time, signed URLs and local paths.
Affected build, device, date, surface: build 3584, iPhone18_1 on iOS 27.0.1, 12 Oct 2026 09:05 UK time. Surface: a finished workout opened from Home, section "XP GAINED / SKILL SPLIT".
Observed symptom: the tester wants a tap on a skill tile to show which exercises in that workout earned the XP. Screenshot: a five-exercise workout with ten skill tiles (Chest +11,271, Back +24,887, Shoulders +10,228, Biceps +1,264, Triceps +5,143, Forearms +1,264, Quads +2,408, Hamstrings +2,268, Glutes +7,520, Core +3,213). A second report from the same session shows the workout's Deadlift (Barbell) earning Back +15,232, so 9,655 of the Back tile came from exercises the player can only find by opening each one in turn.
Reproduction: by source (below). Today the tiles have no tap action.
Private evidence: TestFlight run `ironroad-20261012-0912` (outside Git).
Coverage limitations: one screenshot of the workout page. The other four exercises' names and splits are not in the evidence.

## Design (Ollie, 12 Oct 2026)
Mock-ups: `design/concepts/workout-skill-breakdown/2026-10-12/` (see its README).

![Main flow](../../../design/concepts/workout-skill-breakdown/2026-10-12/skill-tile-breakdown-flow.png)
![Muscle memory line](../../../design/concepts/workout-skill-breakdown/2026-10-12/skill-tile-breakdown-bonus.png)

1. On a workout's page, the hint beside "XP GAINED" reads "TAP A SKILL" (was "SKILL SPLIT"), and each skill tile is tappable.
2. Tapping a tile pushes a skill page in the same stack, built like the exercise page. The hero card shows the skill's picture, eyebrow "SKILL", the skill name, "FROM n OF m EXERCISES" and the tile's XP total. Below it, the section "XP SOURCES / LARGEST FIRST" lists one card per source, largest first, using the set-row card style. An exercise card shows the exercise's picture, its name, "n SETS, p% OF <SKILL>", the XP and an arrow.
3. Tapping an exercise card opens that exercise's existing screen, unchanged.
4. A muscle-memory bonus on that skill is its own card ("Muscle memory", "BONUS, p% OF <SKILL>") with the green muscle-memory edge and no arrow. A Health activity folded into the workout that is not tied to a Hevy exercise is also its own card, using that activity's name, and opens nothing new.
5. The cards always add up to the number on the tile. Where the workout's Energy multiplier changes the tile's figure, it is applied to each card, so every line shows its XP after Energy and the lines still add up to the tile. There is no separate "Energy" line (Ollie, 12 Oct 2026: "the energy multiplier should be on a per-row basis so that it does add up to the total").
6. Tiles on an exercise's own screen and on a set's screen stay non-tappable, since one exercise's split is already explained by its sets.
7. Every XP figure on the exercise and set screens (hero total, skill tiles, set rows, a set's own page) shows XP after the workout's Energy multiplier, matching the skill page's cards (Ollie, 12 Oct 2026). A Health activity's credit is never multiplied, as today.

## Implementation notes (12 Oct 2026)
- Cards show whole numbers apportioned to the tile's rounded figure (largest remainder), so the visible lines always add up to the tile exactly. A card can therefore differ by one XP from the same exercise's own page in rare rounding cases; adding up to the tile was preferred.
- Receipt matching moved into Core (`Sources/IronroadCore/ActivityReceiptMerging.swift`); `Apps/Shared/ActivityReceiptLookup.swift` delegates to it, so the tile, the exercise page and the new list share one rule.
- A tile opens a page only when its skill has at least one source line.
- The muscle-memory card's green edge follows the card's rounded corners (the tiles' cut-corner edge did not fit a card). Checked with a temporary, uncommitted demo bonus: Deadlift 112 + Pull-up 44 + Muscle memory 20 = 176.
- Driven in the simulator from the Log only. Home and a skill's history open the same `PhoneWorkoutDetailScreen`, but were not driven.
- Existing iOS test `PhoneWorkoutPresentationTests.testSavedReadIdentityClearsRenderedStatsBeforeReplacementReturns` fails identically on master 9e26b651; not caused by this change. `testFullScreenOutcomeKeepsForegroundReadsActive` failed once under host load and passed on rerun and on master.

## Investigation and proposed change
Verified source (f53df493):
- One screen serves every entry point. `PhoneWorkoutDetailScreen` (`Apps/iOS/PhoneAdventureLogScreen.swift:550`) is pushed from the Log, from Home (`Apps/iOS/PhoneHomeScreen.swift:281`) and from a skill's history (`Apps/iOS/PhoneSkillDetailScreen.swift:634`). Its tile section is at lines 649-659: `PhoneLogSectionTitle(title: "XP GAINED", detail: "SKILL SPLIT")`, then `PhoneAttributionPanel(attributions: ActivityReceiptLookup.mergedAttributions(detail.attributions, activities: detail.activities), bonus: detail.bonusAttributions, …)`.
- The tiles have no interaction. `PhoneAttributionPanel` → `PhoneAttributionGrid` → `PhoneAttributionTile` (lines 1482-1560) draw a `LazyVGrid` of plain views with no `Button`, `NavigationLink` or gesture. The same panel is reused on the exercise page (line 1121) and the set page (line 1250).
- The phone already has the data. Each `WorkoutExercisePayload` carries its own per-skill `attributions` and `totalXP` (`Sources/IronroadCore/WorkoutPayloads.swift:73-79`). A Hevy row's Health activity receipt is matched to its exercise by `ActivityReceiptLookup.byExerciseIndex` (`Apps/Shared/ActivityReceiptLookup.swift:30`), and the exercise page already merges it (`PhoneExerciseDetailScreen.displayAttributions`, line 1098). Activities without `hevyExerciseIndex` belong to the workout only. Muscle-memory bonus is sent separately as `bonusAttributions` and added to the tile only in `WorkoutSkillTileFigure.figures` (`Sources/IronroadCore/WorkoutSkillTileFigures.swift:13-28`). No server change is needed.
- Exercise rows are `NavigationLink`s to `PhoneExerciseDetailScreen` at `PhoneShellNavigationDepth.secondPush` (lines 707-722), and a set opens at `thirdPush` (line 1150). The depths defined end at `thirdPush` (`Apps/iOS/WorldMap/PhoneShellNavigationDepth.swift:9-12`).

- Energy: the projection keeps set and exercise XP before Energy and applies the workout's recorded multiplier only to the running totals (`Sources/IronroadCore/Projection.swift:287-289`). The detail the phone reads is already after Energy at every level. The workout split sums `xp_event.xp × (recoveryEnergyXPProjectionSQL)` (`Sources/IronroadPersistence/SQLiteWorkoutHistoryStore.swift:589-610`), and each set's XP is `workout_set_xp.xp × (recoveryEnergyXPMultiplierSQL)` (`readEnergyHistoryExercises`, line 665). `validateReconciliation` (line 754) throws `attributionMismatch` unless every skill's workout total equals the sum of its exercises within `WorkoutHistoryConstants` tolerance. So the tiles, the exercise page and the set rows already show the same after-Energy XP (traced 12 Oct 2026 during implementation).

Resolved assumption: the workout split equals the sum of its exercises after Energy, because the server enforces it (above). Both of Ollie's 12 Oct Energy rulings therefore hold with no extra multiplication on the phone. Each card is an exercise's own after-Energy XP for the skill plus its matched Health receipt; the muscle-memory card is `bonusAttributions` as the tile adds it.

Change steps:
- [x] 1. Check the sum. Traced in source (above): tiles, exercises and sets are all after Energy and reconcile server-side. The Core tests in step 2 still assert the cards add up to the tile figure.
- [x] 2. Core: add `WorkoutSkillXPSources` beside `WorkoutSkillTileFigure` in `Sources/IronroadCore/`. Given a `WorkoutDetailPayload`, a skill and the matched receipts, return the ordered source lines (exercise index, title, template ID, set count, XP, share), one bonus line from `bonusAttributions`, and one line per unmatched activity. Sort by XP, largest first, ties by exercise order. Exercises with no XP for the skill are left out. The XP total must equal `WorkoutSkillTileFigure.figures(…)` for that skill. Shares are whole percentages that sum to 100.
- [x] 3. Phone UI: make each tile in the workout page's panel a `NavigationLink` to a new `PhoneWorkoutSkillSourcesScreen`. Add a `tappable` flag to `PhoneAttributionPanel`, on only at line 650, so the exercise and set pages are unchanged. Change that section's hint to "TAP A SKILL". Build the new screen from the existing pieces: `PhoneLogHeroCard` with the skill's picture, `PhoneLogSectionTitle("XP SOURCES", "LARGEST FIRST")`, and a source card styled like `PhoneSetRow`, with the exercise picture in place of the number box. Bonus cards get `.muscleMemoryEdge(true, …)` and no arrow. Exercise cards push the existing `PhoneExerciseDetailScreen` with its matched receipt. Keep `.accessibilityIdentifier`s for UI tests only (no accessibility work, per CLAUDE.md).
- [x] 3a. After-Energy on the exercise and set pages (design point 7): already true. The exercise page and set rows read the same after-Energy `attributions` the cards sum, so no code change is needed. A Core test pins it: one exercise's card equals that exercise's own figure.
- [x] 4. Navigation depth: the skill page opens at `secondPush`, so an exercise opened from it is at `thirdPush` and that exercise's sets would need a fourth. Add `fourthPush = 5` and check the shell header's Back row and z-ordering at that depth (`PhoneShellNavigationDepth.swift`). Also check the path from a skill's history, which already starts one level deeper.
- [x] 5. `Apps/Shared/releases.json`: add "Tap a skill on a workout to see which exercises earned its XP." under the merge date.
- [x] 6. Review: render the new page in the simulator from the demo fixture and compare it side by side with `design/concepts/workout-skill-breakdown/2026-10-12/skill-tile-breakdown-flow.png` before showing Ollie. Use the approved Bent Over Row picture if the separate redraw has landed.
- [ ] 7. Roadmap: release `tf-skill-tile-breakdown` to `branch` with the test evidence, then `merged` after teardown, and `live` after Ollie's TestFlight hand check.

Tests:
- [x] Core (`Tests/IronroadCoreTests/WorkoutSkillXPSourcesTests.swift`): ordering, ties, exercises with no XP for the skill left out, bonus line, unmatched activity line, matched receipt merged into its exercise's line, total equals the tile figure, shares sum to 100. It must fail if a source is dropped or double-counted, which is the bug a player would see as a list that does not add up.
- [x] Step 1's sum check (above).
- [x] Core: at a multiplier of 0.8, one exercise's card on the skill page, and its figure on its own page are the same whole number for every skill, and its set rows sum to that figure to within rounding (one XP per set). This fails if any screen skips the multiplier, which is the "two numbers one tap apart" bug Ollie ruled out.
- [x] UI test in `Tests/iOSUITests/IronroadNativeReviewTests.swift`, launched with `--ironroad-ui-smoke --ironroad-demo-activity-receipts`: open a workout, tap a skill tile, assert the skill page lists the expected exercises in order with the expected total, tap the first exercise, assert its existing page opens, then Back twice back to the workout page.

Acceptance:
- On iPhone 17 Pro iOS 27 in the simulator, tapping any tile on a workout opens its skill page from Home, from the Log and from a skill's history. The cards add up to the tile, and an exercise card opens that exercise's page. Back returns step by step.
- The exercise and set pages' tiles are unchanged.
- Side-by-side frames against the mock-up sheet, reviewed before Ollie sees them.
- Ollie's hand check on the next TestFlight build: the Back tile on a workout with a deadlift lists the deadlift first, and its figure matches the deadlift's own Back figure.
- `./scripts/test.sh`, `python3 tools/art/validate_art.py`, the release-log check, roadmap freshness and `git diff --check` pass.

Open questions:
- Should the Watch's workout summary do the same? The report is from the iPhone, so this plan is phone only. Default: no, unless Ollie asks.
- Answered 12 Oct: the Energy multiplier is applied per row, so the rows add up to the tile with no separate Energy line.
- Answered 12 Oct: the exercise page and its sets also show after-Energy XP, so the same exercise never shows two numbers one tap apart (for example a Deadlift card of 15,232 × 0.8 = 12,186 must match the Deadlift page). See step 3a.
