# home

The Home tab's spoken summaries, Energy card and fitness guide text, plus the Dynamic Type layout branches. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in `HomeScreensSpokenText.swift.txt`. Line numbers are those before the removal, at commit `dfe677d4`. The screens are unchanged for a player with the settings off.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Headline, route, skill preview, workout card, attribution and connection summaries | Spoke the Power headline, each skill route's gain, skill preview, latest-workout Energy cost, attribution rows and the connection badge; `accessibilityText` helpers built the longer ones. | `Apps/iOS/PhoneHomeScreen.swift:122, 128-129, 136, 222, 233-234, 290, 383, 398-399, 536-545, 633-636, 675, 759-762, 860-861, 881-895` | dbeb4424 | Home |
| Energy card summary | Spoke "Energy, N of 100, band" with the latest Energy change and the hint "Opens Energy history and explanation" (`accessibilityText`). | `Apps/iOS/PhoneEnergyCard.swift:92-94, 117-136` | dbeb4424 | Home, Energy card |
| Energy detail row labels | Spoke the balance, each ledger entry, the empty state, the refresh error and the sleep recovery card. | `Apps/iOS/PhoneEnergyDetailScreen.swift:30, 92-95, 116-118, 164-167, 188, 216-219` | dbeb4424 | Energy detail |
| Fitness guide route label and wide-text width | Spoke each route ("Chest, gain 3 levels, from 10 to 13"); at accessibility text sizes the guide card was 310 pt wide instead of 264 pt. | `Apps/iOS/PhoneFitnessGuide.swift:25, 31, 57, 67-68, 82, 97, 127` | dbeb4424 | Power guide popover |
| Skill grid hints and large-text grid | Hints for the Power button and each skill tile; at accessibility text sizes the grid had 2 columns and 116 pt rows instead of 3 columns and 64 pt. | `Apps/iOS/PhoneSkillGridScreen.swift:10, 14, 16, 27, 43, 116, 119` | dbeb4424 | Skills grid |
