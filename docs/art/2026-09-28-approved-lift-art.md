# Approved lift art integration — 28 September 2026

Ollie approved the reviewed selections with: “better. lets get this onto the app and we can improve later. remove this one, it looks like a monser.” The removed screenshot was the retained Wide-Elbow Triceps Press reject; that entire lift is excluded. The earlier Weighted Kneeled Barista skip remains excluded. The accepted scope is batches 1–25 (198 selected lift groups) and flat bench control v3. Unshown batches 26–28 and ungenerated later batches are outside this change.

This adds 182 asset sets and 217 exact Hevy template mappings, retaining the 16 groups already integrated. The resolver now contains 317 IDs sharing 279 assets. Existing mappings remain unchanged. All existing runtime files remain byte-identical except the approved barbell bench PNG. The JSON manifest records original, exact prompt, reviewed icon and runtime hashes for each selection. Each new icon was rebuilt by `tools/art/clean_exercise_picture.py` and matched the reviewed 64-pixel output exactly. Nonhex Walking Lunge, Plate Squeeze and Kettlebell Halo IDs are backed by the repository exercise catalogue; no template IDs were guessed.

The bench replacement has a versioned master and exact prompt beside it. The old bench concept remains historical. The new pose uses the cited Muscle & Fitness photo, with the bicep-curl image supplying character style. Only the runtime barbell bench illustration changes.

## Acceptance and remaining art work

Known anatomical, grip, equipment-contact and movement-phase flaws remain documented in the external review/audit receipts. Owner acceptance permits integration now and improvement later; these assets are not relabelled as anatomical QA passes. No new images were generated for this integration. Original candidates, rejected iterations and exact prompts remain preserved on the SSD.

Approval and audit receipts: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-review-20260927/`; bench controls/audit: `../lift-art-bench-audit-20260927/`. The rejected display SHA is recorded in the manifest and is not included in the integration.

## Technical verification

On source commit `8a5324c6985b2f145d4d2bf642c6996650afd983`: full `tools/scripts/test.sh` passed 2,870 tests in 340 suites (exit 0); generic iOS Simulator compilation succeeded (exit 0), including the shared exercise asset catalogue in IronroadWatch. `tools/scripts/regenerate-project.sh --check` and its five unit tests passed; art validation and diff hygiene passed. Independent review found no mapping, source, exclusion or resource-wiring blockers. The preservation audit confirmed all 100 prior mappings and 194 prior runtime files unchanged, with the bench PNG as the sole prior file replacement. All 198 selected group icons match their reviewed canonical reductions. Exact commands, logs and result JSON are in the task scratch directory below.

These are source, test and compile results. No physical-device installation, executed UIKit asset-loading test or runtime visual acceptance is claimed.

## Storage receipt

Worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-approved-integration`. Independent Git common store: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Projects/ironroad-lift-art.git`. Output, package/compiler cache and per-process temporary paths: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-approved-integration-20260928/{build,cache,tmp}`. Mount UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` and writability were verified before writes; measured SSD free space was 237 GiB, estimated build peak 35 GiB. Only disposable directories are excluded from Time Machine. The scratch baseline records every pre-change runtime file hash. Exact gate commands, logs, results and final measured sizes are retained there.

Post-gate allocation: build 5.5 GiB, cache 899 MiB, temporary files 78 MiB, worktree 931 MiB. Measured free space: SSD 229 GiB, internal 235 GiB. Build processes exited successfully; unique logs/results remain retained.
