# Coins to leather pouch — design review

**13 September 2026. Draft artwork and review mockup; not approved or implemented.**

Open [the interactive inventory review](review.html) and select a state. Each
selection changes the artwork in the same slot of the 4 × 7 inventory grid.
Only the currency occupies a slot in this example: **1 of 28 used**, 27 free.

The newer [combined Inventory and notification review](../inventory-notifications/review.html)
adds player-controlled drag and drop, remembered item positions, equipment
movement and the app-wide notification tray. This older page is the artwork
comparison; use the combined review to try the latest interactions.

## Ollie's direction

Kinetics belongs inside the ordinary 28-slot inventory and consumes one slot.
The separate horizontal currency bar and redundant detail overlay were not
requested and have been rejected. Ollie owns product design: present concrete
artwork, layout and interaction proposals for review before implementing them.

**Equipped-item rule, confirmed by Ollie:** an equipped item appears only in
the Equipment tab. Equipping removes it from Inventory and frees its slot;
unequipping returns it to Inventory. Inventory does not show an “E” badge or
a duplicate of equipped gear. The earlier mockup incorrectly duplicated the
equipped weapon; that item and its marker have been removed.

**Inventory organisation, confirmed by Ollie:** players must be able to press
and drag items into their preferred slots, as in OSRS. Currency moves like
other inventory items and keeps its chosen position as the balance changes.
Slot one is only the artwork mockup's starting arrangement, not a fixed slot.

The initial art brief described an old, shrivelled empty leather pouch filling
until it bulges and spills coins. Ollie then refined the nonzero progression:

1. One Kinetic is a single coin.
2. A few coins form a small loose pile, illustrated with three coins.
3. A larger loose pile is the final coin-only stage, through **15 Kinetics**.
4. At **16 Kinetics**, the coins become a light leather pouch with a few coins
   visible inside. The first pouch is a visible reward for saving.
5. The pouch grows fuller and heavier.
6. The final pouch has the biggest leather belly, with coins spilling over its mouth.

The mockup follows this revised six-state progression. The full and overflowing
preview counts 60 and 250 are illustrations for number placement, not chosen
thresholds. The boundaries between the smaller loose-coin stages remain open.
Slot-one placement is a proposal. The zero-balance treatment and any animation
still need review. An empty pouch at zero is not assumed: the pouch now marks saving.
These still images do not claim a working filling or flapping animation.

The user's compact label examples are fixed: **10,000 → 10k; 100,000 → 100k;
1,000,000 → 1m; 10,000,000 → 10m**. The review formatter uses exact integer
strings and BigInt, preserving the balance while shortening only the label.
Truncation between milestones is a proposal; production formatting still needs
implementation. Full counts remain in accessible labels. Very long labels are
contained within the slot, with ellipsis rather than layout overflow.

## Artwork

- Single coin: existing `Apps/Shared/KineticsAssets.xcassets/KineticCoin.imageset/KineticCoin.png`.
- [Three coins](coins-three.png): small loose pile with the existing K motif.
- [Coin pile](coins-pile.png): a larger mound, illustrated at 15 Kinetics.
- [Light pouch](pouch-light.png): loose chestnut leather and a few visible coins.
- [Full pouch](pouch-full.png): rounded weight and coins reaching the mouth.
- [Overflowing pouch, revised](pouch-overflowing-v2.png): the largest leather body,
  with a mound of coins cascading over the edge. The original
  `pouch-overflowing.png` is a superseded draft: Ollie observed that its body
  looked smaller than the full pouch. It is not used in the review.

The review uses the existing navigation art, closed-gate background and pixel font for context. It is a standalone HTML proposal, not a native app
screenshot. Review controls and explanatory notes are outside the depicted app.
No Swift files, balance logic, capacity enforcement, API, app asset catalogue or
physical installation are changed here.

## Provenance and checks

Generated with the **built-in image_gen tool**. The complete final prompts and
earlier discarded edit prompts are in [prompts.json](prompts.json). Five selected
PNG files are unchanged copies of the generated originals:

| Saved file | Generated source |
|---|---|
| `pouch-overflowing-v2.png` | `exec-53f70d07-344c-4d4d-b996-2b6b3f1ad110.png` |
| `coins-three.png` | `exec-975da038-520a-4ed8-92ea-798c999ebf68.png` |
| `coins-pile.png` | `exec-7dd9f137-0982-4aef-ad52-92f4f5ad26b5.png` |
| `pouch-light.png` | `exec-bf1d9ae2-e072-41e3-adb7-8265e7bf208f.png` |
| `pouch-full.png` | `exec-c922200a-cb56-4ceb-b4e8-327a818b534b.png` |

All selected PNGs report an alpha channel and were visually checked on the
review's dark slot background. Earlier edited drafts contained a baked
checkerboard; they are not selected or referenced by this review. All six
review controls were exercised in the browser: every state retains exactly
28 slots, the counter remains one occupied slot, and the selected art/count
updates in place. All image references loaded successfully. The displayed
10k/100k/1m/10m labels were checked in the browser. Eleven review formatter
cases passed, including 15/16, k/m boundaries and Int64.max. This tests the
mockup only, not native balance arithmetic. No app runtime tests were run for
this artwork-only review.

Claude Artifact publishing is unavailable in this session. The roadmap graph
and generated master Pages mirror are published with the repository script.
