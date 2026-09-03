# Avatar Asset Pipeline and Animation — Design

**Date:** 2026-09-03

**Status:** Largely superseded, same day, by
`docs/product/2026-09-03-journey-view-and-living-world.md`. That document moves the
avatar from a bird's-eye map marker to a close-camera character authored in 3D, which
makes the 85 px budget, the 2D layer compositor and the hip-split segmentation below
obsolete. **Do not implement those.**

What survives and is still worth building: the pixel-grid rule, the
spec-declares-what / script-declares-how split, the manifest, and above all the
fingerprint test recomputed live — Ironroad writes asset hashes today and verifies
none of them. The animation research (layered idle cycles, uneven frame timing,
fidget intervals) also stands, because it describes how motion reads rather than how
it is produced.

Originally superseded `docs/product/2026-09-03-avatar-animation.md`, removed in the
same change; two documents disagreeing about the rig would be worse than none. Nothing here overrides `ironroad-app-spec.md`,
`docs/product/2026-09-02-energy-and-sleep-recovery.md`, or the Move Point and leg
mechanics in `docs/product/2026-09-02-world-map-and-journey-progression.md`.

**Related:** `design/world/README.md` for what the concept plates establish;
`Apps/Shared/SkillAssets.md` for the existing asset extraction contract.

## Summary

The avatar is a static drawing that slides in a straight line between nodes. It
should **sway while standing**, **walk while travelling**, and **follow the drawn
road** rather than cutting across it. All four gear tiers should do all of that.

Every avatar frame is produced offline by a deterministic script from artwork
already in the repository, and committed. No image generation, no 3D, no external
API sits anywhere on this path — the four gear tiers are already drawn in
`design/world/avatar-gear-tiers-source.png`, so tiers are an **extraction**
problem, not a generation problem.

