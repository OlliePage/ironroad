# Adventure Log shows muscle memory as one total line: mark the boosted skill tiles instead

Status: implemented on branch; simulator checks passed 10 Oct 2026; device/TestFlight check (step 8) pending.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 9932471a (origin/master, 10 Oct 2026).
Roadmap node: `tf-workout-muscle-memory-per-skill` (area shell, feeds `go-progression`).

Related PRs:
- #351 (merged 7 Oct, commit fdd13f76) removed the "Equipment found in this workout" row from the Log workout detail. That covers the row in issue 19's crop. The green muscle-memory line beneath it is still on master and is removed here.
- #309 (merged 4 Oct) removed the settled-XP notice from the same detail. No conflict.
- #167 (merged 25 Sep) and #243 (merged 28 Sep) tag boosted skills with a "MUSCLE MEMORY ×2" text capsule on the phone and Watch workout result. Ollie has now chosen a border instead of text for the Log; the phone result sheet follows in the companion plan. The Watch is unchanged.
- Companion plan `docs/superpowers/plans/2026-10-10-tf-workout-detail-trim.md` (node `tf-workout-detail-trim`, which depends on this node) puts the same border on the result sheet's level-up cards. This plan builds the shared marker; that plan reuses it.

## Evidence

Submission markers and content hashes:
- `testflight:local-apple:6817876444:AEUnfPm_f5E-qDLeoHNMQrA` evidence_sha256 `512fef8c674b66787b4d11226407360cb98a64784c1270d41427fa4109044b90` (issue 17)
- `testflight:local-apple:6817876444:AAoLDTzI7AwmPCXYsZJzFqc` evidence_sha256 `d3262bc552e4de5627e1ad2c2f4eb9a5f772f15e77eeee1c09504dcdff94223c` (issue 19)

Affected build, device, date, surface: build 3581 (about master 40b5e6a3), iPhone on iOS 27.0.1, 9 Oct 2026 about 19:50 UK, one minute apart; Log tab, then a workout's detail page.

Observed symptom:
- Issue 17: the tester says muscle memory should be shown on the muscle it applied to; at the moment it shows only as an overall figure. Screenshot: the Adventure Log detail of a Cycling activity. Under "Back" sits a green line "Muscle memory · +29 XP", then the "XP GAINED / SKILL SPLIT" tiles Quads +961, Glutes +1,152 and Conditioning +1,917, then an "ACTIVITY / MEASURED" Cycling receipt listing the same three skills.
- Issue 19: "Remove this." The screenshot is a crop of the same kind of page: an "Equipment found in this workout" row, with the same green "Muscle memory · +29 XP" line directly beneath. Ollie confirmed on 10 Oct that the green line should go.

Reproduction: reported only; not reproduced (plan phase).
Coverage limitations: the screenshots do not show which skill earned the +29; the split exists in the data (below) but not on screen.

## Investigation

