# Ironroad • The field guide

**A design manifesto for the road, the traveller and the things they carry**

[See the illustrated guide and compare moving riders](illustrated-guide.html) · [Read the inventory findings](inventory-review.md)

Required from 30 December 2026 under AD-075. Use the [visual standard](visual-standard.md), [approved references](../../design/style/approved-visuals.json) and [decision log](decision-log.md) for the scope of each approval. The [quartermaster’s book](item-gallery.html) distinguishes app artwork from studies. A study needs a decision before it can become a reference.

## The manifesto

**A stranger should be able to read a life from the contents of the bag.**

The right boot has a replacement lace. The left glove has been patched twice. There is chalk in the grain of the hatchet handle, just where a hand would close around it. Even with the numbers covered, you can tell this traveller has been training.

**Let effort show.** A stronger back changes the cut of a jerkin. A longer stride changes the hang of a cloak. Keep the person recognisable as their proportions change. Give the newest player the same care in the face, hands and stance that the strongest receives.

**Give each thing a maker.** A smith turns a plate into a shield. A weaver runs a plum band through olive cloth. A cook cuts five vents into a pie. Pick one detail the maker would recognise, and carry it through every view. Leave enough quiet surface for that detail to register.

**Let magic interrupt ordinary life.** A sharpening stone has a shallow hollow and a worn grip. One fine gold line stays behind after the blade has gone. That is enough. Reserve the great burst of white-gold light for the casket opening.

**Reward a second look.** From a wrist away, see the silhouette. On the phone, see the fastening. On the iPad, find the repair. If the repair distracts from the fastening, simplify the repair.

## The signature

A three-quarter view, a warm light high on the left and a dark, warm contour hold the inventory together. Start with a single shape in shadow. Cut a broad plane of light across it. Add a narrow highlight only where the material can catch it. The lit edge should turn around the object. A uniform white outline makes the object look pasted on.

| Surface | Look for | Take out |
| --- | --- | --- |
| Iron | Cool grey planes, interrupted highlight, bright filed edge and dark overlap | Chrome gradients, white glare on every surface |
| Bronze | Dark brown recess, ochre body, small pale strike on the high point | Yellow plastic, all-over bloom |
| Leather | Broad russet folds, compressed strap under buckle, wear at the grip | Noise across every panel, floating rivets |
| Linen and wool | Large folds pulled from a shoulder, knot or seam. Let weave disappear at small sizes | Identical creases, woven texture carried over a metal clasp |
| Skin | Warm reflected shadow under the jaw, continuous collarbone and shoulder volume | A cut across the neck, a second deltoid painted into the sleeve |
| Glass | One displaced highlight and a coloured edge around the liquid | Neon rim lighting, opaque coloured stones in every bottle |
| Wood and food | Grain follows the cut. A bowl rim has thickness. The broth covers part of each ingredient | A flat brown ellipse with separate circles on top |

### How to recognise a family

Keep the palette, fastener and cut consistent across an outfit. The Fellrunner wears olive cloth, a dusty plum band and stitched tawny leather. Tidewalker pieces carry weathered blue cloth and turned brown leather. The Abbey uses undecorated warm stone cloth and rope. Still-Hour uses midnight blue, cream and restrained gold. Plate has grey rims. Blackiron has warm metal trim over blue-black plates. Keep these differences when painting a missing back, profile or seated view.

Use the same rule for terrain. Lowland light falls warm and low from the left under a cool sky. Group distant trees into softer masses. Save the sharpest edges for the athlete, pedals, oarlocks and near road. A wheel needs a hub, rim and a convincing connection to the ground. Check that spokes, grass and distant foliage stay quiet as the camera moves.

## Brand and language

Use **Ironroad** in current app copy. The approved illustrated **Iron Road** lettering belongs to the existing icon. Preserve its spacing and image. Use the [brand kit](../../design/branding/README.md) for marks and the [live style definitions](../../app/sources/Shared/IronroadStyle.swift) for UI colours and type.

| Role | Colour | Use |
| --- | --- | --- |
| Charcoal | #141109 | Outer field and emblem ground |
| Well | #23201A | Recessed inventory surfaces |
| Iron | #55524A | Stone tiles and subdued structure |
| Leather | #8A5134 | Working straps and warm midtones |
| Bronze | #8B6A35 | Fasteners and frame edges |
| Gold | #D6BC7A | Companion emblem and editorial headings |
| Parchment | #F2E6C9 | Warm light text |

