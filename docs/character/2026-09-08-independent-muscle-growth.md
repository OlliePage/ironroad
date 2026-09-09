# Independent muscle growth — user requirement and migration boundary

**USER decision AD-023, 2026-09-08. Roadmap: `ch-muscle-growth`.** Ollie:
“you need legs to grow too, calves independently of hamstrings that are
independent of quads and glutes etc.” This is a required correction to the
production avatar, not approval of another grouped-growth preview.

## Required visible behaviour

Calves, quads, hamstrings and glutes develop independently from their existing
current skill levels. Calf training changes the calves, quad training changes
the front thighs, hamstring training changes the rear thighs, and glute
training changes the glutes. Changing one control must not silently increase
the other three. Shared anatomical boundary feathers are allowed; a single
whole-leg expansion is not an implementation of this requirement.

Growth changes muscle width/depth/definition, not stature or limb length.
The rest skeleton stays fixed. Left/right separation is not introduced: the
current skill model has a single level per muscle group, not per side. Core's
existing bearing role, cardio definition and the other non-mass channels are
not changed by this request. Separate upper-muscle controls are a follow-on
to review; this decision's explicit first acceptance target is the lower four.

The same independent physique must be used on the map, in fights, in equipment
and in derived stills. Clothing and armour must respond to the relevant local
muscle changes; equipment cannot reintroduce uniform leg growth or conceal
the progression reward. This must be proven before production body freeze
and garment fitting, not added after those assets have been approved.

**AD-025, 2026-09-09:** after the distinct v2 comparison, Ollie requested
quad, hamstring and glute maxima around 1.5–2 times as pronounced, so they
stand out under clothing and at the player's zoomed-out view. The next
comparison scales the **added local muscle displacement**, not the entire
leg or its length. Hold the v2 reference and calf field fixed; show the
current maximum against nominal 1.5× and 2× candidates with matched cameras,
plus the visual standard's approximate 96–100 pt map-human scale. A changed
glute contour must report its actual peak ratio rather than claim identical
shape scaling. Neither candidate is approved in advance. Unclothed source
stills cannot close the garment-readability gate.

**AD-026, 2026-09-09:** Ollie rejected the v3 shapes' sharp, block-like
edges. Large muscle bellies must look rounded and full, with continuous
transitions into neighbouring tissue. The prior preview already uses smooth
polygon shading; its angular underlying hip/pelvis and muscle contours must
be reshaped in the actual source. Retain the stronger range and independent
controls, not a smaller or uniformly inflated leg. If the local lower-body
basis changes, declare and measure that change, preserve stature/rig and
protected areas, and revalidate it. Prior exact-basis and legacy-geometry
passes do not automatically apply to a new basis. Old sources and their
comparison receipts remain historical evidence, not files to overwrite.

## The reproduced gap

The skill/XP data already distinguishes all four IDs. No new skills, XP
formula, ledger migration or workout attribution change is needed.

Both `ironroad_character/appearance.py` and Swift `AvatarChannels` currently
average the four levels into `mass_lower`. The body then consumes only three
independent geometry inputs (`mu`, `ml`, `le`), using five required morph
targets including two correctives. Five targets do not mean five separately
controlled muscles.

With every skill at level 1 except one lower skill at 99, each of the four
different profiles currently produces `mass_lower = 250` and appearance key
`39338e2ab5ce6fda5afb7714f71fe9373a27b778cdf1f42d35831460b0b2d9c4`
with empty equipment and aura tier 0. Thus calf-only and quad-only progress
are indistinguishable to both geometry and the cache. The fix must carry
independent values all the way through; adding four slider labels alone
would leave the defect intact.

## Contract and compatibility boundary

The schema-1 registries and their golden vectors remain the **legacy executable
profile**, not the production completion target. Do not change old ordinals,
reinterpret cached values, or mark legacy bodies/phone proofs as satisfying
independent growth. The versioned implementation must follow character
contract §10 and record its chosen version and compatibility policy before
rebuilding assets. No contract number, canonical key list or shipped cache
schema is silently bumped by this requirements entry.

