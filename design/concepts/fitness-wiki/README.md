# Fitness and Wiki design review

Interactive design proposals for Ollie's review. These files do not change the native app, progression formula, or player data. No navigation option has been selected for implementation.

## Compare the options

- **A — A book on Home:** a Wiki card on Home, with all eight existing tab positions retained.
- **B — A reference section in Log:** Workouts and Wiki sections within Adventure Log, with all eight existing tab positions retained.
- **C — A dedicated Wiki tab:** explicitly proposes replacing the currently locked Quests tab. Map stays locked at bottom left. Quests would need a home when it becomes playable.

All options show a prominent Fitness headline on Home and Equipment, a compact Fitness entry on Skills, and Total level centred beneath the Skills grid. Tapping Fitness or the island sword opens next-level alternatives, with a link to the Wiki explanation. Phone interaction is tap-based rather than a desktop hover.

The comparison controls show each option's entrance, Skills, next-level panel, or Fitness article. On narrow screens, A/B/C selects one phone at a time; wider screens show all three together. Other screens provide enough navigation context to review the proposals; they are not full app implementations.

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
- Browser review at 1200 px and 390 px: layout, artwork loading, all comparison scenes, Wiki entry routes, Fitness article, mobile option switching, and centred Skills total.
- No browser console errors or warnings. No native tests required for these static design files.

Existing game artwork and fonts are reused. The Wiki book is a small code-native SVG proposal. The roadmap node is `sh-fitness-wiki-review`; its branch release records a reviewable prototype, not an approved or deployed native feature. The roadmap page mirror is published through the repository script; the separate Claude Artifact publisher is unavailable in this session.
