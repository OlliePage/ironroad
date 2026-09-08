# UV-seam equivalence proof — isolated infrastructure

Roadmap: `ch-body-uv-seams`. The executable proof and adversarial tests live
outside the hashed `ironroad_character` package. They do not change the body
source, a binding contract, a validator, built assets or the app. Production
UV authoring and integration remain open.

## Result and reproduction

```sh
.venv-body-source/bin/python tools/character/scripts/source_uv_topology.py --self-test
.venv-body-source/bin/python -m pytest tools/character/tests_source/test_source_uv_topology.py -q
```

The reference is an outward closed tetrahedron with four vertices and four
triangles. Splitting the three vertices of one face creates seven render
vertices, preserving every triangle position and its order exactly. Three
physical vertices each have two render rows with distinct UVs; position,
normal, joint, weight, region and every morph row are identical at those
mates. The proof accepts that equivalence. Today's raw-index manifold check
still rejects it with an edge shared by one triangle.

The focused suite has **74 passing cases**, including a codec round trip,
all 27 existing morph-grid states followed by nontrivial existing linear-blend
skinning, and these adversarial cases:

- Cracks as small as 1 nm, including discrepancies hidden by build quantisation.
- Missing, non-integer, out-of-range, incomplete and falsely reassigned maps.
- Missing, repeated, reversed or reordered triangles; moved physical surfaces.
- Mismatched normals, joints, weights, regions and every required, optional,
  source-corner and artist morph target; missing and non-finite attributes.
- Coincident duplicate render shells; disconnected physical shells at zero,
  near and large separation; a pinched vertex whose raw edge counts pass.
- Invalid UV range/shape, redundant copies with identical UVs, inward winding,
  physical holes, unused physical vertices and quantisation degeneracy.
- Arbitrary shared shading normals, unweighted normals and normals calculated
  separately on each render chart.

These are a seam-equivalence proof on small fixtures. They are not full body,
growth-band, self-intersection, animation, atlas-quality or runtime gates.

Final focused run: **74 passed in 0.55 s**; the standalone command reports
the expected four physical/seven render vertices and rejects the 1 nm crack.
`git diff --check` passes. The shared-checkout art validation run was blocked
by parallel locomotion authoring: T-ART-02 reports the newly declared
`assets/character/sources/locomotion.source.glb` does not yet exist. That is
outside these three files and must be rerun when the parallel output exists.

## API and trust boundary

`split_uv_corners(physical, corner_texcoords) -> (render, render_to_physical)`
splits exact `(physical vertex ID, UV)` pairs in first-use order. UV input is
already in glTF orientation, shaped `(triangle_count, 3, 2)`. It copies all
other attributes and preserves each triangle and corner ordinal. It neither
averages UVs nor changes the original primitive.

`prove_uv_split(physical, render, render_to_physical)` checks against the
independent pre-split physical primitive and returns counts plus the existing
raw-index diagnostic. The map is an integer array with one row per render
vertex, covering every physical vertex. Mapped render faces must equal the
physical faces in their original order. Equality of positions and deformation
attributes is exact **before** quantisation; the proof has no weld tolerance.

The physical reference must originate from the authored topology. A reference
reconstructed by proximity from the render mesh is not evidence. The same
triangles and attributes can describe either deliberately cut charts or
coincident pieces; the original topology and explicit correspondence provide
that otherwise missing intent. The proof cannot authenticate a dishonest or
mutated reference supplied by its caller. Preserve its source provenance and
rerun the proof after export and any transformation of the data.

`area_weighted_render_normals(physical_positions, physical_indices, map)`
first applies the existing position quantiser, sums unnormalised physical
face cross products at each incident physical vertex, normalises once, and
copies that normal to every mapped render row. Call it with the physical
positions at each requested deformation state. The proof admits the explicit
§1.5 normal-component quantisation and the codec's unit-normal decode; its
2e-7 encoding tolerance is never a tolerance between mates or on positions.
It does not accept a general artist shading override.

## Existing interoperability gaps

The following were read and reproduced without editing them:

