# Rook follows the player’s progression

A new player and a new rival stand barefoot in the same linen wrap. Rook keeps his
face. If someone meets him for the first time later in their career, the existing
rival rules match their current levels. He still starts with empty equipment slots.
He can then diverge as his own workouts, finds, wear and wagers settle.

## Which appearance belongs on screen?

| Where | Source |
| --- | --- |
| Friends, including the enlarged avatar | Current skill levels and equipped IDs from the season. Reserve items stay off the body. |
| A visitor, a reward or a farewell | The owner’s last settled rival in the events response. Reading a visit never rolls a new training day. |
| Shared lifting, wagering and a saved result | The appearance at the accepted meeting. Rest scenes use it only on Rook’s turn. |
| Road, bike and boat, including pauses and finishes | The rival admitted to that race. The player and the ghost keep their own kit. |
| Paired Watch | The same workout snapshot. A crowded message can encode the kit by position only if both catalogues match. |
| Short dialogue and small markers | A face crop or the actual item. A speech bubble does not decide the rival’s wardrobe. |

An older record can have no snapshot. Keep the existing face or neutral
motion fallback in that case. Never borrow the account holder’s appearance.
The motion library starts with the right build, loads the verified clothing
through the wearer’s account cache and keeps space for the player’s outfit.
Motion art that has never been cached needs a connection, as it does for the player.

## Art and checks

Use [item intake](item-intake.md) when changing the 102 wearables. Rebuild the
plain series before the fitted series. Run the locked wardrobe tools from the root.

```sh
node tools/art/wardrobe/front.cjs --check
node tools/art/wardrobe/portrait.cjs --check
node tools/art/wardrobe/armour.cjs --check
python3 -B tools/art/validate_art.py
```

The eight front paintings match the player below the neck. For each grip,
register the face from the [two sittings](../../design/style/portrait-poses/rook)
before fitting the eight bodies. Keep the wrist and fingers registered to the
weapon. Trace each open lining around the right face, including the Abbey cowl.
The [94 outfits](2027-01-01-armour-fittings.md) share the same fittings and
growth calculation. The Watch includes both identities. The widget needs only
the player's drawings.

Compare the player with Rook at the same levels. Try an empty wardrobe, one ring,
wrist guards, a two-handed weapon, the Abbey cowl in both grips, mixed armour
and a full set. Look closely at fingers, elbows, shadow under the jaw, gaps in
the hood, toes and both contact shadows. Check visits, a rest, a moving race,
a pause and the finish on their actual screens.

## Setting artwork

The road, courtyard, inn and forge use original Ironroad scenery with room for
the live portrait. OpenAI ImageGen used the three former visitor paintings at
`c7762e640` as references. The original square atlas has SHA-256
`3394b4d68841c5f1eadebb1c73520328a14756de2aa6190ade81e7b022bd0004`.
Cut the four squares in reading order and inset each edge five pixels.
The resulting 617 × 617 squares are in
[SkillAssets](../../app/sources/Shared/SkillAssets.xcassets) under VisitorRook.

<details>
<summary>Original prompt</summary>

```text
Use the attached Ironroad illustrations only as style, setting and lighting references. Create a single SQUARE game environment atlas divided precisely into equal square quadrants, 2 by 2, edge to edge at exactly 50% width and 50% height. Four separate landscape paintings. No gutters, borders, captions, lettering, marks, UI or logo. Each is its own complete square of world. High fidelity painterly fantasy realism, weathered stone and timber, detailed glints of warm sun from the upper left. Absolutely NO central character in any square and no person, hand, face, animal, clothes, silhouettes or ribbon anywhere. These are environment backgrounds for an RPG standing character to be added by the app. EACH square needs substantial unoccupied ground all through the middle and lower centre extending to the bottom edge: a clear floor for someone to stand at y=89%. Interesting props only along outermost edges. Camera at waist height; continuous depth, tranquil midtones, rich natural colour, visible brush textures, atmospheric mountains. TOP LEFT: the mountain road from the first reference in late summer, winding tawny road between low stone walls, white daisies, purple flowers, sunny blue sky, distant arch landmark on right with two small red pennants. TOP RIGHT: outdoor medieval strength training courtyard with honey stone castle walls beneath distant mountains, overhead timber arch in top corners, iron weights on squat rack, ropes and iron rings hanging on one side, low bench with leather arm-wrestling pads only at far right, dusty open flagstone ground through centre and bottom. BOTTOM LEFT: warm inviting open-air medieval inn terrace under timber eaves, valley with stone bridge in distance, golden sunset sky, barrels, golden oil lamp and a small closed book on the far left table beside stone wall, deep timber planked floor. BOTTOM RIGHT: Interior of the blacksmith's forge at twilight; glowing orange coals and stone furnace at left, anvil and hammer at far right, loose gold coins on a small foreground barrel in lower right corner, iron tools, heavy wooden beams and atmospheric smoke in blue shadow, empty charcoal flagstone floor centre. Respect exact 2x2 grid, no panels blending or lines. No people.
```

</details>