The first production extension needs named lower-muscle geometry controls,
their source shapes and definition interactions. Keep coverage/skin regions
separate from muscle identities: the existing `thigh_L/R` can contain distinct
anterior and posterior authored fields. Splitting the region registry merely
to distinguish muscles would be a major schema change and is not required by
this decision. Aggregate upper/lower values may remain explicit inputs for
summary axes and gait/clearance, but not substitutes for local geometry.

Keep the existing level mapping and 25-per-mille display step unless a later
decision changes them. Each independent value must participate in the new
versioned appearance payload before it can select live assets or cached
stills. A mixed-version body/garment/export must fail visibly or use a clearly
labelled legacy path; it must not silently drop unknown muscle weights.

## Required propagation

| Boundary | Work required |
|---|---|
| Skill projection / appearance key | Preserve each named value; Python/Swift parity; distinct keys for isolated calf/quad/hamstring/glute profiles. Existing `liveSkillLevels` already supplies them. |
| Blender source / loader / evaluator | Author distinct calf, anterior-thigh, posterior-thigh and glute fields, with support/feather rules and required definition corners. Preserve them through export, quantisation and morph-before-skin evaluation. |
| Garments | Derive every new body field and corrective through bindings; recheck clearance, transmission and mixed-muscle fits. No fitting before body freeze. |
| Gait / stills | Keep geometry inputs independent even if pose layers derive aggregate mass. Carry the vector into the bake and invalidate stale appearance caches. |
| RealityKit | Version the converter's accepted targets, manifest and supplied weight map together. The present DEBUG lab has only three controls and an exact five-target converter; name-based weight application alone is insufficient. |
| Conformance | Add local-muscle measurements, independence checks and explicit mixed-muscle coverage. Re-run geometry, pose, equipment and render-volume gates on the actual extended body. |

Source references: `Sources/IronroadCore/Avatar/AvatarChannels.swift`,
`AppearanceKey.swift`; `tools/character/ironroad_character/{appearance,body,
morph,garment,animation,validate}.py`; `ironroad_bake/compose.py`;
`tools/character/runtime/export_proof.py`;
`Apps/iOS/AvatarProof/AvatarProofConfiguration.swift` and `AvatarProofRenderer.swift`.

## Acceptance evidence, not yet a production pass

1. Show untrained, calves-only, quads-only, hamstrings-only, glutes-only,
   all-lower-trained and deliberately uneven profiles at the same scale.
   Front, side and rear inspection must distinguish the anterior/posterior
   changes; the actual map/fight cameras must still make progression readable.
2. Raising only one skill changes its geometry weight and appearance identity
   while leaving the other three controls unchanged. Shrinking/decay follows
   the current level; historical peaks must not lock the body large.
3. Author-defined anatomical core zones show the intended local growth;
   unaffected core zones stay fixed within the declared geometry tolerance.
   Measure shared feathers separately, rather than treating the whole thigh
   as either quads or hamstrings.
4. Compare Python, source preview, derived still and phone deformation for
   identical independent inputs, with the same equipped body in both views.
5. Test individual extremes, deliberately uneven combinations, all-high/low,
   definition, bearing, gait transitions and fitted equipment. Merely extending
   the three-input geometry to upper + four lower + lean gives six dimensions:
   the existing full ternary grid becomes 729 samples, not 27. Specify and
   justify the new coverage; the old 27/17 matrices are not sufficient proof.

The initial `lower_muscle_study.py` work is an isolated authoring experiment
using real Blender keys under non-production `artist_leg_*` names. It must
be labelled as such. A smooth partition of the old lower shape can demonstrate
independent controls, but anterior pelvis, front-shin and transition growth
must not be assigned an incorrect muscle name merely to recover the old shape.
Keep that legacy remainder explicitly measured and inactive: the four fields
**plus the remainder**, not the four controls alone, reconstruct the old delta.
This study cannot by itself
approve anatomical quality, production key support, independent growth bands,
mixed-pose safety, garment fit or phone integration.

The tech tree makes `ch-body-script` depend on `ch-muscle-growth`. The body and
garment gates remain open until the requirement is implemented and evidenced.

