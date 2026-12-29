# Live-avatar technical proof

Roadmap: `ch-runtime-proof`, VS-01 in `docs/art/visual-standard.md`.
This derives the **existing technical mesh**, not the approved production art.
It neither changes the glTF authoring contract nor replaces the bake pipeline.

## Rebuild the derived assets

Use the verified external workspace and an external Python environment with the
pinned `tools/character/runtime/requirements.txt` (OpenUSD 26.5) and Python 3.11.
Python 3.11.14 reproduced every committed output byte on 15 September. Python
3.12.12 changes tiny derived normal offsets (at most 1.14e-13 in this screen),
so its export fails the intentional byte-equality gate. Use the original 3.11
interpreter; do not regenerate committed derivatives merely to change Python. New environments, cache and temporary exports belong
under `/Volumes/2TB_SSD_Storage/MacOffload`, per AGENTS.md; the former
repository-local environment instructions are superseded by the 15 September
storage decision. Configure the per-process temporary directory and uv cache
explicitly, and exclude only the disposable environment from Time Machine.

Run `tools/character/runtime/export_proof.py` with that interpreter, then the
`unittest` discovery suite in `tools/character/runtime`. Regenerate the project
through `tools/scripts/regenerate-project.sh` with the pinned XcodeGen 2.46.0.
The exporter writes the tracked derivatives into this external worktree; the
tests export into a test-owned temporary directory and remove it on completion.

Commit all three USDZ files and `AvatarProofManifest.json` together. The manifest
pins source hashes, converter hash, OpenUSD version, clip ranges, rig, growth keys,
socket and output hashes. Packaging timestamps are fixed without repacking or
breaking USDZ's 64-byte alignment. Tests compare a fresh export byte-for-byte.

Inputs are `base_body.glb`, `clips.glb`, `cuirass_iron.glb` and `spear_ash.glb`
under `design/assets/character/`. No Blender re-sculpt, downloaded character, texture
generation or gameplay request occurs. This is a deliberately narrow converter
for those committed, dense, triangle-based canonical assets, not a general glTF
importer. It keeps their positions, topology, four-influence skinning, five shape
offsets and 26-joint bind/rest rig. Missing garment normals are derived.

The spear's vertices are **already in canonical character bind space**. Its
socket node is metadata, not a mesh parent; applying that translation twice
misplaces the weapon. The derivative binds those unchanged vertices to `hand_R`
and verifies the canonical `socket_weapon` bind transform.

## Run the lab

Build the `Ironroad` scheme in Debug. Xcode must have the Metal Toolchain component
(`xcodebuild -downloadComponent MetalToolchain` if the Metal compiler is missing).

Either open **Settings → Development → Avatar lab**, or launch with
`--ironroad-avatar-proof` in the scheme's Run arguments. The dedicated launch
uses the existing isolated preview connection profile, skips default-world
connection, server refreshes, notification registration/delivery and HealthKit
startup, and takes precedence over the live-demo bootstrap. No credentials are
needed. Remove the flag and relaunch to return to the game. The Settings entry
leaves the normal app running; its lab controls still have no gameplay clients.

Release excludes the entry points, implementation, test assets and Metal shader.
watchOS does not compile or bundle the iPhone lab.

Controls offer map/fight treatment, idle/in-place walk, pause, opposite camera,
three growth sliders, untrained/asymmetric/trained presets and sample armour/spear.
Appearance uses the existing `AvatarChannels` quantisation and `AppearanceKey`;
camera and motion never change that key. Corrective shape weights are upper×lean
and lower×lean. Height, XP, MP and inventory are not editable here.

The `Check` button samples actual joint transforms and growth weights across
650 ms, checks enabled kit alignment, and writes only
`Library/Caches/avatar-proof-latest.json` in the app's local sandbox. It is a
runtime state check, **not** a visual-quality or sustained-performance pass.
The development-only `--ironroad-avatar-proof-reduce-motion` argument exercises
the same still-presentation path as the system accessibility setting; it cannot
override an enabled system setting back to animation.

## Runtime decisions proved here

- Separate derived body/armour/weapon files share the canonical rig, not three
  independently authored skeletons. All load once; camera switches reuse them.
- RealityKit can combine each USDZ's parts into one skinned ModelEntity. Keep
  every imported material slot and classify by **material name**, not entity name.
  Replacing a multi-slot material table with a one-element array makes faces
  fall back to magenta. Flesh, cloth, wood and iron remain separate responses.
- One local presentation clock samples all three RealityKit animation controllers.
  Independently resumed controllers drifted when disabled kit was re-equipped.
  Animation remains imported skeletal animation; no Swift vertex deformation or
  replacement keyframe animation is invented. Growth weights are not animated.
- A single imported animation timeline contains idle at 0–4 s and walk starting
  at 121/30 s for 32/30 s. AnimationView trims those ranges. Only the lab suppresses
  root travel; the authoritative walk remains 1.280 m/cycle. No journey is advanced.
- Map uses perspective and lit materials; fight uses an orthographic camera and
  four-tone custom surface shader with a warm rim. Unlit custom shaders must write
  **emissive**, not PBR base color. The lab does not provide the final heavy ink
  outline, textures, enemy-coloured rim, illustrated arena or approved app framing.
- Pause, Reduce Motion, inactive/background scene and leaving the destination stop
  the presentation clock. Dismantling cancels import and frame subscriptions.

## What this does not complete

The input is visibly a technical mannequin. It does not pass production character
art, clothing-fit or natural-motion sign-off. Source A-pose arms, rudimentary gait,
featureless face and simple materials are deliberately not disguised as finished.
Production needs `ch-body-script`, `ch-garments`, `ch-animation`, conformance and
independent visual review, followed by `ch-realitykit`/`ch-fight-treatment` and
real map/fight integration. No enemy, card, combat-intent or economy rule changes.
Sustained frame pacing, memory, thermals, battery and Low Power Mode remain
`qa-live-render-budget`; short test captures cannot close it.
