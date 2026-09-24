# Ironroad — missing-asset inspiration

23 September 2026 · AD-033 · **Proposed looks, awaiting Ollie's selection**

**Latest follow-up — objects only:** [See the rewards in the app](objects-in-app.md), with an [inventory/detail comparison](objects.html). Two generated placement mockups use the current app layout; they are not native captures.

[Open the visual gallery](index.html). Two 1536 × 1024 boards generated with the built-in imagegen tool remain, based on the [asset inventory and production plan in PR #152](https://github.com/OlliePage/ironroad/pull/152). These are inspiration renders, not native screenshots, isolated sprites, approved assets or finished meshes. No item statistics, mechanics or existing style anchors were changed.

**24 September: fight preview rejected and removed.** Use the [approved fight scene](../../../style/fight.png) for future fight work. The four remaining images are unchanged proposals.

## Reward relics — five missing identities, three choices each

![Fifteen proposed reward objects in five rows and three labelled columns](01-reward-relics.png)

The first two rows explore Preservation Potion and Bonus XP Potion. The final three explore Iron Frame, Ash Icon and Moor Palette fragments. These are existing catalogue identities; the renders propose how to recognise them.

My starting recommendation is **Preservation A, Bonus XP A, Iron Frame A, Ash Icon B and Moor Palette C**. The low wire-bound bottle and tall angular phial read differently before colour is considered. The broken frame corner looks like a collectable part; the chipped tablet and pigment wells give the other fragments a tangible identity. These recommendations are AI proposals, not selections.

Candidate C for Preservation drifted toward dark red rather than green; that may compete with existing red draughts. The frame/tablet/pigment distinction also needs a real small-size check. The next useful step is to choose silhouettes, then produce isolated transparent images and controlled exports. Do not crop this board and call those crops qualified inventory assets.

## The Lowlands — a place to make progress

![Three Lowlands journey layouts with a consistent traveller](02-lowlands-journey.png)

- **A · Roadside Refuge:** a winding open road, pedlar cart, small fire and standing stones. A warm first area where progress is easy to read.
- **B · The Old Crossing:** wet stone, willow and a ruined arch. The strongest location hook: a destination you can see ahead and want to reach.
- **C · The Broken Way:** a ruined roadside ironworking sanctuary, bell and old anvil. A natural bridge from the ordinary road to the Anvil encounter.

These began as three alternative layouts for the Lowlands. I would use **A's clarity as the starting visual direction**, then consider **B's crossing and C's sanctuary as later landmarks** if the existing route and generator support them. That is a proposal for a coherent journey, not a new region or navigation specification.

The practical asset families are small: dry-stone wall sections, standing stones, low ruins, a cart/shelter, trees and grass clusters, a fire/bedroll nook and a few signs. Reuse those families across scenes rather than making an unrelated background for every stop. The more distant horizons in these images still need comparison with the approved close map camera; the renders do not establish projection or scale constants.

## Fight reference — retain the approved scene

Ollie rejected the Moor Bandit composition and requested removal of its preview on 24 September. The board and exact prompt have been deleted; its former candidate recommendations no longer apply. Review had also identified edge contact and cropped parts of the player's silhouette.

Future fight work must use [design/style/fight.png](../../../style/fight.png) and the [visual standard](../../../../docs/art/visual-standard.md): the player in the bottom-left viewed from behind, the enemy farther away toward the upper-right, and fully visible, grounded silhouettes. The removal is recorded in [retirement-receipt.json](retirement-receipt.json); it does not approve any replacement artwork.

## References, provenance and next step

- Reward style: approved `red_mist_draught.png` in Armoury PR #144, source head `5e25f7f6ec96876792bb27a6b99c850819936aca`. The reference itself is not duplicated here.
- World framing: `design/style/map-framing.png`; fight composition/treatment: `design/style/fight.png`. Existing anchors remain unchanged.
- [Manifest](manifest.json): real dimensions, byte counts, SHA-256 hashes, prompt hashes and source references for the four retained images. Their same-name `.prompt.txt` files contain the exact prompts and ordered reference paths.
- Storage: all 8,122,614 bytes of retained image data (two boards plus two app-context mockups) live in this SSD worktree. Original tool paths for those four images remain compatibility symlinks; the rejected board's matching symlink was removed with its source.

**Suggested next selection:** choose the reward silhouettes. Start production with the five reward icons; develop a Lowlands camera pilot around the chosen scene direction. The broader 48-image Armoury and accepted character sculpt remain reuse work, not new-art commissions.

Technical checks cover valid PNGs, declared dimensions/hashes, all gallery resources, prompt sidecars and the art/roadmap validators. A separate concept-level visual review is recorded in [review-notes.md](review-notes.md); it is not a native-device critique or art approval.
