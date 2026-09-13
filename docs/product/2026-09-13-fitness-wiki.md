# Native Fitness and Wiki review

Ollie selected the compact **A — Dark Panel** level-up guide and asked for real
app screenshots from automated test suites before reviewing the result.

## Design contract

- Wiki is a ninth permanent iPhone tab, appended to the top row after Equipment.
  Skills, Quests, Inventory, Equipment and all four lower tabs remain in order.
- Home puts next-level guidance to the right of its Fitness number, visible
  without a tap. Skills keeps the selected small dark panel and no chevron.
  Both show up to three suggested, independently sufficient skill gains,
  with a clear “All routes & how it works” link into the Fitness Wiki article.
- Skills uses a small centred Total level footer and has no resource island.
  Returning to Skills continues to reset to its overview.
- Equipment is excluded from the redesign. Its source, worn-slot layout,
  bonuses and equipment behaviour remain unchanged. The shell omits its
  Fitness island entry on Equipment, following Ollie's explicit instruction.
- Settings has a compact overview of Body weight, Sleep recovery, Notifications,
  Connection and Workout diagnostics. Connection details and alert controls live
  on their own pages. Body weight uses the same in-content Back treatment and
  inset material as the other Settings pages. The Settings tab has no status dot.
  Saving connection details, key handling and notification actions are unchanged.
- The Watch keeps its existing destinations. No Wiki tab or new guide is added
  to the Watch in this phone review.

## Mechanics

The existing `HeadlineNumbers.fitnessLevel` calculation is unchanged. The new
`FitnessLevelGuide` calls it for proposed level increases and finds the smallest
sufficient increase in each skill, limited to level 99. It sorts those routes by
required gain, preserving skill order for ties. Missing skills start at level 1.
The compact guide shows three suggested routes; the Wiki shows all available routes.
All fifteen skills contribute, including Chest and Prayer. Level-99 skills still
contribute to the current score, but are excluded from further-gain suggestions.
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

## Equipment capacity question

The production catalogue and `EquipmentSlot` currently support only the
Ironbound Barbell / weapon slot. Ten visible sockets are placeholders, and the
bonus summary and item card currently read that one weapon. A native screenshot
with eleven real items would therefore be misleading; there is no supported
full-loadout state to seed yet.

A future design needs to keep the worn-slot layout, show combined applicable
boosts in the skill summary, and reveal one selected item's details at a time.
That is a proposal for Ollie's design review, not an implemented change or a
newly chosen bonus-stacking formula. No Equipment source is changed here.

## Approved release

Ollie approved the native screenshots for merge and device release, with the
six temporary coin/pouch art samples removed. Inventory now displays only the
real Kinetics stack and owned unequipped items. Its 28 slots, saved positions,
coin-stage thresholds, finger dragging and Watch arrangement sync are retained.
The temporary projection code is removed rather than left enabled in Debug-signed
device builds. Earlier screenshot galleries containing samples are design history.
