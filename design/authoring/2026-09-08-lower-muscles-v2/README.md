# Lower-muscle sculpt v2: comparison views

Unapproved Blender source-sculpt views, not a production schema, game capture, garment check or multidimensional/posed acceptance.

Open `index.html` offline. It immediately shows each muscle's true-side row from the new images; click to inspect all three rows at full size. Rows are front three-quarter (45 degrees), true side (90 degrees), rear three-quarter (135 degrees). Minimum (left) is weight 0; maximum (right) is weight 1 on only the named artist key. These are not skill levels 0/1.

The renderer loads `muscles.source.glb`, never exports a new body, and applies Basis plus one actual artist delta. No legacy ir_mass_lower key or residual is added. Each state uses a rigid rotation/translation, the same fixed orthographic pixels per metre, source material/UVs and directional lighting; there is no fitted camera or exaggerated depth. The lower-body crop is selected once from rest faces and is identical for every state.

`views.json` pins the source, renderer, dependencies and every PNG. `study.json` belongs to the separate anatomy author. The earlier partition study remains linked as rejected history; its source, images and receipts are unchanged.

Regenerate with `Blender -b --python tools/character/scripts/lower_muscle_compare.py -- --source-sha256 <held-v2-GLB-hash>`. The renderer refuses existing comparison outputs; it never writes or overwrites the sculpt source or its receipt.
