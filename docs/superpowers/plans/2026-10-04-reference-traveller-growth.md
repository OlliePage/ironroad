# Reference Traveller Growth Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans for the main integration. Independent export and visual review slices are delegated explicitly.

**Goal:** Bring the actual Blender traveller close to the supplied body and face references while preserving ten independent, twenty-stage muscle controls on that same mesh.

**Architecture:** Retain the new MakeHuman vertex correspondence and export its exact skinning Jacobian. Push the established anatomical rest-space deltas through the new pose and anatomy mapping, then build driven shape keys on the improved body. Fit matching garment shapes to the same controls. Geometry and colour are reviewed separately; visual proximity is not inferred from passing deformation tests.

**Tech Stack:** Existing Blender 5.2, MPFB, NumPy, Pillow, stdlib unittest; external SSD only, no installs.

**Spec:** User's active goal and `design/authoring/2026-10-04-traveller-reference-study/design-contract.json`.

## Global Constraints

- All ten skills remain independent, with twenty stages over levels 1 to 99.
- Fixed approximately 1.8 m adult identity; head, ears, eyes and beard roots do not grow.
- Level one remains healthy and slender. R01/R02/R04 govern shape; R09 guides developed anatomy, without replacing the starting body.
- The same source produces the 3D and pixel views. Real Blender geometry, packed assets and reproducible source are required.
- Keep the earlier source recoverable. Use the existing isolated worktree and SSD profile; never overwrite the user's supplied references.
- Completion requires both visible proximity and functioning growth. A static attractive render is insufficient.

## Review Focus

- Mixed training must combine correctly without resetting unrelated skills: additive-state test and actual Blender driver evaluation.
- High growth must not change face identity or stature: exact identity vertex checks and visible head/feet bounds.
- Clothing must follow growing hips instead of clipping or floating: fitted garment keys and extreme/mixed render inspection.
- UVs must stay attached during growth without duplicate anatomy: identical stored UVs plus colour/clay turnaround inspection.
- The old growth field may be too stylised for the new baseline: inspect mid and high clay states against R09 and refine the actual fields if necessary.

## Task 1 Preserve the pose mapping

- [x] Extend `reference_base.py` with `rest_coords`, `skin_weights`, `bone_names`, `pose_linear`, normalization scale and offset. `pose_linear[v] = scale * sum(weights[v,b] * deform[b,:3,:3])`.
- [x] Validate normalized weights and compare a synthetic displacement transformed analytically against Blender's armature evaluation. Require finite data and unchanged exported posed coordinates.
- [x] Export to this run's external scratch; compare old and new `coords` before replacing the checked-in base. Retain old source in the preceding commit/library.

## Task 2 Put growth on the improved body

Files: create `reference_geometry.py`, `reference_growth.py`, and `tests/test_reference_growth.py`; integrate `reference_study.py`.

- [x] First run a failing test requiring growth on the new reference model, independently of the older proof.
- [x] Extract baseline shaping into `refine(coords, data) -> ndarray` and expose `ReferenceTraveller(path)`, `.base`, `.skills`, `.stage_levels`, `.delta(skill, stage)`, `.coordinates(levels)`.
- [x] Transform fresh anatomical volume deltas using the new per-vertex pose mapping, with the differential of the refinement mapping. Zero displacements outside the originating membership region and throughout the fixed identity zone.
- [x] Test all 200 skill/stage states for finite, distinct geometry; test regional isolation, identity invariance, mixed additivity, level endpoints and invalid skills.
- [x] Create one Basis and 190 absolute stage shape keys, driven by ten custom properties. Reopen the source and compare evaluated Blender coordinates with independent expected arrays for each state and mixed builds.

## Task 3 Refine shape and fit the garment

- [x] Apply the anatomy review's changes to baseline shaping: separated brow ridges, nose/alar form, narrower shoulder stance, clavicle/pectoral landmarks, fuller lower abdomen and clearer knee/calf landmarks.
- [x] Render front/profile and face clay views against R01/R02/R04 before accepting each change. Keep trial values distinct from measured reference proportions.
- [x] Generate linen at representative per-skill stages with stable mesh topology; attach matching driven keys. Inspect balanced and mixed upper/lower-body growth for clearance, collapse and unnatural stretching.
- [x] Render level 1, intermediate, 99 and asymmetric training from the same saved model. Reduce their actual front renders to the existing pixel palette.

## Task 4 Verify and preserve the real result

- [x] Run unittest, fresh-process Blender growth checks, art validator and whitespace checks. Visual review must include clay, colour, profile, rear and growth extremes.
- [x] Store the working Blender source and hashes on the SSD, update comparison images and the remaining-gap record. The active goal stays active unless visual proximity and growth are both proven.
- [x] Commit and push the existing draft PR, with roadmap evidence updated through repository tools. Report actual achieved behaviour and outstanding work without redefining the goal.

## Iteration decisions and evidence

