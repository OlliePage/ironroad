# Lift art batch 8 — candidates for review

Eight back-lift pictures generated on 27 September 2026 with the built-in image_gen tool and approved bench-press reference. Exact prompts and reduction provenance accompany each image. Ollie has not approved this batch; no app asset or catalogue mapping is changed.

[Contact sheet](lift-art-batch-8-sheet.png) · [Originals and 64px gallery](lift-art-batch-8-review.html)

| Lift | Every indexed Hevy template | Owner verdict | Self-check |
|---|---|---|---|
| Negative Pull Up | BW Negative Pull Up [F60BDDF8] | Pending | Fixed plain bar; lowered bent-elbow position; descent direction inferred from lift name. |
| Pendlay Row | BB Pendlay Row (Barbell) [018ADC12] | Pending | Pose phase hold: horizontal hinge corrected, but arms extended rather than peak contraction. |
| Rack Pull | - Rack Pull [FE389074] | Pending | Recognizable rack pull at lockout rather than the requested hardest point. |
| Renegade Row | DB Renegade Row (Dumbbell) [1B89CA1B] | Pending | One dumbbell supports plank, one rows beside ribs; rear angle hides abdominal highlight. |
| Reverse Grip Lat Pulldown | CB Reverse Grip Lat Pulldown (Cable) [046E25A2] | Pending | Seated cable pull; rear view makes underhand grip less explicit at 64px. |
| Ring Pull Up | - Ring Pull Up [5F09F0FC] | Pending | Two rings, suspended feet, bent elbows and visible red back. |
| Rope Straight Arm Pulldown | - Rope Straight Arm Pulldown [9273BA17] | Pending | Rope ends beside thighs, near-straight arms, clear diagonal cable. |
| Seal Row | BB Seal Row (Barbell) [DF3BDB9C]; DB Seal Row (Dumbbell) [7E93E23F] | Pending | Pose phase hold: supported prone row, but arms extended rather than peak contraction. |

The same character, black background, chunky pixel shading and red back highlights are consistent. Every image was inspected at original and 64px sizes. Pendlay and Seal remain explicitly held for movement-phase review after two corrective attempts each: the final poses are recognizable but do not show peak contraction. Four earlier attempts are retained externally. No more retries are implied by this handoff.

## Verification and boundary

Eight reductions pass 64×64 RGBA and binary-alpha checks using the canonical clean_exercise_picture.py. Art validator: all rows pass. Roadmap --check: built pages current. git diff --check: passes. Parent independently inspected the sheet and agrees with the two explicit pose-phase holds. Full Swift/iOS gates are deferred until explicit art approval and runtime integration. Seal Row's barbell and dumbbell IDs must eventually share the approved barbell picture. This batch remains active on ch-lift-art-batch-8; it is not branch-qualified for integration. Claim published at master 062951e6 and the Pages mirror. Claude Artifact tool is unavailable, so that separate preview cannot be refreshed.

## Storage receipt

Owner: lift_art. Verified external SSD UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851, writable, approximately 146 GiB free before setup. Estimated growth: 0.8 GB checkout and below 30 MB artwork/scratch.

Worktree: /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-8

Scratch and detailed receipts: /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-8-20260927

All 12 tool outputs were moved from their exact internal generated_images paths to SSD immediately after the tool returned, with SHA-256 and source-removal verification. The narrow staging exception was explicitly approved for the first batch, followed by Ollie's instruction to keep the style and carry on with the 275; parent coordination applies that disclosed staging-and-move workflow to the continuation. No other internal scratch/cache exception is taken. Final free bytes: external 160584962048, internal 254704971776. Concurrent writes prevent attributing disk-wide changes to this task. Unique rejected images remain under scratch/rejected pending review by 11 October; receipts retained at least 90 days.
