# Lift art batch 2 — approved integration

Eight approved pictures generated with the built-in image_gen tool on 27 September 2026. All calls attach bench-press-barbell.png. Exact prompts and deterministic reduction provenance are beside each image. Ollie explicitly approved the whole batch on 27 September 2026: “Approve batch 2”. The eight images are now wired into the shared app catalogue for every indexed Hevy template ID (nine IDs, because Decline Crunch and its weighted variant share one picture).

[Contact sheet](lift-art-batch-2-sheet.png) · [Full-size and 64px gallery](lift-art-batch-2-review.html)

| Lift | Hevy templates | Owner verdict | Self-check |
|---|---|---|---|
| Dead Bug | D8911FC4 Dead Bug | Approved | Opposite-limb extension; accepted as shown by Ollie. |
| Decline Crunch | BC10A922 Decline Crunch, B2398CD1 Decline Crunch (Weighted) | Approved | Unweighted crunch and decline bench readable. |
| Decline Russian twist | a93618dd-a9e7-4157-9f2b-4dc27e02d19f Decline Russian twist (weighted) | Approved | Weight plate clear of torso; twisted trunk. |
| Dragon Flag | AFC29472 Dragon Flag | Approved | Rigid near-horizontal suspended body, only upper shoulders supported. |
| Dragonfly | B7192800 Dragonfly | Approved | Raised diagonal dragon-flag-family pose. [ASSUMPTION] Dragonfly is the straight-body core variant; Ollie approved the batch as shown. |
| Elbow to Knee | A01BE509 Elbow to Knee | Approved | Raised shoulders and bent knee; elbow-to-knee contact is subtle. |
| Flutter Kicks | 2FA77B28 Flutter Kicks | Approved | Straight legs separated vertically, not crossed. |
| Hanging Knee Raise | 08590920 Hanging Knee Raise | Approved | Fixed pull-up pipe and knee tuck. First attempt rejected for copied barbell plates. |

All originals and the sheet were visually inspected. The character, chunky pixel treatment and black background are consistent. Red remains on abdominal muscles and side waist; no equipment crosses a body. Ollie accepted the displayed poses and the documented Dragonfly interpretation in the batch approval.

## Verification

- Canonical clean_exercise_picture.py: 8/8 icons 64 × 64 RGBA, alpha only 0/255.
- Art validator: all rows pass. Roadmap build --check: pages current (402 nodes). git diff --check: passes.
- Mapping/asset verification failed before wiring and now passes: all nine indexed IDs map to the intended eight images; no duplicate IDs; shipped PNGs equal the approved reductions byte-for-byte.
- Project regeneration check: current; five checks pass.
- Parent agent independently reviewed all nine template IDs, shared Decline Crunch mapping, preserved custom UUID and retained batch 1 mappings; no findings.
- Final full Swift suite after the concurrent source merge: 2,846 tests in 338 suites pass, exit 0.
- Generic iOS Simulator compile: BUILD SUCCEEDED, exit 0, including embedded Watch targets.
- Roadmap node ch-lift-art-batch-2 is released to branch after passing integration gates and feeds go-collections. Claim published to master fff6343e and Pages. Claude Artifact publication unavailable because no Artifact tool is exposed.

## Storage receipt

- Verified SSD /Volumes/2TB_SSD_Storage, UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851, writable; before work approximately 171 GiB free. Estimated checkout growth 0.8 GB plus under 100 MB media.
- Worktree: /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/lift-art-2. Allocated size at review: 794552 KiB.
- Scratch: /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-2-20260927. Allocated size before final receipt: 760 KiB; rejected barbell version retained there. Owner: lift_art_even batch2.
- Nine generated files moved promptly from this agent's generated_images folder to SSD under the user's narrow temporary-internal authorization. SHA-256 and source absence verified; exact source paths, destinations and times in generated-files.jsonl, plus artifact-receipt.json. No shared state relocated.
- Post-generation free bytes: internal 257552633856, external 146903257088. Concurrent tasks write too; disk-wide changes are not attributed to these images.
- Rejected attempt held pending owner verdict; review deadline 11 October 2026. Preserve unresolved failures, then review cleanup after 14 days. Keep small receipts at least 90 days. Unique candidate work is retained.

## Integration storage and ownership

Integration owner: Codex lift_art, transferred from lift_art_even after approval.
Source base includes merged batch 1 and the current published roadmap. No other
batch's unapproved art is activated.

Before writes, SSD UUID and writability were rechecked; 167,718,309,888 bytes
were free. Batch 2 uses its own `build/`, `tmp/`, gate logs and result files in
its scratch run; Time Machine exclusions for those disposable directories
were verified. It reuses only the completed batch 1 compiler/package caches
at `lift-art-batch-1-20260927/cache`, preventing another 25 GiB Xcode CAS
allocation. Those shared caches are now held for batch 2; no active cache is
deleted. Exact command/environment metadata lives in `run_gates.py` and the
per-gate JSON receipts. This qualification does not imply deployment or a
physical-device install.

Both full gates completed successfully at 20:46 UTC on 27 September. Exact
commands and environment paths are in `run_gates.py`; `swift-gate-result.json`
and `ios-gate-result.json` record exit 0 and timings. Full output is preserved
in `swift-gate.log` and `ios-gate.log`. This is source/build qualification;
no device installation or deployment was performed.

### Concurrent source update qualification — resolved

While final roadmap reconciliation was in progress, master received the
skill-records feature source changes. These were merged normally at
`d747aef1`. Initial 2,777-test/build evidence above predates those changes;
the original logs/results have been preserved with `-initial` in their names.
The PR returned to draft while fresh full-suite and iOS qualification ran.
The refreshed Xcode result bundle is `build/ios-refreshed.xcresult`.

The refreshed art check first found four upstream historical concept exports
without sidecars. Their existing README identifies the editable Claude canvas;
source-evidence capture sidecars now record that provenance, last image commit
and SHA-256. Original image bytes are unchanged. Exact historical capture
commands/timestamps are unavailable and no generation prompt was fabricated.
The art validator passes after this provenance-only repair.

The qualification hold is resolved: the refreshed full Swift run passed
2,846 tests in 338 suites (20:53 UTC), and the generic iOS Simulator compile
passed at 20:52 UTC. Project regeneration and all five script checks passed;
the art validator and nine-ID/approved-byte verifier pass. These final results
cover source at `d747aef1`; subsequent provenance, report and roadmap changes
do not alter app or test source. The roadmap returns to `branch` qualification.
