# Watch-native visual direction · 9 September 2026

Ollie supplied [reference one](watch_concept.png) and
[reference two](watch_concept_2.png) while asking for Ironroad to feel crafted for
the Watch. The original images are saved unchanged.

The accepted visual direction is dark charcoal, fine bronze outlines, restrained
warm gold, rich pixel icons, compact navigation and glanceable progress. The
workout dashboard applies it to actual Stats, Results, Workouts and Settings.
Native text entry, scrolling, Back and notification dismissal remain available.
Larger text uses flowing layouts with full labels.

Ollie subsequently reaffirmed the existing **seven-cell slotted honeycomb** from
`320a2e5`. Its equal hexagons, shared seams, two-axis panning and centred Home
anchor take precedence over the four-button arrangements in these images.
`WatchHoneycombLauncher.swift` shares that geometry between workout home and
Journey. These references refine materials; they do not reset the launcher.

The illustrated avatar, resource values, health claims, XP rates and new skill
names are concept content. Current mechanics remain governed by the app spec.
The dashboard displays the recorded total skill level and server result count.

Implementation and verification:
[dashboard work order](../../../docs/superpowers/plans/2026-09-09-watch-workout-dashboard.md),
[materials and layout work order](../../../docs/superpowers/plans/2026-09-09-watch-workout-style.md).
