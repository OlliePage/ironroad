# Revision 05 — continuous barbell alignment

8 September 2026 · `ch-brand-exploration` · Concept for visual review.

![Iron Road app icon with refined barbell alignment](iron-road-rpg-icon-v5.png)

Ollie preferred the rich artwork in revision 04 but could still see a slight
kink. This pass adjusts the grip, collars and far sleeve to follow the long
shaft's extended centreline more closely. It retains the hammered iron plates,
reflective steel, brown leather and stitched wrist strap, diagonal cobbled
road, silver frame and gold **IRON ROAD** lettering.

The selected asset is [iron-road-rpg-icon-v5.png](iron-road-rpg-icon-v5.png).
It is an opaque 1254 × 1254 PNG concept source. The app catalogues and runtime
code are unchanged.

## Alignment reference and provenance

Created with the built-in `image_gen` tool using `precise-object-edit`; no
CLI/API fallback was used. The edit target was the existing revision 04 PNG.
A separate construction overlay supplied one straight line through the grip,
shaft, plate hubs and far sleeve, with perpendicular plate ellipses. The guide
is approximate illustration geometry, not an engineering projection.

- [Exact generation prompt](prompt.txt)
- [Construction overlay](alignment-guide.png) and [its HTML/SVG source](alignment-guide.html)
- [Before/after comparison](comparison.png), revision 04 on the left and 05 on the right

The guide and comparison are browser-rendered review aids. The final artwork
is the generated PNG, copied from the generator's default output directory
into this worktree. The input revision 04 file had an existing local edit;
that file was preserved and is excluded from this revision's commit. Its
SHA-256 at generation was
`21c64a382d6508ba7c0be96464ed0b5d13f57fd9882a07cb2d4a8884952facba`.

## Validation

Visual inspection at source size and in a side-by-side browser preview found
the far sleeve higher, closer to the shaft's extended line, and the grip
transition more continuous. The rich materials, road, frame and correctly
spelled title remain; the output contains no coloured construction marks.
This is a raster illustration and still needs the owner's visual judgment.

PNG decoding, dimensions and opacity, local documentation links and generated
roadmap pages were checked. No Swift/Xcode build was needed for these concept
assets and documentation. This evidence supports `branch`, not approval or
installation of a production identity.

The roadmap master and Pages mirror are published after release. The separate
Claude artifact cannot be refreshed because this session has no Artifact tool.
