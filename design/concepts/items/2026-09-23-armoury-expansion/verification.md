# Verification receipt · 23 September 2026

Owner: Codex task `01a0cef9-f571-7510-a01d-dcf679efc417`.
Branch: `Codex/armoury-imagegen`. Previous art baseline: `56004c04`.
Latest master incorporated before final packaging: `1556446c`; only generated roadmap pages conflicted, and were rebuilt from the merged graph.

## Delivered scope

- Six five-piece outfits: Ironbound and Blackiron (Strength), Abbey and Still-Hour (Prayer), Fellrunner and Tidewalker (Endurance).
- Every outfit includes head, body, legs, hands and feet: 30 armour entries.
- Five weapons, three capes and six provisions complete the 44-entry collection.
- 42 newly generated PNGs, plus the retained Rope Sandals and Creatine Shake from the accepted first review.
- 27 entries follow existing catalogue concepts; 17 are marked as new art proposals.
- No statistics, drop rates, skills, recipes or runtime assets changed. The requested whey ingredient and palm-guards are artwork proposals.

## Executed checks

- Art pipeline validator: all rows pass.
- Collection inspection: 44 of 44 entries present, no missing images, six exact five-slot sets, correct category counts, unique IDs and genuine transparent pixels.
- All 44 PNGs decode as 1254 × 1254 RGBA. The 42 new images total **34,523,818 bytes**. Per-image SHA-256, occupied bounds and alpha statistics are in `manifest.json`.
- All 44 display names pass the existing whole-word vocabulary policy.
- Every new PNG has its exact prompt and existing reference paths. The two reused images retain their original sidecars.
- Gallery rebuilt from `collection.json`; 44 cards, 132 image instances and 278 relative/fragment links validated. No pending assets.
- All nine sections inspected in the in-app browser at its 1280 × 720 viewport, including 48/56 px samples. Stone, parchment and transparency-grid controls worked.
- The two shakes appear together. Whey, chalk and creatine have distinct packaging and silhouettes.
- Independent read-only package review found no issues in scope, catalogue provenance, naming, gallery generation or qualification wording.
- Roadmap build check and Git whitespace check pass.

No native build, simulator, mobile viewport or device acceptance was performed for this art-only package. Responsive breakpoints are present in the gallery source; the visual inspection above was desktop-sized.

## Visual limits

The set families keep consistent materials, palettes and trim because each remaining piece used its generated torso as a reference.
All items are empty equipment or supplies, without a wearer, labels or a baked-in presentation card.
Thin weapon shafts and small cape emblems lose detail at 48 px; set colours and primary silhouettes remain readable.

These are pixel-styled raster masters, with finer shading than a strict low-resolution pixel grid.
Some metal highlights are brighter than the matte brief. Alpha is genuine but includes soft edges and faint fringe pixels.
The reused Creatine Shake retains one corner pixel at alpha 1/255; all new images have zero alpha at all four corners.
No pixels were programmatically altered. Uniform runtime occupied area, edge cleanup and platform-size exports remain separate.

## Storage and preservation

The SSD mount was verified as `/Volumes/2TB SSD_Storage`, UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, writable.
Expected growth was 180 MiB; no dependencies, build caches or environments were installed.

| Location | Measured size / disposition |
|---|---|
| `/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/armoury-imagegen` | 568,816 KiB at final asset inspection; retain unique branch work and the installed shared Git hook target |
| Expansion folder | 34,204 KiB before this small receipt; durable images, prompts and review files |
| `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/armoury-expansion-20260923` | 44 KiB before final receipts; retain small generation, validation and storage evidence for at least 90 days |
| Codex fixed generated-images directory for this task | All 42 newly generated temporary originals removed after copy and SHA-256 verification; zero remain |

The generator's fixed temporary output location was `/Users/olliepage/.codex/generated_images/01a0cef9-f571-7510-a01d-dcf679efc417`.
Every generated image was copied to the SSD, its bytes compared, and only that task-owned temporary original removed.
There were no repository clones, diagnostic datasets or agent-state copies.

Available space moved from approximately 584 to 555.80 GiB on the SSD, and from approximately 23 to 19.99 GiB internally while concurrent tasks were active.
The 32.93 MiB of new image bytes do not account for that system-wide movement. Internal free space is at the 20 GiB threshold; further bulky internal writes should be deferred.
The existing localhost review server on port 50503 is retained for this gallery, using the same worktree and prior task receipt.

## Roadmap publication

The expansion claim was published to master through the roadmap-only publisher.
Branch completion is recorded with this receipt and the complete manifest as evidence.
The supported HTTPS public-page mirror is used because SSH access failed earlier.
No Claude Artifact publishing tool is available in this session, so the separate Claude artifact preview cannot be refreshed here.

