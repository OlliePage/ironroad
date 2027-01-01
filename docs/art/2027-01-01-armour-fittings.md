# Fitted armour in Friends and Combat

The equipped portraits in Friends and the Combat panel in Skills use two standing poses.
A traveller holding a two-handed weapon raises both arms. The other pose works empty-handed,
with a one-handed weapon or with a shield. Hiding gear keeps the stance and framing.

## What qualifies

Read the head, body, legs, hands and feet in `OutfitLadder.slots` order. The four digits used
for grades are 1 for Leather, 2 for Ironbound, 3 for Plate and 4 for Blackiron. For example,
`12121` wears the leather hood with an Ironbound harness and gauntlets. Each neighbouring pair
offers two choices in five slots. The three groups of 32 share the complete Ironbound
and Plate suits, leaving 94 different outfits. This is an art selection rule. It changes
neither ownership nor the skill needed to equip a piece.

A single high lift and a balanced build can qualify for the same item. The renderer fits
each outfit to the eleven lifting skills, keeping hands on the shaft and boots on the ground.
The six even builds and two uneven builds below are review samples. Players still grow in
twenty stages per muscle.

The Abbey cowl, leather jerkin and Abbey handwraps with bare legs and feet have two extra
paintings. This was the reported case where the hood cut across the face. Other incomplete
kits and combinations spanning distant grades continue to use the individual garments.
Watch, widget and moving fight figures have their own art.

## Changing a fitting

Start with the complete figures under `design/style/portrait-poses/armour`. Keep the
painting, generation prompt, reference hashes and landmarks together. Fit each stance
separately. The face and collar belong to a single painting. The forearm and glove must
meet on the correct side of the sleeve. Trace the hand over the handle and check the
cuff, knuckles and heel of the palm at full resolution.

Install the locked dependencies in `tools/art/wardrobe`. Run these from the repository root.

```sh
node tools/art/wardrobe/armour.cjs
node tools/art/wardrobe/armour.cjs --check
python3 tools/art/validate_art.py
```

The generator registers the paintings to the joints, follows the cut of the waist and boots,
and shares matching sections. The app reads 190 entries from `design/assets/PortraitGear/armour`
and draws the weapon between the grip and the foreground fingers. Only the exports ship.
The portrait tests cover the live item identifiers, stance selection, fit and gear switch.

## Visual checks for this change

- Rendered all 94 outfits in both poses through the app compositor at lifting levels
  1, 20, 40, 60, 80 and 99 and with upper and lower levels of 80/20 and 20/80.
  The 1,504 player images and 188 Rook images were distinct. Inspected both pose sheets,
  individual full-size contacts and extra cases for the weapons, accessories and Abbey outfit.
- Independent reviews found a visible join in the harness, a loose buckler, crossed
  glove edges and cut sleeves. Rechecked the corrected artwork at phone size and enlarged.
- Ran the Friends and guide journey on an iPhone 17 Pro simulator with local sample data.
  Inspected ten captures including Rook, the reported cowl, the equipment board and
  Combat with gear shown and hidden. Checked eight refined hand outlines on new
  compositor renders of all 94 standing outfits. Checked the hand and the dimmed Skills grid
  again on the simulator after the final changes.