The pipeline is modelled on the one proven in
[world-of-claudecraft](https://github.com/levy-street/world-of-claudecraft): a spec
declares what to build, a script declares how, a manifest records hashes, and a
test recomputes those hashes live so committed assets cannot drift from their
inputs.

## What exists today

`Apps/iOS/WorldMap/WorldMapAvatarMarker.swift` draws one 67×156 static PNG over a
glow ellipse, at `.interpolation(.none)` and `.antialiased(false)`.

`Apps/iOS/WorldMap/WorldMapView.swift` animates `avatarLegIndex` with a single
`.easeInOut(duration: 0.45)` on the whole content frame, so the avatar's position
and the camera move together in a straight line to the destination node. A
three-leg spend slides the figure along one chord across all three.

`WorldMapRegion` carries node positions but no geometry for the road between them.
The trail is painted into the map plate, so nothing in code knows its shape.

The world map product document specifies Move Points, legs and the reveal radius,
and says nothing about what movement looks like. That is the gap this fills.

## Locked budgets

Decided before any code is written, per the reference pipeline's own gate.

### Display size: 85 art pixels tall

Chosen from composited mockups against the real plate rather than from
measurements alone. The scenery the figure must agree with, measured from
`act-map-tall-source.png`:

| Element | Art px tall |
|---|---|
| Merchant cart, with canopy | 78 |
| Avatar as drawn in the concept plate | 70 |
| Campfire and logs | 45 |
| Trail stone | 12 |

85 px is **a deliberate readability concession**: about 9% over the cart's canopy
and 21% over the concept's own avatar. It is knowingly a little larger than world
scale, in exchange for the walk cycle and the four gear silhouettes having room to
read. That is a normal convention for a map token, and it is a choice rather than
an oversight — the figure no longer quite belongs to the world it stands in, and
that price was accepted with the alternatives in view.

It still improves on the previous 96 px against the constraint that binds hardest:
`PhoneShellOverlayLayout.mapStripHeight = 132`, the band that is the entire map
whenever an overlay is open. 85 px occupies 64% of that band where 96 px occupied
73% — a real gain, though a smaller one than dropping to the concept's 70 px
(53%) would have given.

### The pixel grid

**One art pixel must land on a whole number of device pixels.** The rule that
guarantees it is simply that the 1x rendition's pixel height equals the display
height in points; the catalogue then serves a rendition that is an exact integer
multiple on every device.

| | Today | Locked |
|---|---|---|
| Art grid | 156 px, declared 3x-only | **85 px, with 1x / 2x / 3x** |
| Renditions | — | 85 / 170 / 255 px |
| Display | 96 pt | **85 pt** |
| Device px per art px | 1.846 — uneven | **exactly 2 or 3** |

Today's asset is declared 3x (natural 22.33 × 52 pt) and fitted into a 64 × 96 pt
frame, a 1.846× upscale. Source pixels therefore render at uneven widths and a
one-pixel animation shift rounds inconsistently from row to row — a breathing
shift would shimmer rather than breathe. **Fixing this precedes all animation
work**; without it the technique everything else rests on does not survive
contact with the screen.

The map plate needs no such fix: it is declared `1x` and framed at 1024 × 1536 pt,
already exactly three device pixels per art pixel.

### Map zoom: unchanged at 1:1

Not a lever, for two independent reasons. Any non-integer zoom reintroduces the
defect above (0.5× gives 1.5 device pixels per art pixel on a 3x screen). And 2×,
though clean on the grid, halves the visible route from roughly five legs to two
and a half — below `WorldMapReveal.defaultRevealLegs = 3` and the product doc's
requirement to reveal at least three legs and every branch inside them.

Changing the framing meaningfully would mean re-authoring the plate at a different
resolution. That is a future option, not part of this work.

## Pipeline

Four pieces. The 3D half of the reference pipeline is dropped; we ship PNGs, so
triangle budgets, texture compression and runtime manifests do not apply.

| Unit | Location | Responsibility |
|---|---|---|
| `avatar.json` | `design/world/specs/` | Declares *what*: source plate, per-tier crop bands, art grid, frame table |
| `bake-avatar-sprites.swift` | `scripts/` | Declares *how*: crop, resample, split layers, composite frames, emit renditions |
| `AvatarSprites.manifest.json` | `Apps/Shared/` | Source and output SHA-256s, plus the resolved budget |
| Fingerprint test | `Tests/` | Recomputes the fingerprint live and fails on drift |

A new tier or a new animation is **a spec edit, never a script edit**.

Run by hand, never as part of the build. Output is committed. The build must not
depend on this script, and cannot depend on any network service.

### The fingerprint contract

A SHA-256 over a pinned input list — the source plate, the spec, and the bake
script itself — is recorded in the manifest, and a test recomputes it from those
files and compares. Editing any pinned input means re-baking and re-pinning in the
same change.

Ironroad already writes `SkillAssets.manifest.json` with hashes but **nothing
verifies it**. That gap is how the 1.846× scale defect survived unnoticed, and
closing it is the highest-value single item in this design.

## Segmentation

The bake script finds its joints by scanning the silhouette, not from hardcoded
coordinates, so the same script runs unchanged across all four tiers.

Measured on the shipped 156 px sprite on 2026-09-03:

- **The hip is row 98.** From 98 to 151 the silhouette is exactly two spans and
  the legs never touch. A clean, reliable split.
- **The shoulder is row 61**, where the silhouette first breaks into three spans —
  but that split is *not* stable. The arms re-touch the torso at rows 87–88 and
  91–92, and by 95–97 the left arm has ended. A plain flood-fill below row 61
  merges the left arm into the torso, and a naive per-row span count mislabels
  rows 87–97.

**Split rows are re-derived at the target resolution, never scaled from these
figures.** At row 99 the inter-leg gap is only 3 px at 156 px tall, which resamples
to under 2 px at 85 px; the scan will legitimately settle on a slightly lower row
where the gap is wider. The measurements above are evidence that the split exists,
not constants to divide by.

**Three layers per tier: `body` (above the hip), `legL`, `legR`.** Arm
segmentation is not used in stage one.

## Animation design

### Frames are baked, never transformed at runtime

The marker renders with `.interpolation(.none)` and `.antialiased(false)` to keep
the pixel grid crisp. Any continuous SwiftUI rotation or scale resamples against
that and makes the sprite shimmer.

### Whole-pixel translation only. No rotation, ever.

Rotating pixel art breaks the grid: at any angle that is not a multiple of 45°
the squares cannot line up, and nearest-neighbour rotation yields doubled pixels,
broken lines and jaggies needing hand cleanup. This is a hard constraint on the
rig, not a preference, and it rules out swinging a limb about a joint — the
obvious way to build a walk cycle, and one not available to us.

### The idle is two cycles at different periods

A single loop reads as mechanical. Real idles layer a **breathing** cycle of 2–4 s
against a **weight shift** of 4–8 s, and the mismatch between them is what stops
the eye finding the loop point. "Sway" is the weight shift specifically; breathing
alone is not sway.

Periods are chosen for a small common multiple: breathing on a period of 4 frames,
weight shift on a period of 8, giving **8 unique frames** covering both.

An idle frame is the three layers composited at per-frame offsets, so **gear rides
on the body layer and the sway works across all four tiers for free**.

The technique also calls for secondary elements to counter-move. This sprite has no
hair or cape, so its only candidate is the arms — exactly what segmentation cannot
isolate reliably. The first idle therefore has **no counter-motion**; the upper
body moves as one block over planted legs.

### Frames carry individual durations

Uneven frame timing is the largest single difference between amateur and
professional sprite animation. On a pixel grid easing cannot be expressed as
distance, so slow-in and slow-out are expressed purely as duration: hold the frames
at the extremities of a motion longer than the in-betweens. The frame table is
`[(image, duration)]` and no code path may assume a fixed interval.

### A fidget one-shot every 30–60 seconds

The standard remedy for idle monotony, and it matters more here than in a normal
game: this avatar stands still between *workouts*, so its idle may run for a day
rather than the few seconds a game has to fill.

### Working values

Starting points from established practice, not calibrated constants. The script
holds them as named values in the spec.

| Property | Value |
|---|---|
| Idle frames | 8 (breathing period 4, weight shift period 8) |
| Idle frame duration | 300–500 ms, uneven |
| Breathing displacement | 2 px vertical |
| Sway displacement | 2 px lateral |
| Fidget interval | 30–60 s |
| Walk frames | 4 (contact, passing, contact, passing) |
| Walk frame duration | 100–150 ms, uneven |
| Walk bob | variable, not sinusoidal — shape preserved, magnitude tuned by eye |

Displacements are given for the 85 px grid and were scaled from published guidance
at 16 px and 32 px. They are expected to need tuning against the rendered result;
that tuning is a spec edit.

Idle frame 0 is the rest pose unmodified, so a disabled or reduced-motion avatar is
exactly the extracted sprite.

## The walk, and why it is deferred

Layer offsets can translate legs but cannot swing them, and translated limbs read
stiffer than redrawn ones — the documented method is to copy the previous frame and
redraw what changes. The compositor gives us a cheap way to **try** the
translation-only walk and look at it, leaning on the bob, which does most of the
work at this size where simplification is explicitly favoured over fidelity.

If it reads stiff, the escalation is two hand-authored leg poses that the same
script composites, and the compositing machinery will already exist. We do not
commit art time to a walk cycle before knowing whether it is needed.

## Movement along the route

A separate workstream from the asset pipeline, answering the other half of the
original question.

**`WorldMapRoute`** — the drawn trail is a dotted line of stones that visibly
curves, and the authored node positions are already measured onto those stones. A
**centripetal Catmull-Rom spline through the node positions** passes exactly
through every node and hugs the drawn trail between them, with no new authored data
and no re-measuring of the plate. This replaces the straight chord. Pure `MapPoint`
arithmetic in `Apps/Shared/Orchestration/`, with no CoreGraphics import, because
that target is shared with the server package.

If a leg later needs a hard kink a spline through nodes cannot follow — the locked
shortcut up the scarp is the likely first case — optional per-leg control points
can be added then.

**`WorldMapWalk`** — a pure value type mapping from-leg, to-leg, seconds-per-leg
and elapsed time to a fractional `legProgress` and `isWalking`. The avatar walks
*through* intermediate nodes at a constant pace, so a three-leg spend takes three
times as long and reads as a journey rather than a jump. Timing is what conveys
weight; a brief anticipation before setting off and a settle on arrival are what
sell locomotion, and the current implementation has neither.

Both are unit-tested in `Tests/IronroadAppOrchestrationTests/` alongside the
existing camera and reveal tests.

## Verification

Adversarial, per the reference pipeline: compare against the reference **per
critical feature**, because a global average never excuses a failed identity
feature. Our single fixed three-quarter camera collapses their four-view silhouette
gate to one view, which is the largest simplification we inherit.

Concretely: a contact sheet of every baked frame at 1×, 2× and 3×, composited onto
the real plate beside the cart and campfire, reviewed before the assets are
committed. `Apps/Shared/SkillAssets.md` already records this habit for the skill
logos.

The identity-critical feature for this asset is **tier separability**: tiers 1–4
must remain distinguishable at 85 px. `design/world/README.md` asserts they differ
by "shoulder width, cloak, helmet shape and weapon length" precisely so the tier
survives small rendering — that claim has never been tested and this is what tests
it. If it fails, the size decision reopens with evidence.

## Scope

**Stage one delivers:** the pixel-grid fix, the spec/script/manifest/test pipeline,
tier extraction for all four gear tiers, and the idle sway across all of them.

**Explicitly out of scope:** the walk cycle beyond a translation-only trial, arm
segmentation, secondary motion on cloak and weapon, the tier-4 pet (a separate
entity with its own locomotion), and any asset generation for regions, node icons
or boss art.

## Known limits

**The avatar is back-facing only.** This works because the Lowlands runs bottom to
top. The moment a route turns sideways or descends, the walk cycle is wrong and
needs art that does not exist. Region authoring must respect this until it does.

**Reduce Motion pins frame 0** and moves the avatar to its destination without a
walk, consistent with the existing handling in `WorldMapView`.

**85 px is above world scale by about 9%.** Recorded here so it is not later
mistaken for a measurement error.

## Open questions

- Whether the fidget set is shared across gear tiers or authored per tier.
- Whether arriving at a node kind (campfire, merchant, boss) deserves its own
  arrival beat, or whether one settle serves all of them.
- Whether the walk cycle should slow as Energy falls. Tempting, and it would make
  the map read the body's state — but it edges towards the app commenting on the
  user's condition, which the no-coaching boundary exists to prevent.

## Sources

Established practice consulted on 2026-09-03.

- [SLYNYRD, Pixelblog 8 — Intro to Animation](https://www.slynyrd.com/blog/2018/8/19/pixelblog-8-intro-to-animation)
- [SLYNYRD, Pixelblog 22 — Top Down Character Sprites](https://www.slynyrd.com/blog/2019/10/21/pixelblog-22-top-down-character-sprites)
- [SLYNYRD, Pixelblog 55 — Top Down Character Animation](https://www.slynyrd.com/blog/2025/3/24/pixelblog-55-top-down-character-animation)
- [MoCap Online — Idle Animation for Games: Design Guide](https://mocaponline.com/blogs/mocap-news/idle-animation-game-dev-guide)
- [Sprite-AI — How to animate pixel art](https://www.sprite-ai.art/guides/how-to-animate-pixel-art)
- [Sprite-AI — 12 animation principles for pixel art sprites](https://www.sprite-ai.art/guides/animation-principles)
- [Game Anim — The 12 Principles of Animation (In Video Games)](https://www.gameanim.com/2019/05/15/the-12-principles-of-animation-in-video-games/)
- [Adobe community — pixel art jagged when rotated with nearest neighbor](https://community.adobe.com/t5/photoshop/pixel-art-edges-become-jagged-when-rotated-with-nearest-neighbor-interpolation/td-p/12166447)
- [world-of-claudecraft](https://github.com/levy-street/world-of-claudecraft) —
  `scripts/assets/CLAUDE.md`, `.claude/skills/image-to-glb/SKILL.md`, and
  `docs/image-to-glb-asset-workflow.md` for the spec/fingerprint/budget discipline
  adopted above.
