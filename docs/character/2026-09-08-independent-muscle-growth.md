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

## Completed source-only checkpoint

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
