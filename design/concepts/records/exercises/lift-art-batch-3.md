# Lift art batch 3 — owner review

27 September 2026. Roadmap `ch-lift-art-batch-3`; branch `codex/lift-art-batch-3`.

Eight candidates generated with built-in `image_gen.imagegen` (model/version not exposed), using the approved bench-press character/style reference on every call. Exact prompts accompany originals and canonical 64px derivatives. All owner verdicts remain pending; no runtime files changed.

Review [contact sheet](lift-art-batch-3-sheet.png) or [full-resolution gallery](lift-art-batch-3-review.html).

| Lift | Hevy ID | Owner verdict | Self-check |
|---|---|---|---|
| Hanging Leg Raise | F8356514 | Pending | Fixed pull-up rack replaces rejected floating barbell. Straight-leg L position; abdomen and obliques red. |
| Heel Taps | 567FB505 | Pending | Heel-reaching side bend with lifted shoulders and abdominal red. |
| Hollow Rock | 970ADF87 | Pending | Straight arms and legs in low hollow-body curve; no equipment. |
| Jack Knife | D410F649 | Pending | Feet in suspension straps; knees tuck below torso and arms support body. |
| Jackknife Sit Up | 32B0B590 | Pending | Clear V-shaped balance with straight legs and arms reaching toes. |
| Knee Raise Parallel Bars | 98237BA2 | Pending | Redrawn to separate feet from rails and show both hand grips. |
| L-Sit Hold | 6D54A050 | Pending | Straight-leg L on low parallettes; abdomen, obliques and quadriceps red as prompted. |
| Landmine 180 | 923874CA | Pending | Rotated landmine endpoint; bar visibly overlays foreground thigh rather than ending inside it. Owner should confirm pose clarity. |

## Verification and scope

All eight reductions are 64x64 RGBA with hard alpha 0/255, produced by `tools/art/clean_exercise_picture.py`. The art validator, roadmap build check and whitespace check pass. Same recurring man, black backgrounds, square pixels, no text/floor/border; equipment poses were inspected at original and icon size. The rack reduces figure size at 64px; the review sheet exposes it.

Swift tests, iOS compilation and project regeneration are due only after approved integration; not run or claimed for these candidate-only assets. The node stays active until approval and integration evidence.

## Storage and publication receipt

Verified mounted writable SSD UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, initially 183 GB free. Estimated checkout 0.8 GB plus art below 100 MB. Worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-3`. Scratch: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-3-20260927`. Its `artifact-receipt.json` records every original/icon hash, size, path, generated movement and disk measurement.

Ten generated tool outputs were immediately moved to SSD under the standing narrow authorization; all source paths are absent and hashes match. Two rejected first attempts and prompts remain in owned scratch for review by 11 October; retain failures until resolved, then 14 days, and receipts 90 days. No shared agent state or unrelated files moved. Concurrent disk writes prevent attributing disk-wide deltas solely to this batch.

Claim and gate published to master `4b7c71aa`; Pages mirror published via HTTPS. Concurrent batch-2 gate changes were explicitly reconciled with master ancestry and rebuilt pages. Claude Artifact tool unavailable, so its separate artifact URL remains a publication hold.
