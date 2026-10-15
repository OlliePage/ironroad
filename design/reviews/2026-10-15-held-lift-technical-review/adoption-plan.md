# Approved-subset app adoption plan

Owner selection is pending for 11 originals and one corrected Dumbbell Snatch. This plan authorises no adoption. Root records the explicit selected subset and exact hashes before implementation. Work stays on the claimed isolated branch; root serialises graph/Git/native resources.

## Exact mapping inputs

All 12 IDs/titles below were verified against BOTH `qa/fixtures/exercise-templates.json` and `Sources/IronroadCore/CanonicalLiftMovements.swift` in current source. None is already mapped. The app currently maps 317 IDs to 279 assets; adopting all 12 would yield 329/291. These are local source facts, not a live Hevy census.

| Sprite name | Template ID | New asset name | Master |
|---|---|---|---|
| Burpee | BB792A36 | ExerciseBurpee | archive/pr218/burpee.png |
| Burpee Broad Jumps | 115CC72C | ExerciseBurpeeBroadJumps | archive/pr218/burpee-broad-jumps.png |
| Burpee Over the Bar | 86B00DDE | ExerciseBurpeeOverTheBar | archive/pr218/burpee-over-the-bar.png |
| Clean and Press | D3095577 | ExerciseCleanAndPress | archive/pr218/clean-and-press.png |
| Wrist Roller | 0E4523F4 | ExerciseWristRoller | archive/pr219/wrist-roller.png |
| Seated Calf Raise | 062AB91A | ExerciseSeatedCalfRaise | archive/pr219/seated-calf-raise.png |
| Ball Slams | F51D9080 | ExerciseBallSlams | archive/pr219/ball-slams.png |
| Bear Crawl | B3B1D947 | ExerciseBearCrawl | archive/pr219/bear-crawl.png |
| Downward Dog | 7DA843A3 | ExerciseDownwardDog | archive/pr220/downward-dog.png |
| Farmers Walk | 50C613D0 | ExerciseFarmersWalk | archive/pr220/farmers-walk.png |
| Handstand Hold | BE3615CF | ExerciseHandstandHold | archive/pr220/handstand-hold.png |
| Dumbbell Snatch | F3717B0E | ExerciseDumbbellSnatch | corrections/dumbbell-snatch-mask-v1.candidate.png |

Original master paths start at `design/concepts/records/exercises/held-candidates-2026-10-15/`. Corrected master path starts at this review package. Preserve all masters/prompts/rejection history; never replace originals.

## Implementation immediately after selection

1. Record exact owner words/time, each approved master SHA256, prompt SHA256 and both technical reviews in a NEW `docs/art/2026-10-15-approved-held-lift-art.json` and short companion note. Do not extend AD-036 retroactively or approve whole batches. Add an art decision-log row for the selected assets only.
2. Run the existing deterministic `tools/art/clean_exercise_picture.py` for SELECTED masters, placing each 64x64 derivative at `Apps/Shared/ExercisePictures.xcassets/ASSET.imageset/ASSET.png`. Add standard Contents.json with one universal 1x PNG, same shape as ExerciseDeadHang. Record cleaner source hash, original hash, runtime hash/dimensions/RGBA and hard alpha {0,255}. Inspect each derivative at 64px and enlarged nearest-neighbour view; reject lost grip, disconnected limb or support detail. This is the existing export pipeline, not a new creative raster edit.
3. Add only approved ID-to-asset rows in `Apps/Shared/ExercisePicture.swift`. Add the same IDs to `Sources/IronroadCore/ExerciseArtworkCoverage.swift` and remove those IDs from `Tests/Allowlists/exercise-art-gaps.txt`; parity and exact shrinking-gap tests enforce both. Leave rejected/held IDs absent.
4. Add today's London release note to `Apps/Shared/releases.json`, e.g. "More of your exercises now have their own pictures." No build, rollout or physical-device claim in that line.

## Qualification and native samples

- Run art validator and manifest/hash/export checks; preservation verify confirms old source unchanged. Check no duplicate IDs or asset names, all selected assets load and unselected held artwork is unmapped.
- Focused Swift tests: ExerciseArtworkCoverageInventoryTests (app/Core parity and exact fixture gaps); existing coverage tests for unchanged exclusion behavior. No new test that merely repeats the mapping table.
- Native gate: existing `AppsTests/iOS/ExercisePictureTests.swift` checks actual UIImage asset bundling, app/Core parity and fallback. Build both iPhone/Watch shared catalogue with explicit external DerivedData/package paths; root schedules this to avoid compiler contention. Use the repository's full gate at the appropriate integration checkpoint, not on each commit.
- Native visual sample: actual installed simulator app, seeded deterministic Log/skill rows containing selected template IDs. Capture iPhone Log/skill lift rows and Watch skill grid so each 64px art appears at real UI size and bundled assets are used; include platform/device/OS/build/fixture manifest. Enlarged contact sheet alone is source/export QA, not native proof. If seeded routes are unavailable, root must choose a minimal native preview harness and label that as preview, leaving real flow/device acceptance open.
- Review arm/grip/bar and foot/machine detail after downsampling, alpha fringe on app background, clipping and equal optical scale. No new VoiceOver/Dynamic Type variants.
- Re-run relevant qualification only after source changes; root owns release graph, PR update, merge and device/release stopping point. Originals #218/#219/#220 still contain unresolved candidates, so do not mark each whole batch complete merely because a subset lands.

Rollback: remove selected mappings/Core IDs, restore exact allowlist IDs and remove only their new imagesets; preserved masters/reviews remain. No production data mutation is needed.
