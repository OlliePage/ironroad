# Agentic Blender research for the traveller

Researched 4 October 2026. This records primary-source findings and our resulting workflow decisions. The tools below were researched, not installed or locally qualified in this pass.

## Decision

Reuse established character-authoring methods and existing assets. Keep the current MakeHuman mesh and verified muscle controls while improving anatomical forms through local sculpt corrections, then transfer or bake fine detail from a separate sculpt. A tool that controls Blender is useful, but it does not supply the missing anatomical judgement by itself.

The reviewed projects solve substantial parts of this workflow. None establishes an end-to-end production result matching our particular combination of reference likeness, ten independent muscle skills, twenty stages, fixed identity, moving clothes and two visual finishes. This is a conclusion from the reviewed evidence, not a claim that no such system exists.

## Agent workflows worth reusing

| Project | What is demonstrated | What we should take from it |
|---|---|---|
| [BlenderAlchemy, ECCV 2024](https://github.com/ianhuang0630/BlenderAlchemyOfficial) | Image/text-guided edits to existing Blender files, including prepared body and facial shape-key examples; an edit generator and visual evaluator retain candidates, winning scripts and renders. | Compare a small set of reversible edits under identical cameras. Retain the better candidate and its source. Its body example uses prepared controls; it does not demonstrate creating our anatomical system from scratch. |
| [ViSculpt paper](https://arxiv.org/html/2608.24169v1) and [official implementation](https://github.com/sig-pku/ViSculpt) | Local edits to an existing mesh through planning, visual masks, native sculpt actions and reflection. The paper uses multiple views. The current repository lists Blender 5.1/5.2 and macOS support. | Localise each change and inspect unaffected regions. This is the closest conceptual match to our next sculpting pass. Local compatibility and useful character results remain untested; the paper's original evaluation and today's implementation are different versions. |
| [BlenderGym, CVPR 2025](https://arxiv.org/html/2504.01786v1) | A benchmark for graphics editing, with multiple views and evaluation views withheld from editing. It documents editing and verification failures. | Use profile/rear checks as well as the view being matched. Image similarity alone must not approve anatomy or topology. Its historical model scores are not a current capability ranking. |
| [MCP for Blender](https://github.com/ahujasid/mcp-for-blender) | Live scene inspection, Python execution, viewport screenshots and optional asset-service integrations. | Consider it when live viewport interaction saves time. Our existing Blender scripts already cover execution and rendering, so adding the connector alone would not address the current visual gap. |

These are documented capabilities; the choices in the final column are our synthesis. We should adopt useful methods without importing entire research environments into the working Blender installation.

## Reuse the production character workflow

[Blender Studio's realistic-character research](https://studio.blender.org/training/realistic-human-research/) comes from CHARGE/Project Heist production. It concentrates on modelling and sculpting for animation, rather than claiming to cover every part of a finished game-character pipeline.

Its [base-mesh guidance](https://studio.blender.org/training/realistic-human-research/use-of-base-meshes/) supplies a free, 14.9 MB male Blender base under CC-BY. It recommends an A-pose, real scale, UVs, face sets and even topology suitable for subdivision. The source explicitly distinguishes sculpting topology from animation optimisation. We can evaluate this as an anatomical donor/reference without discarding our existing vertex correspondence or identity.

The [reprojection and sculpt-layer workflow](https://studio.blender.org/training/realistic-human-research/reprojection-sculpt-layers/) explains transferring detail with Multires and Shrinkwrap, and supplies 10.3 MB of CC0 skin stamps. It also warns that its Sculpt Layers add-on can overwrite other deformations. Therefore, use a separate detail sculpt, rather than installing that layer system directly onto our muscle-key master. These resources have not yet been downloaded in this research pass.

[Blender's baking documentation](https://docs.blender.org/manual/en/latest/render/cycles/baking.html) supports high-to-low and Multires normal/displacement baking. Our application is to replace apparent detail from photographed lighting with actual sculpted forms and appropriate surface maps. Fine pores cannot compensate for incorrect shoulders, eyelids or knees.

The existing foundation remains reusable: [MPFB's licence](https://github.com/makehumancommunity/mpfb2/blob/master/LICENSE.md) identifies bundled meshes, targets, rigs and textures as CC0. [Blender's shape-key guidance](https://docs.staging.blender.org/manual/en/latest/animation/shape_keys/workflow.html) supports preserving topology and decomposing complex changes. We should not generate or remesh every muscle stage separately.

## Existing production character systems

[Character Creator 5's custom-morph workflow](https://manual.reallusion.com/Character-Creator-5/Content/ENU/5.0/17-Export/Generating-Target-for-Creating-Morphing-Slider.htm) supports exporting a bind-pose OBJ, sculpting externally and importing a morph slider, provided vertex count/structure and its accompanying key are preserved. This is a credible alternative base pipeline. Our assessment: it could support Blender-authored regional targets, but does not remove the need to author and validate our independent muscle combinations. Evaluate it if the current base prevents adequate quality; no purchase or migration has been made.

[MetaHuman's body controls](https://dev.epicgames.com/documentation/metahuman/metahuman-creator-body-params-tool-in-unreal-engine) offer muscularity, regional measurements and pinned constraints, including height. Its documentation describes correlated controls within a statistical model. Our assessment: useful for a starting body, but those controls do not prove vertex-exact fixed head/hands or ten independent muscle regions. An attractive preset alone would not satisfy our growth contract.

## Image-to-3D is an optional input

[TRELLIS.2](https://github.com/microsoft/TRELLIS.2) generates textured geometry and also exposes shape-conditioned texturing. Its model/code are MIT, with dependency licences separate; the documented local setup requires Linux and an NVIDIA GPU with at least 24 GB. It is not a direct local Mac installation. A later texturing experiment on a duplicate may be useful, but preservation of our topology, rig and morph bank would need testing.

The specific [Hunyuan3D-2.1 community licence](https://github.com/Tencent-Hunyuan/Hunyuan3D-2.1/blob/main/LICENSE) excludes the UK, EU and South Korea from its territory and restricts use of the works/output outside that territory. It is unsuitable as the default under those terms for this UK workflow. A separately licensed service would need its own assessment.

## Next modelling pass

1. Keep the saved v4 master recoverable. Compare any reusable base against our actual clay model and reference pack before deciding whether a donor transfer helps.
2. Work on one anatomical problem at a time: first the shoulder-to-upper-arm and chest attachments, then the face planes. Use local masks and coherent sculpt corrections rather than accumulating broad surface bumps.
3. Review two bounded candidates from locked front, profile and three-quarter cameras, including clay. A candidate must improve the intended form without damaging its other views.
4. Transfer accepted corrections with vertex correspondence intact. Preserve the healthy level-one silhouette, head/hand identity and stature. Recheck all independent stages, mixed extremes and clothing after growth changes.
5. Build detail on a separate sculpt and bake onto stable UVs. Replace the temporary skin projections' photographed lighting; inspect under more than one light arrangement.
6. Render detailed and pixel outputs from the same saved master. Keep artistic acceptance separate from deformation tests and later rig, export, LOD and device qualification.

The next experiment is bounded and reversible. A failed transfer or sculpt trial should leave the verified master intact, not start another replacement character pipeline.

Current evidence: [v4 review](../../design/reviews/2026-10-04-traveller-reference-study/README.md), [editable-source record](../../design/authoring/2026-10-04-traveller-reference-study/source-location.json) and [implementation plan](../superpowers/plans/2026-10-04-reference-traveller-growth.md).
