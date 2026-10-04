# Editable traveller source

Open the preserved `previous-traveller-growth-study.blend` in Blender 5.2 from the SSD location in [source-location.json](source-location.json). The repository art contract excludes Blender binaries from Git; the existing local copy is retained and the rebuild tools reproduce it. It contains the handover example body with the linen wrap and Ironbound Barbell, five cameras, studio lights and procedural materials. Everything needed to view that saved scene is inside the file. The source was reopened and checked after saving.

Select `TRAVELLER | muscle levels` in the Outliner to inspect its ten custom properties. Each level from 1 to 99 selects one of twenty body stages. **These controls change body shape only: the saved pose and kit stay fixed.** Rebuild to refresh the complete fitted character for a different training history. The `START HERE | Traveller study` text block repeats this boundary in the file.

The body keeps 13,380 source vertices and 163 authoring bones. There are 190 driven incremental shape keys plus Basis. Source triangle pairs are restored to quads before subdivision. Eyes and facial hair have retained head/body weights; the cloth and barbell are separate, posed meshes. This is not the 26-bone game rig and has not been qualified for animation.

`source_body.npz` is the durable input copied from the previous MakeHuman proof. SHA-256:
`0edf6c046f559d73ab74539bd24771e1c1c7b292f896b6554cd0352b7b2df491`

[Review, provenance and production limits](../../reviews/2026-10-04-traveller-studio/README.md) · [Rebuild tools](../../../tools/character/studio/README.md)