## First source-only checkpoint — visually rejected

**Visual rejection AD-024:** after seeing this gallery, Ollie found the
quads, hamstrings and glutes too similar. The independent-control checks
remain valid, but partitioning a generic lower-bulk delta is not sufficient
anatomy. Retain the first gallery/receipt as history. The next candidate must
author genuinely distinct local forms and show matched side and three-quarter
views so anterior/posterior depth is visible. Passing tests did not approve
these shapes.

The [local comparison gallery](../../design/authoring/2026-09-08-lower-muscles/index.html)
shows isolated zero/full controls from front and rear. Its [source receipt](../../design/authoring/2026-09-08-lower-muscles/study.json)
pins study `5aee997037e1bc9916596f967224d20f9f1003bb34a3453a6ce9e8ed57b414e8`
to the revised v8 body. The basis, rig, regions, weights, UV/material and all
five legacy targets are exactly preserved; four real Blender targets are added.

The study suite passes 94 tests covering independent current-level projection,
local selector cores, invalid inputs, actual key-block extraction/roundtrip,
unchanged topology and protected feet/stature, and the measured inactive
remainder. The largest isolated vertex displacements are quads 21.931 mm,
hamstrings 26.803 mm, glutes 15.369 mm and calves 21.076 mm. These are
displacements, **not circumference growth-band measurements**. The unassigned
legacy remainder reaches 16.565 mm over 2,202 vertices; it is not exported or
activated as another control.

This closes the initial source-control experiment only. Side-view depth
inspection, sculpt quality, muscle definition interactions, full mixed-growth
and posed conformance, production identity/asset/runtime migration and garment
fit remain open. The existing production loader ignores these artist keys;
installing this study into the app would not implement the requirement.

## Distinct v2 source checkpoint — stronger maxima requested

The [v2 gallery](../../design/authoring/2026-09-08-lower-muscles-v2/index.html)
shows minimum/full growth for each muscle in matched front three-quarter,
true-side and rear three-quarter views. It opens on the side row because
anterior quad growth and posterior hamstring growth are otherwise easy to
miss. The [source receipt](../../design/authoring/2026-09-08-lower-muscles-v2/study.json)
pins `604af3c27971faddae96e0f7abecacfa3c0de250a33acf60aa9b8706a10c02a5`;
[views.json](../../design/authoring/2026-09-08-lower-muscles-v2/views.json)
pins the four actual Blender images, fixed camera and renderer inputs.

`lower_muscle_sculpt.py` authors independent anatomical displacement fields,
not partitions of `ir_mass_lower`: anterior rectus/vastus bellies and a
medial teardrop, paired posterior hamstring bellies, high posterior glute
domes and separate posterior calf bellies. Exact v8 basis, topology,
UV/material, skinning, regions, rig and all five legacy targets are preserved.
Maximum vertex displacements are quads 41.001 mm, hamstrings 31.547 mm,
glutes 40.532 mm and calves 32.236 mm, **not circumference measurements**.

Completed source checks:

- 20 sculpt tests, including real Blender key extraction and dependency
  hashes; 67 comparison-renderer tests. The broader fast source/tool subset
  passed 347 tests in 11.38 s; these counts overlap, not separate totals.
- 33 independent posed-sculpt checks in 190.15 s: seven muscle profiles
  (zero, four isolated maxima, all maxima and uneven) across rest,
  `idle_stand:0`, `walk:0` and `walk:16`. All 28 complete-body configurations
  have zero raw intersections, inverted faces or degenerate faces. Minimum
  growth-normal dot is +0.4405405; edge ratios are 0.86463–1.85259 against
  the unchanged 0.25–4 gate. The four actual muscle peaks receive exactly
  zero displacement from the other three controls.

The first v2 candidate failed four glute-boundary triangle-normal checks in
rest/idle; no actual intersections were measured in those failed samples.
Refining only the glute's lower feather produced the pinned passing source.
No normal, collision, volume or edge threshold was relaxed. Its lower edge
nevertheless remains visibly **too shelf-like**: a numerical pass is not a
sculpt-quality approval. AD-025 now asks for a stronger next comparison and
the glute contour still needs refinement.

