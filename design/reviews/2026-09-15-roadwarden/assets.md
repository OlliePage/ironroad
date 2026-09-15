# Roadwarden native asset preparation — 15 September 2026

## Delivered

Seven images are bundled in `Apps/iOS/RoadwardenAssets.xcassets`. Exact dimensions, alpha ranges, source paths, byte sizes and SHA-256 hashes are in [asset-manifest.json](asset-manifest.json). Every supplied original remains unchanged. Generated files were copied from the built-in image tool, with exact prompts in [generation-prompts.json](generation-prompts.json).

| Asset | Actual pixels | Use and status |
|---|---:|---|
| RoadwardenRoad | 1024 × 1536 | Faithful source road, opaque full plate. |
| RoadwardenCharacter | 1024 × 1536 | Full figure with cleaned contour; single cutout, not a rig. |
| RoadwardenFarewell | 1024 × 1536 | Faithful opaque farewell plate; preserves deliberate staff hand transfer. |
| RoadwardenBoots | 1254 × 1254 | Supplied paired cosmetic with straight alpha. |
| RoadwardenLamp | 1254 × 1254 | Supplied Greater lamp with straight alpha. |
| RoadwardenCasketBase | 1254 × 1254 | Separate open well/base; hanging latch painted through. |
| RoadwardenCasketLid | 1254 × 1254 | Separate arched lid with hanging latch; provisional placement below. |

These are runtime candidates awaiting native composite/device review, not final approved animation exports. Images use intended sRGB but have no embedded ICC profiles. Profile assignment remains an export gate; dimensions above are actual, not upscaled authoring targets. No small 48/96/144-pixel inventory derivatives were created in this pass.

## Casket placement

Draw both layers in one identical square. The base remains fixed. Start the closed lid at x = 0 and y = −0.13 × square height relative to the base. The proposed local lid hinge pivot is (0.64, 0.47); measured projected base hinge midpoint is approximately (0.64, 0.39). The generated view changes some wood texture and geometry, so this translation is a starting registration estimate, not a certified exact match. Check front lip contact at both corners in the native composite. A simple 2D rotation is only puppet motion; a physically correct opening needs a matched inside-lid pose or mesh. Do not alternate the supplied closed/open plates: their base silhouettes differ.

## Review-only layer work

Five separate generated images live under [art-candidates](art-candidates/) and are deliberately excluded from the asset catalog:

- `RoadwardenBody.png`: paints through the viewer-right cloak/arm area; the generated ochre sleeve still occupies that arm area, so it needs masked overlap review.
- `RoadwardenCloak.png`: physically isolated cloak panel, but generated framing and scale drifted. Its shoulder begins near (0.59, 0.05) rather than source (0.64, 0.15).
- `RoadwardenArm.png`: physically isolated bent sleeve/forearm/hand; larger than the original and needs affine registration before use.
- `RoadwardenRoadBackground.png`: removes near milestone/rocks and paints continuous terrain underneath.
- `RoadwardenForeground.png`: isolated milestone/near grass, with small geometry and framing changes. Combine only with the painted-through background after checking milestone registration and overscan.

The last two are genuine scenery layers, but do not yet satisfy the requested four separate sky/ridge, road, ground and grass planes. No separate farewell arm or staff-transfer rig exists yet. Keep ordinary motion to the full cutout until layer assembly is reviewed; do not call whole-sprite movement a staff plant or cloak settle.

## Alpha inspection

The tool's previews display warm RGB values even under fully transparent pixels. Reading the exported PNG confirmed, for example, cleaned character pixel (250, 500) = RGBA (47, 40, 18, 0), so the broad visible amber surround in that preview is hidden colour, not an opaque background. Character alpha ranges 0–254; 875,697 of 1,572,864 pixels are fully transparent. 32,398 pixels have alpha 1–244 and still require edge inspection against charcoal and parchment. Do not strip RGB using the preview alone, or treat PNG alpha-channel presence as completed halo QA.

## Provenance and retention

Owner: roadwarden_assets subagent in `roadwarden-native`, 2026-09-15. Inputs were the explicitly scoped art PNGs and supplied JSON/visual guide, read in place. Four original images were copied, 8,975,536 bytes, within the 40 MiB source-copy budget. Final runtime and review images total 22,299,865 bytes. No environment, user state, credentials or broad directory was copied. The review candidates are unique generated art and durable design evidence, not disposable diagnostic clones; retain with this PR until art review decides whether to adopt or replace them. Unselected earlier generated variants remain in the tool-managed generation directory and were not added to the repository.
