# complications

The Watch complications' spoken sentence. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored
in `ComplicationSpokenText.swift.txt`. Line numbers are those before the removal, at the merge commit
`bc8c1cf9`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `WatchComplicationView.accessibilityText` and its modifiers | One sentence per reading: "Power level, 42. Last known reading. Updated 4 Oct 2026, 13:20." ("out of 100" for Energy; "unavailable. Open Ironroad to connect and refresh." with no reading). | `Apps/WatchComplicationSupport/WatchComplicationView.swift:132-136, 174-175` | 8e31a48b | Watch face complications |
| `WatchSkillComplicationView.accessibilityText` | The same for the skill complication: "Lowest skill, Chest, level 61." | `Apps/WatchComplicationSupport/WatchSkillComplicationView.swift:33-41` | 8e31a48b | Watch face complications |
