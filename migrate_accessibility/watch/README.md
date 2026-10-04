# watch

Removed from the Apple Watch app on 4 October 2026 (node `sh-remove-accessibility`). Line numbers are those before
the removal, at commit `9828b56c`. The Watch app now caps text once at its root (`IronroadWatchApp.swift`,
`.dynamicTypeSize(...DynamicTypeSize.large)`, applied so pushed destinations and the outcome sheet are covered),
so every larger-text layout below can no longer occur and its default branch is the only one left.

Files: `WatchSpokenText.swift.txt` (VoiceOver labels, values, hints, actions), `WatchReduceMotion.swift.txt`
(Reduce Motion variants), `WatchLargeText.swift.txt` (larger-text layout branches).

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Home screen labels | "View equipped character"; "Chest, level 85" on each skill tile. | `WatchCharacterHomeScreen.swift:31, 46` | 294fe0e4 | Home |
| Launcher labels | Named the grid ("Navigation grid"), the re-centre button and its hint. | `WatchHoneycombLauncher.swift:41, 67-68` | 294fe0e4 | Launcher |
| Launcher tile label, value and hint | Home read as "Home, Power level N", Results as "Results, N unread at last check", each with "Opens ...". | `WatchWorkoutDashboard.swift:116-119, 156-160` | 294fe0e4 | Launcher |
| Status line `full` text | The long form of the status under the launcher ("Saved levels. Refresh to update."). | `WatchWorkoutsRootScreen.swift:80, 90, 113-123` | 294fe0e4 | Launcher |
| Resource chips | Read each chip as "Hitpoints, 42" and the compact bar as one sentence, with "Opens resource details". | `WatchResourceIsland.swift:45, 60, 67-69` | 294fe0e4 | Home, Resources |
| Inventory slot label, hint and actions | "Slot 3, Ironbound Barbell"; "Drag to arrange" / "Tap to place selected item"; the "Pick up to move", "Cancel move" and "Place selected item here" actions, the only non-visual way to reorder. | `WatchEquipmentScreens.swift:132-136, 159-161, 174-179, 188-193, 223-224` | 294fe0e4 | Inventory |
| Equipment slot label | "Weapon, empty" or the item's name. | `WatchEquipmentScreens.swift:472` | 294fe0e4 | Equipment |
| `WatchCharacterArtwork.description` | Described the portrait ("holding the equipped Ironbound Barbell" or "with no weapon equipped"). | `WatchMasterStyle.swift:119-121, 131` | 294fe0e4 | Home, Equipment |
| Skill, workout and XP labels | "Chest, 374 XP"; "Workout title, 497 XP"; "374 XP gained" or "Not scored"; "Opens Chest progress and XP history". | `WatchSkillGridScreen.swift:94-96, 184, 356-358, 874` | 294fe0e4 | Skills, Adventure Log |
| Stats card and detail header labels | "Total level 151"; "33,128 XP gained". | `WatchWorkoutStyle.swift:129, 199` | 294fe0e4 | Home, Workout detail |
| `WatchOutcomeSkillAwardRow.spokenLabel` and other result labels | "Chest, plus 374 XP, boosted by muscle memory, times 2"; "Close result"; the stats row "level 5 to 6, plus 120 current XP". | `WatchWorkoutOutcomeScreen.swift:20-23, 94, 203, 399-401` | 294fe0e4 | Workout result |
| Level-up label | "Congratulations ... your level is now N", replacing the visible text. | `WatchLevelUpDialog.swift:36-37` | 294fe0e4 | Level-up result |
| Reduce Motion | Honeycomb re-centre without animation; level-up rays lit at once; an Energy preview. | `WatchHoneycombLauncher.swift:12, 54`, `WatchLevelUpDialog.swift:43-71`, `WatchEnergyDetailScreen.swift:126` | 294fe0e4 | Launcher, Level-up, Energy |
| Larger-text layouts | Stacked or single-column versions of Home, the launcher, Inventory, Skills and the headers above .xLarge. | see `WatchLargeText.swift.txt` | 294fe0e4 | many |

Also removed with no stored code: `.accessibilityHidden(true)` on decorative art and `.accessibilityElement(children:)`
grouping on cards and rows throughout the Watch app, `.accessibilityAddTraits(.isHeader)` on headings,
and the `--watch-proof-large-text` / `--watch-proof-reduce-motion` DEBUG proof flags.
Past design review captures under `design/reviews/` still name those flags; they are history and were left alone.

Behaviour notes: removing `.accessibilityElement(children: .ignore/.contain/.combine)` changes how an
`.accessibilityIdentifier` attaches (to the container or to its children) on the cards that carried both.
The Watch tests that rendered large-text sizes (equipment, workout style, notification, muscle-memory rows) now render
the normal sizes only, and the inventory cell test checks the single 48 pt cell height.

## Text scaling left after the first pass (final review)

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `@ScaledMetric(relativeTo: .title2) private var iconSide: CGFloat = 65` | Grew the level-up icon with text size (it was already clamped to 48 or 60 pt). Now a fixed 65 before that clamp. | `Apps/watchOS/WatchLevelUpDialog.swift:40` | final-review fixes | Watch level-up |
| `@ScaledMetric(relativeTo: .caption2) private var tagFontSize: CGFloat = 10` | Grew the muscle-memory tag on each outcome row with text size. Now a fixed 10 pt. | `Apps/watchOS/WatchWorkoutOutcomeScreen.swift:10` | final-review fixes | Watch workout outcome |
