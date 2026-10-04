# adventure-log

The Adventure Log's spoken row, set and drop descriptions, and its hidden decorations. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in `AdventureLogSpokenText.swift.txt`. Line numbers are those before the removal, at commit `dfe677d4`. The screens are unchanged for a player with the settings off.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Row labels, hints, grouping and hidden icons | Read each workout, exercise, set, XP badge, attribution tile, drop casket and drop item as one sentence ("Chest, 374 XP, ...", "Opens set-by-set XP", "Unopened session drop"), and hid the decorative icons. The `accessibilityLabel` helpers on the workout row, set row and XP badge built those sentences. | `Apps/iOS/PhoneAdventureLogScreen.swift:265, 434-437, 506-508, 533-546, 607, 835, 844, 871, 923-926, 1092-1096, 1231-1240, 1389, 1397, 1448, 1479-1480, 1509-1517, 1549, 1595-1598, 1620, 1663, 1690, 1756, 1931-1932, 1963, 2067, 2105-2106` | dbeb4424 | Adventure Log, workout detail, set detail, drop sheet |
| Item log tile label | Said "Name, obtained N times" or "Name, not yet obtained". | `Apps/iOS/PhoneItemLogScreen.swift:49, 51, 71-74, 126` | dbeb4424 | Item log |

Master's b90e7797 ("Workout detail drops the settled XP notice") moved the pending XP notice into
`PhoneWorkoutXPContext.processingNotice` and brought back its `.accessibilityElement(children: .combine)`, which
read the headline and explanation as one sentence. It was removed again when this branch merged master after the
final review, and is stored at the end of `AdventureLogSpokenText.swift.txt`.
