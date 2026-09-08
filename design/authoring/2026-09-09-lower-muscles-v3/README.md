# Stronger lower-muscle v3 comparison

An unapproved source-shape study, not the game camera or a clothing/readability pass. Open index.html offline. All previous v2 files remain unchanged.

The visible columns are CURRENT / 1x, STRONGER / 1.5x, and STRONGER / 2x. Profiles use exact v2 weight 1, v3 weight 0.75, and v3 weight 1, with the other controls off. Rows are true side and rear three-quarter at fixed scale. The nominal 1.5x/2x labels describe peak targets, not geometry multipliers; the new glute contour differs. views.json records achieved source peaks and exact weights.

The full-body ensemble changes Q/H/G together but holds calf weight 1 in all columns. The approved visual standard describes 96–100 pt map humans on a 402 x 874 pt reference. We choose 100 pt, represented as 100 CSS pixels: a 300-raster-pixel hero at 3x in the 402 CSS pixel-wide image. Camera calibration uses v2 Basis once, with yaw 160 degrees / elevation 20 degrees and unchanged rest pose, then remains shared. It is an orthographic size proxy, not an approved perspective-camera capture.

Every surface uses the same explicitly untextured neutral clay. There is no kit, fake clothing bulge, per-panel fitting, extra depth multiplier, new pose or runtime demonstration. The map-size image is intentionally not enlarged in the gallery.

Reproduce with Blender -b --python tools/character/scripts/lower_muscle_stronger_compare.py -- --v3-sha256 <held-v3-hash>. Source, renderer, dependency and image hashes plus the actual Blender rendering environment are in views.json. map-scale.json is the separate first-image receipt and deliberately does not claim the full profile set. Existing outputs are refused; the renderer never writes source GLBs or the anatomy-owned study.json.