Verified source at 9932471a:
- The total line is `PhoneWorkoutHistoryChanges` (`Apps/iOS/PhoneAdventureLogScreen.swift:2115-2137`). Lines 2121-2124 add up every skill's bonus into one "Muscle memory · +N XP" line. It appears in two places: the workout detail (`:623`, above "XP GAINED" at `:626`) and every workout row in the Log list (`:493`, above the row's skill grid).
- The skill tiles are `PhoneAttributionGrid` and `PhoneAttributionTile` (`:1475-1535`). The detail panel (`PhoneAttributionPanel`, `:1456`, used at `:627`) and the list row (`:496`) both use them, so one change to the tile covers both places.
- The per-skill numbers already reach the app. `bonusAttributions: [WorkoutXPAttributionPayload]?` (`Sources/IronroadCore/WorkoutPayloads.swift:174` and `:231`) is a list of skill and XP pairs. It comes from `readHistoricalBonus` (`Sources/IronroadPersistence/SQLiteEnergyHistoryReaders.swift:161-169`) or the frozen-original path (`:145`). Both read the per-skill `muscleMemory` component, which is built from the `muscle_memory_event` table (`Sources/IronroadPersistence/SQLiteEnergyHistoryAccounting.swift:85-92`). That table stores one row per workout and skill with `xp_bonus` (`Sources/IronroadPersistence/SQLiteStores.swift:1274-1320`). No server, schema or storage change is needed.
- The bonus is worked out and stored apart from earned XP (`muscleMemoryBonus(forEarned:)`, `SQLiteStores.swift:1274`). The tiles show `attributions`, the "earned" component (`SQLiteEnergyHistoryReaders.swift:140` on the frozen path). [ASSUMPTION] So today the tile figures leave the bonus out: in the screenshot, +961, +1,152 and +1,917 would be before the +29. Step 3 proves this with a fixture before changing the sum.
- `bonusAttributions` is nil when the account has no energy-history sources (`SQLiteEnergyHistoryReaders.swift:162`). Those workouts show no border, which is correct.
- The green that the current line and the result-sheet capsule already use for muscle memory is `IronroadStyle.progress` (`#4CE887`, `Apps/Shared/IronroadStyle.swift:25`). The palette's other tile states are fills (`decayingTile`, `:15`), so a green edge does not collide with any existing tile meaning.

## Ollie's decisions (10 Oct 2026)

- M0: remove the green "Muscle memory · +N XP" line.
- M1: mark a boosted tile with a coloured border or icon only, with no "MUSCLE MEMORY ×2" text. The result sheet's level-up cards use the same marker (companion plan).
- M2: change the Log list rows as well as the detail page.
- M3: the tile's XP figure includes the bonus.
- M4 (10 Oct, after renders): the workout headline total and the Log list badge include the bonus too, so they equal the sum of the tiles (Full body 1,065 and 364).
- M5 (10 Oct): every screen that shows one workout's total uses the same figure (`WorkoutSummaryPayload.totalXPIncludingMuscleMemory`): Home's latest-workout card (total, per-skill rows and share bars), the Log badge, and the Watch's latest-workout, history rows and workout header. Skill-level XP, the server, scoring, and the result sheet and notification totals (server award records) are unchanged.

## Proposed marker

A 2 pt inner border in `IronroadStyle.progress` (`#4CE887`) that follows the tile's existing chamfered outline, replacing the tile's normal edge. It uses no new art, no text and no extra icon, so it keeps to "Keep Ironroad's stone/bronze shell, current font and icon assets" (`docs/art/visual-standard.md:61`). It is the same green the game already uses for muscle memory, so a player who has seen the result sheet recognises it. If Ollie later wants an icon as well, that is a follow-up with an approved asset. None exists today, and inventing one breaks the visual standard.

Expected behaviour: the detail page and every Log list row show no separate muscle-memory line. Each skill tile whose skill received a bonus has a green border, and its XP figure is earned XP plus the bonus. Tiles with no bonus look exactly as they do today.

## Change steps

