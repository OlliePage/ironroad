# Traveller reference study source

The reference-led body now retains ten independent muscle skills, each with twenty stages over levels 1–99. It is a fixed 1.8 m adult with separate eyes, short beard fibres and six fitted linen meshes. Head identity, hand shape and low feet remain fixed during growth. A two-bone standing pose opens the arms as the body and wrap widen, preserving hand size while clearing the skirt. This is a standing authoring model; it has no qualified animation rig or game export yet.

The editable Blender file lives on the external SSD, at the path and SHA-256 in `source-location.json`. Earlier static and growth studies remain preserved separately. Four reference images are packed inside the new source. Open it in Blender 5.2 and select `TRAVELLER | muscle levels`; change its ten named custom properties from 1 to 99. The body and all six garment meshes share those controls. Seven named cameras cover the body and face. The `READ ME | Reference study` text block records the qualification.

The repository contains the neutral MakeHuman export, exact pose mapping, anatomical growth fields, provenance, build scripts, review renders and working design contract. Blender binaries remain outside Git under the repository art contract.

`tools/character/studio/reference_rebuild.py` rebuilds the editable source, material and clay views, balanced and mixed training previews, pixel variants and gallery. It then reopens the source in fresh Blender processes for structural checks and 202 growth states. It validates the SSD UUID and uses the existing isolated Blender profile; no install is needed. The checked-in base is sufficient. `reference_base.py` records the MPFB export, including an actual Blender finite-difference validation of the pose mapping.

Growth uses MakeHuman anatomical volume and muscle targets projected into outward tissue growth. Smoothing removes sharp target transitions; the per-vertex pose mapping moves those fields into the new standing body. Regional membership retains independent skills. Each skill activates one absolute stage shape, avoiding accumulated rounding from incremental stages. The linen uses matching native shape keys from a continuous radial body envelope; its hanging edges keep their authored heights. This avoids the pinching observed when the loose fabric followed individual leg surfaces directly.

Reference colours are attached to fixed mesh UVs. They contain supplied image lighting and remaining stretch/seams; they are not production albedo. The clay views show the underlying geometry. Detailed anatomy, final texture bakes, calibrated late-stage forms, animation, cloth collision, LODs and device performance qualification remain outstanding.

[Review and remaining gap](../../reviews/2026-10-04-traveller-reference-study/README.md)
