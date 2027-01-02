# Traveller screen review, 2 January 2027

## What exposed the sleeve fault

Equipping a single ring changed the illustration used for Rook. The old path joined a
shirt front to filled shoulders and a separately cropped belt. The [replacement paintings](2027-01-02-rook-fittings.md)
were already in version 78.3. The wrist guard sample most closely matches the reported
closed fists. The photograph alone does not identify the equipment or installed version.

Use the Debug launch route `--ironroad-open=friends/rival/portrait/wrist` with
`--ironroad-ui-smoke`. Repeat with `first-find`, `barbell` and `empty` in place of
`wrist`. Confirm the expanded card is Rook's. The rival arrives after the first list.
A picture of the first human in the list cannot pass this check.

Compare both shoulders, the skin at the inner arm, cuff depth, fabric gathering at
the buckle and the hand on the shaft against the [standing master](../../design/style/portrait-poses/rook/one.png)
and [raised master](../../design/style/portrait-poses/rook/two.png). Two reviewers
checked expanded iPhone captures at 402 points and at native pixels. The cuffs roll
over both elbows, fabric closes the sides and the shirt gathers above the belt.
The iPad portrait column shows more space around the raised weapon.

## How a new item reaches these views

Follow [item intake](item-intake.md). Keep the artwork in the existing portrait indexes.
The Watch and Skills widget build smaller copies from those indexes. Both use the
phone's stance selector, garment placement and finger order. They omit Rook's private
profile art. An icon near a hand or foot fails review. Check the clean Watch archive
with the release tool because incremental builds can keep obsolete files.

For a new item, test it alone, with its neighbouring pieces, and on both balanced and
asymmetric builds. The widget tests load the actual extension and exercise 102 items
across eight builds. The biceps check exercises both hands on the angled bar at levels
1, 6 and 99. An initial check found changed pixels near the upper hand. The partial
outfit now keeps the same protected grip area as a full suit.

The [94 standing outfits](2027-01-01-armour-fittings.md) and the [training wardrobe](wardrobe.md)
have different coverage. Keep the separate pose drawings for the pedal, oar and stride.
The first-read and account-change frames use the untrained figure in linen until the
player's data arrives. Do not infer full-kit motion coverage from these samples.

## What the review covered

The review began with 76 phone, 37 iPad and 37 Watch captures. It included onboarding,
Skills, the guide, Friends, equipment, challenges, workout and recovery states, results,
settings and the log. The repeat passes covered changed surfaces, including a long
workout name at six widths, an exact tie on the race strip, restored Watch icons,
the resource row and stale widget content. Three short playing simulator clips
covered running, cycling and rowing. We inspected the movement at multiple frames.
These were practice accounts on an iPhone 17 Pro, an 11-inch iPad Pro and a 46 mm
Watch simulator. Hardware, signed performance and a particular player's history
are separate checks.

Independent reviewers used the [UI shell criteria](critique-rubric.md) in order.
They knew the sequence of changes. The scores apply to the inspected interface
frames only. The terrain join has a separate check below.

| Surface | Style | Palette | Detail | Light | Edges | Identity | Legibility | Mean |
|---|---|---|---|---|---|---|---|---|
| iPhone | 8 | 9 | 8 | 8 | 9 | 8 | 7 | 8.14 |
| iPad | 9 | 9 | 8 | 8 | 8 | 9 | 8 | 8.43 |
| Watch | 9 | 9 | 8 | 8 | 9 | 9 | 8 | 8.57 |
| Skills widget | 8 | 9 | 8 | 8 | 9 | 8 | 9 | 8.43 |

- On phone, bronze rails and gold headings hold up at normal size. Secondary
  captions remain small. The race labels now clear the riders' heads.
- On iPad, the kit tiles retain straps and numerals. The split panels have a common
  edge and Combat agrees with its guide. The narrow Numbers screen deliberately
  draws the heart zones behind outlined figures. All five times remain below.
- On Watch, the resource row clears the skills, the seated figure retains detail,
  and each skill remains distinct when the player reaches a marker.
- On the widget, five rows clear the update time. The large panel shows both hands
  on the weapon. The outdated state withholds an unavailable appearance.

## Separate checks

The iPad cycling finish showed two vertical lines through the hills and road.
Rounding the outer view did not remove them. The scenery now covers neighbouring
tile edges by a physical pixel, preserving the distance between tile origins.
An isolated iPad Canvas study showed continuous tiles but also failed to reproduce
the original defect. Use the full app's `PhotoHeartWon` finish to judge this change.

The disabled development world and encounter still use stand-ins. Their 3D staging
fails the [visual standard](visual-standard.md). Keep the world closed until a
separate camera and character review passes. The corrected practice opponent health
total is a data check only. No world feature is enabled by this change.
