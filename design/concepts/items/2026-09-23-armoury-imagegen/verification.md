# Verification receipt · 23 September 2026

Owner: Codex task `01a0cef9-f571-7510-a01d-dcf679efc417`.
Branch: `Codex/armoury-imagegen`. Source baseline: `f0b20861`.
Scope: six proposed item images and a review gallery; no runtime or economy changes.

## Checks performed

- `python3 tools/art/validate_art.py`: all rows pass, before and after the new assets and AI-proposed decision AD-030.
- `python3 design/concepts/items/2026-09-23-armoury/vocab_check.py .`: 312 catalogue strings checked; clean. The item text/data were not changed.
- PNG readback: six 1254 × 1254 RGBA files, 5,591,209 bytes total; genuine transparent pixels and visible content in each. SHA-256 hashes and alpha statistics are in `manifest.json`.
- Every gallery image, prompt and source link resolves to a repository file.
- Desktop gallery inspected at 1260 px wide; 48, 56 and 96 px samples visible for all six items.
- In-app browser inspection at 864 px wide found a narrow-column overflow; the two-column breakpoint was increased to 1050 px and preview sizing made flexible. The corrected layout was inspected.
- Parchment and transparency-grid controls were activated and their selected states checked. Transparent surroundings and strap gaps remain visible.
- `git diff --check`: clean.

No Swift build, simulator run or device acceptance was performed for this art-only proposal.

## Visual review

The drinks are distinguishable by colour and shape, and the Barbell preserves the existing one-ended construction.
The sandals read as a pair; the book's indigo cover and wheel separate it from generic equipment; the goggles retain two green lenses without emitted light.

The generated artwork is finer than the requested 64-pixel logical grid, with stronger reflections on the glass and steel than the strict matte brief suggests.
It reads as pixel-styled raster art, not a pixel-perfect export. Fine details, especially the book wheel and root ties, simplify at 48 px.
These are review candidates, not approved anchors.

Alpha is genuine but includes soft edges and faint fringe pixels. The shake has one corner pixel with alpha 1/255; several files have near-invisible pixels outside the main silhouette.
No generated pixels were programmatically edited. Clean edges, uniform occupied area and exact runtime sizes remain export work after visual selection.
The existing Barbell's native exports are 256/512/768 px; these 1254 px masters are not installed into an asset catalogue.

## Storage and retained artifacts

The SSD mount was verified as `/Volumes/2TB SSD_Storage`, UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, writable.
Expected task growth was below 1 GiB for the worktree and images, with no native build or dependency install.

| Location | Measured size / purpose | Disposition |
|---|---|---|
| `/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/armoury-imagegen` | 521 MiB including the existing repository contents | Retain: unique branch work, PR evidence and installed repository hook target |
| `/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/armoury-imagegen/design/concepts/items/2026-09-23-armoury-imagegen` | Six PNGs: 5,591,209 bytes, plus small prompts/gallery/receipts | Durable proposed artwork; retained in Git |
| `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/armoury-imagegen-20260923` | 8.3 MiB at inspection; Chrome profile and gallery capture | Profile removed after process check; duplicate capture removed after hash verification. Only the small receipt remains. Review by 25 September |
| `/Users/olliepage/.codex/generated_images/01a0cef9-f571-7510-a01d-dcf679efc417` | 0 bytes after transfer | Each of the six outputs copied, SHA-256 compared, then its internal temporary original removed |
| Primary checkout Git metadata | 963 MiB before, 964 MiB after | Existing canonical control data; preserved |

Internal free space changed from about 27 to 25 GiB during this session; external free space from about 590 to 586 GiB.
This task's measured files do not account for the overall movement while other work is active. No claim is made that concurrent growth was caused by these images.
Keep future bulk output external; the internal disk remains below the 30 GiB warning threshold.

The desktop review capture originates from this gallery, stored first in this task's scratch folder and copied to `design/reviews/2026-09-23-armoury-imagegen/gallery-desktop.png`.
The Chrome profile is excluded through Time Machine's supported exclusion control; the worktree is not excluded by this task.
Keep the small receipt for at least 90 days. Do not remove the worktree while the shared Git pre-push hook points into it.

## Roadmap publication

The claim was committed and sent through the roadmap-only master publisher.
SSH access to the public page mirror failed; the supported HTTPS remote succeeded.
No Claude Artifact publishing tool is available in this task, so that separate artifact preview could not be refreshed.
The GitHub Pages mirror is the available publication path; its source commit is verified at release.


Independent package review found no blockers in counts, prerequisites, hashes, prompt references, relative links or proposed-status labelling.

The local filesystem stored the branch under `Codex/`; the HEAD spelling was normalized to that existing reference before push. The push gate required the final manifest evidence to be included in the branch roadmap diff; no guard was disabled.
