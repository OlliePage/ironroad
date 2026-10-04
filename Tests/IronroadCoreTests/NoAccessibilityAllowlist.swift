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
    Task 5: iOS part B	3	Apps/iOS/DiaryCelebrationPixelArt.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/DiaryFireworksView.swift	.accessibilityHidden(true)
    Task 5: iOS part B	4	Apps/iOS/EquipmentSurfacePrimitives.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneActivityReceiptView.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	2	Apps/iOS/PhoneActivityReceiptView.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	10	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	4	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	5	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityHint("Opens exercises and set XP")
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityHint("Opens metrics and skill XP")
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityHint("Opens set-by-set XP")
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityHint("Opens the stored workout result")
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityHint("Opens this workout's drop and adds it to your inventory")
    Task 5: iOS part B	4	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityLabel(
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityLabel("\(name), \(stack.quantity)")
    Task 5: iOS part B	3	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityLabel(accessibilityLabel)
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityLabel(emptyMessage)
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	.accessibilityLabel(isOpening ? "Opening session drop" : "Unopened session drop")
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	Image(systemName: icon).font(.title2).accessibilityHidden(true)
    Task 5: iOS part B	3	Apps/iOS/PhoneAdventureLogScreen.swift	private var accessibilityLabel: String {
    Task 5: iOS part B	1	Apps/iOS/PhoneBagItemDetail.swift	.font(.system(.title, design: .serif).bold()).accessibilityAddTraits(.isHeader)
    Task 5: iOS part B	1	Apps/iOS/PhoneBagItemDetail.swift	}.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneBodyMassScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneBodyMassScreen.swift	.accessibilityLabel("Weight (kg)")
    Task 5: iOS part B	1	Apps/iOS/PhoneClueScrollViews.swift	.accessibilityAction(.escape, close)
    Task 5: iOS part B	1	Apps/iOS/PhoneClueScrollViews.swift	.accessibilityAction(named: "Close", close)
    Task 5: iOS part B	1	Apps/iOS/PhoneClueScrollViews.swift	.accessibilityAddTraits(.isHeader)
    Task 5: iOS part B	1	Apps/iOS/PhoneClueScrollViews.swift	.accessibilityAddTraits(.isModal)
    Task 5: iOS part B	1	Apps/iOS/PhoneClueScrollViews.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	2	Apps/iOS/PhoneClueScrollViews.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneClueScrollViews.swift	.accessibilityHint("Tap to close")
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityAddTraits(.isHeader)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.modifier(DiaryTaskAccessibilityActions(swipeAction: task.swipeAction, taskText: task.text,
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	actionButton.frame(width: actionWidth).accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	content.accessibilityAction(named: Text("\(DiaryCopy.restore): \(taskText)"), restore)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	content.accessibilityAction(named: Text("\(DiaryCopy.untick): \(taskText)"), untick)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	private struct DiaryTaskAccessibilityActions: ViewModifier {
    Task 5: iOS part B	1	Apps/iOS/PhoneEnergyCard.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	1	Apps/iOS/PhoneEnergyCard.swift	.accessibilityHint("Opens Energy history and explanation")
    Task 5: iOS part B	1	Apps/iOS/PhoneEnergyCard.swift	.accessibilityLabel(accessibilityText)
    Task 5: iOS part B	1	Apps/iOS/PhoneEnergyCard.swift	private var accessibilityText: String {
    Task 5: iOS part B	1	Apps/iOS/PhoneEnergyDetailScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	3	Apps/iOS/PhoneEnergyDetailScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	4	Apps/iOS/PhoneEnergyDetailScreen.swift	.accessibilityLabel(
    Task 5: iOS part B	1	Apps/iOS/PhoneEnergyDetailScreen.swift	.accessibilityLabel("Energy refresh error. \(error)")
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityAction {
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityAddTraits(.allowsDirectInteraction)
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityAddTraits(item != nil ? .isButton : [])
    Task 5: iOS part B	4	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	4	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	6	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityHint("Opens all worn equipment slots and active bonuses")
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityHint(item != nil ? "Unequips it and returns it to your inventory" : "")
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityLabel(
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityLabel("Open worn equipment")
    Task 5: iOS part B	2	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityLabel(accessibilityLabel)
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityLabel(bonusAccessibilityLabel)
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityLabel(equipmentAccessibilityLabel)
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.accessibilityValue(
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	.onChange(of: reduceMotion) { _, _ in configureAnimator(bake: bake) }
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 5: iOS part B	2	Apps/iOS/PhoneEquipmentScreen.swift	private var accessibilityLabel: String {
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	private var bonusAccessibilityLabel: String {
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	private var equipmentAccessibilityLabel: String {
    Task 5: iOS part B	1	Apps/iOS/PhoneFitnessGuide.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneFitnessGuide.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	1	Apps/iOS/PhoneFitnessGuide.swift	.accessibilityLabel("\(route.skill.displayName), gain \(route.gain) levels, from \(route.currentLevel) to \(route.targetLevel)")
    Task 5: iOS part B	1	Apps/iOS/PhoneFitnessGuide.swift	.frame(width: 30, height: 37).accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneFitnessGuide.swift	.frame(width: textSize.isAccessibilitySize ? 310 : 264)
    Task 5: iOS part B	1	Apps/iOS/PhoneFitnessGuide.swift	@Environment(\.dynamicTypeSize) private var textSize
    Task 5: iOS part B	1	Apps/iOS/PhoneFitnessGuide.swift	SkillIcon(skill: route.skill).frame(width: 25, height: 25).accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneFitnessGuide.swift	}.accessibilityHidden(true)
    Task 5: iOS part B	2	Apps/iOS/PhoneHomeScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	7	Apps/iOS/PhoneHomeScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	1	Apps/iOS/PhoneHomeScreen.swift	.accessibilityHint("Opens the stored workout and set history")
    Task 5: iOS part B	2	Apps/iOS/PhoneHomeScreen.swift	.accessibilityLabel(
    Task 5: iOS part B	1	Apps/iOS/PhoneHomeScreen.swift	.accessibilityLabel("\(HomeHeadline.primaryTitle) \(viewModel.headline.primaryValue)")
    Task 5: iOS part B	1	Apps/iOS/PhoneHomeScreen.swift	.accessibilityLabel("\(accessibilityLabel) \(value)")
    Task 5: iOS part B	1	Apps/iOS/PhoneHomeScreen.swift	.accessibilityLabel("\(route.skill.displayName), gain \(route.gain) levels")
    Task 5: iOS part B	2	Apps/iOS/PhoneHomeScreen.swift	.accessibilityLabel(accessibilityText)
    Task 5: iOS part B	1	Apps/iOS/PhoneHomeScreen.swift	.frame(width: 26, height: 34).accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneHomeScreen.swift	SkillIcon(skill: route.skill).frame(width: 19, height: 19).accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneHomeScreen.swift	let accessibilityLabel: String
    Task 5: iOS part B	2	Apps/iOS/PhoneHomeScreen.swift	private var accessibilityText: String {
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityAction(named: "Cancel move") { accessibleMoveID = nil }
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityAction(named: "Drop") { dropFromMenu(index: index) }
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityAction(named: "Equip") { equipFromMenu(index: index) }
    Task 5: iOS part B	2	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityAction(named: "Examine") { examineFromMenu(index: index) }
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityAction(named: "Pick up to move") { accessibleMoveID = id }
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityAction(named: "Place selected item here") {
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityAction(named: "Rub") { rubFromMenu(index: index) }
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityAction(named: clue.kind == .scroll ? "Read" : "Open") { use(clue) }
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityAddTraits(.isHeader)
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityAddTraits(hasMenuOpen ? .isSelected : [])
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	3	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityHint(id == nil ? "Drop an item here" : "Drag to arrange")
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityLabel("Slot \(index + 1), \(label)")
    Task 5: iOS part B	1	Apps/iOS/PhoneItemLogScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneItemLogScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	2	Apps/iOS/PhoneItemLogScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneItemLogScreen.swift	.accessibilityLabel(entry.obtained
    Task 5: iOS part B	1	Apps/iOS/PhoneLampSpendSheet.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	3	Apps/iOS/PhoneLiftRecordScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneLiftRecordScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneLogLiftsSection.swift	.accessibilityLabel("Clear search")
    Task 5: iOS part B	1	Apps/iOS/PhoneMindfulAwardDetailScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneOutcomeBanner.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	2	Apps/iOS/PhoneOutcomeBanner.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneOutcomeBanner.swift	.accessibilityLabel("Dismiss notification")
    Task 5: iOS part B	1	Apps/iOS/PhonePetsScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	2	Apps/iOS/PhonePetsScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	2	Apps/iOS/PhonePetsScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhonePetsScreen.swift	.accessibilityHint(card.owned ? "Opens this pet" : "")
    Task 5: iOS part B	1	Apps/iOS/PhonePetsScreen.swift	.accessibilityLabel("Active pet, \(skill.displayName) pet")
    Task 5: iOS part B	1	Apps/iOS/PhoneReadStatusView.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	"\(kindLabel), \(entryTitle), \(accessibilityAmountText) "
    Task 5: iOS part B	6	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	2	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	5	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	5	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityHint(
    Task 5: iOS part B	2	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityLabel(
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityLabel("Try again")
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityLabel("Try loading active effects again")
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityLabel("\(label), \(value) XP")
    Task 5: iOS part B	2	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityLabel(accessibilityLabel)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	private var accessibilityAmountText: String {
    Task 5: iOS part B	2	Apps/iOS/PhoneSkillDetailScreen.swift	private var accessibilityLabel: String {
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	.accessibilityHint("Opens \(snapshot.skill.displayName) training history")
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	.accessibilityHint("Shows the levels needed for your next Power level")
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	@Environment(\.dynamicTypeSize) private var dynamicType
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	let columnCount = dynamicType.isAccessibilitySize ? 2 : 3
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	let rowHeight = max(dynamicType.isAccessibilitySize ? 116 : 64,
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillLiftsSection.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	2	Apps/iOS/PhoneStrengthStandardsView.swift	.accessibilityAddTraits(.isHeader)
    Task 5: iOS part B	1	Apps/iOS/PhoneStrengthStandardsView.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneStrengthStandardsView.swift	.accessibilityHidden(true)
    Task 5: iOS part B	5	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	.accessibilityHidden(true) // the row's own accessibilityLabel already says this
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	.accessibilityLabel("Next update")
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	.accessibilityLabel("\(row.skill.displayName) level \(row.levelBefore) to \(row.levelAfter), gained \(row.levelChange) levels")
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	.accessibilityLabel(Self.skillAwardAccessibilityLabel(award))
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	@Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	@Environment(\.dynamicTypeSize) private var textSize
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	count: textSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	guard !reduceMotion, PhoneLevelUpSequence.gains(in: .outcome(outcome)).isEmpty else {
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	private let reduceMotionOverride: Bool?
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	reduceMotion ? finalPhase : storedPhase
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	reduceMotion: Bool
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	reduceMotion: reduceMotion
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	reduceMotionOverride: Bool? = nil,
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	self.reduceMotionOverride = reduceMotionOverride
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	static func skillAwardAccessibilityLabel(_ award: WorkoutOutcomeSkillAward) -> String {
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutOutcomeScreen.swift	} else if case .canonical = detail, !reduceMotion,
    Task 5: iOS part B	1	Apps/iOS/PhoneWorkoutSyncStatusView.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/SettingsBodyMassHealthSyncSection.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/SettingsDecayPauseSection.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/SettingsPrayerSection.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/SettingsScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/SettingsScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/SettingsScreen.swift	.accessibilityLabel("Save Settings")
    Task 5: iOS part B	2	Apps/iOS/SettingsScreen.swift	.foregroundStyle(IronroadStyle.header).frame(width: 29).accessibilityHidden(true)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneCorrectionPresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: false)
    Tasks 4-5: iOS tests, removed with their screens	2	AppsTests/iOS/PhoneCorrectionPresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: false))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneLampSpendRecoveryTests.swift	.environment(\.dynamicTypeSize, typeSize)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneLampSpendRecoveryTests.swift	for typeSize in [DynamicTypeSize.large, .accessibility3] {
    Tasks 4-5: iOS tests, removed with their screens	2	AppsTests/iOS/PhoneLevelUpPresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: false))
    Tasks 4-5: iOS tests, removed with their screens	3	AppsTests/iOS/PhoneLevelUpPresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomeInboxTests.swift	func reduceMotionRevealPolicy() {
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomeInboxTests.swift	reduceMotion: false
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomeInboxTests.swift	reduceMotion: true
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomePresentationTests.swift	.environment(\.dynamicTypeSize, .accessibility3))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomePresentationTests.swift	for (name, size): (String, DynamicTypeSize) in [("regular", .large), ("large-text", .accessibility1)] {
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomePresentationTests.swift	func testSkillAwardAccessibilityLabelNamesTheBoostedSkillOnly() throws {
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomePresentationTests.swift	let chestLabel = PhoneWorkoutOutcomeScreen.skillAwardAccessibilityLabel(boostedChest)
    Tasks 4-5: iOS tests, removed with their screens	3	AppsTests/iOS/PhoneOutcomePresentationTests.swift	let host = try PhoneOutcomeTestHost(PhoneTestOutcomeDetail(inbox: inbox, reduceMotion: true))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomePresentationTests.swift	let tricepsLabel = PhoneWorkoutOutcomeScreen.skillAwardAccessibilityLabel(unboostedTriceps)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomePresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: reduceMotion)
    Tasks 4-5: iOS tests, removed with their screens	3	AppsTests/iOS/PhoneOutcomePresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomePresentationTests.swift	var reduceMotion: Bool?
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomePresentationTests.swift	}.environment(\.dynamicTypeSize, size))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomeProgressionPresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: false)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomeProgressionPresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneOutcomeProgressionPresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true, detailsExpandedInitially: true))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneStrengthStandardsPresentationTests.swift	.environment(\.dynamicTypeSize, typeSize)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneStrengthStandardsPresentationTests.swift	for (name, typeSize) in [("narrow", DynamicTypeSize.large), ("accessibility", .accessibility3)] {
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneStrengthStandardsPresentationTests.swift	renderer.scale = typeSize.isAccessibilitySize ? 1 : 2
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneWorkoutPresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true)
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
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneActivityReceiptPresentationTests.swift	for: base, compatibleWith: UITraitCollection(preferredContentSizeCategory: scale > 1 ? .extraExtraExtraLarge : .large))
    """#
}
