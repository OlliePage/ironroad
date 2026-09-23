# Skill, total-level and lowest-skill Watch complication

Roadmap node: `sh-complication-skill-picker` (size S). Branch
`claude/sh-complication-skill-picker`.

## Goal

Add one configurable Watch complication, **Skills**, whose face-editor choices are
any of the fifteen skills, **Total level** or **Lowest skill**. Each placed
complication keeps its own choice, so a face can show Chest in one slot and Total
level in another. Nothing fixes every complication to the lowest skill. The three
existing complications (Power, Energy, Kinetics) keep their behaviour.

## Design lines implemented

- `ironroad-app-spec.md` §Screens, "Watch complication": "Customisable — pick
  which skill it shows, or total level, or lowest skill. Not fixed to lowest."
- `docs/product/2026-09-13-watch-complications.md`, line 6: the older
  selected-skill/total-level/lowest-skill proposal remains future work. This node
  is that work, under the same freshness, connection, art and setup rules.
- HANDOVER 2026-09-19: total level is `HeadlineNumbers.totalLevel`; complications
  use the shared maths. Reused, not reimplemented.
- Lessons: "Design the alpha channel and inspect the actual slot" (bounded
  56-pixel art, luminance-in-alpha tint masks, export against black at 34–44 pt);
  "Watch test frameworks need a device-relative runpath" (already set; do not add a
  second embed phase).

## How it works

- **Choice.** `WatchSkillComplicationChoice` (support code, 17 cases: `totalLevel`,
  `lowestSkill`, then the fifteen skills in grid order, raw values equal to
  `Skill` raw values). The extension conforms it to `AppEnum` and wraps it in a
  `WidgetConfigurationIntent`. watchOS offers configurable complications through
  `recommendations()`, so the provider returns one recommendation per choice and
  each appears in the face editor as its own entry under Ironroad.
- **Lowest skill.** `HeadlineNumbers.lowestSkill(levelsBySkill:)` in IronroadCore:
  the lowest current level, missing skills counting as level 1 like total level;
  ties go to the earlier skill in the fixed grid order.
- **Stored snapshot.** `WatchComplicationContext` schema 2 adds optional
  `skillLevels` (every skill's current level, in-level progress and the read time).
  Schema 1 snapshots still decode and validate; they simply lack skill levels
  until the Watch app republishes. Keychain account name unchanged.
- **Reading.** `WatchComplicationReader` gains `skillLevels(at:)`, sharing the
  existing fallback chain (stored snapshot, newer scoped cache, fresh `/skills`
  read, connection-generation guard). The existing metric path is refactored onto
  the same private helper without changing its behaviour.
- **Publishing.** The Watch app's publisher adds skill levels from the loaded skill
  grid and reloads the Skills kind on first publish, connection change, a changed
  level/progress, or the existing 15-minute timestamp renewal.
- **Presentation.** Skill art is the existing `SkillIcons.xcassets` pixel art;
  total level uses the existing `NavSkills` art (the Watch STATS card's icon),
  copied into the complication catalogue as `HeadlineFitness` was. Art passes
  through the existing 56-pixel bounded rasteriser and luminance-alpha mask.
  Circular/corner: icon over value. Rectangular: icon, value and, for a skill, the
  in-level progress bar. Inline: symbol, short name and value. Tapping opens Skills
  (`ironroad://complication/skills`).
- **Staleness.** Same one-hour clock as Power, because it is the same `/skills` read.

## Files

- `Sources/IronroadCore/HeadlineNumbers.swift`, `Tests/IronroadCoreTests/HeadlineNumbersTests.swift`
- `Apps/WatchComplicationSupport/WatchSkillComplication.swift` (new),
  `WatchComplicationData.swift`, `WatchComplicationView.swift`
- `Apps/WatchComplications/IronroadComplications.swift`, `ComplicationAssets.xcassets`
- `Apps/watchOS/WatchComplicationPublisher.swift`, `IronroadWatchApp.swift`,
  `WatchSettingsScreen.swift`
- `AppsTests/watchOS/WatchSkillComplicationTests.swift` (new)
- `project.yml`, `Ironroad.xcodeproj` (regenerated)
- Docs: complication amendment, spec note, HANDOVER line.

## Tests (each able to fail for a real bug)

- Core: lowest skill picks the minimum; ties go to grid order, not dictionary
  order; missing skills count as 1; lowest differs from a fixed skill.
- Every `Skill` has exactly one choice and every non-headline choice maps to a
  skill (a sixteenth skill without a choice fails).
- Readings: a chosen skill reports its own level even when another is lower;
  total level equals `HeadlineNumbers.totalLevel`, not Power; lowest reports the
  lowest skill and its identity.
- Schema: a stored schema-1 snapshot (no skill levels) still decodes and is valid;
  schema 3 is rejected; malformed skill levels (missing skill, level 0, NaN
  progress) invalidate the context.
- Reader: offline falls back to the stored snapshot, a newer scoped cache wins,
  a connection change discards a held response, and a fresh read returns levels.
- Publisher: skill levels are absent before the first load and never carry the
  notification key; a level change reloads the Skills kind.
- Link: only the exact Skills route is recognised.
- Art: every choice yields a bounded, nonempty bitmap in colour and tinted modes;
  a changed value changes visible pixels in colour, tinted and Always On; exports
  at 34/40/44 pt for inspection.

## Assumptions

- [ASSUMPTION] Lowest-skill ties go to the fixed grid order (declaration order of
  `Skill`), and in-level progress does not break ties, so the slot does not flicker.
- [ASSUMPTION] Levels are current (decayed) levels, as the grid shows.
- [ASSUMPTION] Styling follows the existing Power/Energy token art, which Ollie has
  not yet reviewed on his watch face. Inline slots add a short name because they
  cannot show the skill art.
- [ASSUMPTION] Default choice for a newly added intent is Total level (never
  Lowest); on watchOS the recommendations list is what the face editor shows.

## Steps

- [ ] Claim node, plan, draft PR
- [ ] Core lowest-skill selector (test first)
- [ ] Choice, skill-level snapshot, schema 2 and reader (tests first)
- [ ] Publisher and deep link (tests first)
- [ ] View and art (render tests and exports)
- [ ] Extension widget, intent and recommendations; project regeneration
- [ ] Docs
- [ ] Gates: full Swift suite, iOS and Watch compile, Watch unit tests on the assigned simulator
