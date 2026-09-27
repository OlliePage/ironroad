# Lift art batch 16 — owner review

Eight candidate pictures generated with the built-in image_gen tool on 27 September 2026. All calls attach bench-press-barbell.png. Exact prompts and deterministic reduction provenance are beside each image. No app mapping or runtime assets changed.

[Contact sheet](lift-art-batch-16-sheet.png) · [Full-size and 64px gallery](lift-art-batch-16-review.html)

| Lift | Hevy templates | Owner verdict | Self-check |
|---|---|---|---|
| Kneeling Push Up | B74A95BB Kneeling Push Up | Pending | Knees supported, raised feet and bent elbows distinguish the variation; chest red only. |
| One Arm Push Up | B140095E One Arm Push Up | Pending | Single supporting hand and other arm behind back read clearly; rear leg is foreshortened in the wide stance. |
| Plank Pushup | 31436F5D Plank Pushup | Pending | Interpreted as up-down plank: one forearm and opposite palm support the transition. |
| Plate Press | 982734D4 Plate Press | Pending | Interpreted as lying plate bench press; redraw lowers the plate and bends elbows, but exact bottom depth remains stylized. |
| Plate Squeeze (Svend Press) |  | Pending | Redrawn for flat palms squeezing the two plate faces; extended press and visible thin plate edge distinguish the variation. |
| Push Up - Close Grip | 947DAC23 Push Up - Close Grip | Pending | Close palms and tucked elbows at bottom read clearly. |
| Ring Dips | 51A0EDAA Ring Dips | Pending | Suspended crossed feet, bent elbows and two rings read clearly; straps occlude arms without penetrating body. |
| Ring Push Up | AEA56BDC Ring Push Up | Pending | Horizontal plank and two ring grips distinguish this from ring dips; straps remain visible at 64px. |

All originals and the sheet were visually inspected. Character, chunky pixel treatment and black background are consistent. Muscle highlights follow the individual prompt; no equipment crosses the body. Review notes above remain owner decisions, not approval.

## Verification

- Canonical clean_exercise_picture.py: 8/8 icons 64 × 64 RGBA, alpha only 0/255.
- Art validator: all rows pass. Roadmap build --check: pages current. git diff --check: passes.
- Candidate-only change; no Swift/native build required or claimed. Integration and its full gates await owner approval.
- Roadmap node ch-lift-art-batch-16 remains active and feeds go-collections. Claim published to master 4cf19faa and Pages. Claude Artifact publication unavailable because no Artifact tool is exposed.

## Storage receipt

- Verified SSD /Volumes/2TB_SSD_Storage, UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851, writable before work. Estimated checkout growth 0.8 GB plus under 100 MB media; free space sufficient and checked before writes.
- Worktree: /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-16. Allocated size at review: 824112 KiB.
- Scratch: /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-16-20260927. Allocated size before receipt: 1384 KiB. Owner: lift_art_even batch 16.
- 10 generated files moved promptly from this agent's generated_images folder to SSD under the user's narrow temporary-internal authorization. SHA-256 and source absence verified; exact source paths, destinations and times in generated-files.jsonl and artifact-receipt.json. No shared state relocated.
- Post-generation free bytes: internal 254538461184, external 301888208896. Concurrent tasks write too; disk-wide changes are not attributed to these images.
- Rejected attempts, if any, retained in this scratch's rejected directory pending owner verdict; review deadline 11 October 2026. Preserve unresolved failures, then review cleanup after 14 days. Keep small receipts at least 90 days. Unique candidate work is retained.
