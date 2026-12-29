# Authoring a garment for Ironroad

A walkthrough for an artist making one piece of equipment against
`character-contract.md` v1.0.0, in Blender. Nothing here overrides the contract;
it is the contract in the order you will meet it. Where a step says "the build
checks", it means the check happens when you run the pipeline, with the test id
you will see in the output.

## What you are making

One **garment** is one spec and one folder:

```
design/assets/character/specs/garments/<id>.spec.json    what it is (you write this)
design/assets/character/garments/<id>/
    <id>.source.glb       the mesh (you export this)
```

The build makes the other two files in the folder (`<id>.glb`,
`<id>.manifest.json`) and you commit all four. `<id>` is lower-case letters,
digits and underscores, and it is the item's permanent name in the game.

What is still to be made is listed in `game/tests/Allowlists/traveller-model-gaps.txt`:
every item that can be worn or held and has no model, with what the 3D traveller
is drawn in meanwhile. The app finds a new model by the item's id, so a garment
that is finished takes its own line off that list and needs no other change.

You do **not** rig, weight-paint or sculpt shape keys. The build derives all of
that from the body. Your job is the mesh and the spec.

## 1. Set up the scene

1. New Blender file. Scene units: metric, unit scale 1.0. One Blender unit is one
   metre.
2. `File → Import → glTF 2.0` the base body:
   `design/assets/character/body/base_body.glb`. Import with default settings. It
   arrives in Blender's Z-up world facing −Y, which is exactly right: the
   exporter will turn it back into the contract's Y-up, +Z-forward space with no
   settings changed.
3. You will see the armature (26 joints plus `socket_*` empties), the body mesh
   at **channel zero** (scrawny; this is deliberate — every garment is fitted to
   this body and only this body), and the body's shape keys. **Leave every shape
   key at 0** while you model.
4. Optional but useful: with the body selected, drag `ir_mass_upper` to 1 to see
   how much room the garment will need to grow, then put it back to 0 before
   you export. The build will show you all the extremes in a contact sheet.

## 2. Model the garment

Model in place, around the body, in its A-pose. Rules the build checks:

- **Clear of the skin.** Over regions you will hide (`hides_body`, step 4) a
  vertex may touch the skin or sit up to 1 mm inside it; everywhere else keep at
  least **2 mm** of air (`T-GAR-03`). Shrinkwrap with a 3 mm offset is the easy
  way, then apply it — the export must be a plain mesh.
- **Close to the skin if it is cloth.** Anything named `soft_` must be within
  6 cm of the body everywhere (`T-GAR-05`). A cape is `hang_`; a skirt or tabard
  is `soft_` and must stay within 6 cm of the legs.
- **Materials.** At most four, plain glTF metallic-roughness, textures embedded
  PNG no larger than 1024 × 1024. The built file must come in under 4 MB
  (`T-GAR-14`). A material with a texture needs UVs on every piece that uses
  it; the build carries `TEXCOORD_0` through and `T-GAR-14` fails a textured
  piece without them.
- **Triangle budget** for the whole garment: head 2 500, cape 3 000, body 6 000,
  legs 4 000, hands 1 500, feet 1 500 (`T-GAR-04`). Quads are fine; the export
  triangulates.
- **Stay in the slot's envelope** (contract §2.8). A body-slot garment lives in
  x ±0.75, y 0.70–1.62, z ±0.35 metres, and so on. If you are near the edge at
  channel zero you will be outside it at full mass.
- Keep hems and cuffs about 5 mm off the skin so the neighbouring slot's item
  reads through cleanly. This is the one rule the build does not check.

Name the mesh **objects** (not the mesh data) by how each piece deforms:

| name it | when it |
|---|---|
| `soft_<name>` | stretches with the body: cloth, leather, padding, a hood |
| `rigid_<name>` | is one solid shell that gets bigger but never bends: a breastplate, a pauldron, a helmet bowl, a greave |
| `hang_<name>` | touches the body at the top and hangs free below: a cape (cape slot only) |

Add `_L` / `_R` for sided pieces: `rigid_pauldron_L`. Blender's symmetrize
understands the suffix. Names must be lower-case with underscores; anything
else fails `T-GAR-02`. Empties and helper objects without a mesh are ignored;
any mesh object not named this way is an error.

