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
    Permanent: the iOS root text-size cap	1	Apps/iOS/IronroadApp.swift	.dynamicTypeSize(...DynamicTypeSize.large)
    Permanent: the Watch root text-size cap	1	Apps/watchOS/IronroadWatchApp.swift	.dynamicTypeSize(...DynamicTypeSize.large)
    Permanent: the Skills widget text-size cap (separate process)	1	Apps/SkillsWidgets/IronroadSkillsWidget.swift	.dynamicTypeSize(...DynamicTypeSize.large)
    Permanent: the notification extension text-size cap (separate process)	1	Apps/NotificationSupport/LevelUpNotificationContentController.swift	.dynamicTypeSize(...DynamicTypeSize.large)
    Permanent: the one VoiceOver-running read behind the one-time pointer	1	Apps/iOS/IronroadApp.swift	let running = UIAccessibility.isVoiceOverRunning
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/AvatarRuntimeProofUITests.swift	app.launchArguments = ["--ironroad-avatar-proof", "--ironroad-avatar-proof-reduce-motion"]
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/AvatarRuntimeProofUITests.swift	capture("05-reduce-motion-asymmetric", app)
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/AvatarRuntimeProofUITests.swift	func testReduceMotionKeepsGrowthInteractiveWithoutMovement() {
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadEquipmentDiscoveryUITests.swift	"--ironroad-equipment-discovery-reduce-motion"]
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadEquipmentDiscoveryUITests.swift	func testSixFindsRenderTheirNamesRarityAndBenefitsWithReduceMotion() {
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadRoadwardenAcceptanceTests.swift	capture("largest-text-reduced-motion-challenge")
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadRoadwardenAcceptanceTests.swift	capture("largest-text-reduced-motion-pending")
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadRoadwardenAcceptanceTests.swift	capture("largest-text-reduced-motion-quiet")
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadRoadwardenAcceptanceTests.swift	if largestText { app.launchArguments.append("--roadwarden-largest-text") }
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadRoadwardenAcceptanceTests.swift	if reduceMotion { app.launchArguments.append("--roadwarden-reduce-motion") }
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadRoadwardenAcceptanceTests.swift	launch(beat: "challenge", largestText: true, reduceMotion: true)
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadRoadwardenAcceptanceTests.swift	launch(beat: "pending", largestText: true, reduceMotion: true)
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadRoadwardenAcceptanceTests.swift	launch(beat: "quiet", largestText: true, reduceMotion: true)
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadRoadwardenAcceptanceTests.swift	private func launch(beat: String, largestText: Bool = false, reduceMotion: Bool = false) {
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadUISmokeTests.swift	app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/IronroadUISmokeTests.swift	func testCollectionsRoutesAtLargestAccessibilityTextSize() {
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/PhoneDiaryCelebrationUITests.swift	if reduceMotion { environment["IRONROAD_DIARY_CELEBRATION_REVIEW_REDUCE_MOTION"] = "1" }
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/PhoneDiaryCelebrationUITests.swift	private func launch(kind: String, ms: Int? = nil, reduceMotion: Bool = false) {
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/PhonePauseCurtainUITests.swift	attach(app, "shell-largest-text")
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/PhonePauseCurtainUITests.swift	let app = launch(["--pause-curtain-largest-text", "--pause-curtain-reduce-motion"])
    Task 6: UI tests and launch flags	1	Tests/iOSUITests/PhonePauseCurtainUITests.swift	let app = launchShell(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    """#
}
