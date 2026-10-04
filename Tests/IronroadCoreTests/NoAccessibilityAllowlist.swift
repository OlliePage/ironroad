import Foundation

/// Accessibility code that has not been removed yet (see `NoAccessibilityScanTests`).
/// One row per distinct line: reason, count, path, trimmed line, tab separated.
/// Regenerate nothing by hand: a removal task deletes the rows it clears.
enum NoAccessibilityAllowlist {
    struct Entry { let reason: String; let count: Int; let path: String; let line: String }

    static let entries: [Entry] = table.split(separator: "\n").map { row in
        let fields = row.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        return Entry(reason: fields[0], count: Int(fields[1])!, path: fields[2], line: fields[3])
    }

    private static let table = #"""
    Permanent: the iOS root text-size cap and the VoiceOver note's own cap (presented outside the root)	2	Apps/iOS/IronroadApp.swift	.dynamicTypeSize(...DynamicTypeSize.large)
    Permanent: the Watch root text-size cap, at the Watch's own default size	1	Apps/watchOS/IronroadWatchApp.swift	.dynamicTypeSize(...DynamicTypeSize.xLarge)
    Permanent: the Watch level-up long look's text-size cap (its own scene, outside the Watch root)	1	Apps/watchOS/WatchLevelUpNotification.swift	.dynamicTypeSize(...DynamicTypeSize.xLarge)
    Permanent: the Skills widget pinned to one text size (separate process)	1	Apps/SkillsWidgets/IronroadSkillsWidget.swift	.dynamicTypeSize(.large)
    Permanent: the notification extension text-size cap (separate process)	1	Apps/NotificationSupport/LevelUpNotificationContentController.swift	.dynamicTypeSize(...DynamicTypeSize.large)
    Permanent: the one VoiceOver-running read behind the one-time pointer	1	Apps/iOS/IronroadApp.swift	let running = UIAccessibility.isVoiceOverRunning
    """#
}
