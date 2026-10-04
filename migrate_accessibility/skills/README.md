# skills

Spoken text for the skill grid and skill page, and the decay-forecast warning string. Removed from Ironroad
on 4 October 2026 (node `sh-remove-accessibility`); stored in `SkillSpokenText.swift.txt` for the
VoiceOver-native app. Line numbers are those before the removal, at the commit that merged `origin/master`
into the branch (`bc8c1cf9`).

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `SkillProgressBar.levelDescription` | Said a level aloud: "level 61", or "level 58 of a base 61" while a fight has the skill drained or boosted. | `Apps/Shared/PixelIcon.swift:361` | 227d8c88 | Skills grid, skill page, Watch skills grid |
| `SkillProgressBar.accessibilityValue` | Said how far through the level the bar is ("42 per cent to level 62", or "maximum level"). | `Apps/Shared/PixelIcon.swift:366` | 227d8c88 | Skills grid, skill page, Watch skills grid |
| `PhoneSkillTile` label, value and `accessibilityValue` | One spoken sentence per tile: skill and level, then progress, days to decay, pet obtained, and the forecast warning. | `Apps/iOS/PhoneSkillGridScreen.swift:120-131` | 227d8c88 | iPhone Skills grid |
| `WatchSkillTile` label, value and `accessibilityValue` | The same for the Watch tile, with "Mastered" at level 99. | `Apps/watchOS/WatchSkillGridScreen.swift:226-234` | 227d8c88 | Watch Skills grid |
| Skill page hero label and value | Named the skill, level and XP to the next level, with the progress value. | `Apps/iOS/PhoneSkillDetailScreen.swift:171-178` | 227d8c88 | iPhone skill page |
| `SkillDecayWarning.accessibilityText` | Returned the decay-forecast sentence for VoiceOver. | `Apps/Shared/PreviewSkillState.swift:9` | 227d8c88 | Skills grid (both devices) |
| `SkillDecayForecastContent.warning` | "Drops a level within 48 hours unless you practise": the only place this sentence existed; sighted players see only the arrow icon. Also had a display-copy registry entry (`skillDecayForecast`). | `Sources/IronroadCore/SkillDecayForecast.swift:69-74`, `Sources/IronroadCore/DisplayCopyRegistry.swift:132-134` | 227d8c88 | Skills grid (both devices) |

Tests removed with these: `SkillProgressBarAccessibilityTests`, `forecastMarkerAccessibility` (phone and
Watch), the `warningCopy` and `warningCopyIsDefinite` tests, and the `accessibilityText` assertions in
`WorkoutReadModelTests` and `WatchOutcomeReducerTests`. The decision they guarded (no decay string may hedge
with "may", "might" or "could") is in the doc comment kept in the `.swift.txt`.

Also, from the iPhone screens (task 5): Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in `SkillScreensSpokenText.swift.txt`. Line numbers are those before the removal, at commit `dfe677d4`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Ledger row, set row, fact and key labels and hints | Spoke each XP ledger entry, set row, XP fact, set-key legend and retry buttons, with hints about opening the award receipt; `accessibilityLabel` helpers built the row sentences. | `Apps/iOS/PhoneSkillDetailScreen.swift:170, 186, 363, 405, 434, 454, 544, 696, 769, 782-790, 845-850, 880-885, 1108, 1199-1204, 1260, 1440-1441, 1458, 1509-1526, 1589, 1601, 1632-1633, 1667-1670, 1793` | dbeb4424 | Skill detail, XP ledger, set ledger |
| Lift row grouping | Combined each lift row into one spoken element. | `Apps/iOS/PhoneSkillLiftsSection.swift:216` | dbeb4424 | Skill detail, lifts |
| Lift record grouping | Grouped the record headline and the rows. | `Apps/iOS/PhoneLiftRecordScreen.swift:148, 188, 339, 350` | dbeb4424 | Lift record |
| Clear search label | Named the clear-search button. | `Apps/iOS/PhoneLogLiftsSection.swift:270` | dbeb4424 | Log lifts |
| Standards headers and grouping | Marked section titles as headers, combined each standard row and hid the progress bar. | `Apps/iOS/PhoneStrengthStandardsView.swift:14, 63, 121, 149, 165` | dbeb4424 | Strength standards |
| Weight field label | Named the weight field "Weight (kg)" and grouped the panel. | `Apps/iOS/PhoneBodyMassScreen.swift:92, 161` | dbeb4424 | Body mass |
| Mindful award grouping | Combined the award details into one spoken element. | `Apps/iOS/PhoneMindfulAwardDetailScreen.swift:98` | dbeb4424 | Mindful award detail |

## Text scaling left after the first pass (final review)

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `@ScaledMetric(relativeTo: .caption) private var labelSize = 16.0` | Grew the skill tile's name with the player's text size. Now a fixed 16 pt, the default-size value. | `Apps/iOS/PhoneSkillGridScreen.swift:81` | final-review fixes | Skills grid |
