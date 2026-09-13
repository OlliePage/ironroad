# Native Fitness and Wiki review

Ollie selected the compact **A — Dark Panel** level-up guide and asked for real
app screenshots from automated test suites before reviewing the result.

## Design contract

- Wiki is a ninth permanent iPhone tab, appended to the top row after Equipment.
  Skills, Quests, Inventory, Equipment and all four lower tabs remain in order.
- Fitness is prominent on Home and tappable on Skills. Its text has no chevron.
  A small dark panel lists up to three independently sufficient skill gains,
  with skill icons and a link into the Fitness Wiki article.
- Skills uses a small centred Total level footer and has no resource island.
  Returning to Skills continues to reset to its overview.
- Equipment is excluded from the redesign. Its source, worn-slot layout,
  bonuses and equipment behaviour remain unchanged. The shell omits its
  Fitness island entry on Equipment, following Ollie's explicit instruction.
- The Watch keeps its existing destinations. No Wiki tab or new guide is added
  to the Watch in this phone review.

## Mechanics

The existing `HeadlineNumbers.fitnessLevel` calculation is unchanged. The new
`FitnessLevelGuide` calls it for proposed level increases and finds the smallest
sufficient increase in each skill, limited to level 99. It sorts those routes by
required gain, preserving skill order for ties. Missing skills start at level 1.
The compact guide shows three routes; the Wiki shows all available routes.
Maximum Fitness and cases requiring a combination of skills have explicit text.
Nothing awards XP, changes levels, modifies currency or changes equipment.

Wiki explanations cover Fitness/Total, Skills/XP, Kinetics, Energy, Move Points
and Equipment. They are bundled, available offline, and use the current character
levels for the Fitness calculation and next-level advice.

## Review evidence

`IronroadNativeReviewTests` navigates the production SwiftUI screen hierarchy in
an isolated Simulator profile and retains full-screen XCTest attachments. The
profile uses the existing sample skills and sample equipment; disconnected
workout/notification states are labelled in the report. These are real app
renders with test data, not HTML mockups or evidence of a physical install.

The qualification record and original PNGs live under
`design/reviews/2026-09-13-fitness-wiki-native/` when the run is complete.

The previous mockups remain design history on `codex/fitness-wiki-review`.
Only native screenshots are used to review this implementation. No merge,
production deployment or phone installation is part of this screenshot task.
