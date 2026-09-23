# Skills complication renders · September 23, 2026

Native SwiftUI `ImageRenderer` exports of the shipping `WatchSkillComplicationView`,
produced by `WatchSkillComplicationTests.exportTokens` on the watchOS 26.5
Simulator (Apple Watch Series 11, 46 mm). They use fixture readings, not account
data, and are drawn against an explicit black background so transparent art
cannot pass as a filled disc.

- `contact-44.png`: the circular token at 44 points (shown at 3× nearest-neighbour).
  Rows are full colour, tinted and Always On; columns are Chest 33, Prayer 7, a
  four-digit Total level 1234, Lowest skill (Calves 4) and an unavailable Lowest
  skill. The 34- and 40-point exports are written by the same test.
- `sheet-colour.png` and `sheet-tinted.png`: circular, rectangular and inline slots
  for the same five states. Rectangular skill slots carry in-level progress; total
  level has none. Inline slots add a short name because they cannot show the art.

Skill tiles are the existing `SkillIcons.xcassets` pixel art and Total level uses the
existing `NavSkills` art, each bounded to 56 pixels before WidgetKit receives it,
with the same luminance-in-alpha mask as the Power weapon on tinted faces. The
simulator's tinted rendering approximates a face tint with the token gold; the
physical face applies its own colour. These exports do not establish physical
face acceptance, which remains Ollie's check on his watch.
