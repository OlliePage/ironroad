# Lift art batch 9 — owner review

Eight candidate pictures generated with the built-in image_gen tool on 27 September 2026. All calls attach bench-press-barbell.png. Exact prompts and deterministic reduction provenance are beside each image. No app mapping or runtime assets changed.

[Contact sheet](lift-art-batch-9-sheet.png) · [Full-size and 64px gallery](lift-art-batch-9-review.html)

| Lift | Hevy templates | Owner verdict | Self-check |
|---|---|---|---|
| Seated Cable Row - Bar Wide Grip | C3BCABB3 Seated Cable Row - Bar Wide Grip | Pending | Two redraws put bar clearly in front. Grip width is foreshortened and less explicit than intended; owner review required. |
| Seated Cable Row - V Grip | 0393F233 Seated Cable Row - V Grip (Cable) | Pending | Compact handle and tucked elbows; far grip partly occluded by rear view. |
| Seated Row | 1DF4A847 Seated Row (Machine) | Pending | Independent row levers and chest support; back highlights. |
| Single Arm Cable Row | D0C4A899 Single Arm Cable Row | Pending | One cable handle and one working-side back highlight; cable clear of torso. |
| Single Arm Lat Pulldown | 2EE45F81 Single Arm Lat Pulldown | Pending | Half-kneeling single-handle pull; working-side lat red. |
| Sternum Pull up (Gironda) | EE2938D1 Sternum Pull up (Gironda) | Pending | Two redraws lowered bar to sternum and increased recline; contact point still stylized, owner review required. |
| Straight Arm Lat Pulldown | D2387AB1 Straight Arm Lat Pulldown (Cable) | Pending | Nearly straight arms, bar at thighs, cable clear of body. |
| Superman | 218DA87C Superman | Pending | Prone extension with lumbar red and raised arms/legs. |

All originals and the sheet were visually inspected. Character, chunky pixel treatment and black background are consistent. Muscle highlights follow the individual prompt; no equipment crosses the body. Review notes above remain owner decisions, not approval.

## Verification

- Canonical clean_exercise_picture.py: 8/8 icons 64 × 64 RGBA, alpha only 0/255.
- Art validator: all rows pass. Roadmap build --check: pages current. git diff --check: passes.
- Candidate-only change; no Swift/native build required or claimed. Integration and its full gates await owner approval.
- Roadmap node ch-lift-art-batch-9 remains active and feeds go-collections. Claim published to master 20facbfd and Pages. Claude Artifact publication unavailable because no Artifact tool is exposed.

## Storage receipt

- Verified SSD /Volumes/2TB_SSD_Storage, UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851, writable before work. Estimated checkout growth 0.8 GB plus under 100 MB media; free space sufficient and checked before writes.
- Worktree: /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-9. Allocated size at review: 825260 KiB.
- Scratch: /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-9-20260927. Allocated size before receipt: 3432 KiB. Owner: lift_art_even batch 9.
- 12 generated files moved promptly from this agent's generated_images folder to SSD under the user's narrow temporary-internal authorization. SHA-256 and source absence verified; exact source paths, destinations and times in generated-files.jsonl and artifact-receipt.json. No shared state relocated.
- Post-generation free bytes: internal 256761061376, external 127892398080. Concurrent tasks write too; disk-wide changes are not attributed to these images.
- Rejected attempts, if any, retained in this scratch's rejected directory pending owner verdict; review deadline 11 October 2026. Preserve unresolved failures, then review cleanup after 14 days. Keep small receipts at least 90 days. Unique candidate work is retained.