This posed matrix uses raw exported artist geometry with legacy mass/lean
off and bearing 1. It is not full mixed-production growth, all registered
poses, garment fit, foot-lock acceptance or app integration. The scoped
[geometry receipt](../../design/authoring/2026-09-08-lower-muscles-v2/geometry-checks.json)
retains all 28 rows. Keep this source and gallery unchanged as the reference
for the larger v3 study.

## Stronger v3 source comparison — AD-025

The new [source receipt](../../design/authoring/2026-09-09-lower-muscles-v3/study.json)
pins `a4a8287061b0ee996cee669479824870ee0204cef0e9a54ae6ca30149596e5b9`.
`lower_muscle_sculpt_v3.py` and its tests are separate files: the v2 author,
source, receipt and images remain unchanged and reproducible.

| Muscle | V2 maximum added displacement | V3 maximum added displacement |
|---|---:|---:|
| Quads | 41.001 mm | 82.002 mm |
| Hamstrings | 31.547 mm | 63.095 mm |
| Glutes | 40.532 mm | 81.065 mm |
| Calves | 32.236 mm | 32.236 mm, exact unchanged target |

Quads and hamstrings double their original local fields. The glute instead
has a reshaped posterior dome and longer outer lower transition, calibrated
with a fixed coefficient to a 2× peak envelope. Field values do not depend
on how many vertices are queried or their order. This is not uniform glute
scaling, not a stature change and not a circumference-band measurement.

The longer glute transition materially overlaps upper hamstring support:
226 vertices between y = 0.74347 and 0.91319 m at the source extraction
threshold (0.0002 mm). With both fields above 0.5 mm, 164 vertices overlap
between y = 0.7688 and 0.9006 m. Glute displacement reaches
50.702 mm below the old y = 0.885 m support and 22.799 mm below y = 0.84 m.
The actual quad and hamstring peak vertices still receive exactly zero glute
displacement. These are independent controls with a shared transition,
**not disjoint anatomical fields**; the overlap must be judged visually and
with later muscle/garment measurements, not hidden behind passing peak tests.

The [stronger comparison](../../design/authoring/2026-09-09-lower-muscles-v3/index.html)
places unchanged v2 maximum beside v3 target weights 0.75 and 1, giving
nominal 1.5× and 2× peak comparisons. Isolated profiles use fixed true-side
and rear three-quarter cameras; all other muscles are off. The full-body
size proxy changes quads/hamstrings/glutes together with calves fixed at 1.
It uses a 100 pt human on a 402 pt reference width, shown as 100 CSS pixels
at native size, with a fixed elevated rear orthographic view. This is a
documented size proxy, **not the approved live perspective camera or an app
capture**. Its neutral clay material deliberately does not claim production
skin, fitted clothing or clothed readability.

Completed checks on that held source:

- 20 new authoring tests, alongside the unchanged 20 v2 tests; 50 new
  comparison tests include all completed images and their receipts.
- The final fast source/tool suite passed **417 tests in 17.26 s**. This
  includes those authoring/render tests and the older fast suites; do not
  add overlapping counts. Slow unchanged body/locomotion checks retain the
  separately dated evidence in the motion report.
- Independent [geometry checks](../../design/authoring/2026-09-09-lower-muscles-v3/geometry-checks.json)
  passed **37 tests in 198.82 s**. All 28 complete-body configurations have
  zero raw intersections, flipped or degenerate faces, with unchanged
  thresholds. Minimum normal dot is +0.1440756; edge ratios are
  0.88888–3.33811. Four additional 0.75/0.75/0.75/1 interaction samples pass
  surface checks only; they do **not** claim intersection coverage.
- V8 carrier, skin, material/UV, legacy fields and rig are unchanged;
  preservation checks also compare raw nodes, skins and stored inverse-bind
  bytes. The v2 reference, body, clips and v3 hashes stayed fixed during QA.

