# migrate_accessibility

Ironroad carries no accessibility code. The owner decided on 4 October 2026 that a separate
VoiceOver-native app will serve that audience, so VoiceOver labels, values, hints, grouping, hidden
flags, actions, traits and focus, Dynamic Type layout branches, and Reduce Motion / Reduce
Transparency variants are being removed from this app. `.accessibilityIdentifier` stays, because the
UI tests use it.

What stays: the default branch of every removed variant (normal animation, normal layout); a single
text-size cap at each app root (`.dynamicTypeSize(...DynamicTypeSize.large)` on iOS and watchOS); and
a one-time sheet, "Ironroad for VoiceOver", shown when VoiceOver is running at launch
(`Sources/IronroadCore/ScreenReaderPointer.swift`). `UIAccessibility.isVoiceOverRunning` is the only
accessibility read left in the apps.

## Convention

Anything worth keeping for the VoiceOver-native app (spoken-text helpers and the logic behind them)
is moved here rather than deleted, one subfolder per feature:

- `migrate_accessibility/<feature>/`, for example `skills/`, `diaries/`, `fights/`, `celebrations/`,
  `shell/`, `watch/`, `lamp-ritual/`, `first-run/`.
- Removed Swift is stored as `<name>.swift.txt`, so nothing compiles it.
- Each subfolder has a `README.md` listing every piece it holds: what it did for the player in one
  sentence, its original file and line, the commit that removed it, and the screen it belonged to.

## The guard

`Tests/IronroadCoreTests/NoAccessibilityScanTests.swift` fails on any accessibility API under
`Apps/`, `AppsTests/` and `Tests/iOSUITests/` that is not listed in
`Tests/IronroadCoreTests/NoAccessibilityAllowlist.swift`. Each row names the task that removes it, and
a row with no matching code also fails, so every removal deletes its rows. The list may only shrink.
When removal is finished, the only rows left are the "Permanent" ones: the two root text-size caps and
the VoiceOver-running read.
