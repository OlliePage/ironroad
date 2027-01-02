# Bringing a new item into Ironroad

Use this workflow for every new item and for changes to a silhouette, grip, slot or fit.
The person adding the item owns the artwork through release. A second reviewer checks the
rendered results independently. The author fixes defects and both review the changed
views again. The owner only needs to decide a genuine change in art direction or game rules.

## Open one record for the item

From the repository root, `python3 tools/art/item_review.py llama_wool_scarf` prints an
editable Markdown checklist. For a proposed ID, give its slot too, for example
`python3 tools/art/item_review.py winter_wrap --slot neck`. Use `--slot none` for an
ordinary inventory item. Keep the record with the PR and link the evidence. It reads
the catalogue and current exports. A file count never approves a drawing.

For a shared change such as a new Rook pose, use one record for the affected family.
List the affected IDs and contact types. Attach the matrices for representative loadouts
to that record. Do not invent a catalogue entry for an underlying body.

Give each view a decision. **Worn** means it is visible on the wearer. **Stowed** needs
a drawn attachment and a believable place to carry it. **Concealed** names the surface
hiding it, such as a closed gauntlet. **Absent by rule** names the game or presentation
rule, such as a two-handed weapon occupying the shield hand. **Missing** blocks that
item. A failed download, a missing layer or a fallback that silently drops the piece is
missing. Record the view and reason even when the player cannot see the item.

## From drawing to release

1. **Define it.** Give the item one permanent catalogue ID. Record the slot, handedness,
   requirements, acquisition route and what distinguishes it from its closest neighbour.
   Check the actual content rows and run `tools/content/content.py check` after editing.
   Keep an incomplete item out of player rewards and shops.
