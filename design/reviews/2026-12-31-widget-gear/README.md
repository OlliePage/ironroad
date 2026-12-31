# Equipment in the large Skills widget

![Three builds holding the Ironbound Barbell and three dressed travellers](fittings.png)

The first three panels show the same equipped weapon at lifting levels 1, 40 and 99.
The final three show plate, leather and Golden Stag with different weapons.
Each panel uses the Swift widget renderer with local game art and example equipment.
The captions and black wells are a review layout. This is neither a Home Screen capture
nor a new authority for character art.

The Equipment tab and widget use the same occupied slots. The phone only sends the
item ID in each occupied slot. A second copy kept in inventory makes no difference.
An empty set draws the base portrait. Older saved Ironbound portraits still put the
weapon in the hand.

## Checks

- Compare the grip, shaft, head size and clearance from the legs across the row.
- Check the handle behind the gauntlet, the shield over the other hand and the
  cape behind the legs. The shoulders and legs grow independently on the last two figures.
- The [front fittings](../../../tools/art/wardrobe/widget.cjs) use the phone artwork in
  the [item audit](../../../docs/art/item-audit.csv). The generator draws closed hands
  and separate left and right footwear and checks contact and clipping on all eight builds.
- The widget uses a relaxed carry for long and two-handed weapons. Which slots a
  weapon occupies still comes from Equipment. The illustration is a standing portrait,
  independent of combat and training poses.

## Simulator checks

The [329-point](widget-large-329.png), [364-point](widget-large-364.png) and
[atrophy](widget-fading-large.png) images are native SwiftUI renders of the widget
view with test data on an iPhone simulator. All 18 widget tests passed, including
equipping and removing an owned item, account changes, and rendering each of the
102 equippable items on all eight builds. A physical Home Screen refresh remains
unchecked.
