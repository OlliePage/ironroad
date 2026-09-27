# Lift art batch 13 — candidates for review

Eight quad-lift candidates generated on 27 September 2026 with the built-in image_gen tool, attaching the approved bench-press character/style reference to every call. Exact prompts and reduction provenance accompany each image. Awaiting Ollie approval; no runtime asset or catalogue mapping changes.

[Contact sheet](lift-art-batch-13-sheet.png) · [Original and 64px gallery](lift-art-batch-13-review.html)

| Lift | Indexed catalogue templates | Owner verdict | Self-check |
|---|---|---|---|
| Reverse Lunge | - Reverse Lunge [C284D923]; BB Reverse Lunge (Barbell) [818BA121]; DB Reverse Lunge (Dumbbell) [FFDA283B] | Pending | Unweighted bottom lunge; backward movement direction inferred from name. |
| Single Leg Extensions | - Single Leg Extensions [629AE73D] | Pending | One extended working leg, other knee bent, red on raised quadriceps. |
| Single Leg Press | MC Single Leg Press (Machine) [3FD83744] | Pending | One foot presses sled, other rests below; highlight confined to working thigh/hip. |
| Sissy Squat | WT Sissy Squat (Weighted) [F5DEF1EB] | Pending | Weight plate held at chest; heels raised and rigid backward lean. |
| Split Squat | DB Split Squat (Dumbbell) [20C1A3CB] | Pending | Two dumbbells outside thighs, low staggered stance. |
| Step Up | - Step Up [128A2381] | Pending | Single foot on box; trailing foot airborne; working thigh red. |
| Sumo Squat | - Sumo Squat [3F5F8D40]; BB Sumo Squat (Barbell) [6622E5A0]; DB Sumo Squat (Dumbbell) [05293BCA]; KB Sumo Squat (Kettlebell) [5E10D0E6] | Pending | Wide turned-out stance, deep squat, red quadriceps/adductors. |
| Walking Lunge | - Walking Lunge [32HKJ34K]; DB Walking Lunge (Dumbbell) [A733CC5B]; SB Walking Lunge (Sandbag) [F30A4F01] | Pending | Dumbbells match first HTML variant; stride direction inferred from name. |

All eight originals inspected: consistent character, chunky square pixels, black background and red working thigh muscles; equipment stays clear of the body. Static lunge pictures cannot establish stepping direction. Glute highlights use the same diagram convention over the shorts; underlying shorts remain grey. No rejected attempts or unresolved pose holds in this batch.

Walking Lunge uses dumbbells because that is the first variant in the HTML brief. The CSV also contains bodyweight ID 32HKJ34K, omitted by the HTML. Parent checked all three Walking Lunge IDs against the 464-entry repository qa/fixtures/exercise-templates.json catalogue; all three are non-custom entries. This is local catalogue evidence, not a fresh Hevy API check. After approval, all three should share the approved image.

## Verification and approval boundary

Canonical cleaner produced eight 64×64 RGBA images with binary alpha. Art validator passes, roadmap --check reports current pages, and git diff --check passes. Original and native64 contact sheet inspected. Full Swift and native builds follow approval and actual integration; this is candidate-only review work. Node ch-lift-art-batch-13 remains active. Claim published to master 3af00dce and Pages. Concurrent sh-skill-records-resync claim preserved during explicit roadmap reconciliation. Claude Artifact tool unavailable, so that separate preview cannot be refreshed.

## Storage receipt

Verified writable SSD UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851 with approximately 153 GiB free before setup. Estimated growth 0.8 GB checkout plus under 30 MB artwork/scratch.

Worktree: /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-13

Scratch: /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-13-20260927

Eight generated files moved from the built-in internal output directory to SSD after each tool return, with SHA-256 and source absence verification. The user approved narrow temporary staging for the first batch then directed continuation of the same workflow for the 275; parent coordination applies that disclosed staging-and-move process. No other internal-storage exception taken. Detailed exact paths, hashes and timings are in generated-files.jsonl and artifact-receipt.json. Post-generation free bytes: external 183785492480, internal 254606856192. Preserve unique images and receipts; keep small receipts at least 90 days. No disposable build/cache created.
