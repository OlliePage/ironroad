# notifications

The level-up notice's larger-text layout and its re-fit on a text size change. Removed on 4 October 2026
(node `sh-remove-accessibility`); stored in `LevelUpNoticeLargeText.swift.txt`. Line numbers are those before
the removal, at the merge commit `bc8c1cf9`. The normal layout (icon beside the copy) stays.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Accessibility-size branch in `LevelUpNotice.body` | Stacked the icon above the copy at accessibility text sizes. | `Apps/NotificationSupport/LevelUpNotice.swift:19-30` | 8e31a48b | Level-up notification (expanded) |
| Title and body line limits | Title on one line, scaled to half, and an unlimited body at those sizes. | `Apps/NotificationSupport/LevelUpNotice.swift:51-52, 57` | 8e31a48b | Level-up notification (expanded) |
| `.accessibilityElement(.combine)` | Read the whole notice as one element. | `Apps/NotificationSupport/LevelUpNotice.swift:37` | 8e31a48b | Level-up notification (expanded) |
| `registerForTraitChanges` for the content size category | Re-fitted the expanded notification when the text size changed. | `Apps/NotificationSupport/LevelUpNotificationContentController.swift:28-31` | 8e31a48b | Level-up notification (expanded) |

Test removed: `testLargerTextReflowsOneFinalSkillLevelAndUpdatesPreferredHeight` in
`LevelUpNotificationContentTests`.