The [render receipt](../../design/authoring/2026-09-09-lower-muscles-v3/views.json)
records the source and renderer hashes, actual Blender 5.2.1 LTS/Cycles
settings, all three 1600 × 2200 profile images and the 1206 × 630 map-size
image. That last image displays at exactly 402 × 210 CSS pixels in the
gallery; its 3× raster density must not be mistaken for a larger map hero.

**Visual review, not approval:** the larger quad/anterior and
hamstring/posterior silhouettes are evident in the comparisons. The glute's
lower contour is more continuous, but its high horizontal ridge, angular
rear planes and pinched inner junction remain conspicuous. Do not report
the shelf defect as fixed, or a readable unclothed ensemble as proof through
kit. The gallery was opened in Safari for Ollie's inspection.

No production body, garment, appearance identity, runtime weight or phone
build is replaced by this study. The matrices keep legacy growth/lean off
and bearing 1, so full mixed-growth, all registered poses, actual live
cameras and garment fit remain open. Neither stronger candidate has
received visual approval.

## Rounded v4 source checkpoint — AD-026

**Accepted by Ollie as the sculpt baseline under AD-027, 2026-09-09:**
“looks much better, lets save that and update the tech tree”. The
[approval record](../../design/authoring/2026-09-09-rounded-muscles-v4/approval.md)
pins the exact source, author and reviewed images. Carry this rounded,
prominent independent anatomy forward; this does not freeze the entire body
or complete production growth, clothing, materials, motion or phone integration.

The held fresh-Blender source is
`8b7c7c081cb6b5da27d0b1b64c6f9f365fcfd02327ea06117a1df6bf8618808a`.
Its [authoring receipt](../../design/authoring/2026-09-09-rounded-muscles-v4/study.json)
records exact geometry parity to the selected, explicitly temporary collars8
prototype and actual Blender key-block/readback proofs. The final generator
has no temporary-prototype file dependency. The source shape is now accepted
under AD-027 but is not installed in the app. Capture-time receipts remain
unchanged as historical records; this approval is recorded separately.

AD-026 changes the actual local source geometry, not just its shading. Matched
side/rear review rejected both an initial transverse refinement and a larger
XYZ refinement because they retained the pointed glute shelf. An explicit
rounded end-surface projection finally changed the silhouette. Its first
attachment treatment still produced sharp fan-like creases; smoothing across
both sides of those joins, rather than freezing zero-delta neighbours, made
the transition materially more continuous. Quads and hamstrings retain their
strong anterior/posterior bellies with softer knee attachments.

The selected recipe fits paired rounded glute surfaces, then uses shared
local surface smoothing for the base and grown endpoints. The old v2/v3
sources, scripts and receipts remain unchanged. The first rejected v4
Blender source and its capture-time author/renderer/QA snapshots are retained
under `design/authoring/2026-09-09-rounded-muscles-v4/rejected-early/`.
Intermediate array prototypes were explicitly labelled and cannot enter the
final gallery as fresh Blender sources.

Unlike v3, this revision may redistribute local tissue in X, Y and Z. The
edit domain is measured on the held v3 coordinates: 0.515 < Y < 1.115 m and
|X| < 0.23 m. Protected vertices, the rest skeleton, skeletal limb lengths,
crown/sole stature, topology, skin weights, UVs/material, five legacy delta
buffers and the calf delta remain fixed. Individual tissue-vertex Y identity
was an experiment constraint, not the fixed-stature requirement.

The actual base changes 2,524 vertices by at most 32.2603 mm, including up to
15.1480 mm of local Y redistribution. Base volume is 1.00734 times v3; stature
stays 1.8 m. The grown muscle measurements are:

| Muscle | Maximum added displacement | Peak relative to v3 | Added volume relative to v3 |
|---|---:|---:|---:|
| Quads | 82.0017 mm | 1.0000 | 1.01536 |
| Hamstrings | 63.0945 mm | 1.0000 | 1.01049 |
| Glutes | 77.7895 mm | 0.95960 | 1.23886 |
| Calves | 32.2362 mm | 1.0000 | 1.00000 |

