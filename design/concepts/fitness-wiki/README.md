# Fitness and Wiki design review

Revised interactive design proposals for Ollie's review. These files do not change the native app, progression formula, or player data. The requirement is a permanent additional Wiki tab. Ollie selected **A — Dark Panel** for the level-up guide on 13 September 2026; this is the guide finish to carry into implementation.

## Compare the options

- **A — An inset game panel (selected):** compact dark stone and bronze level guide, using existing skill icons.
- **B — A note from the guidebook (reference only):** the same compact content on warm parchment; not selected for implementation.

Both have nine permanent tabs. The top row is Skills, Quests, Inventory, Equipment, Wiki; the bottom row stays Map, Home, Log, Settings. Wiki is appended to the top row, preserving the order and availability of all existing destinations. Locked Map remains bottom left. Quests is retained.

Skills has no resource island; the panel uses that space. Total level is a slim centred footer (16 px type in a 23 px strip). Fitness has no dropdown chevron. Tapping the text opens an anchored 264 × 231 px guide with three skill icons and the required gains. Tap outside, press Escape, or tap Fitness again to dismiss. The guide links to the full Fitness article in Wiki. The resource island remains on other tabs.

The comparison controls show Skills, the level guide, Wiki, or Home. On narrow screens A/B selects one phone at a time; wider screens show both together. Other screens provide navigation context for reviewing these changes, not full app implementations.

## Feedback incorporated

Ollie rejected the first three placements on 13 September 2026. Wiki must be an additional permanent tab; replacing Quests or any existing feature is outside scope. He also rejected the Fitness chevron, oversized basic guide, Skills resource island, and oversized Total level footer. Those designs are superseded by this review.

**Equipment is explicitly outside this redesign.** Ollie rejected the mockup's simplified Equipment screen and the unsolicited Fitness headline there. Native implementation must preserve the existing Equipment layout and behaviour, with no added Fitness headline or guide entry inside Equipment. The browser preview now mirrors the existing eleven worn sockets and skill-bonus columns from `PhoneEquipmentScreen.swift`, replacing the misleading single-item placeholder. The island's Fitness entry is also omitted while Equipment is open, following his explicit instruction that Fitness should not appear there. Its sample weapon is illustrative; no native Equipment source was edited.

## Specimen character

The fictional character has Total level 191 and Fitness level 5. Its eleven lifting levels sum to 187 (average 17; minimum 1); Endurance, Conditioning, Flexibility and Prayer are each level 1.

The calculation matches `Sources/IronroadCore/HeadlineNumbers.swift`: floor of 25% lifting average + 25% lowest lifting skill + 40% Endurance/Conditioning average + 10% Flexibility/Prayer average. The example gives 4.25 + 0.25 + 0.40 + 0.10 = 5.

Any one of these independently raises this example to Fitness 6:

- Forearms 1 → 5 (+4 levels).
- Endurance 1 → 6 (+5 levels).
- Conditioning 1 → 6 (+5 levels).

These are illustrative values, not Ollie's live character. The mockup makes the current rule understandable; changing that rule remains a separate design decision.

## Preview and verification

From this worktree, run `python3 -m http.server 8992 --bind 127.0.0.1`, then open `http://127.0.0.1:8992/design/concepts/fitness-wiki/review.html`.

Verified on 13 September 2026:

- JavaScript syntax check and independent assertions of the total, Fitness value and next-level alternatives.
- Revised browser review at 1100 px and 390 px: both guide finishes, nine-tab order, no island on Skills, small centred Total, untruncated skill labels, guide-to-Wiki route, tab re-entry and dismissal.
- No browser console errors or warnings. No native tests required for these static design files.

Existing game artwork and fonts are reused. The Wiki book is a small code-native SVG proposal. The roadmap node is `sh-fitness-wiki-review`; its branch release records a reviewable prototype, not an approved or deployed native feature. The roadmap page mirror is published through the repository script; the separate Claude Artifact publisher is unavailable in this session.
