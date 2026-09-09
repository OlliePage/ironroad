# Rejected early v4: captured QA evidence

These files are immutable captures for source SHA256 `366936f818ffd7b3d89040ad7cbc0c2c0fbea68bd4c1b458733c7db3bfba2a4a`, archived at `../muscles.source.glb`.

`snapshot.py` is the exact QA file used for this early run (SHA256 `5de3b3bf264837110cbd0febbf60b50ff287cde1e2d4b64351eeefe1d8b02261`). It is historical source text, not a test to execute from this relocated directory. `diagnostics.json` and `pytest.log` retain the original output and capture-time paths; their temporary backup references are superseded by this durable archive, not rewritten inside the captures.

The result was **33 cheap tests passed, 55 deselected**, not full geometry acceptance. No complete-body self-intersection sweep or imported legacy grid27 was run on this rejected candidate. The checks covered preservation, local X/Z-only Basis changes, normals, four fullness controls, four zero-pose comparisons, twenty midgrowth surface samples and contour measurements.

The parent visually rejected the shape: the pointed side shelf and rectangular rear ledge remained. Quantitative results were mixed: the all-max posterior hinge decreased, but isolated-glute and lateral-hip angles increased. No art threshold or approval was inferred from numerical passes.

Later v4 design permits local tissue Y redistribution inside the same reference-space lower-body domain while preserving stature, limb skeleton, extremities and outside-domain geometry. That source-design correction does not alter this earlier snapshot or its result. Current v4 tests and any final Blender source require their own evidence.
