# Traveller reference modelling checkpoint

The level-one traveller has a reference-led face, a slender neutral body, separate eyes, beard fibres and a gathered linen wrap. The same improved body now has ten independent muscle controls and twenty stages per skill. This is visible progress from the earlier mannequin; the remaining gap to the supplied references is still substantial in close-up geometry and skin quality.

[Comparison gallery](index.html) · [Editable source and rebuild](../../authoring/2026-10-04-traveller-reference-study/README.md) · [Working design contract](../../authoring/2026-10-04-traveller-reference-study/design-contract.json)

[Agentic Blender research and next workflow](../../../docs/art/2026-10-04-agentic-character-workflow-research.md) records the production and research methods being adopted for the next sculpting pass. No new agent framework or generator was installed during that research.

## What changed

The new body retains low starting muscle mass, a fixed 1.8 m height and relaxed hands. The arms sit closer to the torso, the waist is less pinched, and clavicle, chest, knee and calf landmarks are clearer. Actual facial coordinates now give the nose a broader bridge, separate the brow ridges, strengthen the upper lids, cheek planes, jaw corners and chin. The linen has a shorter irregular overlap, stronger gathered creases, two waistband folds and a wrapped cloth tie.

The growth shapes are on this new body itself. Ten separate controls support balanced training, upper/lower-body differences and mixed builds. Fixed head and hand geometry prevent a new identity or inflated fingers. A two-bone standing adjustment moves the arms and hands outward as bulk increases; their shape stays fixed. This addresses the actual hand/skirt contact found in the fully grown standing build. The fitted garment has its own driven stages, preserving the hanging folds rather than pulling them into individual legs. The level50 and level99 forms remain candidates; they have not been visually calibrated or approved as exact progression endpoints.

The body uses a CC0 MakeHuman diffuse on its original UV layout, with a mild regional balance for the pale torso and arms. The head still uses supplied reference colour on fixed mesh UVs and contains reference lighting. Material renders demonstrate a direction; clay renders are the evidence for actual shape. Much of the fine facial likeness still comes from colour, not sculpted wrinkles.

The 190, 150 and 64 pixel variants come from the same Blender body and growth states, using the existing sixteen-colour palette and actual material-classification renders. They are review previews. No runtime character assets were replaced.

## Working visual contract

R01 defines the healthy, slender starting body, R02 its profile, R04 face identity and R06 the undyed linen. R03 supplies rear colour without authorising its more developed baseline muscle mass. R09 guides developed anatomy, not an approved exact level99 endpoint. The bald adult has a short dark beard and bare feet; every skill begins at 1. One model supplies both 3D and pixel finishes.

This checkpoint is unarmed so the body can be judged. Future weapon work follows the user's plain-steel and believable-weight correction. The earlier blue weapon is not the target. The reference pack is pinned by hash; supplying it and requesting modelling does not mean the resulting model has been visually approved.

## Face and surface refinement (v3)

The orbital band and both complete eye helpers now sit 8.5 mm higher, reducing the oversized forehead without moving the crown or body. Lid arcs, the nasal wedge and posterior jaw planes have been refined. Submillimetre forehead, frown and nasolabial crease geometry is evaluated after subdivision and remains unchanged at balanced level99. These are subtle shape changes; the reference projection still supplies much of the apparent fine facial detail.

The beard now uses 28,000 curved ribbons rooted on the evaluated face, with density and colour tapering at the cheek and jaw. Source ear vertices are excluded from the beard mask, and broad fibre sheen is reduced. Both eyes have radial iris detail and separate convex corneal interfaces. Rear scalp colour uses a clean swatch with object-space variation to remove the stretched ear/silhouette projection; its detail is still smoother than the front of the head.

The historical v2-to-v3 face comparison remains in prior commits. The current `face-progress.png` compares the immediately previous and current checkpoints through the same front camera; v5 retains that facial geometry. `face-profile.png` compares R04 and actual colour/clay side views. The profile camera now frames the entire nose. Independent visual review found v3 an improvement in orbital proportions, eye depth, beard coverage and the rear-ear projection. It did not find the head reference-equivalent: the clay cheek/brow/lid planes remain soft, and beard colour/detail and scalp continuity need more work.

`surface-verification.json` checks actual evaluated displacement against the authoring field, verifies that non-head surfaces are untouched, and compares the same head at balanced levels1 and99. It also checks render/viewport subdivision agreement and modifier order. `source-verification.json` checks the saved beard mask excludes source ear vertices and that both corneal meshes exist. The 202 growth and 202 standing-pose checks still run independently of this surface detail.

## Anatomical growth refinement (v4)

The slender level-one body is unchanged. Developed shoulders now put less volume above the joint, and the chest grows into a shallower, broader form. Elbow and wrist tapers separate the muscle bellies without the sharp elbow pinch found in the first trial. Shallow abdominal and oblique forms share the existing chest/back support, preserving the ten-skill system.

Quadriceps growth carries more volume towards the knee, with the inner mass ending lower than the outer mass. The knee sides retain some width while the front kneecap stays quiet; calf growth tapers into a longer Achilles. A bounded allocation of inward growth prevents the separate thigh fields consuming the same space. The regression test reproduces the earlier thigh crossing before the correction and checks individual and combined leg growth afterwards.