- [x] 1. Add one shared phone modifier, `muscleMemoryEdge(_ boosted: Bool, cornerCut:)`, in `Apps/iOS/` (or alongside `skillTileSurface` in `Apps/Shared/IronroadStyle.swift` if the Watch may ever use it). It draws the 2 pt `IronroadStyle.progress` chamfered stroke when `boosted` is true and nothing otherwise. The companion plan reuses it on the result sheet's level-up cards.
- [x] 2. Give `PhoneAttributionGrid` and `PhoneAttributionTile` an optional bonus map, `[String: Double]` keyed by skill raw value and built from `bonusAttributions`. Apply `muscleMemoryEdge` to tiles whose bonus is above zero.
- [x] 3. Write a fixture test first to prove whether `attributions` excludes the bonus (the [ASSUMPTION] above). If it does, show `attribution.xp + bonus` on the tile (M3). If it already includes the bonus, leave the figure alone. Never count the bonus twice.
- [x] 4. Delete the total line at `PhoneAdventureLogScreen.swift:2121-2124`. Keep the energy-check and adjustment rows in `PhoneWorkoutHistoryChanges`, and drop its `bonus` parameter.
- [x] 5. Pass `detail.bonusAttributions` to the detail panel (`:627`) and `workout.bonusAttributions` to the list row grid (`:496`).
- [x] 6. Check that the workout hero card's total and the Log list badge still agree with the sum of the tiles after step 3. If they disagree, report it rather than adjusting either. **Result:** they now disagree by the bonus. `totalXP` on the hero card and list badge is the sum of `attributions`, which excludes the bonus (proved by `SQLiteWorkoutMuscleMemoryTileFigureTests`), while boosted tiles show earned plus bonus. Reported, then decided by Ollie (M4): the totals now include the bonus. `WorkoutSkillTileFigure.bonusXP` adds it once, only for skills that have a tile; the hero card and list badge use it.
- [x] 7. Add a player-facing line to `Apps/Shared/releases.json`, for example "Muscle memory now shows on the skill it boosted, with a green edge, instead of a separate line."
- [ ] 8. On the next TestFlight build, confirm that the "Equipment found in this workout" row (issue 19, removed by #351) is gone.
- [x] 9. No accessibility additions (repo rule of 4 Oct 2026): no labels or hints for the border. Keep `.accessibilityIdentifier`, and add `phone.log.skill-tile.<skill>.muscle-memory` only if a UI test needs it.

## Acceptance

- A view test renders a workout detail whose `bonusAttributions` is [glutes: 29]. It asserts that no "Muscle memory ·" text appears anywhere, that the Glutes tile has the boosted marker, that Quads and Conditioning do not, and that the Glutes figure is earned plus 29. It fails today because the total line renders.
- A workout with empty or nil `bonusAttributions` renders every tile unmarked, with unchanged figures.
- The same assertions hold for a Log list row.
- Simulator captures of a Health activity (Cycling) detail and a Hevy workout detail with one boosted skill, and of the Log list, compared against the existing tile look so that only the boosted tile's edge changes.

## Open questions

None outstanding. M0 to M4 are settled above.

## Simulator verification (10 Oct 2026, iPhone 17 Pro, iOS 27.0)

- [x] Captures of a Cycling activity detail, a Hevy workout detail with one boosted skill, and the Log list, each with and without a boost (so only the edge and figure change). Rendered through an uncommitted throwaway change to `PhoneActivityReceiptDemoFixture` (adds `bonusAttributions`: Back +29 on "Full body", Conditioning +29 on "Leg day") and a throwaway UI test; neither is committed (diff kept in the scratch folder). No "Muscle memory" line appears; the boosted tile has the 2 pt green edge and shows earned plus 29 (Back 156 to 185, Conditioning 140 to 169); unboosted tiles unchanged.
- [x] Existing suites touching the tile or Log: `PhoneWorkoutPresentationTests` 14/14, `PhoneWorkoutHistoryPolicyTests`, `WorkoutReadModelTests`, `PhoneActivityReceiptPresentationTests` all pass.
- Not caused by this PR: `IronroadActivityReceiptAcceptanceTests` has 2 of 3 failing (`testTheNineteenSeptemberRowExplainsItself`, `testAPendingQuestionCanBeAnsweredSeparate`: receipt elements not found). The identical 2 failures occur on a clean origin/master build.
- Closed (M4): headline total and Log badge now include the bonus (Full body +1,065 and +364, matching the tiles). Final captures: `muscle-memory-totals/final-detail.png`, `final-list.png`.
- Closed (M5): Home's latest-workout card shows +364 with Back +185, matching the Log (`final-home.png`). Its "Recent progress" skill tiles still show recent earned XP (Back +156); that is skill-level progress and was left alone.
