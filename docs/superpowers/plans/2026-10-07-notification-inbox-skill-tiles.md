# Compact notification inbox with skill level transitions

Status: implementation authorised and completed on the draft branch; qualification recorded separately.
Roadmap: `nt-inbox-skill-tiles`. See [branch qualification](../../qa/2026-10-07-notification-inbox-skill-tiles.md).
App: Iron Road, `6817876444`, `uk.co.ollie.ironroad`.
Source inspected: `cdbaf02f36faa561af63daa0df9186c6ed1c95e6` on 7 October 2026.

A workout that raises several skills currently produces an inbox row with a
generic Skills icon and a truncated paragraph of levels. Replace that row with
compact, equally weighted skill tiles showing each recorded **before → after**
transition. The inbox remains a floating overlay with Home visible behind it.

## Selected direction and evidence

The owner preferred the skill-tile concept, then requested less screen space,
no singled-out Triceps/leading skill, and before-arrow-after levels matching the
rest of the app. The revised A2 concept was preferred on 7 October; this PR
records that direction for implementation.

- Submission: `testflight:local-apple:6817876444:AH8nWS8XRn3X1m8y9OEaohA`.
- Collector evidence SHA-256:
  `77f6f7f094cf953b66ed3dfe4a7b0db344d0525cbd193ae018888191a91a7f21`.
- Hash method: SHA-256 of Python sorted-key JSON containing submission attributes
  with screenshots/expiring URLs removed, relationships, and attachment
  index/status/SHA-256. Original fields remain private; the digest is opaque.
- Build 3574; iPhone screenshot reported 5 October 2026. Observed: a generic
  icon, one prominent skill and a two-line list ending in an ellipsis.
  The image was inspected; the issue has not been reproduced on a device here.
- Private collection reference: `ironroad-20261007-chat-01a11674`, report 7.
  All 17 submissions and attachments were collected completely.
- Preferred concept: `A2-compact-transitions.png`, private concept reference
  `ironroad-20261007-chat-01a1169e/notification-concepts`, SHA-256
  `d877c36de731336374af0fdf139b9466c4b87aec1787e06a0c98b9bdeb13bd19`.
  Exact prompts and provenance are preserved beside it. Raw feedback, tester
  identifiers, screenshots and local machine paths are not published in this PR.

The concept's before-level numbers are illustrative, each one lower than its
pictured final level. Never carry those values, generated lettering or
approximate anatomy into code. Use canonical skill assets and recorded receipt
values. The written rules here take precedence over generated pixels.

