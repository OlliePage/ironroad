# Standing portrait review, 2 January 2027

The reference was version 79 at `47e75cce0`. Its front view could replace a whole
person when the loadout changed. We reproduced that failure in the Abbey sequence
and across the last change of physique. The axe also exposed a weakness in the test.
A hand can occupy the expected area and still fail to hold the tool.

## Recheck the fourteen failures

Start in the Abbey Cowl and Leather Jerkin at the indicated lifting levels. Equip
Abbey Handwraps, then Wayfarer’s Boots. Measure the fraction of changed pixels in
the original head window after each change. The limit is 1%. For linen the measure
is the relative change of silhouette area below the neck between successive stages.
The absolute limit is 10%. The values below come from the original audit script.
The [repeatable check](../../tools/art/wardrobe/inspect/check.py) returned the same
50 records. All 36 previously passing cases stayed within their limits.

| Wearer | Level | Change | Before | After |
| --- | ---: | --- | ---: | ---: |
| Player | 5 | Add handwraps | 32.269% | 0.000% |
| Player | 5 | Add boots | 32.269% | 0.000% |
| Player | 40 | Add handwraps | 33.151% | 0.000% |
| Player | 40 | Add boots | 33.151% | 0.000% |
| Player | 99 | Add handwraps | 34.742% | 0.000% |
| Player | 99 | Add boots | 34.742% | 0.000% |
| Player | 91 | Linen, 90 to 91 | 29.113% | 0.568% |
| Rook | 5 | Add handwraps | 33.301% | 0.000% |
| Rook | 5 | Add boots | 33.301% | 0.000% |
| Rook | 40 | Add handwraps | 34.088% | 0.000% |
| Rook | 40 | Add boots | 34.088% | 0.000% |
| Rook | 99 | Add handwraps | 35.785% | 0.000% |
| Rook | 99 | Add boots | 35.785% | 0.000% |
| Rook | 91 | Linen, 90 to 91 | 29.113% | 0.569% |

The largest single step across the 20 linen stages was 0.632%. The extra 80
controls cover each stage, stance and wearer. They require increasing area, identical
underlying pixels when hiding equipment in a given stance, a localised ring change,
and unchanged legs when placing a weapon in the hands. A new stance legitimately
changes the limbs. Check that transition by eye too.

## What changed after inspection

| Defect | Correction and recheck |
| --- | --- |
| The level 1 barbell appeared to add muscle and wrist wraps. | Both sittings begin in long linen, with bare feet and wrists. Compare the same eleven levels between resting, axe and raised poses. |
| A cropped face broke through the cowl. Equipping boots changed the wraps. | Draw the lining around the correct face. Check the head, shoulders and face shadow with each neighbour absent and present. |
| The axe in outfit 20 sat against a closed fist. | Fit the rear palm and opposing thumb and fingers around the curved handle. Match the silver blade and flared end to the inventory drawing. Inspect the player and Rook with code `12112`, both up close and at phone size. |
| A bare wrist, glove cuff or ring could change with another slot. | Give each hand material its own contact drawing. Inspect the grip from the blade end through the palm to the pommel. Check hands alone, both hands on the bar and an empty slot. |
| Mixed harnesses, skirts, boots and capes showed broken edges. | Check the hem with short and tall boots, the collar below the hood, the belt under the breastplate and the cape behind each arm. |
| A wider weapon canvas could make the person smaller. | Use a common display scale in the app, widget and Rook scenes. Check the soles and the shadow, including narrow rooms. |

## Coverage and reproduction

Use the [fitting guide](portrait-fittings.md) and the [Swift exporter](../../tools/art/wardrobe/inspect/main.swift).
The 94 outfits include every adjacent pair of grades in five slots, with the two
middle complete suits counted once. The two stances and eight level profiles
produce 1,504 renders per wearer. Both roles appear on 32 review sheets, including
80/20 and 20/80. This deliberately includes gear above a character’s current level.
The level comparison applies actual requirements when choosing complete outfits.

| Native export | Files | Purpose |
| --- | ---: | --- |
| Matrix | 3,008 | All outfits with axe and Ironbound Barbell |
| Progression | 408 | First finds, linen, rings, all stage boundaries and level-selected gear |
| Original cases | 36 | Abbey changes, partial clothing and equipment at 5, 40 and 99 |
| Controls | 364 | Tool changes, mixed builds and hidden equipment |
| Individual pieces and themed sets | 1,026 | Each applicable garment, mixed hems and Abbey outfits at levels 1, 40 and 99 |
| Fittings | 386 | Hands and weapons, omissions, neighbours and the reported axe |
| Edges | 1,330 | Single items, asymmetric growth, mixed kits and off-hand blocking |

The website uses lossless exports from the production compositor. Each reusable
strip must match every visible pixel of its source band. The comparison covers
99 levels, two clothing choices and three weapon choices. The wardrobe includes
every matrix render. The two views serve different purposes. A pre-unlock axe
is labelled as a preview.

## Inspection results

The art reviewer inspected all 16 player sheets, the second reviewer all 16 Rook
sheets. They also reviewed the 36 single-piece sheets between them, full Abbey
outfits, enlarged grips and the reduced artwork from the Watch and widget bundles.
Both signed off on the standing portraits. A separate review of 16 in-app views
using the character rubric scored the ten observable attributes 8.3 on average.
Lighting was lowest at 7. The night background reduces contrast behind Blackiron.
The static review does not score the travelling silhouette or animations.

The iPhone 17 Pro simulator passed 18 portrait and widget tests and the Friends
journey. The camera check renders the resting, axe and barbell stances in four
rooms, including 65 × 86 and 92 × 116 points. We reviewed 28 captures at 402 points
and opened the contact areas at their original pixel size. We rejected three solo
workout captures with an empty scene above populated statistics. Two further
Combat captures showed a trained Friends fixture over the new player’s Skills
screen. The debug guide now borrows only the outfit. The visible skill levels
supply the body, including the level one start before the first read.

The original art validators, 9 intake tests and 123 source and register checks
passed. The gallery uses local sample characters. No screenshot establishes a
particular player’s history or physical device behaviour.

The new masters use generated artwork with role, stance and equipment-specific
fitting. Source records and prompts live with those drawings. The inspection
covers static portraits. The [movement checklist](item-intake.md#the-same-traveller-in-a-race)
records the separate work needed for an item to appear during a stride or stroke.
