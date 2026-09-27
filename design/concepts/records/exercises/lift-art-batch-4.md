# Lift art batch 4 — owner review

Eight candidate pictures generated with the built-in image_gen tool on 27 September 2026. All calls attach bench-press-barbell.png. Exact prompts and deterministic reduction provenance are beside each image. No app mapping or runtime assets changed.

[Contact sheet](lift-art-batch-4-sheet.png) · [Full-size and 64px gallery](lift-art-batch-4-review.html)

| Lift | Hevy templates | Owner verdict | Self-check |
|---|---|---|---|
| Leg Raise Parallel Bars | 0482DA98 Leg Raise Parallel Bars | Pending | Locked arms and straight horizontal legs; parallel rails clear of torso. |
| Lying Knee Raise | BD5935CF Lying Knee Raise | Pending | Bent knees and supported upper body; no equipment. |
| Lying Leg Raise | 09C9F635 Lying Leg Raise | Pending | Straight joined legs at low hovering angle. |
| Oblique Crunch | DBE341AA Oblique Crunch | Pending | Knees tilted to side with lateral trunk curl. |
| Reverse Crunch | 7952B5CD Reverse Crunch | Pending | Pelvic curl lifts hips distinctly above supported shoulders. |
| Reverse Plank | 99B49684 Reverse Plank | Pending | Face-up rigid body, straight arms and legs. |
| Side Bend | 37F9EDA7 Side Bend, 026FD047 Side Bend (Dumbbell) | Pending | Unweighted standing lateral bend with oblique red. |
| Side Plank | E3EDA509 Side Plank | Pending | Redrawn to rest elbow and horizontal forearm; rejected vertical-forearm version retained. |

All originals and the sheet were visually inspected. Character, chunky pixel treatment and black background are consistent. Muscle highlights follow the individual prompt; no equipment crosses the body. Review notes above remain owner decisions, not approval.

## Verification

- Canonical clean_exercise_picture.py: 8/8 icons 64 × 64 RGBA, alpha only 0/255.
- Art validator: all rows pass. Roadmap build --check: pages current. git diff --check: passes.
- Candidate-only change; no Swift/native build required or claimed. Integration and its full gates await owner approval.
- Roadmap node ch-lift-art-batch-4 remains active and feeds go-collections. Claim published to master 97a05eeb and Pages. Claude Artifact publication unavailable because no Artifact tool is exposed.

## Storage receipt

- Verified SSD /Volumes/2TB_SSD_Storage, UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851, writable before work. Estimated checkout growth 0.8 GB plus under 100 MB media; free space sufficient and checked before writes.
- Worktree: /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-4. Allocated size at review: 794168 KiB.
- Scratch: /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-4-20260927. Allocated size before receipt: 668 KiB. Owner: lift_art_even batch 4.
- 9 generated files moved promptly from this agent's generated_images folder to SSD under the user's narrow temporary-internal authorization. SHA-256 and source absence verified; exact source paths, destinations and times in generated-files.jsonl and artifact-receipt.json. No shared state relocated.
- Post-generation free bytes: internal 257003462656, external 168837279744. Concurrent tasks write too; disk-wide changes are not attributed to these images.
- Rejected attempts, if any, retained in this scratch's rejected directory pending owner verdict; review deadline 11 October 2026. Preserve unresolved failures, then review cleanup after 14 days. Keep small receipts at least 90 days. Unique candidate work is retained.
