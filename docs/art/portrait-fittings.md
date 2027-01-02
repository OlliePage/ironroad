# Fitting equipment to the traveller and Rook

This is the standing portrait step of [item intake](item-intake.md). Keep the
[approved views](visual-standard.md), [field guide](field-guide.md) and
[art review rubric](critique-rubric.md) open while you work.

## The person comes first

The old paths selected a different full painting for an empty bag, a partial
outfit and a recognised suit. Equipping boots could replace the head and wrists.
The old front sheets could also change a whole body at a median boundary.

[Blizzard's character art account](https://news.blizzard.com/en-gb/article/23665024/diablo-iv-quarterly-updatejune-2021)
describes fitting armour to different bodies and checking the materials at both
game and close-up distances. Ironroad applies those principles in painted 2D.
The original character and equipment art sets the style. A patchwork of inventory
icons cannot establish a convincing joint or a hand around a handle.

The production sources live under `design/style/portrait-poses`. Trace a garment on
the registered figure in each stance. Use the complete suit as a reference for where
light falls, where straps stop and what is hidden. Supply the lining, wrist, hem or
neckline that becomes visible when an adjacent piece comes off. Keep the full master,
the registration data and the exact references. Record the artist or generation tool,
source hashes, original prompt where applicable and export revision. Keep studies that
did not pass out of the runtime folder.

| Input | What it may change | What must stay |
| --- | --- | --- |
| Current lifting skill levels | Local shape and definition through all 20 stages | Identity, hand anchors, height and floor |
| Role | Face, hair and jaw shading | Anatomy, clothing fit and speed of growth |
| Two-handed weapon | Stance, hand contact, visible weapon and shield exclusion | Training, skin tone and starter wrap |
| An individual item | Its cloth or metal, its shadow, and the contact it covers | Other exposed body parts and distant items |
| Hide gear in Combat | Visible items and their masks | Build, identity, stance and framing |

The eight catalogue keys still label the test builds. They share the two skeletons.
The app applies the eleven growth values every time, including on the first item,
the fifth item and the removal of the last item. Eligibility remains a game rule.
Inspect all stress combinations, even where an item cannot currently be earned.

## Make and register the contact

1. Start from the item record and approved bag painting. Describe how the object
   is supported. Mark contact points in the 1024 × 1536 master, including every
   joint that changes angle. The bare reference, both silhouettes and the item
   separated from its neighbours all have to read at phone size.
2. Paint the complete contact before cutting it apart. Use `armour.cjs` for shared
   landmark registration, `tailoring.cjs` for leather and Abbey, `breastplates.cjs`
   and `surcoats.cjs` for torsos, `rook-head.cjs` for other head openings,
   `greaves.cjs` and `lower-tailoring.cjs` for legs, belts, soles and tucked hems.
   Check the two roles individually. Leave the real neckline in front of each face.
   If the body must be masked, draw its removal shape in the same coordinates.
   Never erase the opposite hand, an ankle or a different garment.
3. For a one-handed tool, measure the centre and angle through the grasp in
   `rig-config.json`. Register a matching palm and curl for bare skin and every
   supported glove in `handles.cjs`. Paint a new angle if the thumb cannot oppose
   the fingers. The draw order is palm, handle, curled fingers and thumb. A straight
   shaft must emerge on the same axis. For a curved haft, check its local tangent
   through the fist. A wrist wrap must not appear in an empty slot.
4. On the two-handed sitting, line up both hand centres. Restore the high forearm
   across the chest, paint sleeves behind the arm, and put the front fingers back
   over the bar. Check the two bare contacts and each occupied hand slot in
   `handwear.cjs` and the registered suit cuts. Check collars, pommels, plates,
   tassels and straps against the canvas edge. Verify that a two-handed weapon
   suppresses the shield and that removing the weapon restores it.
5. Fit shields around the off-hand boss or carrying strap. Place the outside face
   toward the viewer. Fit a scarf around the neck under a hood, a cape behind the
   arms with a fastening at the shoulders and a pendant between its collar points.
   Check the near and far hands for ring placement. An opaque glove covers the
   setting. The exposed arc must follow the bare finger in both poses.
6. Compare all eight builds at their actual display size, then enlarge the contacts.
   Correct the sources and repeat. Reject a raw unregistered item, a new build
   lookup that switches anatomy, a repeated bracelet on an empty hand, or a special
   whole-suit shortcut that conceals a broken part.

## Export and prove the result

Run from the project root with the locked wardrobe dependencies. An inventory
change also requires both registers and the [inventory gallery](inventory-review.md).
Update `widget.cjs` for the catalogue, then run `held-weapons.cjs`, `armour.cjs`
and `portrait.cjs` in that order under `tools/art/wardrobe`. The last step uses
the generated accessories and weapon registrations. Repeat each affected generator
with `--check`. Run `python3 tools/art/validate_art.py` and the item review tests.
The native source is `app/sources/iOS/EquippedPortrait.swift`. The watch and widget
bundle compiler follows the same manifest, omitting Rook only for the widget.

For a repeatable review, compile `tools/art/wardrobe/inspect/main.swift` with the
production compositor, `app/sources/Shared/PhysiqueRaster.swift` and IronroadCore.
Use the project's external scratch, cache and lease rules. Pass the PortraitGear
directory, an empty evidence directory and one mode per invocation. The JSON
manifest records the effective slots, pose, identity, levels and canvas of each PNG.

| Mode | What to inspect |
| --- | --- |
| `native` | Levels 1–99, including all 20 stages, plain linen, ring, barbell, partial finds and complete sets |
| `cases` | The original Abbey, boot, axe and barbell failures at 5, 40 and 99 |
| `controls` | Hold the levels and clothes still, change only the tool, then compare both hidden loadouts |
| `pieces` | Each piece at 1, 40 and 99, full themed outfits, individual hems and mixed boots |
| `fitting` | Both hands, each hand material at each angle, all tools and single-slot omissions |
| `edges` | Every slot, individual muscle changes, crossed requirements, mixed gear, hidden gear and shield blocking |
| `matrix` | 94 distinct neighbouring-grade outfits × 2 stances × 8 builds × 2 identities |

Use sibling output directories named for each mode. Run the adjacent `check.py` with
their parent and `--out` pointing to a new evidence JSON file. The original two
thresholds remain in force. A change over 1% of the head region on changing wraps
or boots fails, as does an absolute change above 10% of the silhouette area below
the head between stages. The controls additionally require exact hidden-body
equality, local ring changes, untouched lower-body pixels on tool changes and
monotonic growth. Look for individual defects even when the scores pass.

Inspect the phone, reduced Watch and widget drawings and the side-by-side web
output separately. Check the 90-to-91 boundary and asymmetric upper and lower
training, then zoom in on grips, trim and soles. For every rejection, keep the
filename, role, slot, exact levels, build revision, diagnosis, correction and new
render. Two independent reviewers must inspect the corrected artwork. Keep a
rejection open until its specific view passes. Release only the reviewed inputs.

## Running, cycling and rowing

Carry the same role, growth and worn item IDs into the existing motion system.
Standing cuts cannot follow a stride, the bend over the bars or the catch.
Use the [motion guide](wardrobe.md) and the movement table in [item intake](item-intake.md).
Each new visible piece needs registered views on the relevant moving segments,
including their far sides and occlusions. Preserve the colour, insignia and material
that make it recognisable. Keep the hands free for an oar or handlebars. A stowed
weapon or shield requires its own supported fastening and clearance study.

Review a complete loop at speed and frame by frame. Check the runner's arm crossing,
the bicycle's furthest pedal and knee, and the rower's catch, drive, finish and
recovery. Inspect seated, standing, rest and finish states on both builds and roles.
Record any unsupported slot or shared drawing explicitly against the motion coverage
register. A passing standing portrait never certifies a workout animation.
