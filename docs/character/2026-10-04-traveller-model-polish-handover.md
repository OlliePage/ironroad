# Traveller Blender modelling handover

4 October 2026. Stop condition: 5 October 2026, 00:00 Europe/London, best effort preserved in draft [PR303](https://github.com/OlliePage/ironroad/pull/303). No merge or runtime release is authorised by this checkpoint.

The original goal remains unmet: a production-quality protagonist close to the supplied references, with independently growing muscles, and both detailed 3D and pixel finishes from one model. The model is a useful authoring checkpoint. Its anatomy and materials still fall short, and it has no qualified animation rig or runtime export.

## Start here

- [Short brief: objective, criteria and complexity](2026-10-04-traveller-modelling-brief.md).
- [Comparison gallery](../../design/reviews/2026-10-04-traveller-reference-study/index.html), including immediate previous/current comparisons, reference, clay, turnaround, growth and pixel previews.
- [Source record](../../design/authoring/2026-10-04-traveller-reference-study/source-location.json), which pins the actual Blender file by path, size and SHA256.
- [Working design contract](../../design/authoring/2026-10-04-traveller-reference-study/design-contract.json).
- [Retro](../retros/2026-10-04-traveller-blender-reference-refinement.md) and [primary-source workflow research](../art/2026-10-04-agentic-character-workflow-research.md).
- [Implementation history and plan](../superpowers/plans/2026-10-04-reference-traveller-growth.md).

The worktree is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/ch-traveller-model-polish`, branch `codex/ch-traveller-model-polish`. The draft PR is stacked on `claude/ch-pixel-traveller-proof`; do not silently change its base or merge the dependency. Refresh live Git/PR state before continuing.

## The character contract

A healthy slender adult starts at level 1 in every skill, approximately 1.8 m tall, bald with a short dark beard, barefoot, wearing plain undyed linen. R01 controls neutral proportions, R02 profile, R04 facial identity and R06 cloth. R03 and R07 do not authorise a muscular starting body. R09 guides developed anatomy but does not define an approved exact level 99 endpoint.

Ten independent muscles each have twenty stages across levels 1–99. Mixed builds must combine correctly. Height, facial identity and hand shape stay fixed during growth; the standing pose may move the hands rigidly to clear the garment. The baseline is unarmed. Future equipment must respect the user's plain-steel and believable-weight correction. One source supplies both rendering finishes.

## What the session produced

The broader session moved the handed-over mannequin towards the reference-led body, face, eyes, beard and gathered linen, then restored independent growth onto that improved mesh. Earlier checkpoints are retained. The latest work adds a pinned neutral-body sculpt correction, less excessive developed mass, smoother shoulder transitions, native-UV CC0 body skin and 4,200 fine attached hair strands.

The Blender file has 191 body shape keys: Basis and 190 trained stages. Each of six linen meshes has matching driven shapes. The controller is `TRAVELLER | muscle levels`; its ten named properties accept 1–99. There are seven named cameras and a `READ ME | Reference study` text block. The two-bone arm-clearance rig serves the standing authoring pose only. It is not a substitute for a full animation skeleton.

The CC0 skin texture, material licence evidence and receipt are checked in under `design/authoring/2026-10-04-traveller-reference-study/assets/makehuman-skin/`. Four reference images plus that texture are packed in the Blender file. The body uses original source UVs and a local torso/arm tone correction; the head retains reference colour with baked lighting. Body-hair roots sample fixed IDs on the evaluated surface and require subdivision 2 and unchanged topology.

The Blender Studio realistic-human donor was downloaded and inspected. Two face-transfer strengths were rejected because they compressed the lips and did not improve likeness enough. No donor geometry was adopted. The existing facial geometry and identity were preserved.

## Verification and qualification

The v5 source was rebuilt and reopened in fresh Blender processes. Ten NumPy tests, 202 growth states, 202 standing poses, six garment-clearance samples and facial-surface invariance passed. Native UV corners, packed texture and active shading links were checked. All 4,200 body-hair roots passed at level1, balanced99 and mixed training, with 256 nearest-surface samples per state and topology fingerprint/guard checks. The art validator passed.

Source SHA256: `c2de3739b6924a07c1dcbc1068ac094a2fa309df6ddb0f095c9d761ca34e5589`. The detailed results and remaining visual gaps are in the gallery receipt and independent reviews.

The verification covers sampled growth, standing deformation and attachment accuracy. It does not establish all possible mixed-build collisions, animation quality, exact likeness, production albedo, UV bake quality, LODs, export or device performance. The supplied artwork is a reference image, not evidence that a comparable rigged game asset exists. No runtime artwork was replaced.

## Exact locations

| Item | Location |
|---|---|
| Reference pack | `/Volumes/2TB_SSD_Storage/MacOffload/Libraries/GeneratedArt/2026-10-04/traveller-reference-pack-01a10792/index.html` |
| Best preserved Blender source | `/Volumes/2TB_SSD_Storage/MacOffload/Libraries/3D/Ironroad/2026-10-04-traveller-reference-study/traveller-reference-growth-v5.blend` |
| Previous verified v4 | `/Volumes/2TB_SSD_Storage/MacOffload/Libraries/3D/Ironroad/2026-10-04-traveller-reference-study/traveller-reference-growth-v4.blend` |
| Current review gallery | `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/ch-traveller-model-polish/design/reviews/2026-10-04-traveller-reference-study/index.html` |
| Current iteration scratch | `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-traveller-model-polish/reference-v5` |
| Existing Blender/MPFB profile | `/Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/blender-ironroad-mpfb` |
| Donor and licence receipt | `/Volumes/2TB_SSD_Storage/MacOffload/Libraries/3D/Ironroad/ReferenceAssets/BlenderStudio-RealisticHuman` |
| Original native skin bundle | `/Volumes/2TB_SSD_Storage/MacOffload/Libraries/3D/Ironroad/ReferenceAssets/MakeHumanSkin` |

The small [source record](../../design/authoring/2026-10-04-traveller-reference-study/source-location.json) and [artifact receipt](../../design/reviews/2026-10-04-traveller-reference-study/artifact-receipt.json) are authoritative for hashes and current output paths. Editable `.blend` source files remain on the SSD, outside Git under the existing art contract. GitHub preserves the tools, base data, licence evidence, documents, review images and source pointers.

## How to continue

Use the existing external worktree after checking its owner, branch and dirty state. The rebuilding entry point is `tools/character/studio/reference_rebuild.py`; its defaults and source README describe prerequisites. It uses the installed Blender 5.2 binary, explicit external profile and per-run temporary folder, and verifies the SSD UUID before writing. No new installation is needed.

Start by inspecting the gallery and independent visual review. Work on large neutral clay forms before adding detail: shoulder/pectoral attachment, elbow and knee structure, and the head's brow/eyelid/cheek planes. Keep the retained growth topology and identity constraints. Use bounded local sculpt transfers from a suitable anatomical source when they improve actual multiview comparison.

Next, replace the remaining photographic head lighting with a coherent skin material and sculpt-derived normal/displacement detail. Recalibrate high and mixed growth after the baseline is stable. Keep the exact endpoint visibly provisional until approved. Full rigging, animation/cloth deformation, export and measured device budgets follow as separate work. The Geometry Nodes hair attachment is an authoring system; it still needs an export/LOD strategy for the game.

Do not resume random global muscle tuning, treat a code test as art approval, copy the developed reference onto level1, or install another agent framework without a concrete capability gap it will solve.

## Preservation and cleanup

Retain previous Blender sources and rejected pilots until user acceptance and backup verification. The v5 artifact receipt lists the exact retained directories and sizes. Review date is 6 October; this is a review queue, not deletion authority. No originals or another session's files were removed.

The approved SSD UUID is `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`. Recheck mount, writability and free space before continuing. All new modelling media, downloads, profile and temporary output are external. The existing shared Git store at `/Users/olliepage/Developer/ironroad/.git` remains under a migration hold: coordinate with all active Ironroad callers before moving it. Volume-wide disk changes include concurrent work and must not be attributed to these small renders without evidence.

The model checkpoint was pushed as `0c484816ce51ae49679da4566dd1d68c6c08275b`; subsequent delivery-note commits do not change the model. Draft PR303 was verified open after that push, and roadmap-only commit `5300aac4` published the branch checkpoint. The session ends at the requested deadline. No automatic continuation or merge is scheduled.
