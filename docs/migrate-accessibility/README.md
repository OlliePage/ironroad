# Accessibility code for the other app

Ironroad carries no accessibility code. The owner decided on 4 October 2026 that a separate
VoiceOver-native app will serve that audience, so VoiceOver labels, values, hints, grouping, hidden
flags, actions, traits and focus, Dynamic Type layout branches, and Reduce Motion / Reduce
Transparency variants are being removed from this app. `.accessibilityIdentifier` stays, because the
UI tests use it.

What stays: the default branch of every removed variant (normal animation, normal layout); one
text-size cap per separately running piece of the app (listed under "The guard" below); and a one-time
sheet, "Ironroad for VoiceOver", shown when VoiceOver is running at launch
(`game/sources/IronroadCore/ScreenReaderPointer.swift`). `UIAccessibility.isVoiceOverRunning` is the only
accessibility read left in the apps.

## Convention

Anything worth keeping for the VoiceOver-native app (spoken-text helpers and the logic behind them)
is moved here rather than deleted, one subfolder per feature:

- `docs/migrate-accessibility/<feature>/`, for example `skills/`, `diaries/`, `fights/`, `celebrations/`,
  `shell/`, `watch/`, `lamp-ritual/`, `first-run/`.
- Removed Swift is stored as `<name>.swift.txt`, so nothing compiles it.
- Each subfolder has a `README.md` listing every piece it holds: what it did for the player in one
  sentence, its original file and line, the commit that removed it, and the screen it belonged to.

## The guard

`game/tests/IronroadCoreTests/NoAccessibilityScanTests.swift` fails on any accessibility API under
`app/sources/`, `app/tests/`, `app/tests/iOSUITests/` and `game/sources/IronroadCore` that is not listed in
`game/tests/IronroadCoreTests/NoAccessibilityAllowlist.swift`. A row with no matching code also fails, so
whoever removes one of those lines must delete its row. Every row is permanent; there are six:

| Row | Where | Why it stays |
|---|---|---|
| iOS root text-size cap, `...large` (counted twice: the root and the VoiceOver note) | `app/sources/iOS/IronroadApp.swift` | The app is drawn at one text size range. The note is presented from outside the root, so it carries its own cap. |
| Watch root text-size cap, `...xLarge` | `app/sources/watchOS/IronroadWatchApp.swift` | The Watch's default on 44 mm and larger cases, the size its screens were approved at. |
| Watch level-up long look cap, `...xLarge` | `app/sources/watchOS/WatchLevelUpNotification.swift` | The long look is its own scene, outside the Watch root. |
| Skills widget pinned to `.large` | `app/sources/SkillsWidgets/IronroadSkillsWidget.swift` | The widget runs in its own process; its fixed layouts neither grow nor shrink. |
| Notification extension cap, `...large` | `app/sources/NotificationSupport/LevelUpNotificationContentController.swift` | The extension runs in its own process. |
| The one VoiceOver-running read | `app/sources/iOS/IronroadApp.swift` | Decides whether to show the one-time VoiceOver note. |
