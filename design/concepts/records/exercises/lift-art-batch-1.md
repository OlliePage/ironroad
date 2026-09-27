# Lift art batch 1 — owner review

27 September 2026. Roadmap `ch-lift-art-batch-1`; branch
`codex/lift-art-batch-1`, cut from `origin/master` at `4517ea27`.

Eight candidates from the supplied lift-art brief, generated with Codex desktop's
built-in `image_gen.imagegen`. The image model/version is not exposed. Every
generation used `bench-press-barbell.png` as the style and character reference;
the exact final prompt is beside each original and derived icon.

Review [the sheet](lift-art-batch-1-sheet.png) or [the local gallery](lift-art-batch-1-review.html).
The gallery opens originals at full resolution; the sheet pairs scaled originals
with native 64px icons and enlarged icon previews. Nothing is wired into the app.

| # | Lift | Hevy template ID | Owner verdict | Self-check |
|---|---|---|---|---|
| 1 | Ab Scissors | B4F2FF72 | Pending | Abdomen-only red; crossed-leg silhouette. First attempt rejected for red chest. |
| 2 | Ab Wheel | 99D5F10E | Pending | Character and equipment readable. Rollout remains partly extended; confirm pose before acceptance. |
| 3 | Bicycle Crunch | A41C7261 | Pending | Low extended leg, bent opposite knee, abdominal red. Elbow-to-knee twist is subtle. |
| 4 | Bicycle Crunch Raised Legs | 594450D2 | Pending | Elevated extended leg visibly differs from #3; same character and abdominal red. |
| 5 | Cable Core Pallof Press | CC55119B | Pending | Redrawn so cable ends at hands clear of torso. Lateral anti-rotation orientation needs owner confirmation. |
| 6 | Cable Crunch | 23A48484 | Pending | Kneeling curl, rope held beside temples, no equipment through body. |
| 7 | Cable Twist (Down to up) | 92D858EA | Pending | Redrawn with low pulley and high hands; cable entirely outside body silhouette. |
| 8 | Cable Twist (Up to down) | A2D838BD | Pending | High pulley and low hands; cable visibly passes in front of body, not through it. |

All candidates keep short brown hair, warm tan skin, dark shorts, black trainers
with white soles, square-pixel shading, dark outlines, black background and no
text/floor/border. Red stays on the abdomen and waist; poses and muscle emphasis
remain subject to the owner's review. The full-size cable-machine equipment
makes the figures smaller at 64px than the floor movements; the sheet exposes
that tradeoff rather than concealing it with enlarged-only previews.

## Verification at the review boundary

- Canonical `tools/art/clean_exercise_picture.py` produced all eight reductions.
  Each is 64 × 64 RGBA with only alpha 0 and 255.
- `python3 tools/art/validate_art.py`: all rows pass after adding required
  prompt/provenance sidecars for every derived icon and sheet.
- `python3 tools/roadmap/build_tech_tree.py --check`: built pages current,
  401 nodes; batch feeds `go-collections` and onward to production readiness.
- `git diff --check`: passed.
- No runtime assets, `ExercisePicture.swift` mappings or build inputs changed.
  Swift suite, iOS compile and project regeneration gates remain due after
  approval and integration; they are not claimed as passed here.

The node remains active. Once Ollie records explicit individual or batch approval,
wire only approved images and every template ID for each approved lift. Redraw
rejected or held candidates. Run the full gates from the brief, then release
the node to `branch` with this file as evidence. Approval is not inferred from
the existence of these files or the draft PR.

## Storage and publication receipt

- SSD `/Volumes/2TB_SSD_Storage` verified mounted, writable and UUID
  `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` before writes; initial free space
  193,446,539,264 bytes. Estimated new checkout 0.8 GB and art under 100 MB.
- Worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-1`.
- Scratch: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-1-20260927`.
  Contains exact prompt sets, the sheet builder, three rejected attempts,
  movement receipts and SHA-256 inventory in `artifact-receipt.json`.
- Ollie explicitly allowed temporary internal generated files for this batch.
  All 11 generated source files were moved promptly from this agent's
  `/Users/olliepage/.codex/generated_images/01a0e465-a5b6-7052-9073-97d62d6ae556/`
  outputs to the SSD, with matching hashes and original-path absence verified.
  No other agent's images or shared control directories were altered.
- Post-generation measurement: worktree 814,069,890 bytes; scratch 2,296,210
  bytes before this final receipt. Internal free 258,186,768,384 bytes;
  external free 190,030,708,736 bytes. Concurrent sessions are writing too;
  disk-wide changes are not attributed to this batch. Its generated data is
  accounted for by individual hashes and paths.
- Rejected candidates remain owned by this task, held pending review until
  11 October 2026. Preserve until the replacement verdicts are resolved, then
  review cleanup under the 14-day failure retention rule. Keep the small
  receipt at least 90 days. No unrelated scratch was copied or deleted.
- Claim published to master `a5304b19`; Pages mirror published successfully
  via HTTPS after SSH authentication failed. The existing pre-push roadmap
  gate ran successfully. The Claude Artifact tool is unavailable in this
  session, so that separate artifact URL could not be refreshed.