Use the house font through IronroadStyle for app text. Georgia belongs to the companion brand material and field guide. Let the app render live labels, prices, timers and levels. Preserve the existing state colours for progress, lag and decay. Keep baked lettering confined to the approved mark.

Give each item a name a traveller could say across a counter. Write in UK English, with a concrete noun and one observation. The catalogue’s Roadwarden’s Boots read “A spare lace is tucked inside. Someone thought ahead.” A new jar might read “Someone has tied the spoon to the handle.” Keep equip actions, requirements and quantities literal. Never imply a bonus the catalogue does not grant.

## Four kinds of icon

| Where | Reference | Production rule |
| --- | --- | --- |
| App and notification | [Approved rich icon](../../design/app-icon-source.png) | Preserve the opaque square original. Use the matched 1024 px phone and Watch exports. Leave the final mask to the system. |
| Companion mark | [Painted and gold mauls](../../design/branding/index.html) | Painted for generous space, gold for compact charcoal headers. Keep the established opaque ground. |
| Action or status | Existing control in the same screen family | One clear gesture, familiar shape and the existing stroke weight. Keep the surrounding stone and bronze structure in the interface. Test selected, unselected and disabled states. |
| Inventory or reward | [Equipment pilot](../../design/items/approved/equipment-pilot-v2/README.md) and [approved outfit set](../../design/items/approved/armoury-pilot-style-v1/README.md) | Full-colour, transparent, isolated. The game supplies tile, quantity, rarity and selection. Use the specific approved reward reference for a lamp, potion, fragment or casket. |

### Inventory drawing specification

1. Read the catalogue ID, name, examine line and slot. Compare the [audit](item-audit.csv) and [approved exports](item-exports.csv) before commissioning anything. A current image may have a different name from the item.
2. Set the camera at a slight three-quarter angle. A tool runs from lower-left grip to upper-right tip. Make the neck and cuffs of empty clothing dark enough to show the openings. Show a pair where the object is a pair. A single lost glove stays single.
3. Draw an isolated sRGB RGBA master on a square of at least 1254 px for new equipment. Keep the whole object, all negative spaces and clear margins. No baked tile, ground shadow, price, badge, lettering, fake transparency or unrelated prop.
4. Follow the pilot exporter for the standard set. It measures the visible bounds at alpha 8 and fits the longest edge to 76% of the canvas. Export 256, 512 and 768 px directly from the master. The bag separately trims above alpha 16 and insets the slot by 10% on each side. Keep fine extremities inside the silhouette. Preserve documented exceptions such as Roadwarden Watch art.
5. Test on charcoal, stone and parchment. Read the shape as a black silhouette and distinguish it from its nearest neighbour. At 26 pt check the full Watch picture, at 29 pt the trimmed Watch slot, at 48 pt a bag, at 52 pt the undiscovered log silhouette and at 240 pt the phone detail. Check the iPad kit well with actual badges. Test in the native views before publishing.
6. A stronger variant needs a second shape cue. The proposed thick whey has an upright spoon. The thick creatine has a wider mouth and a heap of crystals. Gold alone cannot separate the two.

**Limited exception for the first 47 additions.** The [field guide pack](../../design/items/candidates/field-guide-v1/README.md) has original 512 px cells. Their dedicated export uses 160, 320 and 480 px canvases to keep each object within its painted resolution. Use the full master specification for future commissions.

## The same person on every screen

Start a [review record for each new item](item-intake.md), including the views that need a different drawing.

