# Every exercise has a picture, starting with Bench Press (Dumbbell)

**Status, 15 October 2026:** PR #324 delivers the completed read-only coverage
tooling slice, proposed child node `ch-exercise-art-coverage-tooling`. Its
acceptance is the shared pictured-ID/exclusion inventory, fixture regression
guard, read-only history report, command/parser, operator wrapper and runbook,
with the verification in the [tooling receipt](../../reviews/2026-10-15-exercise-art-coverage-tooling.md).
Root owns the roadmap reconciliation and final readiness/merge checkpoint.

The original full brief below remains the follow-up contract for parent node
`ch-exercise-picture-coverage`: missing artwork (starting with dumbbell bench),
an authorised production census, owner review, integration and native/release
proof remain unfinished. Merging the tooling slice does not complete that goal.

## Summary

Ollie wants every exercise a player has ever logged to show its own pixel-art picture. Most already do, but any exercise without one falls back to a generic dumbbell, a dashed empty box or a plain weight, and the first known gap is Bench Press (Dumbbell). This card adds a check the server can run against real player history that lists every exercise with no picture, then draws the missing ones through the art quality gate, beginning with Bench Press (Dumbbell). It matters because a lift as common as the dumbbell bench shows the wrong thing on the skill page, the Log and the Watch. It needs no other card first, but the real gap list can only come from production, which this Mac cannot read.

## What the player sees today

The pictures are looked up by Hevy's exercise template ID in `ExercisePicture.assetNames` (`Apps/Shared/ExercisePicture.swift:14`, with `assetName(templateID:)` at the end of the table). It holds 317 template IDs sharing 279 pictures. `3601968B`, Bench Press (Dumbbell), is not in it, which I confirmed by searching the file. The ID is known to the app elsewhere: `Sources/IronroadCore/CanonicalLiftMovements.swift:72` groups it under the "Bench Press" movement beside the barbell, cable and Smith machine versions.

What shows instead depends on the screen, and the three fallbacks do not match:

- Skill page training history and the Log's exercise rows draw a small generic pixel dumbbell, added in #285 (commit `3fbdf4b50`, "Show a dumbbell icon, not a bare rank number, for a lift with no picture"): `Apps/iOS/PhoneSkillDetailScreen.swift:886-891` and `PhoneLogIcon.exercise` at `Apps/iOS/PhoneAdventureLogScreen.swift:1337-1340`, both using `InterfacePixelArt.lift` (`Apps/Shared/PixelIcon.swift:242`).
- The skill page's list of lifts draws a dashed empty box (`Apps/iOS/PhoneSkillLiftsSection.swift:219-232`).
- The Watch draws its own `WatchPixelArt.weight` (`Apps/watchOS/WatchSkillGridScreen.swift:820-826`).

Scale of the gap, measured against the captured Hevy library `qa/fixtures/exercise-templates.json`: it holds 464 templates, of which 13 are custom and 451 are Hevy built-ins; 146 of the 451 built-ins have no picture. That figure is the whole library, not what players have done, and it includes lifts Ollie excluded on purpose (below). This audit finding is not in the 3 October register (no F-number); the source is Ollie's 4 October comment. There is no before capture; capture one from a Log or skill page that shows a dumbbell-bench set. Canvas artboard: none yet, [ASSUMPTION] add one beside "Checking a skill" on the audit canvas.

## Ollie's decisions

- 4 October 2026: "All exercises should have artwork attached", with Bench Press (Dumbbell) as the known gap.
- 28 September 2026 (`docs/art/2026-09-28-approved-lift-art.md`): Ollie accepted 198 lift groups ("better. lets get this onto the app and we can improve later") and removed the Wide-Elbow Triceps Press, ID `B31EB524`: "it looks like a monser" [sic]. The Weighted Kneeled Barista skip also stays excluded. The coverage check must treat these as deliberate exclusions and not report them as missing, or the list will never reach zero. Do not redraw them without asking.
- 22 to 25 September 2026 (node `ch-exercise-pictures` and its follow-ons): style is the skill-icon style, 64 by 64, transparent background, tan skin, working muscles in red, dark outline; prompts kept beside every file; GymVisual was priced and rejected.
- Art quality gate (standing rule): every generated drawing is checked against the art quality checklist before Ollie sees it, and sent to him as image files, never embedded in an HTML page.

## What to build

**1. A coverage check on the server.** Add a read-only server command that lists every `template_id` in the player's history that has no picture, with the exercise's title and how many times it was logged, most-used first, so the biggest gaps are drawn first. History lives in two tables: `workout_exercise` (live Hevy workouts, `Sources/IronroadPersistence/Database.swift:150-158`) and `lift_history_exercise` (imported older history, `:2075-2084`); the skill ledger already joins `workout_exercise.template_id` (`Sources/IronroadPersistence/SQLiteSkillLedgerStore.swift:356-372`). Query both, group by `template_id`, keep rows where the ID is null or unmapped, and report null IDs separately.

The server already has operator commands in the same shape: `ServerCommandLine` (`Sources/IronroadServer/ServerCommandLine.swift`) parses `list-users` and `list-items [filter]`, both read-only, and `docs/operations/production-runbook.md:234-236` documents them. Add `list-exercises-without-art` the same way, and add it to the runbook with the exact way to run it against production.

**2. One list of pictured IDs that both the apps and the server can read.** The mapping today is Swift in `Apps/Shared`, which the server cannot import. Move the template-ID set into `IronroadCore` (or a small JSON file under `Sources/IronroadCore/Resources/` that Core loads), keep the ID-to-asset-name table in the app, and have a test assert the two agree. `AppsTests/iOS/ExercisePictureTests.swift` already checks every mapped asset is bundled; extend it to compare against the Core set. Carry the deliberate exclusions as a short list with a reason next to each, drawn from the 28 September approval manifest `docs/art/2026-09-28-approved-lift-art.json`.

