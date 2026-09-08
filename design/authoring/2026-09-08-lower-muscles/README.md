# Experimental lower-muscle source study

Stage-two authoring only. Not art approved, in-game, a production schema, or garment/posed-growth conformance.

`muscles.source.glb` was built from nothing in Blender by `tools/character/blender/lower_muscle_study.py`, using the held body author pinned in `study.json`. Its unchanged body surface, UV palette, rig, regions and five legacy source keys are preserved. Four actual Blender artist keys were added: `artist_leg_quads`, `artist_leg_hamstrings`, `artist_leg_glutes`, `artist_leg_calves`.

The four canonical skill levels project independently as `display(u(level))/1000`. Study evaluation starts from Basis and adds only the artist keys: no old lower-growth key or unassigned remainder is automatically applied. Anterior pelvis/low torso, the tibial front and anatomical feather zones retain a measured LEGACY UNASSIGNED remainder. Four fields plus that remainder recover the old lower delta; all four controls at one deliberately differ from old full-lower growth there. The receipt reports its magnitude and support.

The unchanged `_rig.source_document` filters noncanonical keys. The study adapter reads the actual Blender key-block coordinates and appends their deltas after that export; roundtrip coordinate hashes are checked. The existing production loader/evaluator ignores these artist keys. This does not establish canonical independent-growth support, regional growth bands, garments, normal treatment across a full growth space, multidimensional acceptance or live rendering.

The four named PNGs show the actual exported lower-body skin, cropped for inspection. Columns are FRONT 0, FRONT 1, REAR 0, REAR 1; only that image's named artist control changes. The camera/material/lighting stay fixed. They are Blender authoring comparisons, not in-game renders or art approval.

Regenerate from the pinned script/dependency revisions with the documented `--body-sha256` argument and an empty declared output location. Results are never overwritten. No `.blend` file or generated mesh service is a source.
