# Lift art batch 1 — approved integration

27 September 2026. Roadmap `ch-lift-art-batch-1`; branch
`codex/lift-art-batch-1`, cut from `origin/master` at `4517ea27`.

Eight approved pictures from the supplied lift-art brief, generated with Codex desktop's
built-in `image_gen.imagegen`. Ollie approved all eight on 27 September 2026: “looks good with those 8, keep that style and then carry on on the 275”. The image model/version is not exposed. Every
generation used `bench-press-barbell.png` as the style and character reference;
the exact final prompt is beside each original and derived icon.

Review [the sheet](lift-art-batch-1-sheet.png) or [the local gallery](lift-art-batch-1-review.html).
The gallery opens originals at full resolution; the sheet pairs scaled originals
with native 64px icons and enlarged icon previews. Each approved icon is now wired into the shared app catalogue and every corresponding Hevy template ID from the source index.

| # | Lift | Hevy template ID | Owner verdict | Self-check |
|---|---|---|---|---|
| 1 | Ab Scissors | B4F2FF72 | Approved | Abdomen-only red; crossed-leg silhouette. First attempt rejected for red chest. |
| 2 | Ab Wheel | 99D5F10E | Approved | Character and equipment readable. Rollout remains partly extended; accepted as shown by Ollie. |
| 3 | Bicycle Crunch | A41C7261 | Approved | Low extended leg, bent opposite knee, abdominal red. Elbow-to-knee twist is subtle. |
| 4 | Bicycle Crunch Raised Legs | 594450D2 | Approved | Elevated extended leg visibly differs from #3; same character and abdominal red. |
| 5 | Cable Core Pallof Press | CC55119B | Approved | Redrawn so cable ends at hands clear of torso. Lateral anti-rotation orientation accepted as shown by Ollie. |
| 6 | Cable Crunch | 23A48484 | Approved | Kneeling curl, rope held beside temples, no equipment through body. |
| 7 | Cable Twist (Down to up) | 92D858EA | Approved | Redrawn with low pulley and high hands; cable entirely outside body silhouette. |
| 8 | Cable Twist (Up to down) | A2D838BD | Approved | High pulley and low hands; cable visibly passes in front of body, not through it. |

All candidates keep short brown hair, warm tan skin, dark shorts, black trainers
with white soles, square-pixel shading, dark outlines, black background and no
text/floor/border. Red stays on the abdomen and waist; poses and muscle emphasis
were accepted as shown in the batch review. The full-size cable-machine equipment
makes the figures smaller at 64px than the floor movements; the sheet exposes
that tradeoff rather than concealing it with enlarged-only previews.

## Verification

- Canonical `tools/art/clean_exercise_picture.py` produced all eight reductions.
  Each is 64 × 64 RGBA with only alpha 0 and 255.
- `python3 tools/art/validate_art.py`: all rows pass after adding required
  prompt/provenance sidecars for every derived icon and sheet.
- `python3 tools/roadmap/build_tech_tree.py --check`: built pages current,
  401 nodes; batch feeds `go-collections` and onward to production readiness.
- `git diff --check`: passed.
- Integration receipt: all eight indexed IDs resolve to their intended images;
  each asset is byte-identical to its approved reduction, with unique template IDs.
- Project regeneration check: current, five script checks pass.
- Full Swift gate passed: 2,777 tests in 326 suites; exit 0.
- Generic iOS Simulator compile passed: `BUILD SUCCEEDED`, exit 0; embedded
  Watch targets compiled as part of the iPhone scheme.
- Parent agent independently reviewed the eight mappings, catalogue manifests,
  unchanged approved image bytes and approval receipt; no findings.

The eight approved assets use one universal 1x 64px image per imageset. The shared
mapping covers each lift's complete indexed template list (one ID each in batch 1),
so iPhone and Watch consumers resolve the same artwork. The node is released to `branch` after these integration gates passed. No merge, deployment or physical-device proof
is implied by artwork approval.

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

### Approved integration qualification

Approval and integration completed on 27 September 2026. Gate commands,
environment overrides, start/finish times and exit codes are preserved in
`swift-gate-result.json`, `ios-gate-result.json` and `run_gates.py` under the
same SSD scratch directory; full logs are `swift-gate.log` and `ios-gate.log`.
The canonical image/mapping verifier is `verify_integration.py` in that run.
It failed before wiring and passed after wiring for all eight indexed IDs.

Build products use `build/swift`, `build/DerivedData`, `build/SourcePackages`
and `build/ios.xcresult`. Package, compiler, SDK and content-addressed caches
use `cache/`; temporary files use `tmp/`. All resolve onto the verified SSD;
`tmutil isexcluded` confirmed all three disposable directories excluded.
Xcode's content-addressed compilation cache allocated approximately 25 GiB,
which explains the temporary storage growth. Build/cache files remain held
until final source-base review, then the task owner will reclaim only those
rebuildable artifacts after confirming no active callers. Exact logs, result
metadata, rejected art and approval evidence stay preserved.

This is compile/test qualification, not physical-device or deployment proof.
