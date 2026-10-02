# Canonical loot casket: integration review, 28 September 2026

Roadmap node `it-loot-casket-art`; art decision AD-038. This records how the
owner-approved lit casket was fitted to the app's existing reveals, what was
measured against the older plates, and the native captures. Captures come
from a headless iPhone 17 Pro simulator (iOS 26.5) running a Debug build of
this branch; they are integration evidence, not device acceptance.

## How the reveals worked before this change

- **Roadwarden reveal** (`RoadwardenCasketRig`, 300 pt square). The closed
  plate `RoadwardenCasketClosed` crossfaded to `RoadwardenCasketOpen` over the
  encounter's 0.7 s ease-out. The lid was cut out of the open plate along a
  straight seam from (0, 420) to (1254, 671) in master pixels and turned from
  72° to 0° about a pivot at (727, 564) on the axis (1, 0.16, 0), perspective
  0.12. The hinge barrels sit near (485, 500) and (995, 610), so that pivot
  lies on the hinge line. The older separate lid was never used here.
- **Workout drop casket** (`PhoneDropCasketIcon`, 29 pt and 54 pt). Sealed, it
  stacked `RoadwardenCasketLid` 39/300 of its height above
  `RoadwardenCasketBase`; opened, it showed the base alone. No animation.

## What was measured (`registration-overlay.png`, `registration-hardware-blend.png`)

Silhouettes compared at alpha ≥ 200 in the shared 1254 px canvas
(`registration_overlay.py` redraws both images).

| Pair | Agreement | Offset |
|---|---|---|
| Old open plate vs `OpenLit`, body below the seam | IoU 0.9955 | none; lower exterior differs by 5.7/255 on average |
| Old open plate vs `OpenLit`, lid above the seam | IoU 0.9932 | none |
| Old closed plate vs `OpenLit`, front body | IoU 0.966 | about 18 px left, 6 px down |
| Old base vs `BaseLit` | IoU 0.846 | different perspective, central rivet in place of the buckle |
| Old stacked icon (base + lid) vs `BaseLit`, lower front | IoU 0.914 | buckle, corner caps and rivets 50–100 px apart |
| Old closed plate vs `BaseLit`, lower front | IoU 0.966 | as the closed plate above |

`OpenLit` is a lighting-only edit of the old open plate, so the reveal's seam,
pivot, axis and scale carry over exactly. The old base and lid are a
different drawing and cannot pair with the lit art. About 47 per cent of the
new glow's alpha lies above the seam, so it turns with the lid while the lid
is moving.

## What changed

- `RoadwardenCasketOpenLit` (384/768/1024 px as 1x/2x/3x, for the 300 pt
  reveal) and `RoadwardenCasketBaseLit` (64/128/192 px, for the 54 pt opened
  drop) are image sets in `RoadwardenAssets.xcassets`, byte-identical to the
  approved package's exports of the masters.
- The reveal cuts its body and lid from `OpenLit`. Because a lid painted in
  its open pose turned by 72° floats as a flat card above the closed dome
  (`phone-reveal-swing-points-72deg.png`, the lit art on the unchanged 72° swing), the closed plate
  now hands over to the lit master between 30 and 60 per cent of the ease,
  behind the rising light, and the lid swings through only its last 24°.
  Reduce Motion cuts straight from closed to open, with no motes.
- The drop casket shows the closed plate while sealed and `BaseLit` once
  opened, so the same body stays in place and only the lid and light change.

## Captures

- `phone-reveal-opening-frames.png`: the real encounter view, recorded as it
  turns from its casket stage to its opening stage (`--ironroad-loot-casket-review
  --loot-casket-animate`). The two lids overlap for roughly 100 ms at the
  start of the ease; the lid then settles by about 235 ms and the light and
  motes continue.
- `phone-reveal-reduce-motion.png`: the same with Reduce Motion.
- `phone-reveal-swing-points.png`: the rig held at fixed points of its swing
  (`--loot-casket-progress=`), as shipped; `phone-reveal-swing-points-72deg.png`
  is the same before the swing was shortened.
- `phone-reveal-opened.png`: the opened Roadwarden casket through
  `--ironroad-roadwarden-proof --roadwarden-beat=opening`.
- `phone-sealed-casket-review.png`: the workout's sealed casket, sealed and
  opened at 54 pt, and the closed casket at 29 pt.
- `phone-log-sealed-drop.png`: the workout log's unopened drop
  (`--ironroad-demo-drop-log`).

The Watch does not show the casket: its bag and workout reveal use the
inventory and quest glyphs, so there is no Watch capture.

## Still open

The overlap of the two lids, the 18 px ghosting of the closed plate and the
glow turning with the lid all come from missing art: a closed state and a
separate lid drawn from the canonical master. See
`docs/art/2026-09-28-loot-casket-closed-and-lid-brief.md`. Device acceptance on
a signed iPhone is also still to do.
