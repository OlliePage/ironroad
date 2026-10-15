# Traveller v5: actual neutral material study — 15 October 2026

The retained v5 was safely reopened and rendered with its original skin, a
constant neutral skin candidate and diagnostic clay. The neutral skin removes
the projected dark facial patch, exposing the underlying smooth face and dark
eyes. **This is a diagnostic authoring study, not an adopted material, a
reference-quality traveller or completion of PR #303/#288.** Root inspected
the actual portrait/front comparisons and agreed that the face still appears
flat and waxlike. No owner adoption prompt is appropriate for this result.

## Actual outputs and preservation

Owner: Codex `finish_avatar`, node `ch-traveller-neutral-material`, branch
`codex/traveller-neutral-material-20261015`, claimed at `812fabba` from
`46b03b7b`. Root owns graph/publication, integration and PR delivery.

Run root:
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-traveller-neutral-material`.
The `candidate-v2/index.html` comparison has front, profile and portrait rows,
each showing original v5, neutral skin and clay: **nine actual Blender renders**.
The bounded `eye-v1/index.html` adds two portraits isolating corneal refraction.
The saved source state is level 1 in all ten skills, explicitly a source
study, never the account's live levels/equipped kit.

| Artefact | SHA-256 / result |
|---|---|
| Original `Libraries/3D/Ironroad/2026-10-04-traveller-reference-study/traveller-reference-growth-v5.blend` | `c2de3739b6924a07c1dcbc1068ac094a2fa309df6ddb0f095c9d761ca34e5589`, unchanged after both launches and saved-candidate reopen |
| `candidate-v2/traveller-v5-neutral-skin-CANDIDATE.blend` | `2ecf24631df77485f5bac30eeba797e20e4bf993e48a4457f933457380377b8f` |
| Canonical geometry/rig parity record | `4ab5e361ce8541a609593a74f02d1c8eb1da7d2928b6e20115ee1356614b85fc` |
| Per-render bytes | Nine independent hashes in `candidate-v2/candidate-receipt.json`, rechecked against files |
| Eye-only candidate | `67a877b607ba03cf17f1f351162c6ff5a19b1a6d40e40599e24008c48ea84e91`, with the identical source parity digest |

`launch-v2.json` records the exact argument array, interpreter/script identity,
isolated profile, temporary path and exit status. `blender-v2.log` records the
completed render/save/reopen sequence. `source-parity.json` contains component
hashes and rig/driver records, about 1.29 MB, without copying source vertex arrays.

## What changed and what was proved

The [new pipeline](../../tools/character/traveller_material_candidate.py) imports
only stdlib and installed `bpy`; no historical module, rebuilding stack, addon,
embedded text or driver namespace is executed. Factory startup and disabled
autoexec are mandatory; `open_mainfile` uses `use_scripts=False` and
`load_ui=False`. Fresh run-owned profile/temp paths are external. Before any
explicit dependency update/render, inherited drivers are muted through raw
datablock access. Their original states are restored before save/parity checks.
Factory handlers must remain identical before/after opens and every render.

All five packed image hashes match the historical input pins. Linked libraries,
unpacked/unexpected images, executable module texts, OSL script nodes and external
cache/audio/movie/volume datablocks fail explicitly. The original .blend is read
in place. Output creation is exclusive; an existing run is never reused.

The candidate changes only the body's single material assignment to a new
constant skin shader. Original graphs are retained without node edits; their
recorded RNA/node/link/socket fields match after saved-candidate reopen.
Nested ColorRamp/CurveMapping payloads are not exhaustively serialised, so
this is not an exhaustive shader-graph comparison. The original .blend's
full-file SHA remains unchanged. The old skin is retained through its
fake-user retention bit. Render-only driver mutes, camera/size/thread/sample
settings and clay override are restored. The clay shader is removed before
saving. Source mesh positions/topology, all 191 body keys, UV/attributes,
weights, all 18 meshes, 1,332 driver states, poses and the two-bone
standing-clearance rig have exact before/after and saved-candidate parity.
Node groups are compared within the recorded-field scope above.
This parity proves preservation, not anatomical quality or a production rig.

Eleven focused stdlib tests pass, covering source drift, exclusive output,
symlink/ancestor/escape boundaries, geometry/driver mismatch, packed resources,
unexpected handlers, bounded outputs, two-component integer attributes and the
exact body/cornea assignment whitelist while retaining iris/pupil materials.
Art validator, brand check and `git diff --check` pass. No Swift/native suite,
runtime export, simulator or physical-device work applies to this tools-only
study. Production schema/identity, six poses, equipped garment fit, animation,
native consumers and game-camera/device/performance gates remain open.

The first run stopped before rendering at an unqualified `INT32_2D` mesh
attribute. Installed Blender RNA confirmed it is an integer pair. The fixed
inventory hashes both components, with a RED→GREEN regression, rather than
omitting that attribute. `candidate-v1`, its log and launch receipt are retained.
Blender 5.2 reported the upstream `Material.use_nodes` deprecation for 6.0;
the current 5.2 execution completed successfully.

## Bounded eye follow-up and remaining authoring work

The existing source has separate sclera, radial brown iris, pupil and
transmissive cornea meshes. Actual original cornea inputs are transmission 1,
IOR 1.376 and roughness .035. The follow-up rendered the neutral body with that
cornea and with a nonrefractive shell (92% transparent, 8% glossy reflection).
An opaque cap would hide the existing iris/pupil, so transparency was retained
without refraction or emission. Camera, exposure and all mesh/rig data stayed
identical. The body and two cornea material assignments are the complete
whitelist; recorded iris/sclera/pupil node/link/socket/RNA fields still match.
The original cornea is
retained in the saved candidate with its fake-user bit, recorded from false to
true; recorded shader fields and the recorded mesh/key/rig/driver parity pass
after candidate reopen. The nested-graph qualification limit above also applies.

The brown iris and reflection are a little more visible, but the eyes remain
dark under their lids and the smooth face is unchanged. This isolates an optical
contribution without establishing a complete eye fix or a geometry defect.
The two compact actual portraits and provenance are preserved with
[the checked-in review bundle](../../design/reviews/2026-10-15-traveller-neutral-material/README.md).
No eye or neutral-material adoption was requested from the owner.

Future material work could add restrained procedural pore normal and
roughness variation in metre-scale object coordinates, reusing the existing
`Skin roughness` and `Beard foundation` attributes. Preserve the existing
191 keys and anatomical surface. Compare original, neutral and detailed
candidates under the same front/profile/portrait lights. This additional skin
polish was deferred: the observed facial-plane problem remains. Do not restore the
projected face image as albedo or compensate with camera-dependent emission.
This can improve material response; it cannot repair missing facial planes or
reference likeness. Any actual sculpt change needs its own named region,
measured fixed-head/stature/locality criteria and source/candidate comparisons.

The current visual authority remains `docs/art/visual-standard.md` and
`design/style/approved-visuals.json`; historical R01–R04 are retained references,
not new approval. AD-042's actual-level/equipped-kit/six-pose requirements remain
binding for player-facing adoption. Any further experiment needs a scoped
implementation decision; this receipt adopts neither the eye variant nor the
current neutral shader.

## Storage and retention

The SSD UUID/writability and both disks were checked; the run uses isolated
external profile/temp/output paths and two CPU threads. Combined study output
and durable derived copy stay below 100 MiB, under the authorised 256 MiB cap;
metadata is below 8 MiB. No
historical source tree or reference-image directory was copied. The candidate
is a newly derived saved file. No new internal cache/environment was requested.
The original neutral candidate was copied with matching full SHA to
`Libraries/3D/Ironroad/2026-10-15-traveller-neutral-material/` by root approval;
its scratch original remains. The eye variant remains held in run Scratch.
Concurrent work changed disk free space; whole-volume changes are not assigned
to this bounded study. Exact sizes/free-space checks and retention ownership are
in the adjacent `artifact-receipt.json`.

Retain the unaccepted candidate, successful evidence and first failure for
owner/root review. Review due 29 October 2026; this is a review date, not deletion
authority. Small evidence reports retain at least 90 days. No originals,
historical failures, other sessions' output or worktrees were deleted.
