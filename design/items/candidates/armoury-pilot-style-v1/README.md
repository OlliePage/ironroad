# Thirty outfit pieces in the pilot style

27 September 2026 · **All thirty approved by Ollie under AD-035: "Use all 30 new versions"**

[Open the phone gallery](https://ironroad-equipment-concepts.olliepage.chatgpt.site/armoury/).

Ollie requested the thirty existing outfit pieces in the gallery, aligned with
the six merged pilot items. This pack contains thirty individual transparent
PNG revisions, exact edit prompts, source hashes and generation receipts.
The approved `armoury-v1` originals remain byte-for-byte unchanged.

Ollie has since approved all thirty as artwork (Ironroad Crossroads decisions
page, 27 September 2026, 17:06 UTC). The unchanged approved masters, exact
approval and updated per-asset status are saved in
[the approved armour pack](../../approved/armoury-pilot-style-v1/README.md).
This candidate pack remains the historical review record; the manifest below
now also carries `user_approved: true` and each asset's `approval_id`.

| Outfit | Reviewed pieces |
|---|---|
| Ironbound | Headguard, harness, knee-wraps, gauntlets, boots |
| Blackiron | Helm, cuirass, greaves, gauntlets, sabatons |
| Abbey | Cowl, robe, robe skirt, handwraps, rope sandals |
| Still-Hour | Cowl, robe, skirt, handwraps, slippers |
| Fellrunner | Cap, vest, breeches, gloves, studs |
| Tidewalker | Hood, coat, breeches, gloves, boots |

Each set covers head, body, legs, hands and feet. This is artwork delivery,
not a complete eleven-slot character loadout or an implementation of wearable
models, item stats or drop-table entries. The `style_review_passed` status
below records the agent review, not the later user approval; `user_approved`
is now `true` on every asset (AD-035) and `runtime_ready` stays `false`.

## Rendering and preservation

The older Armoury prompts requested pixel clusters and stepped contours. The
AD-033 simplified pilot uses smooth contours, calmer surfaces, broad painted
shading and fewer tiny scratches or seams. Each original was supplied as the
edit target, with merged pilot images as rendering references. Silhouettes,
family colours, garment construction and single/pair identities were retained.
No image postprocessing was used. All final images are 1254 × 1254 RGBA PNGs.

One harness output had a corruption stripe and was replaced. One robe edit
changed its small oval fitting into a cross-like motif; a bounded correction
restored a plain oval. Both rejected attempts remain in the task's external
scratch, separate from the final thirty images, with provenance in the receipts.

## Review and verification — 24 September 2026

- Generation workers inspected every full-size output against its original and
  pilot references. The parent independently compared all six sets at 150 CSS
  pixels and each final item at 32, 48 and 64 CSS pixels in a browser.
- All thirty preserve their item identity and paired pieces, with smooth edges,
  broad shading, consistent family colours and readable small silhouettes.
  No final image contains visible corruption or a clipped equipment silhouette.
- Padding varies: some visible bounds have less than the requested 10% margin,
  and very faint native alpha can extend farther. Browser review found the
  complete silhouettes optically acceptable. Runtime export sizing still needs
  its own qualification; this is not a native-device or blind-rubric pass.
- The finished gallery was reviewed at 390 × 844 and 1280 × 760. Its thirty
  cards fit without horizontal overflow; set navigation and collapsible original
  comparisons work. Every card includes 32/48/64 pixel previews.
- All thirty original hashes, revision hashes, prompt hashes and referenced
  source hashes match. All final images are square RGBA, and per-worker alpha
  inspection confirms genuine transparency. All transient internal source PNGs
  are absent after relocation. Total final PNG size: 37,774,648 bytes.
- The approved-pack validator passes for all forty-eight original assets;
  repository art validation passes. The gallery builder/manifest received a
  separate read-only audit with no actionable findings.
- Gallery file/link/hash checks, brand validation and whitespace checks are
  recorded in the task's final verification receipt. Swift and native builds
  are outside this art-only change; their prior gameplay evidence is unchanged.

The gallery shows all thirty revisions, with each untouched original available
under its card. Six current pilot references remain at the top, including the
selected compact amulet. The builder verifies that amulet against its own
selected-source manifest. Existing pilot/discovery gallery content is preserved.

## Rebuild and provenance

`tools/art/build_armoury_pilot_gallery.py` accepts the existing Site's `dist`
directory and builds `armoury/` from this manifest. Only rows marked
`style_review_passed` are shown as revisions; each source/copy hash is checked.
A pending row displays a clearly labelled original. Browser CSS changes display
sizes without altering image bytes. `receipts/gallery-publication.json` records
the published source, version and deployment; the gallery's `asset-receipt.json`
pins all displayed image hashes.

The task's scratch and final files are on the verified SSD at
`/Volumes/2TB_SSD_Storage/MacOffload`. Ollie explicitly allowed up to 30 MB of
concurrent temporary output under `~/.codex/generated_images`, moved immediately
per image. Three workers held at most one output each; the largest individual
output was below 1.5 MB. No generated source PNG remains internally.

Task scratch: `Development/Scratch/ironroad/equipment-armoury-style`.
Its storage receipt records final sizes and cleanup. Retain unique rejected
attempts, prompts and evidence for at least 90 days. Rebuildable upload archives
are removed after verified publication; local review pages can be removed after
acceptance and active-user checks. The worktree remains for the open PR.
