# shell

The iPhone shell's spoken text, VoiceOver focus and hiding, and its Reduce Motion variants. Removed on 4 October
2026 (node `sh-remove-accessibility`); stored in `PhoneShellSpokenText.swift.txt`. Line numbers are those before the
removal, at commit `058928c8`. The shell is unchanged for a player with the settings off.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Tab rail label, value, hint, trait | Named each tab; "Selected"; "Visitor waiting" on Quests; "Locked" on the map; "Opens <tab>" / "Closes this panel". | `Apps/iOS/PhoneRootScreen.swift:1468-1482` | 3b16991a | Top and bottom rails |
| `@AccessibilityFocusState focusedTab` and its writes | Returned VoiceOver focus to the tab after a panel or a Roadwarden visit closed. | `Apps/iOS/PhoneRootScreen.swift:84, 318, 338, 360, 498-500, 859, 1423, 1482` | 3b16991a | Shell |
| Hidden and container flags on the world, panels and overlays | Kept VoiceOver off the world while a panel was open and off retained panels that were not selected. | `Apps/iOS/PhoneRootScreen.swift:259, 296, 303-304, 392, 753, 949-950, 1197` | 3b16991a | Shell |
| Labels | "Dismiss Power guide", "Opening the fight", "Walking", "N unread notifications", "Open notifications", "Closed iron gate. The world is not yet available.", resource island "title, value". | `Apps/iOS/PhoneRootScreen.swift:370, 1093, 1150, 1509, 1542, 1593-1594, 1718` | 3b16991a | Shell |
| Reduce Motion in the banner and transitions | A fade instead of the slide in, a 0.2 s ease instead of the snappy spring. | `Apps/iOS/PhoneRootScreen.swift:66, 417, 427, 431-432` | 3b16991a | Outcome banners |
| Pause curtain Reduce Motion and proof flags | The curtain's motion switch and the proof screen's `--pause-curtain-reduce-motion`, `--pause-curtain-largest-text`, destination label and hidden flags. | `Apps/iOS/PhonePauseCurtain.swift:18, 63, 76-157`; `Apps/iOS/PhonePauseCurtainProof.swift:12-147` | 68401f24 | Pause curtain |
