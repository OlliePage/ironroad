# Pixel traveller tools (AD-040)

Scripts for the proof that the traveller's body can follow each lifting skill
separately and still look like the approved pixel art
(`design/concepts/character/2026-10-04-pixel-traveller/51-ladder-v3.png`).

## The MakeHuman build (v2, current)

Review: `design/reviews/2026-10-04-pixel-traveller-proof-v2/README.md`.

| File | What it does |
|---|---|
| `mpfb_build.py` | Runs inside Blender with the MPFB 2 extension. Builds the traveller from MakeHuman (male, weedy macros, identity targets for the head and frame), exports the base mesh, the bulk delta, every per-region muscle target, the default rig's skin weights and the posed bone matrices for the standing and seated poses to one `.npz`, and writes both poses in MPFB's pose JSON format beside it. |
| `mpfb_body.py` | Loads that `.npz`; splits the body into ten skill regions (a soft partition from the rig's weights); morphs each region by its own skill's level (`levels.py`); poses by linear blend skinning. `python3 mpfb_body.py --isolation OUT.json` prints and writes the isolation measurements. |
| `mpfb_render.py` | The pixel finish: a numpy z-buffer at 4x with majority vote, hard light bands, ink outline, grooves between grown muscles, the face painted per sample, and the kit (loincloth, Ironbound Barbell) built around the posed body. |
| `anatomy.py` | The procedural muscle heads: all growth of shoulders, back, triceps, forearms and calves from level 1 (soft early, carved late), and all growth of every other skill above level 60: 34 domes placed from the rig's bones, joined with creases, each owned by one skill and masked by its region. `mpfb_body.morph()` applies them to MakeHuman's mesh and the renderer adds their finer detail on the subdivided body. |
| `mpfb_sheets.py` | Writes the six review sheets (comparison, widget-size comparison, ladder, pose, skills alone, mixed accounts). |
| `raster.py` | The shared deterministic rasteriser. |
| `mpfb_blender_light.py` | The skin light pass: exports each posed figure with a camera matched to the pixel grid and renders it in Blender (EEVEE by default, or Workbench), for `mpfb_render.render(..., skin_light=...)`. `mpfb_sheets.py` runs it for every figure; `--numpy-light` skips it. |
| `mpfb_fit99.py`, `fit99.json` | The level-99 fit: measures the approved outline band by band and solves each skill's smooth level-99 field (`mpfb_body.FIT_KNOTS`) so the every-skill-99 silhouette matches it; writes the magnitudes to `fit99.json`. |
| `mpfb_demo.py` | The demo GIFs (growth, one-muscle sequences, widget size) from the current body and renderer. |
| `relief.py` | Drawn muscle heads for levels 30 to 60: per skill, a lit crown and a crease round each head, confined to its region (shading only); they hand over to the geometric heads of `anatomy.py` between levels 60 and 85. |
| `subdiv.py` | Loop subdivision as a fixed linear map, applied to the posed body before rendering so the light bands follow forms rather than polygons. |
| `levels.py`, `quantise.py` | Level to stage weight (20 stages), and the approved ladder's 16-colour palette. Shared with v1. |

Reproduce (the `.npz` is about 1.5 MB, rebuilt in a few seconds, and lives in scratch, not in Git):

```
SCRATCH=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-pixel-traveller-proof/v2
BLENDER_USER_RESOURCES=/Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/blender-ironroad-mpfb \
  /Applications/Blender.app/Contents/MacOS/Blender -b \
  --python tools/character/pixel/mpfb_build.py -- --out $SCRATCH/traveller_mpfb.npz
TRAVELLER_MPFB_NPZ=$SCRATCH/traveller_mpfb.npz python3 tools/character/pixel/mpfb_body.py \
  --isolation design/reviews/2026-10-04-pixel-traveller-proof-v2/isolation.json
TRAVELLER_MPFB_NPZ=$SCRATCH/traveller_mpfb.npz python3 tools/character/pixel/mpfb_sheets.py \
  --light-dir $SCRATCH/light-sheets   # runs Blender (isolated profile) once for all figures
TRAVELLER_MPFB_NPZ=$SCRATCH/traveller_mpfb.npz python3 tools/character/pixel/mpfb_demo.py \
  --light-dir $SCRATCH/light-demo
```

Always run Blender with `BLENDER_USER_RESOURCES` set as above: MPFB is
installed in that isolated profile on the SSD, and without it Blender would
use (and could change) Ollie's own profile. The MakeHuman system assets are
in that profile too. `TRAVELLER_MPFB_NPZ` defaults to the scratch path above.

Needs Blender 5.2 with MPFB 2.0.17 for the export, and Python 3 with numpy and
Pillow for the rest. The light folders are keyed by levels, size and pose, not by the body's
shape: after changing the body, use a fresh folder. Everything is deterministic: two independent Blender
exports were array-identical, and the sheets rendered from them byte-identical.

## The first proof (v1, superseded)

`build_proof_body.py`, `render_pixel.py` and `compare_sheet.py` built the
first proof on the PR #52 mannequin; see
`design/reviews/2026-10-04-pixel-traveller-proof/README.md`.
