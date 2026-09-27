# Lift art batch 11 — owner review

27 September 2026. Node `ch-lift-art-batch-11`; branch `codex/lift-art-batch-11`.

Eight candidates generated with built-in `image_gen.imagegen` (model/version not exposed), approved bench-press man/style reference attached to every call. Exact prompts and canonical derivatives accompany originals. All owner verdicts pending. No app integration.

Review [sheet](lift-art-batch-11-sheet.png) or [full-resolution gallery](lift-art-batch-11-review.html).

| Lift | Hevy IDs | Owner verdict | Self-check |
|---|---|---|---|
| Dumbbell Step Up | BF6ECE89 Dumbbell Step Up | Pending | Loaded step-up with lead foot on box, trailing leg airborne; dumbbells clear of body, far weight partly occluded. Quadriceps/glute highlights. |
| Frog Jumps | 207DC636 Frog Jumps | Pending | Airborne frog tuck with knees wide and arms reaching forward; leg highlights and silhouette distinct. |
| Front Squat | 5046D0A9 Front Squat | Pending | Deep front squat with bar across front rack, forward elbows and planted feet; front load position distinct. |
| Full Squat | 1283BBA6 Full Squat | Pending | Deep back squat, hips below knees, bar behind shoulders and feet planted; lower-body highlights. |
| Hack Squat | AC5A4C58 Hack Squat, 1E42FD5F Hack Squat (Machine) | Pending | Traditional barbell variant: bar behind legs, straight arms reaching behind; equipment separation readable. See variant source note. |
| Jump Squat | 70D4EBBF Jump Squat | Pending | Airborne squat jump, feet clear and knees moderately bent, arms raised; distinct jump silhouette. |
| Jumping Lunge | 5CC07A1F Jumping Lunge | Pending | Airborne split lunge with bent knees and opposed running arms; leg separation readable. |
| Kettlebell Goblet Squat | A127DA73 Kettlebell Goblet Squat | Pending | Deep goblet squat holding one kettlebell at chest by both horns; hands and weight clear, leg highlights. |

## Verification and boundaries

All eight cleaned icons are 64x64 RGBA with alpha only0/255. Canonical cleaner used; art validation, roadmap build check and whitespace check pass. Originals and icons visually checked for recurring man, pixel style, black background, no text/floor/border, listed muscle highlights and equipment separation. Any pose caveats remain in the individual checks.

Node stays active. Swift tests, iOS compile and project regeneration are due after approved runtime integration and are not claimed here.

## Storage and publication receipt

Worktree `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-11`; scratch `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-11-20260927`. Mounted writable SSD UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` verified before writes; estimated checkout0.8 GB and art below100 MB. Exact originals/icons, hashes, measured sizes, source movement and disk measurements in `artifact-receipt.json` in scratch.

Every generated output moved promptly to SSD with matching SHA-256 and internal source absence verified under the existing narrow authorization. No shared state or unrelated files moved. Pending and rejected work remains owned by this batch; review by11 October, retain failures until resolved then14 days, receipts90 days. Concurrent tasks also write disks; disk-wide deltas are not assigned solely to this batch.

Batch 11 claim published through the supported roadmap publisher to master `b15471baf536f8fb32f07d5a4e1a940108c80501`; GitHub Pages mirror publication succeeded using the supported HTTPS remote. Claude Artifact publication remains held because that tool is unavailable. Publication lock released to coordinator.

## Hack Squat variant source

The brief lists generic Hack Squat (`AC5A4C58`) before Hack Squat (Machine) (`1E42FD5F`), matching separate names in `qa/fixtures/exercise-templates.json`. The candidate therefore uses the first-listed traditional barbell movement. [Hevy’s barbell Hack Squat guide](https://www.hevyapp.com/exercises/how-to-hack-squat/) confirms the bar held behind the legs. The machine variant will share this candidate only if the owner approves that mapping.
