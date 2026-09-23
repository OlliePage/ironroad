# Ironroad — missing-asset inspiration

23 September 2026 · AD-033 · **Proposed looks, awaiting Ollie's selection**

**Latest follow-up — objects only:** [See the rewards in the app](objects-in-app.md), with an [inventory/detail comparison](objects.html). Two generated placement mockups use the current app layout; they are not native captures.

[Open the earlier visual gallery](index.html). Three original 1536 × 1024 boards generated with the built-in imagegen tool, based on the [asset inventory and production plan in PR #152](https://github.com/OlliePage/ironroad/pull/152). These are inspiration renders, not native screenshots, isolated sprites, approved assets or finished meshes. No item statistics, mechanics or existing style anchors were changed.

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

## Moor Bandit — three alternative identities

![Three proposed Moor Bandit appearances presented against a consistent traveller](03-moor-bandit.png)

- **A · The Road Cutter:** lean outlaw, moss cloak and short sword. Familiar and readable as the first threat on the road.
- **B · The Quarry Deserter:** heavier quilted kit, dented open helmet and cleaver. More weight and a strong occupational history.
- **C · The Fen Stalker:** broken hood silhouette, reed-grey cloth and low knife. My preferred starting direction for the Moor Bandit: it has the most distinct outline and belongs to the damp landscape.

These captions describe alternative looks for **one registered Moor Bandit**, not three approved species, tiers or attacks. B could inspire a later region variant only after a separate content decision. The next deliverable after selecting a look would be matching idle and windup drawings with shared scale/pivots, a rough blockout and actual fight-stage review.

The protagonist is held broadly consistent with the approved fight reference. Full-resolution review still shows tight outer margins on some feet/arms and illustration-level pose variation; production composition needs safe padding. New UI, damage predictions and balance numbers have deliberately not been invented in these scene-only renders.

## References, provenance and next step

- Reward style: approved `red_mist_draught.png` in Armoury PR #144, source head `5e25f7f6ec96876792bb27a6b99c850819936aca`. The reference itself is not duplicated here.
- World framing: `design/style/map-framing.png`; fight composition/treatment: `design/style/fight.png`. Existing anchors remain unchanged.
- [Manifest](manifest.json): real dimensions, byte counts, SHA-256 hashes, prompt hashes and source references. The three same-name `.prompt.txt` files contain the exact prompts and ordered reference paths.
- Storage: all 11,208,505 bytes of new image data (three boards plus two app-context mockups) live in this SSD worktree. Original tool paths are compatibility symlinks to these preserved files; no generated-image originals remain internally for this batch.

**Suggested next selection:** choose the reward silhouettes and either A or C for the Bandit. Start production with the five reward icons; develop a Lowlands camera pilot around the chosen scene direction. The broader 48-image Armoury and accepted character sculpt remain reuse work, not new-art commissions.

Technical checks cover valid PNGs, declared dimensions/hashes, all gallery resources, prompt sidecars and the art/roadmap validators. A separate concept-level visual review is recorded in [review-notes.md](review-notes.md); it is not a native-device critique or art approval.