These are displacement and added-volume comparisons, not circumference-band
measurements. The glute remains near twice the v2 peak while its rounded
envelope contains more added tissue than v3. The shared collars are not
disjoint supports: at the hamstring peak, the glute field contributes
0.082107 mm; at the glute peak, the hamstring field contributes 0.001073 mm.
Other fields are exactly zero at the quad and calf peaks. The receipt records
all overlaps and the sub-micrometre anterior glute tail; no independent
control is driven by another control's value.

Validation must distinguish these domains:

- Actual new geometry and growth are checked against the new source's own
  base, with unchanged absolute mesh, inversion, stretch and collision rules.
- Old-v3 to new-base edge/normal differences are asset-redesign diagnostics,
  not a runtime morph between two models. Section 3.4.7 constrains a channel
  sample against **its own rest mesh**, not a historical source's edge lengths.
  Report these differences without treating them as a hidden exemption.
- Legacy compatibility uses the unchanged importer, quantisation, masks,
  corrective derivation and original 27-sample gate. It does not validate
  independent production channels that the legacy importer still ignores.

The [final gallery](../../design/authoring/2026-09-09-rounded-muscles-v4/index.html)
and [render receipt](../../design/authoring/2026-09-09-rounded-muscles-v4/views.json)
use that held source: three 1600 × 3000 matched side/rear images, plus a
1206 × 630 full-body reference displayed at 402 × 210 CSS pixels, with the
human at 100 pt. It is the same neutral-clay, elevated orthographic size
proxy as v3, not an actual game camera or clothed capture. The gallery was
opened in Safari. At capture, source selection and passing checks did not
constitute Ollie's approval; the later AD-027 decision accepts this sculpt.
The faint medial fold, outer-upper-hip seam and small quad/knee transition
lines remain documented. The old angular glute shelf is visibly replaced by
a full rounded curve; this is not approval of the complete production body.

Completed verification on the held source:

- Fast source/tool/gallery suites: **493 passed in 10.40 s**, including the
  current author and final render/artifact checks. Historical source/tool
  tests are included; do not add earlier checkpoint counts to this total.
- Original imported-body measurement subset: **56 passed, 13 skipped,
  30 deselected in 20.81 s**. Skips are central loops with no mirrored side.
  The exclusions are the 27 grid samples run separately below, the old
  exact-five-source-key assertion (v4 deliberately has nine), and the old
  v8-only provenance and regeneration assertions. No measurement tolerance
  changed; the new source has its own nine-key and actual-export proof.
- Independent [geometry receipt](../../design/authoring/2026-09-09-rounded-muscles-v4/geometry-checks.json):
  **90 passed in 317.96 s**. All **28 raw artist** full-body configurations
  and **27 imported original legacy-grid** configurations have **zero raw
  intersecting triangle pairs**. Twenty further intermediate-growth cases
  have surface-only coverage, not additional collision coverage. Preservation,
  actual Blender coordinates, locality, normal derivation, contour measurement
  and the corrected diagnostic-domain helpers are covered separately.
- Old-to-new source edge ratios include four edges below 0.25, with a minimum
  of 0.232609. These are measured redesign differences, not runtime growth
  violations: the affected new edges are 1.36683 and 2.56033 mm and their
  mirrors, above the unchanged absolute minimum. Actual new-source growth
  comparisons retain the original limits.
- The additional absolute-edge diagnostic on imported legacy `mu = 1`
  still finds 28 sub-millimetre upper-torso triangles in nine samples. Their
  IDs and actual positions are exactly unchanged from imported v3. The
  original grid gate passes; this inherited diagnostic is not silently
  reclassified as an unconditional full-conformance pass.

Source, author, renderer, QA and historical-reference hashes were held for
their respective runs. The five legacy float32 displacement buffers are
preserved only after proving that they reconstruct every actual authored
Blender key coordinate exactly; all ten base/key coordinate hashes survive
the GLB readback. Previous production assets, schema registries and hashed
modules are unchanged. Production independent-channel migration, mixed
growth/definition, equipment, all-clip live presentation and phone/Watch
integration remain open; this source checkpoint does not freeze the body.