A **brigandine** is one `soft_body` object and several `rigid_plate_01`,
`rigid_plate_02`, … objects sitting on it. A **cuirass** is a `soft_gambeson`
(the padding under the plates is what covers the skin) with `rigid_breastplate`
and `rigid_backplate` over it and `soft_strap_L` / `soft_strap_R`. A **tunic** is one
`soft_tunic`. A **hooded cape** is `hang_cape` plus `soft_hood`.

Rigid pieces need to touch the body somewhere: at least 8 vertices within 6 cm.
That contact is how the build works out what the piece should do when the body
grows (`T-GAR-06` warns if there are fewer). A helmet bowl that floats 8 cm
above the head has nothing to follow.

Two habits for torso plates. Hang a plate from the joint at the *bottom* of
what it covers (`spine_02` for a breastplate, set with `pieces` in the spec):
the plate pivots about its anchor when the character slumps, and a plate hung
from a joint above its own centre swings its lower edge into the belly. And
stop a front plate below the collarbone (about 1.40 m up at rest): the
shoulders roll forward when the character slumps and carry the upper chest
into anything rigid above that line. The demonstration cuirass does both.

## 3. Export

`File → Export → glTF 2.0`, format **glTF Binary (.glb)**, to
`design/assets/character/garments/<id>/<id>.source.glb`. Settings:

- Include: **Selected Objects** with only your garment objects selected. The
  body and the armature must not be in the file; the build rejects them
  (`T-GAR-01`). The piece name the build reads is the **Object** name, not the
  mesh datablock name.
- Transform: **+Y Up** (the default). Do not change it.
- Mesh: Apply Modifiers on. UVs and normals on. Vertex Colors optional.
- Animation: off. Skinning: off. Shape Keys: off.

The build applies any object transforms it finds, so you need not apply them
first, but the result must be the garment in place around the body.

## 4. Write the spec

`design/assets/character/garments/<id>/<id>.spec.json`:

```json
{
  "contract": "1.0.0",
  "kind": "garment",
  "id": "brigandine_leather",
  "slot": "body",
  "source": "design/assets/character/garments/brigandine_leather/brigandine_leather.source.glb",
  "body": "design/assets/character/body/base_body.glb",
  "coverage": {"torso_upper": "full", "torso_lower": "full",
               "upper_arm_L": "partial", "upper_arm_R": "partial"},
  "hides_body": ["torso_upper", "torso_lower"],
  "occludes": [],
  "outputs": {"glb": "design/assets/character/garments/brigandine_leather/brigandine_leather.glb",
              "manifest": "design/assets/character/garments/brigandine_leather/brigandine_leather.manifest.json",
              "previews": "design/assets/character/previews/brigandine_leather"}
}
```

- `slot`: one of `head cape body legs hands feet` for garments.
- `coverage`: which body regions the garment covers and how much. Regions are
  `head neck torso_upper torso_lower pelvis upper_arm_L upper_arm_R forearm_L
  forearm_R hand_L hand_R thigh_L thigh_R shin_L shin_R foot_L foot_R`. Grades
  are `none` (leave it out), `partial`, `full`. The build measures the real
  coverage and fails `T-GAR-09` if your declaration disagrees, so say what the
  mesh does, not what you meant.
- `hides_body`: regions of the skin that are not drawn while this is worn. Only
  regions you called `full` may be listed, and every `full` region should be
  here unless the garment clears the skin by 2 mm at every body extreme
  (`T-GAR-10`). When in doubt, hide. The build hides only the skin your mesh
  actually covers, so a neckline never opens a hole.
- `occludes`: `["halo"]`, only for a cape-slot hood. A head-slot item hides the
  halo whether or not it says so; that is the design.
- `pieces` (optional): only if a rigid piece should scale about a different
  joint or with a different policy than the build chose, or if a piece binds to
  the wrong part of the body (a sleeve grabbing the ribs at the armpit: give it
  `"bind_regions": ["upper_arm_L"]`). See the contract's Appendix C.

Props (weapon, shield, neck, ammunition, ring) are simpler: author the mesh in
the socket's frame with the socket at the origin — a weapon with its grip at the
origin and its tip along +Y, standing upright — and write a spec with `"kind":
"prop"` and the slot. Props never deform and may pass through the hand.

## 5. Build and look

From the repository root, with the toolchain installed
(`tools/character/README.md`):

```
.venv/bin/python -m ironroad_character build design/assets/character/specs/garments/<id>.spec.json
```

The build:

