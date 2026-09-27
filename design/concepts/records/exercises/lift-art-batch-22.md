# Lift art batch 22 — owner review

Eight candidate pictures generated with the built-in image_gen tool on 27 September 2026. All calls attach bench-press-barbell.png. Exact prompts and deterministic reduction provenance are beside each image. No app mapping or runtime assets changed.

[Contact sheet](lift-art-batch-22-sheet.png) · [Full-size and 64px gallery](lift-art-batch-22-review.html)

| Lift | Hevy templates | Owner verdict | Self-check |
|---|---|---|---|
| Reverse Skull Crusher | 9ca4b1da-17cf-4bc1-b1ce-eb29c2a29998 Reverse Skull Crusher | Pending | Custom reps-only lift interpreted as bodyweight bench skull crusher; redraw brings forehead toward hands with elevated elbows. Owner to confirm intended variation. |
| Seated Dip Machine | 5122E7D9 Seated Dip Machine | Pending | Seated lever handles and rear-arm highlights read; machine geometry is stylized. |
| Seated Triceps Press | 234BC743 Seated Triceps Press | Pending | Single dumbbell behind head and raised elbows read clearly. |
| Single Arm Triceps Pushdown | 552AB030 Single Arm Triceps Pushdown (Cable) | Pending | One working arm and high cable attached to handle; rear triceps highlighted only. |
| Triceps Extension | 2F8D3067 Triceps Extension (Barbell), 21310F5F Triceps Extension (Cable), 3765684D Triceps Extension (Dumbbell), 3092FADD Triceps Extension (Machine), 6182EE83 Triceps Extension (Suspension) | Pending | Second redraw uses strict side profile to show barbell behind head and deeply bent elbow; far arm and far plate occluded. |
| Triceps Kickback | EC3B69A3 Triceps Kickback (Cable), 6127A3AD Triceps Kickback (Dumbbell) | Pending | Second redraw restores pulley in front; cable visibly overlaps shorts/leg in foreground perspective. Owner must review cable clearance before integration. |
| Triceps Pressdown | CDC472B1 Triceps Pressdown | Pending | Short straight attachment and both arms near extension distinguish pressdown. |
| Triceps Rope Pushdown | 94B7239B Triceps Rope Pushdown | Pending | Second redraw shows both complete arms connected and fists gripping both rope ends; chest stays tan. |

All originals and the sheet were visually inspected. Character, chunky pixel treatment and black background are consistent. Muscle highlights follow the individual prompt. The kickback cable has a visible foreground overlap and remains an explicit owner-review hold for clearance. Review notes above remain owner decisions, not approval.

## Verification

- Canonical clean_exercise_picture.py: 8/8 icons 64 × 64 RGBA, alpha only 0/255.
- Art validator: all rows pass. Roadmap build --check: pages current. git diff --check: passes.
- Candidate-only change; no Swift/native build required or claimed. Integration and its full gates await owner approval.
- Roadmap node ch-lift-art-batch-22 remains active and feeds go-collections. Claim published to master a8068db5 and Pages. Claude Artifact publication unavailable because no Artifact tool is exposed.

## Storage receipt

- Verified SSD /Volumes/2TB_SSD_Storage, UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851, writable before work. Estimated checkout growth 0.8 GB plus under 100 MB media; free space sufficient and checked before writes.
- Worktree: /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-22. Allocated size at review: 825100 KiB.
- Scratch: /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-22-20260927. Allocated size before receipt: 5180 KiB. Owner: lift_art_even batch 22.
- 15 generated files moved promptly from this agent's generated_images folder to SSD under the user's narrow temporary-internal authorization. SHA-256 and source absence verified; exact source paths, destinations and times in generated-files.jsonl and artifact-receipt.json. No shared state relocated.
- Post-generation free bytes: internal 250970648576, external 255512260608. Concurrent tasks write too; disk-wide changes are not attributed to these images.
- Rejected attempts, if any, retained in this scratch's rejected directory pending owner verdict; review deadline 11 October 2026. Preserve unresolved failures, then review cleanup after 14 days. Keep small receipts at least 90 days. Unique candidate work is retained.

## Movement interpretation

The fixture marks Reverse Skull Crusher as custom and reps_only without equipment. The bodyweight bench interpretation is consistent with [coach Nick Tumminello’s reverse skull crusher description](https://archive.t-nation.com/workouts/unconventional-workout-triceps/); it is an inference pending owner confirmation, not a verified definition of this custom lift.

Git common storage: /Volumes/2TB_SSD_Storage/MacOffload/Development/Projects/ironroad-lift-art.git (external independent object store).