**Workout reference.** Begin with the [painted traveller between sets](own-body-brief.md#the-painted-workout-traveller).
Compare [linen in the valley](rest-valley.html) and [the seated cuirass](wardrobe-gallery.html).
Keep the neck flowing into the shoulders, the forearm resting on the thigh and the cloth
compressed under it. The soles and stone share a shadow. Carry that anatomy, weight and light
into every new build and motion. The early pixel rider, the old thin figures and the six
standing studies are history. The front portraits below show progression only.

![The same traveller from level 1 to 99](../images/brochure/growth.jpg)

Use the [front portrait guide](own-body-brief.md#front-view-in-skills) for Skills, Watch, the large widget
and the README. Hold the eyes and feet steady across all eight drawings. Follow the neck down into the
collarbones and check how light falls across the chest. Draw each uneven build as one figure.

**Start with an ordinary adult (AD-083).** At levels 1 and 20 the waist is relaxed and almost flat
in profile. Soften the chest and limbs. Leave ribs and abdominal divisions out. Show the first gains
in the shoulders, arms and thighs before deepening the shadows between muscles. In front and side
views, compare the jaw, shoulder, waist and heel at the same scale. Keep head size and limb length
steady. The October start and the round-bellied draft stay in the archive.

An inventory painting answers what the player owns. The [wardrobe](wardrobe.md) answers how that object fits the person. The link is the item ID. Across the two, keep the same collar cut, trim, buckle count, wear location and palette. Match what a player can point to.

For the training study, paint a continuous head, neck, collar and torso for each required posture. The moving arm owns the shoulder. Keep the fabric behind it. Start with a forward lean for cycling and an upright torso for the other current poses. Repaint wherever a bend reveals different folds. Keep the face, hairline and direction of light stable. A hood covers hair. It must never interrupt the jaw.

Inspect lean, strong and uneven builds. Check the [rest poses](rest-valley.html) under the clock. Keep the hips on the seat and feet on the ground in both orientations. Freeze the pedal at top dead centre, the run at foot strike, the walk at toe-off and the row at both catch and finish. Trace jaw to sternum, shoulder to sleeve, waist to saddle, fingers to grip, sole to pedal. Check far limbs, the oar passing the knees, the return stroke, the pause and both finish reactions. Fix a recurring gap in the source drawing. Use a frame correction for a single exception.

The camp traveller, the detailed training study and the dimensional world traveller each have a defined treatment. Keep the approved camp proportions and existing face decision. For map and fight, share the character, equipment and sockets. Follow the [current visual standard](visual-standard.md) for the Closer map and diagonal fight, the [intent-only rule](../product/2026-09-08-intent-only-combat.md) for combat information and the [approved manifest](../../design/style/approved-visuals.json) for generation inputs. Never adopt an old proof capture as a design target.

## A brief for the next artist or model

Copy this paragraph into a new brief after filling the brackets. Supply actual images. The first one sets the finish, the second fixes identity. Mark any proposed study as such.

> Draw [item ID and name] for [view, camera and smallest size]. Use [approved reference and decision] for the finish. Keep [two identifying features] from [source]. It is made from [material] and fastened by [construction]. Show [one mark of use] where [action] would leave it. The silhouette differs from [nearest neighbour] at [shape]. Light from [direction] catches [one edge]. Use [named palette]. Leave [required clear areas]. Deliver [canvas, transparency, poses and variants]. Check [specific failure] beside [neighbour] on [device].

**Example for the road.** Draw the Whetstone for a 44 pt equipment view. Use the approved Woodcutter’s Axe for its warm grip and firm outline. A hollow worn in blue-grey slate runs from lower left to upper right. Two bronze bands hold a short leather grip. A loop at the blunt end distinguishes it from a blade. Let one fine gold line sit in the hollow. Leave open air in the loop. Check the silhouette beside the Quarry Blade and the light beside the Greater Lamp.

### Before calling anything ready

- Check the reference’s decision and scope. Explore distinct shapes, colours or levels of detail for a new subject as required by the [art contract](art-pipeline-contract.md). Preserve originals, exact prompts, input paths, attribution and stable item IDs.
- Compare in context. Record where the drawing fails, which drawing changed and what stayed fixed. Follow the [independent critique rubric](critique-rubric.md) and obtain a recorded human selection. A generated variant, a hash and a passing script each answer different questions.
- Register only the selected source. Use the owning exporter. Remove a gap only once its asset resolves. A new wearable also needs the [motion review](wardrobe.md). Do not assign a slot or invent a new item to make a picture appear.
- Rebuild the [audit and gallery](inventory-review.md#repeat-the-audit). Verify the actual app and Watch views, then record the build that contains them. An asset in a draft branch is still a proposal to the player.