1. binds every vertex to the body, derives the shape keys and the skin,
2. fits each rigid piece,
3. measures coverage and transmission,
4. writes `<id>.glb`, the manifest, and a contact sheet under
   `design/assets/character/previews/<id>/` showing the garment at channel zero, at
   full upper mass, full lower mass, full lean, and all three together, from
   behind, the side and the front,
5. runs every test that applies and prints each as
   `T-GAR-12  ok  measured=0.71  threshold=>=0.35  transmission at chest`.

Look at the contact sheet before anything else. The numbers say it conforms;
the sheet says whether it is any good.

If a test fails, the line tells you the measured value and the threshold.
The usual ones:

| failure | what it means | what to do |
|---|---|---|
| T-GAR-03 | a vertex is inside the skin, or closer than 2 mm where the skin stays visible | push it out; shrinkwrap with a 3 mm offset |
| T-GAR-05 | a `soft_` vertex is more than 6 cm from the skin | bring it in, or (capes) make it `hang_` |
| T-GAR-06 | a rigid piece has too little contact, or is too thin along an axis to fit | it still builds; the held axis is reported — give it more contact if the fit looks wrong |
| T-GAR-07 | a rigid piece wanted to scale outside 0.8–1.9 | the contact set is picking up the wrong skin; restrict `bind_regions` or add contact |
| T-GAR-09 | your `coverage` does not match the mesh | change the declaration to what it measured |
| T-GAR-10 | skin pokes through at a body extreme, or `hides_body` names a region not declared `full` | add the region to `hides_body`, or declare it `full` |
| T-GAR-12 | the garment hides too much of the growth | give a rigid piece more contact, or use `scale_xz` (the default) rather than `translate` |
| T-ENV-01 | outside the slot envelope at an extreme | trim the garment |
| T-ANM-07 | the garment cuts into the body in some pose at some extreme | the report names the clip, frame and regions; add the region to `hides_body` or give the piece clearance there |

## 6. Commit

Commit the four files in the garment folder and the preview folder together.
The manifest pins the hashes of your source, your spec, the body and the build
code; the test suite recomputes them, so a source edited without a rebuild fails
CI. That is what stops a garment drifting from the body it was fitted to.

## Body

A production body follows §3 and §11.3, not this guide's garment rules --
the loader is `tools/character/ironroad_character/body.py`'s
`sculpted_body`. This section is the short version.

Model at channel zero (the scrawny base figure, §1.2), rig to the 26 joints
at exactly their registry positions (§2.5 -- Import the base body as in step
1 above to get them right, and do not move them), and sculpt five shape
keys, named exactly:

| key | what it is |
|---|---|
| `ir_mass_upper` | the body at full upper mass (`mu = 1`) |
| `ir_mass_lower` | the body at full lower mass (`ml = 1`) |
| `ir_lean` | the body at full lean/definition (`le = 1`) |
| `src_corner_upper_lean` | the body at full upper mass **and** full lean together |
| `src_corner_lower_lean` | the body at full lower mass **and** full lean together |

The last two are the **whole body**, sculpted as one shape at that corner --
not a delta, and not `ir_mass_upper` plus `ir_lean` added by hand. The build
subtracts the linear sum for you and keeps only the genuinely non-linear
part (the corrective, §3.4.6); sculpt what the body actually looks like
there and let it do the subtraction.

Regions are **not** Blender vertex groups (rejected, §13.10: glTF exporters
drop them on export, so nothing would survive). Leave the source without a
region attribute and the build derives regions itself, from each vertex's
single highest-weighted joint (§2.7) -- which is exactly why accurate skin
weights matter here in a way they do not for a garment.

Two 5 mm gates (§3.4.4, §3.4.6): a shape key that changes the body outside
its declared support, or a corner that disagrees with the linear sum outside
the corrective's support, fails the build naming the key and the
millimetres. There is no despiking or repair on this path -- if it fails,
the sculpt itself has to change. An overreach of at most 5 mm is not an
error: it is zeroed silently and recorded in the built primitive's
`key_largest_masked_magnitude_m` extras for the record.

Export exactly as step 3 above (glTF Binary, +Y Up, apply modifiers, UVs and
normals on), except: include the armature and every shape key (Skinning and
Shape Keys **on**, the opposite of a garment export), and select the body
mesh plus its armature, nothing else.

## What you never do

- Sculpt shape keys on a garment, or rig it. The build does it and yours would be
  ignored.
- Fit to a body that is not channel zero.
- Rename a piece after it has shipped; add a new one instead.
- Edit `base_body.glb`. It is the decide-once asset; every garment ever made is
  fitted to it.
