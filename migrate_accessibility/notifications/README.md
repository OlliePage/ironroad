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

## Notification overlay and level-up history (Task 4)

Stored in `NotificationOverlaySpokenText.swift.txt`. Line numbers are those before the removal, at commit `058928c8`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Bell and dismiss labels | "Notifications" with value "N unread"; "Dismiss notifications". | `Apps/iOS/PhoneNotificationOverlay.swift:17-18, 26, 41-42, 48-49` | 3b16991a | Notification inbox |
| Row label and value | Read each row as its congratulations text plus the date, then "Read" or "Unread". | `Apps/iOS/PhoneNotificationOverlay.swift:158-159` | 3b16991a | Notification inbox |
| Escape action | VoiceOver two-finger scrub closed the panel. | `Apps/iOS/PhoneNotificationOverlay.swift:132` | 3b16991a | Notification inbox |
| Reduce Motion transition and animation | A plain fade in 0.1 s instead of the scale-in. | `Apps/iOS/PhoneNotificationOverlay.swift:9, 56` | 3b16991a | Notification inbox |
| `HistoryCopy.spoken` | The whole row as a sentence group: "Congratulations! Chest 62. Also Back 64, Biceps 55. Power level 88." | `Apps/iOS/PhoneLevelUpSequence.swift:90-98` | 3b16991a | Notification inbox rows |
| `Gain.congratulations` | "Congratulations, you just advanced a/an <skill> level." (only spoken uses remained after the Watch change). Restored in the app after the final review, because master's lamp ritual result now shows it on screen; the `skillArticles` test came back with it. | `Apps/iOS/PhoneLevelUpSequence.swift:25-31` | 3b16991a | Level-up pages (iPhone) |

Tests removed: the `congratulations` and `spoken` assertions and `skillArticles` in `PhoneLevelUpSequenceTests`.
