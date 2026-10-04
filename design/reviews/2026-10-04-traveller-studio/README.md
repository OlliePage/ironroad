# Traveller: Blender refinement, 4 October 2026

[Open the review gallery](index.html) · [Editable Blender source and preserved location](../../authoring/2026-10-04-traveller-studio/README.md) · [Rebuild instructions](../../../tools/character/studio/README.md)

This pass turns the handed-over body into a complete Blender character study and shows it in 3D and pixels from the same model. It is ready for visual review, with runtime production work still outstanding. No app assets, equipment records or approved-art manifest have been replaced.

## What to inspect

| Sheet | Purpose |
|---|---|
| [Both finishes](paired-study.png) | Identical body, kit and front camera in 3D and at 190 pixels. |
| [Before and after](before-after.png) | An original proof crop beside the refined model and its pixel output. |
| [Progression](progression.png) | Level 1, balanced 50 and level 99 at a common comparison scale. |
| [Mixed builds](mixed-builds.png) | Five training histories at a common scale. |
| [Turnaround](turnaround.png) | Front, three-quarter, side and rear, including the cloth and grip. |
| [Face and native sizes](identity.png) | Actual rendered face, then 190, 150 and 64 pixel figures. |

The handover build uses chest 25, back 30, shoulders 25, biceps 40, triceps 25, forearms 25 and all four leg skills at 20. These are the earlier example levels, not a fresh account read. The only kit is a plain linen wrap and the Ironbound Barbell. The proportions retain a weedy level 1 and exaggerated level 99.

The face now has modelled eyes and fitted facial hair. Head, hand and foot proportions are less enlarged than the proof. Muscle transitions and the rib-to-waist shape were adjusted in geometry. The cloth wraps around the body, with a raised rear waistband, folds, a knot and an asymmetric hem; the barbell has bevelled plates, a blued shaft and a leather grip. Both finishes inherit these changes.

The pixel output is a deterministic reduction of the Blender beauty render. A material-class render keeps skin highlights in the skin colour range and cloth in the linen range. It uses the existing sixteen-colour palette without dithering, then adds a one-pixel outer contour. It is not a separately painted character. The softer anatomy and smaller head change the pixel reading; this is a proposed refinement, not an approved replacement for the original pixel treatment.

## Evidence and limits

- Seven builds rendered from five cameras: 35 beauty renders, plus seven front material passes. All seven Blender body evaluations matched the authoring coordinates within 0.02 mm.
- The saved file was reopened in a fresh Blender process. All twenty stages of every skill were checked with the saved pose: 202 evaluations, including restoration of the handover build. Worst error was under 0.001 mm. The file contains 191 shape keys including Basis, 163 authoring bones and no external image dependencies.
- Eight focused Python tests passed: level mapping, distinct finite stages, additive mixed growth, rejection of unknown skills, unchanged identity and zero movement outside each skill's region.
- `tools/art/validate_art.py` passed. Independent review caught inactive controls when saving without all keys; saving now always includes them. It also prompted the rear waistband and facial-hair corrections.
- Standing account and level 99 kit were inspected from the rear and three-quarter cameras; the published sheets and close portrait were inspected after the final render.

The saved level sliders deform **the body only**. They keep the saved account pose and posed kit. Rebuild a complete view to refresh the growth-dependent pose and fit the kit to that physique. This limitation is also written inside the Blender file. The meshes are an authoring source, not an interactive equipped-character system.

The seated cloth experiment failed, and the new renderer explicitly rejects that pose. The earlier proof and its animations are preserved. This pass does not qualify sitting, walking, combat or the six away poses.

Before production: settle the face and pixel treatment in art review; convert and test the game rig and skin weights; bind cloth, grip and facial components for movement; author seated drapery and corrective poses; create UVs and texture bakes; set LOD and texture budgets; then test clipping, performance and rendering on the target devices. No runtime export, animation acceptance or device profiling is claimed here. The current 163-bone authoring rig is not the game's 26-bone contract.

## Source and storage

The source body is the MakeHuman export used by PR #288, preserved as `source_body.npz` beside the Blender file. Its hash and every delivered file's hash are in [receipt.json](receipt.json). The original proof tools remain unchanged; the refinement lives in `tools/character/studio/`.

MakeHuman core assets and exported models are available under CC0 according to the [official licence guidance](https://static.makehumancommunity.org/about/license.html) and [MPFB export guidance](https://static.makehumancommunity.org/mpfb/faq/use_in_closed_source.html). That does not make the MPFB application code CC0; no plugin code or installer is included in this delivery. New eyes, hair, cloth, prop geometry and procedural materials are generated by the repository's authoring scripts.

All new source, previews and temporary outputs are on the verified 2 TB SSD. [storage-receipt.json](storage-receipt.json) records paths, measured sizes and retention. Failed seated previews and earlier trials are held separately in this task's scratch folder; they are not published as finished assets. Keep them while this art review is unresolved. After acceptance, retain successful rebuildable scratch for at least 48 hours and failed diagnostics for 14 days after resolution, with active-user and preservation checks before any removal. No prior session's folders were cleared.

Roadmap node: `ch-traveller-model-polish`. This work is a dependent refinement of draft PR #288. Roadmap status can reach branch verification; art approval, merge and live integration remain separate. The repository's Pages mirror is published; the older Claude artifact preview cannot be updated from the available tools.
