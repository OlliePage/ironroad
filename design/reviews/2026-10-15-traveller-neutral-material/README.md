# Traveller v5 neutral-material study

Actual Blender renders of the retained **source level-1** model. Same source,
mesh, rig, linen, camera, lighting and exposure. This is a diagnostic comparison,
not the live account's appearance, accepted new artwork or a finished avatar.

Open [the portable comparison](index.html), or inspect the original-size images:

| View | Original v5 | Neutral-skin candidate | Diagnostic clay |
|---|---|---|---|
| Front | [Original](renders/original-front.png) | [Neutral](renders/neutral-skin-front.png) | [Clay](renders/clay-front.png) |
| Profile | [Original](renders/original-profile.png) | [Neutral](renders/neutral-skin-profile.png) | [Clay](renders/clay-profile.png) |
| Portrait | [Original](renders/original-portrait.png) | [Neutral](renders/neutral-skin-portrait.png) | [Clay](renders/clay-portrait.png) |

![Original source portrait](renders/original-portrait.png)
![Neutral-skin candidate portrait](renders/neutral-skin-portrait.png)

Removing the projected colour/light exposes a smoother face with dark eyes.
Root reviewed these real front/portrait pixels: the neutral result remains
flat and waxlike. It is **not presented for adoption**. The clay/neutral views
show why material replacement alone cannot establish reference likeness or
correct missing anatomical planes. All existing reference/production gates
remain open, including the full rig, growth-channel identity, six poses,
equipped kit, runtime and physical-device qualification.

The saved/reopened candidate is preserved at
`/Volumes/2TB_SSD_Storage/MacOffload/Libraries/3D/Ironroad/2026-10-15-traveller-neutral-material/traveller-v5-neutral-skin-CANDIDATE.blend`.
The original run and component-level parity report are retained at
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-traveller-neutral-material/candidate-v2`.
The original durable v5 remains in `Libraries/3D/Ironroad/2026-10-04-traveller-reference-study/`.
No .blend is copied into this repository. [Provenance](provenance.json) pins the
original/candidate source, executed pipeline, all nine original-size renders
and the parity report. Original source SHA-256 remains
`c2de3739b6924a07c1dcbc1068ac094a2fa309df6ddb0f095c9d761ca34e5589`.

The [operation receipt](../../../docs/operations/2026-10-15-traveller-neutral-material-study.md)
records tests, safety/retention, the first refused run and the next bounded
material/eye diagnostic proposal. The exact launch argument array and isolated
environment paths are retained in the adjacent run's `launch-v2.json`.

## Bounded cornea diagnostic

The [two-portrait eye comparison](eye-diagnostic/index.html) uses the same neutral
body shader, camera, lights, exposure and meshes. The existing cornea is compared
with a nonrefractive shell: 92% transparent and 8% glossy reflection, without
emission. An opaque cap would hide the real iris/pupil, so this comparison
isolates refraction while retaining visibility of those existing surfaces.

| Original transmissive cornea | Nonrefractive diagnostic |
|---|---|
| ![Original cornea](eye-diagnostic/eye-original-transmission-portrait.png) | ![Nonrefractive cornea](eye-diagnostic/eye-nonrefractive-coat-portrait.png) |

The brown iris and reflection are a little more visible through the new shell.
The eyes still look dark beneath the lids; the smooth face is unchanged. This
is useful optical evidence, not an adopted eye fix. Recorded mesh/key/rig parity
passes; iris/sclera/pupil materials retain matching RNA/node/link/socket fields after
saved-candidate reopen. Nested ColorRamp/CurveMapping payloads are not
exhaustively serialised. The original .blend's full-file SHA remains unchanged;
only the body and two existing cornea material slots differ. The original
cornea shader inputs and its retained fake-user bits are in the
[eye provenance](eye-diagnostic/provenance.json). The separate unaccepted eye
candidate stays in the run's `eye-v1` directory. No extra skin polish was adopted.

The comparison is evidence of preservation and a real authoring experiment.
It closes neither PR #303 nor #288, changes no approved visual anchor and adds
no player-visible feature or release-note entry.