`anatomy-comparison.json` compares the prior committed fields with v4. It verifies the unchanged baseline and increasing aggregate growth at every stage, and records the reduction in sampled thigh midline crossings. The saved Blender verification repeats the midline check on evaluated coordinates across all 202 tested states. This is a targeted check, not complete self-collision certification.

`growth-form-progress.png` compares the previous and current developed clay forms against R09. `growth-clay.png` exposes level50 and level99 from the actual saved model. Both remain candidate progression endpoints. The chest boundary and shoulder/upper-arm attachments still look schematic, and the abdominal detail is too soft to match the reference. These are the next sculpting targets; this checkpoint is not visual approval or production qualification.

## Best-effort checkpoint at midnight (v5)

This is the selected source at the requested stop on 5 October 2026, 00:00 Europe/London. It is an intermediate checkpoint, not reference-quality acceptance. The immediate v4-to-v5 body comparison is `body-progress.png`; the older handed-over mannequin remains visible in `comparison.png`.

The neutral frame has lower shoulders/chest and slightly fuller forearms, thighs and calves. Head, hands and feet are unchanged. A pinned static correction is applied equally to all trained states. Developed muscle expansion is smaller and locally smoother at the shoulders, reducing the shelves and abrupt upper-arm corners found in the earlier candidate. Attachments, abdominal planes and knee structure remain simplified.

Native UV body skin replaces the stretched body projections. A local torso/arm colour correction was selected after global saturation/hue pilots made the legs too orange or red. The regional version is warmer without that regression, but pale feet and uneven skin detail remain. The face retains its previous appearance and projected reference lighting. Two donor-face trials were rejected; no donor geometry was adopted.

There are 4,200 fine body-hair ribbons, rooted to the evaluated surface rather than a static standing position. They are subtle at full-body scale. The saved-source check verifies every root in three growth states and 256 nearest-surface samples per state, unchanged root data, body topology correspondence and a changed-subdivision guard. This does not certify every strand against clothing or animation.

`final-visual-review.json` records the independent art review and accepted/rejected tone pilots. Its verdict is mixed progress versus v4 and a remaining substantial gap to the supplied reference. `code-review.json` records the texture preflight, active shader-graph and hair-topology findings and their resolution.

## Remaining gap

| Area | Required next work |
|---|---|
| Head | Stronger eyelid, brow and cheek structure in clay; more coherent moustache/beard appearance and refinement of ear/nose transitions. |
| Body | More anatomical shoulder, rib, elbow and knee transitions; hand and foot refinement; calibrated mid/late growth silhouettes. |
| Skin | Consistent UV textures without photographed lighting, stretched thigh/waist detail or mismatched feet; match rear-scalp detail to the face. |
| Linen | Better worn fibres and edge breakup; full combined-build clearance and pose tests. Fixed hems and finite meshes alone do not prove collision freedom. |
| Movement | Fit and test an animation rig, face/eye attachments and moving cloth across extreme poses and growth stages. |
| Runtime | Game export, texture and mesh budgets, LODs and measured device performance. |

## Verification boundary

`source-verification.json` records a fresh Blender process reopening the delivered file, checking valid finite meshes, approximately 1.8 m stature, seven cameras, six skin UV layers, six linen meshes and four packed images, then rendering the saved camera.

`growth-verification.json` checks the actual saved body across 200 individual skill/stage states plus balanced99 and mixed training. It compares evaluated Blender coordinates to expected arrays, checks identity and stature, checks one active stage per trained skill, and verifies matching active garment drivers and fixed authored hem heights. Another 202 checks compare the actual standing armature against its expected transformation and check rigid hand shape. Six balanced, mixed and individual lower-body builds measure actual garment movement and reject sampled penetration deeper than 1 mm against the full subdivided body. Passing these samples is not complete collision certification across all poses and combinations.

The ten NumPy tests cover distinct finite stages, independent regions, mixed additivity, level-one identity, fixed hands, invalid skill rejection, thigh midline crossings and pinned neutral-sculpt identity/correspondence. The old and new sources remain separately recoverable. `render-hashes.json` pins the shown evidence. No verification result certifies artistic approval or production readiness.

## Decisions from this iteration

- The inherited procedural muscle shapes produced inflated/angular results on the new body. Fresh MPFB volume fields plus radial growth preserve the skeleton and give smoother tissue expansion.
- Nineteen incremental float32 stage keys accumulated a 2.006 micrometre error. One absolute active key per skill removes that source of drift without relaxing the verification tolerance.
- Direct Surface Deform binding, including a continuous cage trial, damaged the loose overlap. Native radial garment shapes now preserve its authored vertical drape. Mixed envelopes still need collision qualification.

- Actual geometry probes classified the remaining expanded-skirt contacts as fixed fingers/metacarpals. A driven standing arm pose now repositions the hands rigidly; widening the skirt further would have worsened those contacts. The pose and hand shape are checked independently of muscle deformation.