| Boundary | Current behaviour | Required integration |
|---|---|---|
| `blender/_rig.py:_texcoords` | Averages differing loop UVs and advises splitting vertices. | Read each triangle's actual UV loop; split by original vertex identity and encoded UV. Copy all attributes with one shared map. |
| `gltf.Primitive` and codec | One UV per render vertex; no typed physical ID. Primitive extras survive a single-primitive round trip. | Carry a versioned physical-ID field explicitly, validate its length/type and preserve/rebase it through every allowed merge. |
| `body._load_sculpted_source` | Accepts the seam-split fixture's skin and source keys. | Validate physical correspondence before accepting the source. |
| `body.sculpted_body` | Preserves render positions/indices/UVs, drops source primitive extras, recomputes normals using render indices. | Preserve physical IDs; mask/derive keys on physical data and expand once; recompute physical normals from quantised positions. |
| `validate` T-BDY-02 | Passes render indices directly to `geometry.is_closed_manifold`. | Validate the physical quotient and strict seam equivalence, retaining the strict raw-index path when no map exists. |
| Garment/preview/bake consumers | Several independently call `geometry.vertex_normals` on the raw mesh. | Route physical normals and physical adjacency to each consumer consistently. Preserve face/corner order for triangle bindings. |

The existing code paths involved include `garment.py`, `geometry.py`'s closest
point/normal path, `validate.py`, `cli.py` contact sheets and
`ironroad_bake/compose.py`. Audit vertex-counted coverage/support measurements
as well: counting a seam mate twice can bias a physical-surface quantity.
Intersection tests must use physical adjacency without widening §8.9 exemptions.
The runtime conversion/render path also needs explicit preservation and actual
texture/growth/normal evidence; this fixture does not supply it.

The codec test uses `extras.uv_topology_proof` only as an experimental carrier.
It is not a proposed production schema: today's same-material primitive merge
keeps the first primitive's extras rather than merging per-vertex metadata,
and the sculpted builder discards it. Treating that extras field as production
support would be incorrect.

## Proposed narrow contract clarification — not ratified here

§3.1 currently defines one closed manifold mesh, and T-BDY-02 operationally
means raw render indices. §3.4.1 requires normals from incident faces, while
§11.3 provides no separate physical topology. §13.21 requires UV preservation.
An implementation must not silently reinterpret these clauses to pass a split
source. A targeted §13 decision and associated §1.5/§3.1/§3.4.1/§11.3 wording
are needed before production integration. Suggested text for review:

> A body may duplicate a physical vertex solely to represent distinct
> `TEXCOORD_0` values. Every render vertex in such a body MUST carry an explicit
> physical-vertex ordinal. Physical ordinals refer to the author's pre-split
> topology; they MUST NOT be inferred by position or proximity. Every physical
> vertex is referenced, and replacing each render index by its physical ordinal
> MUST reproduce the authored physical triangle and corner order exactly.
>
> Vertices with one physical ordinal MUST have exactly equal POSITION, NORMAL,
> JOINTS_0, WEIGHTS_0, region and every morph-target delta. Only their UVs may
> differ. Validate equality before and after build quantisation. The physical
> mesh MUST retain the existing closed, manifold, one-component, outward and
> non-degenerate requirements; duplicate faces or disconnected coincident
> surfaces are not seams. Existing assets without physical ordinals retain
> identity correspondence and the current raw-index topology checks.
>
> Incident faces in §3.4.1 mean all incident physical faces, each counted once,
> using the quantised positions at that deformation state. Compute one
> area-weighted normal per physical vertex and copy it to every mapped render
> vertex. A UV seam does not create an independent shading normal. Physical
> measurements and adjacency MUST not depend on how many UV charts meet there.

A concrete production schema can add `Primitive.physical_vertex_ids: (N,)`
and glTF `_IR_PHYSICAL_VERTEX` as an unsigned scalar attribute, with contiguous
ordinals `[0, physical_vertex_count)`. Keep a versioned topology record with
the original physical vertex/triangle counts and an order-sensitive digest of
the physical face indices, tied to the source's existing provenance/manifest.
The exporter has the original Blender vertex indices and verifies against
them before encoding. The reader verifies the mapped face digest; the builder
preserves IDs and the reference through quantisation, morph derivation and
write/read validation. A general primitive merge must either rebase complete
ID domains deliberately or reject unsupported mixed metadata; copying only
the first primitive's IDs is invalid.

No schema, numerical gate, contract version or production asset changes in this
proof. Existing assets keep their raw-index interpretation. The next integration
step belongs after the targeted clarification: codec → exporter → sculpted
loader/normal consumers → validator/runtime, with one final rebuild after all
hashed-package edits. Production atlas authoring, deformation review and art
approval remain separate work.