**3. A guard so coverage cannot silently regress.** A test over `qa/fixtures/exercise-templates.json` (451 built-ins) with an allowlist of IDs known to lack a picture, which may only shrink, in the style of the audit's `CatalogueArtTests`. New lifts Hevy adds will not be in that fixture, which is why the production check in step 1 exists.

**4. Draw the pictures.** Start with Bench Press (Dumbbell) (`3601968B`). Use the approved barbell bench (`design/concepts/records/exercises/bench-press-barbell-control-v3-64.png` and its prompt) as the style reference, as the 28 September bench replacement did, and the existing `incline-bench-press-dumbbell` for how a dumbbell version of a pose is drawn. Generate with the Codex CLI image tool as the earlier batches did, clean with `tools/art/clean_exercise_picture.py` (turns a picture on flat black into a 64 by 64 transparent icon), keep the master, the 64-pixel file and the exact prompt beside each other in `design/concepts/records/exercises/`, add an imageset under `Apps/Shared/ExercisePictures.xcassets` (one 64-pixel PNG, as the others), and add the ID to the table. Then work down the production gap list in batches, each batch checked against the quality gate and shown to Ollie as image files before it is wired in.

**5. Decide on the fallback.** Three different fallbacks for one missing picture is a small inconsistency; the check makes missing art rare, so one shared fallback (the pixel dumbbell) would be enough. This is optional polish and belongs in this PR only if it is a few lines.

## Out of scope

- Strength standards, the skill page redesign, and the Watch's other screens.
- Redrawing already-approved pictures ("improve later").
- Redrawing the excluded lifts.
- Changing how template IDs are matched (the canonical movement table).
- The per-exercise movement table beyond Ollie's own history: the check lists what players have actually logged, not all 451.

## Depends on and blocks

- Depends on `sh-audit-punchcards` (merged), for the skill page, Log and fallback this builds on.
- Builds on `ch-exercise-pictures`, `ch-exercise-pictures-routines` and `ch-exercise-pictures-everywhere` (all merged), which created the pipeline, the 82 routine exercises and the lookup on every screen.
- Blocks nothing. The production gap list needs Ollie, or a session with the production read key, to run the new command; this Mac has no production read key.

## References

- Lookup and screens: `Apps/Shared/ExercisePicture.swift`, `AppsTests/iOS/ExercisePictureTests.swift`, the screens named above, `Sources/IronroadCore/CanonicalLiftMovements.swift`, `docs/analysis/2026-09-28-canonical-lift-records.md`.
- Art history: `docs/art/2026-09-28-approved-lift-art.md` and `.json`, `design/concepts/records/exercises/` (`README.md`, `sample-set.md`, `routines-set.md`, `lift-art-batch-1.md`, `lift-art-batch-2.md`), `design/reviews/2026-09-23-exercise-pictures/README.md`, `tools/art/clean_exercise_picture.py`, `tools/art/logged_exercises.py`.
- Art rules: `docs/art/visual-standard.md`, `design/style/approved-visuals.json`, `docs/art/decision-log.md` (add a row for the new batch).
- Roadmap nodes: `ch-exercise-pictures`, `ch-exercise-pictures-routines`, `ch-exercise-pictures-everywhere`, `sh-audit-punchcards`.
- #285 fallback commit: `3fbdf4b50`. Server command shape: `Sources/IronroadServer/ServerCommandLine.swift`, `Sources/ironroad-server/Entrypoint.swift`, `docs/operations/production-runbook.md`.
- Reference branch #286 did not touch exercise pictures.

## Parent follow-up acceptance and proof

- A set of Bench Press (Dumbbell) shows its own picture on the skill page, Log and Watch, not the generic icon.
- `ironroad-server list-exercises-without-art` prints each unmapped template ID, title and times logged, from the real history tables, and excludes the deliberate exclusions. Run against production by someone with the read key; save the output as an evidence file under `design/reviews/2026-10-05-exercise-picture-coverage/`.
- After the gap list is drawn, the command prints no unexplained rows.
- Guards: the Core set and the app table agree (test); `3601968B` resolves (test); the fixture allowlist only shrinks.
- Captures: the skill page and Log with a dumbbell-bench set, saved under `design/reviews/2026-10-05-exercise-picture-coverage/`.
- Release-log line: "Dumbbell bench press now has its own picture." (44 characters). Later batches reuse a line such as "More of your exercises now have their own pictures." (51 characters).

## Open questions for Ollie

1. Should Bench Press (Dumbbell) get its own drawing, or share the barbell bench picture as Standing Military Press shares the overhead press? Your 4 October comment implies its own, which is what this brief assumes.
2. When the production list arrives, which batch size do you want to review at a time?

## Checklist

- [ ] Claim is in place (node `ch-exercise-picture-coverage`).
- [x] Share the pictured template ID inventory through Core with the exclusions list; test it against the unchanged app table.
- [x] Add `list-exercises-without-art` to `ServerCommandLine` and the entrypoint; document it in the production runbook; add tests.
- [x] Add the fixture guard with a shrinking allowlist.
- [ ] Draw Bench Press (Dumbbell); quality gate; send to Ollie as images; wire it in with the prompt and master kept.
- [ ] Have the command run against production; save the output; draw the next batches in order of use.
- [ ] Captures; add an art decision-log row; add the release-log line to `Apps/Shared/releases.json`.
- [ ] TestFlight build; update the audit canvas.
- [ ] Release roadmap node `ch-exercise-picture-coverage` (`branch`, `merged`, `live`).