- Export validation passed: the old neutral fields stayed byte-identical; actual Blender pose finite differences differed by at most 0.100 micrometres.
- Ruling: replace inherited inflated muscle domes with fresh MPFB radial tissue fields, retaining exact skill membership. The visual cost is that late-stage anatomy needs fresh calibration.
- Ruling: use one absolute stage key per skill. A diagnostic reproduced accumulated 19-key float32 error at 2.006 micrometres; changing the representation avoids loosening the test.
- Ruling: preserve hand shape, with a wrist taper. The independent reviewer caught hand inflation from the old forearm region.
- Ruling: direct body/cage Surface Deform distorted the loose cloth. Use native per-skill garment keys derived from a continuous radial envelope, with authored Z fixed. Combined-build clearance remains a separate gate.
- Six NumPy tests pass. Full rebuilt-source verification and final visual review are recorded in the review receipts; do not infer overall visual completion from tests.

- Ruling: keep hand size fixed while allowing rigid arm/hand repositioning. Actual Blender probes showed all remaining skirt contacts were finger/metacarpal faces, not the thigh. A two-bone standing-clearance rig replaces the overly strict fixed-hand-position assumption; 202 posed-coordinate checks and sampled full-body clearance pass on growth10. This is not a full animation rig.

## Continuing face and surface refinement

The preceding goal turn made progress: v2 was rebuilt, reopened, verified and preserved in commit a131955f and draft PR303. Visual proximity remains incomplete, so the same goal continues.

- [x] Inspect current colour, clay and turnaround against R04. Identify tall forehead, soft orbital forms, flat beard and absent cornea as specific gaps.
- [x] Preserve topology and growth; raise orbital band and helper eyes together 8.5 mm, refine lid arcs, nasal wedge and jaw planes.
- [x] Add head-limited submillimetre crease geometry after subdivision, with a fresh-process check of actual displacement and growth invariance.
- [x] Root curved beard ribbons on the evaluated face and add radial iris materials and convex corneal interfaces. Keep supplied references unchanged.
- [x] Inspect front, profile and three-quarter colour/clay renders; revise visible regressions before accepting the candidate.
- [x] Rebuild both finishes and growth samples; rerun affected source, growth, surface and art gates. Preserve v3 with byte verification and update the draft PR.

Storage preflight: approved SSD UUID verified writable, external free approximately 504 GiB, internal approximately35 GiB. This iteration estimates less than1 GiB external peak growth; profile and temporary paths remain explicit and external. No install. The existing shared Git store is retained under the previously recorded migration hold.

V3 evidence: fresh source, 202 growth states, 202 standing-pose states, six garment clearance samples and actual facial displacement passed. Independent review confirms forward visual progress but leaves reference proximity open. The ear projection, rear scalp stretching and hair roots on ears found during review were corrected before preserving this source. Final source and checks are pinned in the authoring/review receipts.

## Anatomical growth checkpoint and researched workflow

- [x] Preserve the exact level-one baseline while refining shoulder caps, chest depth, elbow/wrist transitions, quadriceps, knee sides and Achilles taper.
- [x] Reproduce and fix inward thigh crossings with a bounded allocation shared by quads and hamstrings. Seven NumPy tests pass, and the saved Blender checks cover 202 growth and 202 standing states.
- [x] Review multiple clay candidates; soften the overly pinched elbow trial and widen knee sides before selecting v4. Preserve the v4 source with hash verification and a before/reference/after clay comparison.
- [x] Research agentic editing and established character workflows from primary sources, with independent technical review. Record findings in `docs/art/2026-10-04-agentic-character-workflow-research.md`.
- [x] Evaluate a production anatomical donor against the current clay model; retain topology, identity and the growth bank unless a replacement is explicitly justified by comparison evidence.
- [x] Apply bounded local sculpt corrections with fixed-camera candidate review, beginning with shoulder/upper-arm and chest attachments.
- [ ] Build fine detail on a separate sculpt and bake it onto stable UVs, replacing the temporary skin projections' photographed lighting.

V4 remains an intermediate checkpoint. Passing shape and growth checks does not establish reference proximity, animation readiness or production acceptance. R09 remains anatomical guidance rather than an approved exact level 99 endpoint. The external source and all prior versions remain recoverable.

## Final time-bounded refinement on 4 October

Ollie requested a hard stop at midnight Europe/London, preserving the best effort with a retro, handover, session documents and draft PR. This changes the stopping condition to a documented checkpoint; it does not waive the original visual or growth criteria.

- [x] Evaluate the Blender Studio realistic-human base and reject both face-transfer strengths after fixed-camera comparison.
- [x] Improve neutral shoulder/chest height and limb proportions using a pinned static vertex correction; protect head, hands and feet.
- [x] Replace body photo projection with the existing MakeHuman CC0 native-UV diffuse, retaining the face. Preserve asset/licence/provenance in the repository.
- [x] Calibrate excessive developed mass and smooth shoulder transitions after independent clay review.
- [x] Add fine body hair rooted to the live evaluated mesh and a saved-source verifier for balanced/mixed growth.
- [x] Rebuild, independently review and preserve v5; record verification and remaining visual gap in the review receipts.
- [ ] Push the checkpoint and all session documentation to draft PR303. No merge, runtime integration or automatic continuation.
