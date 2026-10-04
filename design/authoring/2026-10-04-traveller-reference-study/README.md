# Traveller reference study source

This is the new level-one authoring model. It is a static 1.8 m body with real eyes, short beard fibres and six fitted linen meshes. It is separate from the earlier driven growth proof, whose source remains preserved.

The editable Blender file lives on the external SSD, at the path and SHA-256 in `source-location.json`. Its four reference images are packed inside it. Open it in Blender 5.2; the saved camera is the three-quarter view. Seven named cameras cover the body and face. The `READ ME | Reference study` text block records the source's qualification.

The repository contains the neutral MakeHuman export, its provenance, the build scripts, the review renders and the working design contract. Blender binaries are kept out of Git under the repository art contract.

Run the repository's `tools/character/studio/reference_rebuild.py` to rebuild the source, all material and clay views, pixel variants, comparison gallery and fresh-process source checks. It defaults to an external scratch directory, validates the SSD UUID, uses the existing isolated Blender profile and installs nothing. The checked-in base is sufficient; rebuilding does not require another MakeHuman export. `reference_base.py` records how that base was created using the existing MPFB installation.

Reference colours are projected onto fixed mesh UVs. They contain the supplied image lighting and some remaining stretch/seams. This is not production albedo. The clay views expose the actual underlying geometry. Rig fitting, growth transfer, animated cloth, final UV bakes, LODs and device performance qualification remain outstanding.

[Review and next modelling priorities](../../reviews/2026-10-04-traveller-reference-study/README.md)
