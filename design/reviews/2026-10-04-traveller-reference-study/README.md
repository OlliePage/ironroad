# Traveller reference modelling checkpoint

The level-one traveller now has a recognisable reference-led face, a leaner neutral body, separate eyes, short beard fibres and a fitted linen wrap. This is meaningful progress from the earlier smooth mannequin. It is not yet close enough to the supplied reference to release to paying players.

[Comparison gallery](index.html) · [Editable source and rebuild](../../authoring/2026-10-04-traveller-reference-study/README.md) · [Working design contract](../../authoring/2026-10-04-traveller-reference-study/design-contract.json)

## What changed

The new base removes the old pixel-specific forehead compression, enlarged head and weapon fist. It uses low muscle and body mass, a fixed 1.8 m height and relaxed hands. The chest and leg landmarks, brow, nasal bridge and chin were reshaped. The wrap has a fitted waist, an asymmetric overlap, a compact cloth tie, uneven hems and woven surface detail.

Four supplied reference images provide temporary colour projections. The model has real geometry; the images are attached to fixed UV layers and never follow the camera. Photographed lighting is still present in those colours. The material renders therefore demonstrate a direction, while the clay renders are the evidence for shape. They must be reviewed together.

The 190, 150 and 64 pixel outputs are derived from the same front Blender render using the existing sixteen-colour palette and a separate material classification pass. They are baseline previews, not accepted replacement sprites. No runtime assets were replaced.

## Working visual contract

The user supplied the reference pack and asked to begin modelling. R01 defines the healthy, slender starting body; R02 supplies the profile; R04 supplies face identity. R06 guides the undyed linen. R03 supplies rear colour but does not authorise its more developed muscle mass. The larger or stronger images do not override the level-one brief.

The traveller is an adult, bald, with a short dark beard, plain undyed linen and bare feet. Every skill starts at level 1. One future body must support both the detailed 3D view and the pixel finish. This checkpoint is unarmed so the underlying body can be judged clearly. Future weapon work must follow the user's plain-steel and believable-weight correction; the earlier blue weapon is not the target.

The image pack is pinned by file hash in the contract. This is the working baseline for iteration, not a claim that the new model has been visually approved. The separate contract draft and remaining progression references are recorded there.

## Remaining gap

| Area | Next required modelling work |
|---|---|
| Head | Match the nose length, eyelids, cheek structure, jaw and ear forms in clay. Much of the current likeness comes from projected colour. |
| Body | Refine the shoulder and chest joins, elbow and knee landmarks, hands and feet; compare silhouette and joint positions in all views. |
| Skin | Replace image projections with a consistent UV texture set. Remove baked light, stretched thigh/waist detail, side and scalp seams, and foot colour differences. |
| Linen | Add more convincing fine creases, edge thickness, fibre breakup and motion-ready attachment. Current folds are authored geometry, not cloth simulation. |
| Movement | Fit and test the rig, transfer the ten independent growth controls, bind the garment and face, and verify extreme poses and all body stages. |
| Runtime | Produce the game export, texture and geometry budgets, LODs and actual device performance evidence. |

## Verification boundary

`source-verification.json` records a fresh Blender process reopening the delivered source, checking finite valid meshes, approximately 1.8 m stature, seven cameras, five skin UV projections, six linen meshes and four packed reference images, then rendering the saved camera. `render-hashes.json` identifies the exact rendered evidence. These structural checks do not certify artistic quality or animation.

The existing growth-control checks were run directly through their assertions because the host Python has no pytest installation: regional independence, twenty finite distinct stages, additive mixed builds and unknown-skill rejection passed. The old growth pipeline is preserved separately. No claim is made that those controls drive this new static study.

The repository art validator also checks the source-storage policy. The previous Blender binary has been preserved on the SSD with a verified hash and removed from Git tracking; its local original remains. Source binaries and references have not been deleted.