2. **Draw the object.** Follow the [field guide](field-guide.md#inventory-drawing-specification).
   Keep the master, credits, references, prompts or sketches, and approval. Compare its
   silhouette at 26 and 29 pt on Watch, 48 and 52 pt in the bag and log, and 240 pt in
   detail. Check badges on iPad. Follow the [inventory audit](inventory-review.md#repeat-the-audit)
   for both registers, the observation and the gallery. An ordinary item stops at the
   surfaces that actually use it, including its reward reveal.
3. **Draw it on the wearer.** Start with the hardest contact in the table below. Draw the
   visible body and the piece together. Supply a hand-fitted study for each of the eight
   builds in every applicable stance. Paint the parts that turn away, the lining and the
   overlap. Reuse a rigid centre only when the perspective and light match. Redraw every
   changed contact. Keep the art for each joint with its master. A scaled inventory icon
   or an automatically warped view cannot complete a fitting.
4. **Put it into every relevant renderer.** Check the [large widget](own-body-brief.md),
   the individual portrait pieces, [fitted suits](2027-01-01-armour-fittings.md), Rook,
   training, rest and finishes. Check the Watch layouts separately. List camp, map and
   fight presentation in the record and follow the [approved views](visual-standard.md).
   The Skills Combat panel and an encounter are different views. Record any view that
   does not yet support the slot. Supply that support before promising the item there.
5. **Inspect the result.** Capture the actual app with the same player, levels and loadout
   across views. Compare with approved sources at phone size, Watch size where relevant,
   and enlarged. Watch motion at normal speed before stepping through each frame. Keep
   the source revision, item ID, build, level sets, device, pose, frame and review evidence
   together. Each reviewer records defects, the correction and a verdict for that revision.
   A changed source invalidates the affected approvals. Follow the
   [art critique rubric](critique-rubric.md) and record the approved reference or selection.
6. **Verify delivery.** Run the checks below. Compare the installed assets to the approved
   build. Check first use, an offline relaunch after caching, a missing download and an
   account change. A temporary base figure must stay complete and belong to the right
   player. Confirm the correct outfit returns. Record the signed archive and TestFlight
   result. Simulator evidence and device evidence stay separate.

## Which parts need another drawing?

| Item | Make the fit visible | Try to break it |
|---|---|---|
| Shield | Draw the outside, edge, grip, straps and supporting forearm. Put the fingers and rim in the correct order. | Try bare hands, heavy gloves, a short weapon and a two-handed switch. Check the far edge against hip and cape. |
| Scarf | Paint the back loop, compressed collar and front folds with the jaw intact. Give the tails their own overlap as the arm passes. | Try a hood, a high collar, an open jerkin, the raised hand, the ride lean and the rowing catch. A scarf replaces another neck item. |
| Pendant | Hang the chain from two collar points and draw the drop resting on cloth or armour. | Check a broad chest, a low neck, a high gorget and the bend over the bars. Keep the chain out of the beard. |
| Ring | Paint the band around the finger. Hide the far arc and the parts under a glove. | Try a bare fist, fingerless grips and a closed glove. Keep the icon legible when the ring disappears at race scale. |
| Armour or weapon | Draw the mating surfaces as a pair. A weapon keeps its shape and the fingers pass over its handle. | Test both adjacent grades, bare neighbours, a mixed partial set and a legal distant grade. Include the opposite side of each joint. |

## What the 94 outfits cover

The 94 are five-piece suits from four neighbouring grades. They are a reference set
for testing. A new shield can share one rigid boss while its forearm fittings change.
A new chest piece can change the collar, sleeves, glove boundary, waist and leg overlap.
Check which contacts have actually changed. Test a new accessory against each distinct
contact it can meet. Render all affected suits when a shared surface changes. An item
outside the five grade slots does not need 94 independent copies of its centre.

Start with even levels 1, 20, 40, 60, 80 and 99, then upper and lower levels of 80/20
and 20/80. Stress one relevant muscle at a time, including the transition between painted
sizes. Keep the item available for visual checks even if a given character cannot earn
it yet. A high single lift can unlock gear before the whole physique catches up.

Check the individual garment route with the item alone and a partial kit. Check it
again on the fully fitted route with its valid neighbours. For a new core garment,
verify which route is selected. An unrecognised grade combination can switch the
entire portrait back to individual pieces. Review the other four pieces after the swap.
In Friends compare the small portrait, expanded avatar and equipment board. In Skills
toggle equipment without changing the pose. Check both identities at all eight builds
in each applicable grip. The 16 poses share garment, forearm and finger fits. Each pose
includes a separate painting of Rook. If a hood or helmet shows his face, check its own
lining against his jaw. A neutral headpiece may use the shared layer.

Start with Rook's empty kit at the same build. Try a lone ring, one-handed weapon,
two-handed weapon, complete suit and back to empty. Check his face, shoulders, waist,
wrists and fists at each change.
Include the original Abbey cowl, leather jerkin and handwraps when changing collars or shoulders.

## The same traveller in a race

The portrait change shipped two standing poses. Training uses its own side-view artwork.
Use the same equipped IDs, identity details and eleven muscle levels. Keep the existing
stride, stroke and pedal timing. Draw motion masters around those contacts. The race
simulation stays independent of the costume.

At the time of the change, 68 of 102 equippable items appear in the training register.
Those are 66 distinct fits and two named cuirass aliases. All 68 have entries in eleven
pose families. The 27 weapons, five shields and two rings have no training layers.
A new stowed shield or a visible ring needs actual support in the motion book and
renderer. The following is the art direction for new work. It does not add those layers.

| Motion | Check on every build | How equipment travels |
|---|---|---|
| Run and walk, 12 frames each | Check strike, passing, toe-off, arm crossing and the last-to-first seam. | Keep armour on. Let cloth trail the stride. A carried shield needs a drawn strap and clearance behind the swinging arm. |
| Cycling, 8 frames | Check top and bottom pedal positions, saddle, knee against torso and both hands on the bars. | Compress the collar and waist. Clear the wheels and chain. Keep both hands free for the bars. |
| Rowing, 12 frames | Check catch, drive, finish and recovery. Follow the near and far arms past knees, oars and gunwale. | Keep the torso recognisable through the lean. Draw loose ends clear of the oars. Let the boat hide only what sits behind its edge. |
| Pause, rest and finish | Check the on-foot pause, held pedals, held rowing stroke, both reactions and four rest views. | Carry the same kit through each change. Watch uses the tall seated rest view. Verify the switch between whole rest paintings and fitted layers. |

The default for new motion work is to keep wearable armour visible. Leave hand-held
kit off the athlete where it interferes with the sport. Prefer a fitted back strap or
a secured place in the boat when the object can be carried convincingly. Otherwise
record that it is set aside for this activity. Never change the equipment record or
its effects. Let tiny jewellery disappear naturally at distance. Keep it inspectable
in Equipment. A visible racing shield is a separate art and rendering task.

**First motion trial.** Take one existing mixed suit, a scarf, gauntlets and a shield
through the run, bicycle and boat with a single legal loadout. Use a second pass with
a pendant in place of the scarf. Compare Friends, race, pause and finish side by side.
Inspect all eight builds before extending the treatment. A contact that fails through
the cycle needs a new master. One bad frame gets a painted correction. Recheck the
frames on both sides and the loop seam.

## Production checks

- Refresh the [registers and gallery](inventory-review.md#repeat-the-audit). For portrait
  changes check the affected generators in `tools/art/wardrobe` with `--check` in order,
  `widget.cjs`, `held-weapons.cjs`, `portrait.cjs`, then `armour.cjs`. Use the focused
  portrait and widget tests. Verify the exports in the signed app.
- For [motion](wardrobe.md), plan the fit, paint the guides, build, review and correct.
  Extend the rig and layer order first if the cut or slot has no matching support.
  Import the approved review ID, verify a fresh build, regenerate coverage, rerun
  the registers and run `python3 tools/art/validate_art.py`. The review ID identifies
  the pixels. The two reviewers decide whether the result is ready.
- Follow [wardrobe delivery](wardrobe-delivery.md) for both the phone/iPad and Watch.
  Verify each hosted catalogue and its objects against the signed version. Bring the
  same loadout through a cold start and a cached session on each supported device.
