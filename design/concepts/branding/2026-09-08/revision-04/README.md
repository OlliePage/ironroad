# Revision 04 — the original rich RPG treatment

8 September 2026 · `ch-brand-exploration` · Rich style preferred; alignment refined in [revision 05](../revision-05/README.md).

![Iron Road RPG app icon](iron-road-rpg-icon-v4.png)

## The style correction

Ollie rejected the flat gold maul and sparse black background. The requested
direction is the original app icon's rich, interesting, dimensional RPG
treatment, with corrected maul alignment and a substantial diagonal road in
the backdrop. Future revisions should take `design/app-icon-source.png` as the
material/style authority. The geometric guide is only a guide to alignment;
its flat rendering and thin discs are not the desired artwork.

## This revision

- Restores the original hammered iron plate stack, blue-silver reflective
  shaft, layered brown leather grip and stitched wrist strap.
- Restores the substantial worn silver frame and dimensional gold lettering,
  replacing FS with the full two-line title **IRON ROAD**.
- Fills the background with a diagonally receding cobbled road, chipped stone,
  rocky shoulders, moss and vegetation. Warm light on the road and cool steel
  reflections provide depth and contrast.
- Keeps the shaft straight and applies a local correction to the plate stack
  and far sleeve so their alignment follows the shaft more closely.

The selected image is [iron-road-rpg-icon-v4.png](iron-road-rpg-icon-v4.png), an
opaque 1254 × 1254 concept source. No app catalogue or display-name changes
are part of this revision.

## Generation and evidence

Created with the built-in `image_gen` tool, with no CLI/API fallback. The first
edit used the original high-resolution app icon as its primary target and
`../revision-03/maul-construction.png` only as a geometry reference. The second
edit made a local alignment adjustment to the resulting rich icon.

- [Full composition prompt](prompt.txt)
- [Local alignment prompt](alignment-prompt.txt)

The selected output is copied into this worktree. Original generated files
remain in the generator's default directory.

Visual inspection checked the restored material treatment, complete road
backdrop, readable IRON ROAD spelling, absence of FS, straight shaft, iron
plate stack, leather grip and strap. The second pass retains the road, frame
and title while adjusting the weight head. The raster is illustration, not an
engineering projection or a pixel-identical edit of the original.

Local previews were inspected at 256, 120 and 60 CSS pixels. Source dimensions
and opacity were verified with `sips`; local review links and generated
roadmap pages were checked. This is concept evidence, not a claim about
installed device rendering. No runtime code changed, so no Swift/Xcode build
was needed for this revision.

The roadmap is released to `branch` for the reviewable design. Its master and
Pages mirror are published; the separate Claude artifact cannot be refreshed
because this session has no Artifact tool.