A bounded search covered all 349 PRs at initial collection, subsequent PRs
through #351, exact report/hash markers, source and relevant history.
[PR #313](https://github.com/OlliePage/ironroad/pull/313) remains an open draft for
the broader celebration system; it has design/docs, not this inbox implementation.
This plan neither replaces that work nor commissions banners, sounds, Watch
presentation or push-delivery changes. Other-session Settings, Home-copy and
inventory work is separate; do not edit that worktree.

## Current code and intended changes

References below are at the inspected commit.

| Source | Finding and change |
|---|---|
| [PhoneNotificationOverlay.swift](../../../app/sources/iOS/PhoneNotificationOverlay.swift), lines 105–151 | `rowCopy` and `notificationRow` render `HistoryCopy`, including a two-line `others` string. Route structured level-up outcomes to the new compact tile row; preserve the stored-copy fallback for other kinds and level-up items with no structured gains. |
| [PhoneNotificationOverlay.swift](../../../app/sources/iOS/PhoneNotificationOverlay.swift), lines 18–20, 45–99 | Panel height assumes 130 points per notification. Replace that estimate with layout driven by the visible content and a bounded scrolling region; retain controls, errors and Undo. |
| [PhoneLevelUpSequence.swift](../../../app/sources/iOS/PhoneLevelUpSequence.swift), lines 10–24, 55–70 | `Gain` already supplies subject, before and after; `gains(in:)` filters increases, orders skills by `Skill.allCases`, then appends Power from a complete progression snapshot. Reuse these facts without recomputing XP or levels. |
| [PhoneLevelUpSequence.swift](../../../app/sources/iOS/PhoneLevelUpSequence.swift), lines 74–118 | `historyCopy` deliberately leads with the biggest gain and flattens the rest. The new inbox view must not use this ordering/text for its skill tiles. Inspect callers before altering or removing this helper; preserve unrelated banners and pushes. |
| [SkillIcon.swift](../../../app/sources/Shared/SkillIcon.swift) | Reuse canonical per-skill artwork and sizing behaviour. Do not replace art or globally resize icons to fit this one view. |

### Layout and interaction

1. Keep the bell, floating stone/bronze panel and house typography. Tighten
   vertical padding and keep the unread count alongside the title. Mark all as
   read and Clear all retain their existing actions and usable hit areas.
2. A level-up notification has one modest congratulations heading and a
   two-column grid. Every raised skill has the same tile dimensions and visual
   weight, in Stats order. A tile contains its actual icon, full skill name,
   muted before value, visible arrow and highlighted after value.
3. Use recorded `Gain.before` and `Gain.after`. A multi-level jump displays its
   full range. Unchanged/decreased skills are excluded by the existing gain
   rules. Do not synthesise a prior level by subtracting one.
4. Power is a separate compact **Power level before → after** row, only when
   the recorded progression includes a Power increase. It has no muscle icon.
   Power-only notifications remain valid; legacy receipts without a complete
   progression snapshot show only the facts they contain.
5. Single-skill notices use the same compact tile language, without reserving
   four empty rows. Keep the date, unread distinction and whole-notification
   tap target. Opening still calls `inbox.openNotification(item)`; individual
   tiles do not create new destinations or acknowledge rewards.
6. For the eight-skill A2 case on a 402 × 874 point viewport, target an overlay
   at most half the screen height, with visible Home below. Treat this as a
   visual acceptance target, not a hard-coded height. Keep the panel inside the
   actual safe content area and leave the bell/actions reachable. Smaller
   screens and long histories may scroll; do not shrink text into illegibility.
   All raised skills must be reachable without ellipsis or dropped rows.
7. Preserve empty/loading/error presentation, read/unread persistence, clear
   and Undo, account isolation and outcome routing. Non-level-up rows and level-up items without structured gains retain
   their existing stored-copy rendering; do not show an empty grid. Keep only test identifiers; add no accessibility
   labels, traits, grouping, Dynamic Type or motion preference variants.

## Implementation sequence and acceptance

The owner selected option 2 (implementation) on 7 October 2026. The branch
continues as a draft PR; merge, release and feedback deletion remain separate.

- Extend [PhoneLevelUpSequenceTests.swift](../../../app/tests/iOS/PhoneLevelUpSequenceTests.swift)
  and relevant presentation tests to prove exact before/after facts, Stats
  ordering, equal treatment of tied/unequal jumps, Power-only and legacy
  receipt behaviour. Change expectations for the inbox deliberately without
  changing banner/push copy contracts.
- Add the compact inbox view, scoped to `PhoneNotificationOverlay.swift` or a
  small adjacent view if that keeps responsibilities clear. Address panel
  sizing with content/available-space rules; avoid event-count-only estimates.
- Add deterministic UI fixtures and captures covering one skill, eight skills,
  all supported raised skills, a multi-level jump, one- and two-digit levels, Power
  alone, skill-plus-Power, a level-up item with no structured gains, long names,
  empty inbox, and mixed notifications.
  Reuse the inbox interaction coverage in
  [IronroadInventoryNotificationTests.swift](../../../Tests/iOSUITests/IronroadInventoryNotificationTests.swift)
  and add focused cases where missing. Verify open, read, clear and Undo, and
  that every tile can be reached when scrolling.
- Run affected iPhone unit/UI tests and an iPhone build with supported external
  scratch/cache paths. Capture the reference viewport and a smaller supported
  iPhone. Compare against A2: compact footprint, equal emphasis, exact arrows
  and values, correct sprites, no clipping, and usable controls. Record actual
  device/simulator/OS and tested commit. Transport delivery is outside scope.
- When code becomes player-visible, add the appropriate short UK-English note
  to that day's `Apps/Shared/releases.json`. This plan-only PR adds none.
- Obtain independent code review, record checks and remaining device gaps,
  then update this PR. Do not merge, release, deploy or delete feedback without
  the corresponding owner authorisation. A merged plan is not a resolved bug.

No product decision blocks the plan. Exact tile metrics and narrow-screen
scrolling remain implementation qualification items; escalate only if readable
layout cannot meet the compactness direction.

## Original plan verification and limits

At the planning checkpoint this PR contained documentation and its roadmap claim. Validate local document links,
evidence/concept hashes, `git diff --check` and generated roadmap freshness.
No application tests or simulator runs are claimed for the plan. Keep the node
active as plan-only until implementing evidence exists; do not release it as
branch/merged/live on the strength of this document.
