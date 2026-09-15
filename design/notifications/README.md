# Ironroad notification surface concepts

**Historical concepts, superseded on 9 September 2026.** The current
[notification contract](../../docs/superpowers/plans/2026-09-09-level-up-notification-channels.md)
uses one congratulations per raised skill at its final recorded level, with
that skill's icon and native notification dismissal. Combined level summaries
and notification Continue/Skip controls below are not the accepted design.
The [independent Watch work](../../docs/superpowers/plans/2026-09-09-independent-watch-workouts.md)
also replaces iPhone-directed recovery with native Watch connection and results.
The HTML boards remain concept history; use the current work orders and actual
app captures for implementation and review. The three raster exports retained
the retired brand and were removed from the current tree on 13 September 2026.
Git history preserves those original images; they were not edited into new
screenshots or presented as current evidence.

These boards turn the reference images into a production-shaped notification
system that uses Ironroad's existing stone, gold, pixel-art, app icon, and
RuneScape-inspired type. The UI is deterministic HTML/CSS and reuses checked-in
app assets; no generated text or third-party game artwork is baked into it.

## Recommendation

Ship the completed-workout outcome first:

1. When the app is backgrounded, show one native push per workout. A level-up
   outranks a normal XP summary; multiple skill gains are combined.
2. When the app is foregrounded, suppress the duplicate system banner and drop
   one stone banner into the app. Its tap target opens the exact stored outcome.
3. Add Energy and progression widgets next. They are a better home for state
   that remains useful for hours or days.
4. Do not ship a Live Activity on the current Hevy-completion data path.
   Ironroad receives no trustworthy start or live-state event, and Energy-
   adjusted XP is not authoritative until phone evidence or the server deadline
   terminalises it. A Live Activity is a separate future architecture in which
   Ironroad starts or owns the workout session.

This is completion-first, not necessarily instant: under the current private
Recovery Energy protocol, a closed iPhone may not submit evidence until it next
wakes or foregrounds. The accurate outcome waits for that claim or the server's
current 24-hour neutral fallback. A faster closed-app path would be a separate
best-effort background-push design, not a Live Activity.

This preserves the existing Phase 1 architecture in
`docs/superpowers/plans/2026-09-02-live-workout-notifications.md`, which already
requires one logical alert per workout, native system notification chrome, and
a single foreground banner.

## Production event matrix

| Event | Push default | In-app banner | Widget | Live Activity |
|---|---:|---:|---:|---:|
| Workout with milestone/level-up | Yes | Yes, if foreground | Recent result | No |
| Workout scored, no level | Yes | Yes, quieter treatment | Recent result | No |
| Personal best inside a workout | No separate push | Yes, after outcome | Optional | No |
| Energy restored after sleep | Opt-in morning summary | On next open | Primary | No |
| Energy low/exhausted | No | Contextual only | Primary | No |
| Decay warning | Future opt-in | Yes | At-risk skill | No |
| Bonus event/challenge | Future opt-in | Yes | Active event | No |
| Ironroad-owned tracked workout | No | Live HUD | No | Future architecture |
| Connection/fetch failure | No | Factual retry state | Never | No |

## Copy and behaviour rules

- One workout produces at most one visible alert. Suggested precedence:
  milestone level-up, ordinary level-up, ordinary XP summary, zero-XP
  diagnostic.
- Use exact, server-stored facts. Whole XP is easier to scan in notification
  copy; detail can retain full precision.
- Gold is reserved for level-ups and milestone moments. Green means healthy
  progress/Energy, red means depleted or destructive change, and blue/purple
  are informational achievements.
- No guilt language, streak threats, coaching, or invented loot. Say what
  happened and what a tap will open.
- Foreground banners last no more than four seconds, remain tappable, respect
  Reduce Motion, and are available immediately without waiting for animation.
- A notification tap deep-links to its immutable workout outcome. A failed
  detail fetch keeps the alert factual and offers retry; it never fabricates a
  result.

## Swappable content contract

Scoring emits typed facts; it never writes user-facing prose. At Energy
terminalisation, one canonical presenter combines closed category/route rules
with an injected, versioned content catalogue for title, body, safe icon token,
and action label. It freezes the result as one presentation snapshot. Native
push, the foreground banner, the outcome inbox, and the Watch surface all
consume that same snapshot.

Changing voice or wording therefore means replacing the catalogue and bumping
its version. It does not require edits to XP rules, Energy finalisation,
persistence ordering, APNs transport, or channel-specific views. Existing
outcomes retain the copy with which they were created; only future outcomes use
the new catalogue.

## Files

- `notification-surfaces.html` — all three boards; add
  `?board=level-up`, `?board=live`, or `?board=push` for one 1600×1000 artboard.
- Original raster exports are preserved in Git history before the
  13 September 2026 brand cleanup. Open the corresponding HTML board above
  for the maintained concept presentation.

## Platform fit

Apple describes Live Activities as a way to follow an ongoing task or event
with a defined start and end, ideally within eight hours. Apple also advises
against using them for promotions. HealthKit live workout state comes from an
`HKWorkoutSession` the app creates and owns; observer queries react after data
is saved to the HealthKit store. Widgets are intended for glanceable, relevant
information, and the system owns the abbreviated notification banner even when
an app supplies a custom expanded notification interface.

Primary references:

- <https://developer.apple.com/design/human-interface-guidelines/live-activities>
- <https://developer.apple.com/design/human-interface-guidelines/widgets/>
- <https://developer.apple.com/documentation/usernotificationsui/customizing-the-appearance-of-notifications>
- <https://developer.apple.com/documentation/healthkit/hkworkoutsession>
- <https://developer.apple.com/documentation/healthkit/hkobserverquery>
