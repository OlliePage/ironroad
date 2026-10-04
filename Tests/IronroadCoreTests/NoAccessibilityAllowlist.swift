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
    Permanent: the one VoiceOver-running read behind the one-time pointer	1	Apps/iOS/IronroadApp.swift	let running = UIAccessibility.isVoiceOverRunning
    Task 2: Shared, widgets, complications, notification support	1	Apps/NotificationSupport/LevelUpNotice.swift	.accessibilityElement(children: .combine)
    Task 2: Shared, widgets, complications, notification support	1	Apps/NotificationSupport/LevelUpNotice.swift	.lineLimit(dynamicTypeSize.isAccessibilitySize ? 1 : nil)
    Task 2: Shared, widgets, complications, notification support	1	Apps/NotificationSupport/LevelUpNotice.swift	.lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : bodyLineLimit)
    Task 2: Shared, widgets, complications, notification support	1	Apps/NotificationSupport/LevelUpNotice.swift	.minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.5 : 1)
    Task 2: Shared, widgets, complications, notification support	1	Apps/NotificationSupport/LevelUpNotice.swift	@Environment(\.dynamicTypeSize) private var dynamicTypeSize
    Task 2: Shared, widgets, complications, notification support	1	Apps/NotificationSupport/LevelUpNotice.swift	if dynamicTypeSize.isAccessibilitySize {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Avatar/AvatarDirector.swift	guard !reduceMotion else {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Avatar/AvatarDirector.swift	if reduceMotion {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Avatar/AvatarDirector.swift	public var reduceMotion: Bool
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Avatar/AvatarDirector.swift	reduceMotion: Bool = false
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Avatar/AvatarDirector.swift	self.reduceMotion = reduceMotion
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Avatar/AvatarSpriteView.swift	.accessibilityHidden(true)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Avatar/AvatarSpriteView.swift	guard !reduceMotion else {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Avatar/AvatarSpriteView.swift	private var reduceMotion = false
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Avatar/AvatarSpriteView.swift	public func play(clip: BakeAtlas.Clip, reduceMotion: Bool, onComplete: (() -> Void)? = nil) {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Avatar/AvatarSpriteView.swift	self.reduceMotion = reduceMotion
    Task 2: Shared, widgets, complications, notification support	2	Apps/Shared/EquipmentArtProof.swift	.accessibilityAddTraits(.isHeader)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/EquipmentArtProof.swift	.accessibilityElement(children: .contain)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/ExercisePicture.swift	.accessibilityHidden(true)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/IronroadStyle.swift	.accessibilityHidden(true)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/ItemArtwork.swift	.accessibilityHidden(true)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/ItemSlotArtwork.swift	.accessibilityHidden(true)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/KineticsInventoryIcon.swift	.accessibilityElement(children: .ignore)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/KineticsInventoryIcon.swift	.accessibilityLabel("\(balance) Kinetics")
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/KineticsInventoryIcon.swift	.dynamicTypeSize(...DynamicTypeSize.large)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/KineticsViews.swift	.accessibilityElement(children: .ignore)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/KineticsViews.swift	.accessibilityHidden(true)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/KineticsViews.swift	.accessibilityLabel("\(wallet.balance) Kinetics. \(XPFormat.whole(wallet.progressXP)) of 4,000 XP toward the next Kinetic.")
    Task 2: Shared, widgets, complications, notification support	2	Apps/Shared/KineticsViews.swift	.scaleEffect(arrived || !animate || reduceMotion ? 1 : 0.6)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/KineticsViews.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/KineticsViews.swift	guard !reduceMotion else { arrived = true; return }
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/LevelUpParchment.swift	.accessibilityHidden(true)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/CelebrationHaptics.swift	if reduceMotion { return [.init(atMS: 0, intensity: 0.7, sharpness: 0.5)] }
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/CelebrationHaptics.swift	public static func beats(for size: CelebrationSize, reduceMotion: Bool) -> [DiaryCelebrationHapticBeat] {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/DiariesPresentation.swift	accessibilityLabel: DiaryCopy.diaryRowAccessibilityLabel(
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/DiariesPresentation.swift	markers: [DiaryTierMarker], isComplete: Bool, accessibilityLabel: String) {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/DiariesPresentation.swift	public let accessibilityLabel: String
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/DiariesPresentation.swift	self.accessibilityLabel = accessibilityLabel
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/DiaryCelebrationHaptics.swift	public static func reduceMotionBeats() -> [DiaryCelebrationHapticBeat] {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/DiaryCelebrationPlan.swift	public func accessibilityLabel(justTicked: Bool) -> String {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/DiaryCelebrationPlan.swift	return DiaryCopy.checklistRowAccessibilityLabel(taskText: taskText, diaryName: diaryName, tier: tier, state: stateWord)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/FightCopy.swift	accessibilityLabel: "Intent: staggered, it makes no move."
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/FightCopy.swift	accessibilityLabel: spoken(["Intent: \(label.lowercased()).", "Move unknown.", tell])
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/FightCopy.swift	accessibilityLabel: spoken(["Intent: \(label.lowercased()).", "\(move).", gloss, tell])
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/FightCopy.swift	public let accessibilityLabel: String
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/FightCopy.swift	samples += text.visibleText.filter { $0 != text.tell } + [text.accessibilityLabel]
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/PetCollection.swift	public func accessibilityLabel(foundOn date: String?) -> String {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/RewardLightState.swift	guard !reduceMotion else { return .settled } // a static gold glow, no rise or motes
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/RewardLightState.swift	public static func contentsHaveRisen(elapsedMS: Int, reduceMotion: Bool) -> Bool {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/RewardLightState.swift	public static func stage(isOpen: Bool, elapsedMS: Int, reduceMotion: Bool) -> RewardLightStage {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/RewardLightState.swift	reduceMotion || elapsedMS >= RewardLightTiming.contentsRiseStartMS
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/SealedRewardReveal.swift	empty, unreadable, openOnPhone, accessibilityHint]
    Task 2: Shared, widgets, complications, notification support	2	Apps/Shared/Orchestration/SealedRewardReveal.swift	labels.append(accessibilityLabel(reveal))
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/SealedRewardReveal.swift	public static func accessibilityLabel(_ reveal: SealedRewardReveal) -> String {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/SealedRewardReveal.swift	public static let accessibilityHint = "Opens this drop and adds it to your inventory"
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/Orchestration/SealedRewardReveal.swift	var labels = [heading(reveal.casket), accessibilityLabel(reveal)]
    Task 2: Shared, widgets, complications, notification support	3	Apps/Shared/PixelIcon.swift	.accessibilityHidden(true)
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/PixelIcon.swift	static func accessibilityValue(progress: Double, level: Int) -> String {
    Task 2: Shared, widgets, complications, notification support	1	Apps/Shared/PreviewSkillState.swift	var accessibilityText: String { SkillDecayForecastContent.warning }
    Task 2: Shared, widgets, complications, notification support	2	Apps/Shared/RecoveryEnergyPresentation.swift	.accessibilityHidden(true)
    Task 2: Shared, widgets, complications, notification support	2	Apps/Shared/SkillIcon.swift	.accessibilityHidden(true)
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	.accessibilityElement(children: .combine)
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	.accessibilityElement(children: .ignore)
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	.accessibilityElement(children: .ignore).accessibilityLabel(Self.label(headline))
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	.accessibilityLabel("\(row.skill.displayName), level \(row.level)")
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	.accessibilityLabel(Self.label(headline))
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	.accessibilityLabel(portrait.description)
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	.accessibilityValue(row.level == LevelCurve.maximumLevel
    Task 2: Shared, widgets, complications, notification support	2	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	.dynamicTypeSize(.large).foregroundStyle(IronroadStyle.figure)
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	.dynamicTypeSize(.large).foregroundStyle(IronroadStyle.levelUp)
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	Text("IRONROAD").font(IronroadStyle.gameFont(size: 24)).dynamicTypeSize(.large)
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	Text(String(headline.primaryValue)).font(IronroadStyle.gameFont(size: 22)).dynamicTypeSize(.large)
    Task 2: Shared, widgets, complications, notification support	1	Apps/SkillsWidgetSupport/SkillsWidgetView.swift	}.accessibilityElement(children: .ignore)
    Task 2: Shared, widgets, complications, notification support	1	Apps/WatchComplicationSupport/WatchComplicationView.swift	.accessibilityElement(children: .ignore)
    Task 2: Shared, widgets, complications, notification support	1	Apps/WatchComplicationSupport/WatchComplicationView.swift	.accessibilityLabel(accessibilityText)
    Task 2: Shared, widgets, complications, notification support	1	Apps/WatchComplicationSupport/WatchComplicationView.swift	private var accessibilityText: String {
    Task 2: Shared, widgets, complications, notification support	1	Apps/WatchComplicationSupport/WatchSkillComplicationView.swift	.accessibilityElement(children: .ignore)
    Task 2: Shared, widgets, complications, notification support	1	Apps/WatchComplicationSupport/WatchSkillComplicationView.swift	.accessibilityLabel(accessibilityText)
    Task 2: Shared, widgets, complications, notification support	1	Apps/WatchComplicationSupport/WatchSkillComplicationView.swift	private var accessibilityText: String {
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofConfiguration.swift	active && !reduceMotion && !paused
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofConfiguration.swift	func shouldAnimate(active: Bool, reduceMotion: Bool) -> Bool {
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofRenderer.swift	func update(_ configuration: AvatarProofConfiguration, active: Bool, reduceMotion: Bool) {
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofRenderer.swift	if configuration.shouldAnimate(active: active, reduceMotion: reduceMotion) {
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofRenderer.swift	let expectedMotion = configuration.shouldAnimate(active: active, reduceMotion: reduceMotion)
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofRenderer.swift	private var reduceMotion = false
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofRenderer.swift	renderer.update(configuration, active: active, reduceMotion: reduceMotion)
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofRenderer.swift	self.reduceMotion = reduceMotion
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofRenderer.swift	self.update(configuration, active: self.active, reduceMotion: self.reduceMotion)
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofRenderer.swift	uiView.accessibilityLabel = "Live technical avatar, \(configuration.treatment.rawValue) camera"
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofRenderer.swift	var reduceMotion: Bool
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarProofRenderer.swift	view.accessibilityLabel = "Live technical avatar, \(configuration.treatment.rawValue) camera"
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarRuntimeProofScreen.swift	.frame(minWidth: 44, minHeight: 44).accessibilityLabel("Turn camera around")
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarRuntimeProofScreen.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarRuntimeProofScreen.swift	active: visible && scenePhase == .active, reduceMotion: stillPresentation
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarRuntimeProofScreen.swift	reduceMotion || ProcessInfo.processInfo.arguments.contains("--ironroad-avatar-proof-reduce-motion")
    Task 4: iOS part A	1	Apps/iOS/AvatarProof/AvatarRuntimeProofScreen.swift	renderer.update(configuration, active: false, reduceMotion: stillPresentation)
    Task 4: iOS part A	1	Apps/iOS/CelebrationFeedback.swift	UIAccessibility.isReduceMotionEnabled
    Task 4: iOS part A	1	Apps/iOS/CelebrationFeedback.swift	haptics.play(CelebrationHaptics.beats(for: size, reduceMotion: reduced))
    Task 4: iOS part A	1	Apps/iOS/CelebrationFeedback.swift	init(haptics: HapticBeatPlaying, sounds: SystemSoundPlaying, defaults: UserDefaults, reduceMotion: @escaping () -> Bool) {
    Task 4: iOS part A	1	Apps/iOS/CelebrationFeedback.swift	let reduced = reduceMotion()
    Task 4: iOS part A	1	Apps/iOS/CelebrationFeedback.swift	private let reduceMotion: () -> Bool
    Task 4: iOS part A	1	Apps/iOS/CelebrationFeedback.swift	reduceMotion: {
    Task 4: iOS part A	1	Apps/iOS/CelebrationFeedback.swift	self.reduceMotion = reduceMotion
    Task 4: iOS part A	1	Apps/iOS/CelebrationFeedback.swift	|| UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory
    Task 5: iOS part B	3	Apps/iOS/DiaryCelebrationPixelArt.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/DiaryFireworksView.swift	.accessibilityHidden(true)
    Task 5: iOS part B	4	Apps/iOS/EquipmentSurfacePrimitives.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightActionRow.swift	.accessibilityHint("The enemy makes its move")
    Task 4: iOS part A	1	Apps/iOS/Fight/FightActionRow.swift	.accessibilityHint(fleeHint)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightActionRow.swift	.accessibilityLabel(
    Task 4: iOS part A	1	Apps/iOS/Fight/FightActionRow.swift	.accessibilityLabel("End turn")
    Task 4: iOS part A	1	Apps/iOS/Fight/FightBagScreen.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightCardView.swift	.accessibilityHint(card.id == .catchBreath ? "Ends your turn" : "Plays the card")
    Task 4: iOS part A	1	Apps/iOS/Fight/FightCardView.swift	.accessibilityLabel(accessibilityLabel)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightCardView.swift	.accessibilityValue(entry.isPlayable ? "" : (entry.isAffordable ? "unavailable this turn" : "unaffordable"))
    Task 4: iOS part A	1	Apps/iOS/Fight/FightCardView.swift	private var accessibilityLabel: String {
    Task 4: iOS part A	1	Apps/iOS/Fight/FightEncounterCard.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightEndingView.swift	.accessibilityElement(children: .combine)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightEndingView.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightEnemyPlate.swift	.accessibilityElement(children: .ignore)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightEnemyPlate.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightEnemyPlate.swift	.accessibilityLabel(accessibilityLabel)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightEnemyPlate.swift	private var accessibilityLabel: String {
    Task 4: iOS part A	1	Apps/iOS/Fight/FightHandView.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightHandView.swift	.accessibilityLabel("Your hand")
    Task 4: iOS part A	1	Apps/iOS/Fight/FightIntentPanel.swift	.accessibilityElement(children: .ignore)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightIntentPanel.swift	.accessibilityLabel(text.accessibilityLabel)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightLoadoutStrip.swift	.accessibilityAddTraits(entry.isLit ? .isSelected : [])
    Task 4: iOS part A	2	Apps/iOS/Fight/FightLoadoutStrip.swift	.accessibilityElement(children: .ignore)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightLoadoutStrip.swift	.accessibilityLabel("Equipped: \(weaponName), armour \(session.state.input.armourDefence)")
    Task 4: iOS part A	1	Apps/iOS/Fight/FightLoadoutStrip.swift	.accessibilityLabel(perk.isEarned
    Task 4: iOS part A	1	Apps/iOS/Fight/FightLoadoutStrip.swift	.accessibilityLabel(sealLabel(entry))
    Task 4: iOS part A	1	Apps/iOS/Fight/FightLoadoutStrip.swift	.accessibilityValue(entry.isLit ? "lit" : "")
    Task 4: iOS part A	1	Apps/iOS/Fight/FightScreen.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightScreen.swift	.accessibilityLabel("Turn \(session.turn)")
    Task 4: iOS part A	1	Apps/iOS/Fight/FightStageView.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightStageView.swift	.accessibilityLabel("You")
    Task 4: iOS part A	1	Apps/iOS/Fight/FightStageView.swift	.accessibilityLabel(session.species.name + (session.state.enemyStaggered ? ", staggered" : ""))
    Task 4: iOS part A	1	Apps/iOS/Fight/FightStageView.swift	.accessibilityLabel(text.replacingOccurrences(of: "\n", with: ", ").lowercased())
    Task 4: iOS part A	1	Apps/iOS/Fight/FightStageView.swift	.animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: session.state.events.count)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightStageView.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 4: iOS part A	1	Apps/iOS/Fight/FightTellLine.swift	.accessibilityLabel(text.isEmpty ? "Your turn" : text)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightYourPlate.swift	.accessibilityElement(children: .ignore)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightYourPlate.swift	.accessibilityLabel(accessibilityLabel)
    Task 4: iOS part A	1	Apps/iOS/Fight/FightYourPlate.swift	private var accessibilityLabel: String {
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
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	reduceMotion: reduceMotion || !animatesReveal, animatesContinuously: false)
    Task 5: iOS part B	1	Apps/iOS/PhoneAdventureLogScreen.swift	var reduceMotion = false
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
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryCelebrationReviewScreen.swift	private static var reduceMotion: Bool { ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_REDUCE_MOTION"] == "1" }
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryCelebrationReviewScreen.swift	reduceMotionOverride: Self.reduceMotion, previewElapsedMS: Self.elapsedMS,
    Task 4: iOS part A	2	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityAddTraits(.isHeader)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityAddTraits(.isModal)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityElement(children: .combine)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	5	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityElement(children: .ignore)
    Task 4: iOS part A	2	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityFocused($chatFocused)
    Task 4: iOS part A	2	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityHidden(!live)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityHidden(opacity == 0)
    Task 4: iOS part A	2	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityLabel("\(page.diaryName) Diary progress: " + spoken.joined(separator: ", "))
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityLabel("\(row.diaryName) Diary progress: " + markers.map {
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityLabel(DiaryCopy.closeCelebration(isSession: queue.isSession))
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityLabel(DiaryCopy.rewardChestLabel)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityLabel(lines.map(\.0).joined(separator: " "))
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.accessibilityLabel(row.accessibilityLabel(justTicked: isTarget))
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.opacity(later || !reduceMotion ? 1 : fade(elapsed, group: 0))
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.overlay { if reduceMotion { staticStars(wrap: 72).opacity(fade(elapsed, group: 0)) } }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	.overlay { if reduceMotion { staticStars(wrap: wrap).opacity(fade(elapsed, group: 0)) } }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	@AccessibilityFocusState private var chatFocused: Bool
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	@Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	@Environment(\.dynamicTypeSize) private var dynamicType
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	CelebrationPalette.dim.opacity(target * Motion.linear(elapsed, from: 0, duration: reduceMotion ? 100 : 220))
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	beats = DiaryCelebrationHaptics.reduceMotionBeats()
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	diaryName: page.diaryName, tier: page.tier, items: page.rewardItems, reduceMotion: reduceMotion,
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	guard previewElapsedMS == nil, !reduceMotion else { return false }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	guard soundsEnabled, !reduceMotion else { return }
    Task 4: iOS part A	6	Apps/iOS/PhoneDiaryCelebrationView.swift	if !reduceMotion {
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	if !reduceMotion { chestGlint(elapsed: elapsed, from: start + 700, size: size) }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	if !reduceMotion, !skipped, let script = heroScript(page, size: size) {
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	if !reduceMotion, !skipped, let script = taskScript(page, size: size) {
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	if page.isDiaryComplete, !reduceMotion {
    Task 4: iOS part A	2	Apps/iOS/PhoneDiaryCelebrationView.swift	if reduceMotion {
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	if reduceMotion { return (fade(elapsed, group: 0), 0) }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	if reduceMotion { return (fade(elapsed, group: group), 0) }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	if reduceMotion { return 400 }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	let bob = reduceMotion ? 0 : 2 * sin(max(0, elapsed - start - 450) / 1_000 * 2 * .pi / 2.4)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	let boxScale = isTarget && !reduceMotion && tickAge >= 0 && tickAge < 300
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	let count = reduceMotion ? characters.count : max(0, min(characters.count, Int((elapsed - startAt) / Double(DiaryCelebrationHeroTimeline.msPerCharacter))))
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	let glowOpacity = reduceMotion ? fade(elapsed, group: 0) : Motion.linear(elapsed, from: glowAt, duration: 400)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	let glowScale = reduceMotion || !bounceGlow ? 1
    Task 4: iOS part A	2	Apps/iOS/PhoneDiaryCelebrationView.swift	let growth = reduceMotion ? 1 : Motion.bezier(0.3, 0.7, 0.3, 1, Motion.linear(elapsed, from: times.grow, duration: times.growDuration))
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	let raysOpacity = reduceMotion ? 0 : Motion.linear(elapsed, from: glowAt, duration: 500)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	let ringProgress = isTarget && !reduceMotion && tickAge >= 0 && tickAge < 500 ? tickAge / 500 : nil
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	private func shown(_ elapsed: Double, at start: Double) -> Bool { reduceMotion || elapsed >= start }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion || dynamicType.isAccessibilitySize }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	var opacity = reduceMotion ? fade(elapsed, group: 0) : 1.0, offset = 0.0, zoom = 1.0
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	var reduceMotionOverride: Bool? = nil
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryCelebrationView.swift	var zoom = 1.0, opacity = reduceMotion ? fade(elapsed, group: 1) : 1.0
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	.accessibilityAddTraits(.isHeader)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	.accessibilityElement(children: .ignore)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	.accessibilityFocused($headingFocused)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	.accessibilityLabel(age == nil ? "Reward chest, closed" : "Reward chest, open")
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	.accessibilityLabel(item.name)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	@AccessibilityFocusState private var headingFocused: Bool
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	RoadwardenCasketRig(progress: lid, reduceMotion: reduceMotion)
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	guard previewOpenedAgoMS == nil, scenePhase == .active, !reduceMotion else { return false }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	haptics?.play(reduceMotion ? DiaryCelebrationHaptics.claimBeats()
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	if reduceMotion { return 100_000 }
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	let lid = age.map { reduceMotion ? 1 : Motion.bezier(0, 0, 0.58, 1, min(1, $0 / Self.lidMS)) } ?? 0
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	let reduceMotion: Bool
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	let shake = failAge.map { $0 < 450 && !reduceMotion ? sin($0 / 28) * 7 * (1 - $0 / 450) : 0 } ?? 0
    Task 4: iOS part A	1	Apps/iOS/PhoneDiaryRewardChestScreen.swift	let t = reduceMotion ? 1 : (age - riseStart(index)) / Self.riseMS
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityAddTraits(.isHeader)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneDiaryViews.swift	.accessibilityLabel(row.accessibilityLabel)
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
    Task 4: iOS part A	1	Apps/iOS/PhoneEquipmentDiscovery.swift	.accessibilityAddTraits(.isHeader)
    Task 4: iOS part A	1	Apps/iOS/PhoneEquipmentDiscovery.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/PhoneEquipmentDiscovery.swift	.multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
    Task 4: iOS part A	1	Apps/iOS/PhoneEquipmentDiscovery.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 4: iOS part A	1	Apps/iOS/PhoneEquipmentDiscovery.swift	Image(systemName: "chevron.right").accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneEquipmentDiscovery.swift	return reduceMotion
    Task 4: iOS part A	1	Apps/iOS/PhoneEquipmentDiscovery.swift	return reduceMotion || ProcessInfo.processInfo.arguments.contains("--ironroad-equipment-discovery-reduce-motion")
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
    Task 5: iOS part B	1	Apps/iOS/PhoneEquipmentScreen.swift	animator.play(clip: clip, reduceMotion: reduceMotion, onComplete: onClipComplete)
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
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	.accessibilityLabel(row.accessibilityLabel)
    Task 5: iOS part B	1	Apps/iOS/PhoneInventoryScreen.swift	var accessibilityLabel: String { [verb, itemName].compactMap { $0 }.joined(separator: " ") }
    Task 5: iOS part B	1	Apps/iOS/PhoneItemLogScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneItemLogScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	2	Apps/iOS/PhoneItemLogScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneItemLogScreen.swift	.accessibilityLabel(entry.obtained
    Task 4: iOS part A	1	Apps/iOS/PhoneKineticsForgeView.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/PhoneKineticsForgeView.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneKineticsForgeView.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 4: iOS part A	1	Apps/iOS/PhoneKineticsForgeView.swift	@Environment(\.dynamicTypeSize) private var dynamicType
    Task 4: iOS part A	1	Apps/iOS/PhoneKineticsForgeView.swift	if !reduceMotion { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    Task 4: iOS part A	1	Apps/iOS/PhoneKineticsForgeView.swift	private var staticPresentation: Bool { reduceMotion || dynamicType.isAccessibilitySize }
    Task 4: iOS part A	3	Apps/iOS/PhoneKineticsForgeView.swift	}.allowsHitTesting(false).accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneLampSpendSheet.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	3	Apps/iOS/PhoneLiftRecordScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneLiftRecordScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneLogLiftsSection.swift	.accessibilityLabel("Clear search")
    Task 5: iOS part B	1	Apps/iOS/PhoneMindfulAwardDetailScreen.swift	.accessibilityElement(children: .combine)
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.accessibilityAction(.escape) { inbox.isShowingInbox = false }
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.accessibilityAddTraits(.isButton)
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.accessibilityAddTraits(.isHeader)
    Task 4: iOS part A	2	Apps/iOS/PhoneNotificationOverlay.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.accessibilityLabel("Dismiss notifications")
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.accessibilityLabel("Notifications")
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.accessibilityLabel(copy.spoken + " " + item.finalizedAt.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.accessibilityValue("\(inbox.unreadNotificationCount) unread")
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.accessibilityValue(isRead ? "Read" : "Unread")
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.animation(.easeOut(duration: reduceMotion ? 0.1 : 0.22), value: inbox.isShowingInbox)
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.opacity(isRead ? 0.7 : 1).accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	.transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: .topTrailing).combined(with: .opacity))
    Task 4: iOS part A	1	Apps/iOS/PhoneNotificationOverlay.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 5: iOS part B	1	Apps/iOS/PhoneOutcomeBanner.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	2	Apps/iOS/PhoneOutcomeBanner.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneOutcomeBanner.swift	.accessibilityLabel("Dismiss notification")
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtain.swift	.accessibilityAddTraits(.isHeader)
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtain.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtain.swift	.accessibilityHidden(!isClosed || tagOpacity < 0.9)
    Task 4: iOS part A	3	Apps/iOS/PhonePauseCurtain.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtain.swift	.accessibilityHint("Ends your skill decay pause")
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtain.swift	.accessibilityLabel(isSaving ? "Resuming" : "Resume")
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtain.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtain.swift	motionAllowed: allowsMotion && !reduceMotion && !lowPower && scenePhase == .active,
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtainProof.swift	.accessibilityHidden(isClosed)
    Task 4: iOS part A	2	Apps/iOS/PhonePauseCurtainProof.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtainProof.swift	.accessibilityLabel(destination.title)
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtainProof.swift	.allowsHitTesting(false).accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtainProof.swift	.environment(\.dynamicTypeSize,
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtainProof.swift	@Environment(\.dynamicTypeSize) private var systemTextSize
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtainProof.swift	allowsMotion: !arguments.contains("--pause-curtain-reduce-motion"),
    Task 4: iOS part A	1	Apps/iOS/PhonePauseCurtainProof.swift	arguments.contains("--pause-curtain-largest-text") ? .accessibility5 : systemTextSize)
    Task 5: iOS part B	1	Apps/iOS/PhonePetsScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	2	Apps/iOS/PhonePetsScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	2	Apps/iOS/PhonePetsScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhonePetsScreen.swift	.accessibilityHint(card.owned ? "Opens this pet" : "")
    Task 5: iOS part B	1	Apps/iOS/PhonePetsScreen.swift	.accessibilityLabel("Active pet, \(skill.displayName) pet")
    Task 5: iOS part B	1	Apps/iOS/PhonePetsScreen.swift	.accessibilityLabel(card.accessibilityLabel(foundOn: card.acquiredAt.map(PhonePetDate.text)))
    Task 4: iOS part A	2	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityAddTraits(.isHeader)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocused)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityElement(children: .contain).accessibilityIdentifier("event.\(stage.rawValue)")
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityElement(children: .ignore)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityLabel("Best outing")
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityLabel("Complete")
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityLabel(notice.verified ? RandomEventPresentationCopy.verified :
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityLabel(stage == .lamp ? notice.lampName : "Roadwarden's Boots")
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityLabel(stage == .opening ? "Open casket" : "Reward casket")
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.accessibilityValue(notice.verified ? RandomEventPresentationCopy.verified :
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.animation(reduceMotion ? nil : .easeOut(duration: 0.5), value: notice.bestMetres)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.font(.title3).accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.frame(height: 230).clipped().accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.frame(width: 280, height: 220).accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.offset(x: arrived || reduceMotion ? 0 : 12, y: portrait ? 0 : 4)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.offset(y: moved || reduceMotion ? 0 : 20)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.opacity(arrived || reduceMotion ? 1 : 0)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.opacity(moved || reduceMotion ? 1 : 0)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.opacity(stampLanded || reduceMotion ? 1 : 0)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	.scaleEffect(stampLanded || reduceMotion ? 1 : 1.12)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	@AccessibilityFocusState private var headingFocused: Bool
    Task 4: iOS part A	3	Apps/iOS/PhoneRandomEventViews.swift	@Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	Circle().fill(IronroadStyle.phoneBronze).frame(width: 5, height: 5).accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	Image(image).resizable().scaledToFit().frame(width: 48, height: 48).accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	RandomEventRoadScene(artwork: artwork, portrait: true, reduceMotionOverride: reduceMotionOverride)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	RoadwardenCasketRig(isOpen: stage == .opening && (moved || reduceMotion),
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	RoadwardenMotes(reduceMotion: reduceMotion || portrait)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	continueAction: advance, reduceMotionOverride: reduceMotionOverride, referenceDate: referenceDate)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	guard !reduceMotion, scenePhase == .active else { stampLanded = true; return }
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	if reduceMotion {
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	private var entering: Bool { !portrait && !reduceMotion && !arrived }
    Task 4: iOS part A	3	Apps/iOS/PhoneRandomEventViews.swift	private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    Task 4: iOS part A	2	Apps/iOS/PhoneRandomEventViews.swift	reduceMotion: reduceMotion)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	reduceMotionOverride: reduceMotionOverride)
    Task 4: iOS part A	3	Apps/iOS/PhoneRandomEventViews.swift	var reduceMotionOverride: Bool? = nil
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	}.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneRandomEventViews.swift	}.clipped().accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneReadStatusView.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	LootCasketRevealReplay(reduceMotion: reduceMotion)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	RewardLightView(opening: .roadwardenOpen, layer: .haze, isOpen: true, reduceMotion: reduceMotion)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	Text("LOOT CASKET · REVIEW · DEBUG · progress \(progress, specifier: "%.2f")\(reduceMotion ? " · reduce motion" : "")")
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	if !reduceMotion {
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	init(isOpen: Bool, reduceMotion: Bool) {
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	init(progress: Double, reduceMotion: Bool) {
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	isEnabled: animated && !reduceMotion)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	let clock = animated && !reduceMotion && scenePhase == .active
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	let reduceMotion: Bool
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	paused: !animated || reduceMotion || scenePhase != .active)) { context in
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	private let reduceMotion: Bool
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	private var lidAngle: Double { reduceMotion ? 0 : (1 - swing) * Self.swingDegrees }
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	reduceMotion = arguments.contains("--loot-casket-reduce-motion")
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	reduceMotionOverride: reduceMotion ? true : nil,
    Task 5: iOS part B	2	Apps/iOS/PhoneRoadwardenArtwork.swift	self.reduceMotion = reduceMotion
    Task 5: iOS part B	3	Apps/iOS/PhoneRoadwardenArtwork.swift	var reduceMotion: Bool
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	var rig = RoadwardenCasketRig(isOpen: false, reduceMotion: reduceMotion)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	}.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenArtwork.swift	}.accessibilityHidden(true).allowsHitTesting(false)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	.environment(\.dynamicTypeSize, configuration.largestText ? .accessibility5 : systemTextSize)
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	@Environment(\.dynamicTypeSize) private var systemTextSize
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	continueAction: { state.advance() }, reduceMotionOverride: motionOverride,
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	largestText = arguments.contains("--roadwarden-largest-text")
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	let reduceMotion: Bool
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	private var motionOverride: Bool? { configuration.reduceMotion ? true : nil }
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	reduceMotion = arguments.contains("--roadwarden-reduce-motion")
    Task 5: iOS part B	1	Apps/iOS/PhoneRoadwardenProof.swift	reduceMotionOverride: motionOverride, referenceDate: configuration.now)
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityAddTraits(selected == item ? .isSelected : [])
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityElement(children: .combine)
    Task 4: iOS part A	5	Apps/iOS/PhoneRootScreen.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityElement(children: .ignore)
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityFocused(focusedTab, equals: item)
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityHidden(!shell.isShowingJourney || shellOverlayVisible)
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityHidden(presentation.isClosed)
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityHidden(shell.openDestination != destination)
    Task 4: iOS part A	6	Apps/iOS/PhoneRootScreen.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityHint(mapLocked && item == .map ? "Locked" : "Tap to open; tap again to close")
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityHint(selected == item ? "Closes this panel" : "Opens \(item.title)")
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityLabel("Closed iron gate. The world is not yet available.")
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityLabel("Dismiss Power guide")
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityLabel("Open notifications")
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityLabel("Opening the fight")
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityLabel("Walking")
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityLabel("\(count) unread notifications")
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityLabel("\(title), \(value)")
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityLabel(item.title)
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.accessibilityValue([selected == item ? "Selected" : nil,
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.animation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3),
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	.onChange(of: reduceMotion) { _, newValue in
    Task 4: iOS part A	2	Apps/iOS/PhoneRootScreen.swift	.transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	@AccessibilityFocusState private var focusedTab: ShellDestination?
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	avatarDirector.reduceMotion = newValue
    Task 4: iOS part A	2	Apps/iOS/PhoneRootScreen.swift	avatarDirector.reduceMotion = reduceMotion
    Task 4: iOS part A	1	Apps/iOS/PhoneRootScreen.swift	let focusedTab: AccessibilityFocusState<ShellDestination?>.Binding
    Task 4: iOS part A	1	Apps/iOS/PhoneSealedRewardView.swift	.accessibilityHint(isTappable ? SealedRewardRevealCopy.accessibilityHint : "")
    Task 4: iOS part A	1	Apps/iOS/PhoneSealedRewardView.swift	.accessibilityLabel("New item in your collection log")
    Task 4: iOS part A	1	Apps/iOS/PhoneSealedRewardView.swift	.accessibilityLabel(SealedRewardRevealCopy.accessibilityLabel(reveal))
    Task 4: iOS part A	1	Apps/iOS/PhoneSealedRewardView.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 4: iOS part A	1	Apps/iOS/PhoneSealedRewardView.swift	PhoneDropCasketIcon(isOpen: opened != nil, reduceMotion: reduceMotion)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	"\(kindLabel), \(entryTitle), \(accessibilityAmountText) "
    Task 5: iOS part B	6	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	2	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	5	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	5	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityHint(
    Task 5: iOS part B	3	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityLabel(
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityLabel("Try again")
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityLabel("Try loading active effects again")
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityLabel("\(label), \(value) XP")
    Task 5: iOS part B	2	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityLabel(accessibilityLabel)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	.accessibilityValue(
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	SkillProgressBar.accessibilityValue(progress: snapshot.progress, level: snapshot.level)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillDetailScreen.swift	private var accessibilityAmountText: String {
    Task 5: iOS part B	2	Apps/iOS/PhoneSkillDetailScreen.swift	private var accessibilityLabel: String {
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	.accessibilityElement(children: .ignore)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	.accessibilityHint("Opens \(snapshot.skill.displayName) training history")
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	.accessibilityHint("Shows the levels needed for your next Power level")
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	.accessibilityLabel("\(snapshot.skill.displayName), "
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	.accessibilityValue(accessibilityValue)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	@Environment(\.dynamicTypeSize) private var dynamicType
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	if let warning = snapshot.decayWarning { parts.append(warning.accessibilityText) }
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	let columnCount = dynamicType.isAccessibilitySize ? 2 : 3
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	let rowHeight = max(dynamicType.isAccessibilitySize ? 116 : 64,
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	var accessibilityValue: String {
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillGridScreen.swift	var parts = [SkillProgressBar.accessibilityValue(progress: snapshot.progress, level: snapshot.level)]
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillLiftsSection.swift	.accessibilityElement(children: .combine)
    Task 5: iOS part B	1	Apps/iOS/PhoneSkillLiftsSection.swift	.accessibilityLabel(DiaryCopy.diaryMarkAccessibilityLabel)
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
    Task 4: iOS part A	1	Apps/iOS/RewardLightView.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/RewardLightView.swift	let animated = !reduceMotion && (animatesContinuously || raw < Self.settleAfterMS)
    Task 4: iOS part A	1	Apps/iOS/RewardLightView.swift	let stage = RewardLightState.stage(isOpen: isOpen, elapsedMS: Int(raw), reduceMotion: reduceMotion)
    Task 4: iOS part A	1	Apps/iOS/RewardLightView.swift	let strength = reduceMotion ? 1 : min(1, raw / 250)
    Task 4: iOS part A	1	Apps/iOS/RewardLightView.swift	paused: !isOpen || reduceMotion || settled || scenePhase != .active
    Task 4: iOS part A	1	Apps/iOS/RewardLightView.swift	var reduceMotion: Bool
    Task 5: iOS part B	1	Apps/iOS/SettingsBodyMassHealthSyncSection.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/SettingsDecayPauseSection.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/SettingsPrayerSection.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/SettingsScreen.swift	.accessibilityElement(children: .contain)
    Task 5: iOS part B	1	Apps/iOS/SettingsScreen.swift	.accessibilityHidden(true)
    Task 5: iOS part B	1	Apps/iOS/SettingsScreen.swift	.accessibilityLabel("Save Settings")
    Task 5: iOS part B	2	Apps/iOS/SettingsScreen.swift	.foregroundStyle(IronroadStyle.header).frame(width: 29).accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	.accessibilityAddTraits(selected ? .isSelected : [])
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	.accessibilityElement(children: .combine)
    Task 4: iOS part A	2	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	3	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	.accessibilityLabel("\(chart.title(for: node)). \(chart.detail(for: node))")
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	.accessibilityLabel("\(region.name) terrain")
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	.accessibilityLabel(label).accessibilityIdentifier("phone.route-map.\(id)")
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	.accessibilityValue("\(Int(zoom * 100)) per cent")
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	.allowsHitTesting(false).accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	.opacity(reduceTransparency ? 1 : 0.91)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift	@Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellNavigationDepth.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	.accessibilityAction(.escape, onDismiss)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	.accessibilityAddTraits(.isHeader)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	.accessibilityHidden(destination == nil)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	.mask(PhonePanelReveal(progress: reduceMotion ? 1 : reveal, source: source, panel: panelFrame))
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	.opacity(displayed == nil ? 0 : reduceMotion ? Double(reveal) : 1)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	.opacity(reduceTransparency ? 1 : 0.30))
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	.opacity(reduceTransparency ? 1 : PhoneShellOverlayLayout.surfaceOpacity))
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 4: iOS part A	2	Apps/iOS/WorldMap/PhoneShellOverlay.swift	@Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    Task 4: iOS part A	1	Apps/iOS/WorldMap/PhoneShellOverlay.swift	reduceMotion
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapAvatarMarker.swift	.accessibilityElement(children: .ignore)
    Task 4: iOS part A	3	Apps/iOS/WorldMap/WorldMapAvatarMarker.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapAvatarMarker.swift	.accessibilityLabel("You are here")
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapAvatarMarker.swift	.onChange(of: reduceMotion) { _, _ in configure(presentation: presentation, bake: bake) }
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapAvatarMarker.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapAvatarMarker.swift	animator.play(clip: clip, reduceMotion: reduceMotion, onComplete: onClipComplete)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapNodeMarker.swift	.accessibilityAddTraits(onTap != nil ? .isButton : [])
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapNodeMarker.swift	.accessibilityElement(children: .ignore)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapNodeMarker.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapNodeMarker.swift	.accessibilityHint(tapHint)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapNodeMarker.swift	.accessibilityLabel(accessibilityLabel)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapNodeMarker.swift	private var accessibilityLabel: String {
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapView.swift	.accessibilityElement(children: .contain)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapView.swift	.accessibilityHidden(true)
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapView.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapView.swift	if !reduceMotion, avatarBake != nil, let avatarWalkDuration, avatarWalkDuration > 0 {
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapView.swift	reduceMotion
    Task 4: iOS part A	1	Apps/iOS/WorldMap/WorldMapView.swift	reduceMotion ? nil : avatarMovementAnimation,
    Permanent: the Watch root text-size cap	1	Apps/watchOS/IronroadWatchApp.swift	.dynamicTypeSize(...DynamicTypeSize.large)
    Task 3: watchOS app	1	Apps/watchOS/WatchActivityReceiptView.swift	.accessibilityElement(children: .contain)
    Task 3: watchOS app	1	Apps/watchOS/WatchCharacterHomeScreen.swift	@Environment(\.dynamicTypeSize) private var typeSize
    Task 3: watchOS app	1	Apps/watchOS/WatchCharacterHomeScreen.swift	}.buttonStyle(.plain).accessibilityLabel("View equipped character")
    Task 3: watchOS app	1	Apps/watchOS/WatchCharacterHomeScreen.swift	}.buttonStyle(.plain).accessibilityLabel("\(snapshot.skill.displayName), level \(snapshot.level)")
    Task 3: watchOS app	1	Apps/watchOS/WatchEnergyDetailScreen.swift	.environment(\.accessibilityReduceMotion, true)
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentDiscovery.swift	.accessibilityAddTraits(.isHeader)
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentDiscovery.swift	.accessibilityElement(children: .contain)
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	.accessibilityAction(named: "Cancel move") { cancelMove() }
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	.accessibilityAction(named: "Pick up to move") { movingID = id }
    Task 3: watchOS app	2	Apps/watchOS/WatchEquipmentScreens.swift	.accessibilityAction(named: "Place selected item here") {
    Task 3: watchOS app	3	Apps/watchOS/WatchEquipmentScreens.swift	.accessibilityElement(children: .ignore)
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	.accessibilityHidden(true)
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	.accessibilityHint("Open Challenges")
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	.accessibilityHint("Tap to place selected item")
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	.accessibilityHint(movingID == nil ? "Drag to arrange" : "Tap to place selected item")
    Task 3: watchOS app	3	Apps/watchOS/WatchEquipmentScreens.swift	.accessibilityLabel("Slot \(index + 1), \(label)")
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	.accessibilityLabel("\(position.title), \(item?.item.name ?? "empty")")
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	.allowsHitTesting(false).accessibilityHidden(true)
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	.onChange(of: dynamicTypeSize) { _, _ in cancelMove() }
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	@Environment(\.dynamicTypeSize) private var dynamicTypeSize
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	dynamicTypeSize > .xLarge ? 2 : width < 185 ? 3 : 4
    Task 3: watchOS app	1	Apps/watchOS/WatchEquipmentScreens.swift	index: index, large: dynamicTypeSize > .xLarge,
    Task 3: watchOS app	1	Apps/watchOS/WatchHoneycombLauncher.swift	.accessibilityHint("Returns the Home tile to the middle")
    Task 3: watchOS app	1	Apps/watchOS/WatchHoneycombLauncher.swift	.accessibilityLabel("Centre honeycomb")
    Task 3: watchOS app	1	Apps/watchOS/WatchHoneycombLauncher.swift	.accessibilityLabel("Navigation grid")
    Task 3: watchOS app	1	Apps/watchOS/WatchHoneycombLauncher.swift	@Environment(\.accessibilityReduceMotion) private var reduceMotion
    Task 3: watchOS app	1	Apps/watchOS/WatchHoneycombLauncher.swift	withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpDialog.swift	.accessibilityAddTraits(.isHeader)
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpDialog.swift	.accessibilityElement(children: .ignore)
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpDialog.swift	.accessibilityHidden(true)
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpDialog.swift	.accessibilityLabel("\(gain.congratulations) \(gain.newLevel)")
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpDialog.swift	.opacity(reduceMotion || illuminated ? 1 : 0.15)
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpDialog.swift	@Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpDialog.swift	guard !reduceMotion else { illuminated = true; return }
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpDialog.swift	if WatchMasterProof.screen != nil && ProcessInfo.processInfo.arguments.contains("--watch-proof-reduce-motion") { return true }
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpDialog.swift	private var reduceMotion: Bool {
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpDialog.swift	return systemReduceMotion
    Task 3: watchOS app	1	Apps/watchOS/WatchLevelUpNotification.swift	.accessibilityAddTraits(.isHeader)
    Task 3: watchOS app	2	Apps/watchOS/WatchLevelUpNotification.swift	.accessibilityElement(children: .combine)
    Task 3: watchOS app	1	Apps/watchOS/WatchMasterProof.swift	@Environment(\.dynamicTypeSize) private var typeSize
    Task 3: watchOS app	1	Apps/watchOS/WatchMasterProof.swift	content.environment(\.dynamicTypeSize, .xxxLarge)
    Task 3: watchOS app	1	Apps/watchOS/WatchMasterProof.swift	if WatchMasterProof.screen != nil && ProcessInfo.processInfo.arguments.contains("--watch-proof-large-text") {
    Task 3: watchOS app	1	Apps/watchOS/WatchMasterStyle.swift	.accessibilityHidden(true)
    Task 3: watchOS app	1	Apps/watchOS/WatchMasterStyle.swift	.accessibilityLabel(artwork.description)
    Task 3: watchOS app	1	Apps/watchOS/WatchMasterStyle.swift	}.frame(height: 5).accessibilityHidden(true)
    Task 3: watchOS app	1	Apps/watchOS/WatchResourceIsland.swift	.accessibilityHint("Opens resource details")
    Task 3: watchOS app	1	Apps/watchOS/WatchResourceIsland.swift	.accessibilityLabel(facts.map { "\($0.title), \($0.value)" }.joined(separator: ". "))
    Task 3: watchOS app	2	Apps/watchOS/WatchResourceIsland.swift	.buttonStyle(.plain).accessibilityLabel("\(fact.title), \(fact.value)")
    Task 3: watchOS app	1	Apps/watchOS/WatchResourceIsland.swift	@Environment(\.dynamicTypeSize) private var typeSize
    Task 3: watchOS app	1	Apps/watchOS/WatchResourceIsland.swift	}.buttonStyle(.plain).accessibilityElement(children: .ignore)
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	([snapshot.isAtMaximumLevel ? "Mastered" : SkillProgressBar.accessibilityValue(progress: snapshot.progress, level: snapshot.level)]
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	+ [snapshot.decayWarning?.accessibilityText].compactMap { $0 }).joined(separator: ", ")
    Task 3: watchOS app	8	Apps/watchOS/WatchSkillGridScreen.swift	.accessibilityElement(children: .combine)
    Task 3: watchOS app	2	Apps/watchOS/WatchSkillGridScreen.swift	.accessibilityElement(children: .ignore)
    Task 3: watchOS app	3	Apps/watchOS/WatchSkillGridScreen.swift	.accessibilityHidden(true)
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	.accessibilityHint(
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	.accessibilityLabel(
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	.accessibilityLabel("\(label), \(value) XP")
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	.accessibilityLabel("\(snapshot.skill.displayName), "
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	.accessibilityLabel(isScored ? "\(XPFormat.whole(xp)) XP gained" : "Not scored")
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	.accessibilityValue(accessibilityValue)
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	@Environment(\.dynamicTypeSize) private var dynamicTypeSize
    Task 3: watchOS app	2	Apps/watchOS/WatchSkillGridScreen.swift	@Environment(\.dynamicTypeSize) private var typeSize
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	let layout = dynamicTypeSize.isAccessibilitySize
    Task 3: watchOS app	1	Apps/watchOS/WatchSkillGridScreen.swift	var accessibilityValue: String {
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	.accessibilityElement(children: .ignore)
    Task 3: watchOS app	3	Apps/watchOS/WatchWorkoutDashboard.swift	.accessibilityHidden(true)
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	.accessibilityHint("Opens \(item.title)")
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	.accessibilityHint("Opens your progress and latest workout")
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	.accessibilityIdentifier(item.accessibilityID)
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	.accessibilityLabel("Home")
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	.accessibilityLabel(item.title)
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	.accessibilityValue(headline.map { "\(HomeHeadline.primaryTitle) \($0.primaryValue)" } ?? "Levels not loaded")
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	.accessibilityValue(item == .results
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	@Environment(\.dynamicTypeSize) private var dynamicTypeSize
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	if dynamicTypeSize > .xLarge {
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutDashboard.swift	var accessibilityID: String {
    Task 3: watchOS app	3	Apps/watchOS/WatchWorkoutOutcomeScreen.swift	.accessibilityAddTraits(.isHeader)
    Task 3: watchOS app	2	Apps/watchOS/WatchWorkoutOutcomeScreen.swift	.accessibilityElement(children: .combine)
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutOutcomeScreen.swift	.accessibilityElement(children: .ignore)
    Task 3: watchOS app	4	Apps/watchOS/WatchWorkoutOutcomeScreen.swift	.accessibilityHidden(true)
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutOutcomeScreen.swift	.accessibilityLabel("Close result")
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutOutcomeScreen.swift	.accessibilityLabel(facts.forecastAt == nil
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutOutcomeScreen.swift	.accessibilityLabel(spokenLabel)
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutStyle.swift	.accessibilityElement(children: .combine)
    Task 3: watchOS app	3	Apps/watchOS/WatchWorkoutStyle.swift	.accessibilityHidden(true)
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutStyle.swift	.accessibilityLabel("Total level \(totalLevel)")
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutStyle.swift	.accessibilityLabel("\(xpText) XP gained")
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutStyle.swift	@Environment(\.dynamicTypeSize) private var dynamicTypeSize
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutStyle.swift	let layout = dynamicTypeSize.isAccessibilitySize
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutsRootScreen.swift	.accessibilityLabel(status.full)
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutsRootScreen.swift	.frame(width: size.width, height: dynamicTypeSize <= .xLarge ? size.height : nil, alignment: .top)
    Task 3: watchOS app	2	Apps/watchOS/WatchWorkoutsRootScreen.swift	@Environment(\.dynamicTypeSize) private var dynamicTypeSize
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutsRootScreen.swift	edges: settings.configuration != nil && dynamicTypeSize <= .xLarge ? .all : .bottom)
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutsRootScreen.swift	height: size.height + (status == nil && dynamicTypeSize <= .xLarge
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutsRootScreen.swift	if dynamicTypeSize > .xLarge {
    Task 3: watchOS app	1	Apps/watchOS/WatchWorkoutsRootScreen.swift	if settings.configuration != nil, dynamicTypeSize <= .xLarge {
    Task 2: Shared tests	3	AppsTests/Shared/AvatarAnimatorTests.swift	animator.play(clip: clip, reduceMotion: false)
    Task 2: Shared tests	1	AppsTests/Shared/AvatarAnimatorTests.swift	animator.play(clip: clip, reduceMotion: false, onComplete: { completions += 1 })
    Task 2: Shared tests	1	AppsTests/Shared/AvatarAnimatorTests.swift	animator.play(clip: clip, reduceMotion: true)
    Task 2: Shared tests	1	AppsTests/Shared/AvatarAnimatorTests.swift	func reduceMotionHoldsFrameZero() throws {
    Task 2: Shared tests	1	AppsTests/Shared/AvatarDirectorTests.swift	func reduceMotionSkipsWalkAndChain() {
    Task 2: Shared tests	1	AppsTests/Shared/AvatarDirectorTests.swift	let director = AvatarDirector(bakeID: "bake-1", initialCampState: .standing, reduceMotion: true)
    Task 2: Shared tests	1	AppsTests/Shared/AvatarQueueIntegrationTests.swift	animator.play(clip: clip, reduceMotion: false, onComplete: { [director] in
    Task 2: Shared tests	1	AppsTests/Shared/SkillPanelLevelTests.swift	#expect(!PhoneSkillTile(snapshot: value, height: 64).accessibilityValue.contains(SkillDecayForecastContent.warning))
    Task 2: Shared tests	1	AppsTests/Shared/SkillPanelLevelTests.swift	#expect(DisplayCopyPolicy.violations(in: value.decayWarning!.accessibilityText).isEmpty)
    Task 2: Shared tests	1	AppsTests/Shared/SkillPanelLevelTests.swift	#expect(PhoneSkillTile(snapshot: value, height: 64).accessibilityValue.contains(SkillDecayForecastContent.warning))
    Task 2: Shared tests	1	AppsTests/Shared/SkillPanelLevelTests.swift	func forecastMarkerAccessibility() {
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/AvatarProofTests.swift	#expect(!sample.shouldAnimate(active: false, reduceMotion: false))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/AvatarProofTests.swift	#expect(!sample.shouldAnimate(active: true, reduceMotion: false))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/AvatarProofTests.swift	#expect(!sample.shouldAnimate(active: true, reduceMotion: true))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/AvatarProofTests.swift	#expect(sample.shouldAnimate(active: true, reduceMotion: false))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/AvatarProofTests.swift	@Test func lifecycleAndAccessibilityOverridePlayback() {
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/CelebrationFeedbackTests.swift	#expect(haptics.played == [CelebrationHaptics.beats(for: .large, reduceMotion: false)])
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/CelebrationFeedbackTests.swift	#expect(haptics.played == [CelebrationHaptics.beats(for: .large, reduceMotion: true)])
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/CelebrationFeedbackTests.swift	let (feedback, _, sounds) = try make(soundOn: true, reduceMotion: false)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/CelebrationFeedbackTests.swift	let (feedback, haptics, sounds) = try make(soundOn: false, reduceMotion: false)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/CelebrationFeedbackTests.swift	let (feedback, haptics, sounds) = try make(soundOn: true, reduceMotion: true)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/CelebrationFeedbackTests.swift	private func make(soundOn: Bool, reduceMotion: Bool) throws -> (CelebrationFeedback, Haptics, Sounds) {
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/CelebrationFeedbackTests.swift	return (CelebrationFeedback(haptics: haptics, sounds: sounds, defaults: defaults, reduceMotion: { reduceMotion }), haptics, sounds)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/LevelUpNotificationContentTests.swift	controller.traitOverrides.preferredContentSizeCategory = .accessibilityExtraLarge
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneActivityReceiptPresentationTests.swift	XCTAssertEqual(SkillProgressBar.accessibilityValue(progress: 0, level: 1), "0 per cent to level 2")
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneActivityReceiptPresentationTests.swift	XCTAssertEqual(SkillProgressBar.accessibilityValue(progress: 0.42, level: 61), "42 per cent to level 62")
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneActivityReceiptPresentationTests.swift	XCTAssertEqual(SkillProgressBar.accessibilityValue(progress: 0.7, level: 99), "maximum level")
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneActivityReceiptPresentationTests.swift	final class SkillProgressBarAccessibilityTests: XCTestCase {
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneBagItemMenuTests.swift	#expect(rows.map(\.accessibilityLabel) == ["Rub Greater Lamp", "Examine Greater Lamp", "Cancel"])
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
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneRoadwardenPresentationTests.swift	"--roadwarden-reduce-motion", "--roadwarden-largest-text"
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneRoadwardenPresentationTests.swift	.environment(\.dynamicTypeSize, .accessibility5)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneRoadwardenPresentationTests.swift	.environment(\.dynamicTypeSize, .accessibility5))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneRoadwardenPresentationTests.swift	XCTAssertTrue(configuration.reduceMotion)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneRoadwardenPresentationTests.swift	advance: {}, skip: {}, reduceMotionOverride: true)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneRoadwardenPresentationTests.swift	reduceMotionOverride: true).environment(\.scenePhase, .background))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneRoadwardenPresentationTests.swift	reduceMotionOverride: true, referenceDate: configuration.now)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneRoadwardenPresentationTests.swift	stage: .cosmetic, advance: {}, skip: {}, reduceMotionOverride: true))
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneSkillsWidgetPresentationTests.swift	.environment(\.dynamicTypeSize, .accessibility3), size: size,
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneSkillsWidgetPresentationTests.swift	.environment(\.dynamicTypeSize, typeSize)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneSkillsWidgetPresentationTests.swift	for typeSize in [DynamicTypeSize.large, .accessibility3] {
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneStrengthStandardsPresentationTests.swift	.environment(\.dynamicTypeSize, typeSize)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneStrengthStandardsPresentationTests.swift	for (name, typeSize) in [("narrow", DynamicTypeSize.large), ("accessibility", .accessibility3)] {
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneStrengthStandardsPresentationTests.swift	renderer.scale = typeSize.isAccessibilitySize ? 1 : 2
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/PhoneWorkoutPresentationTests.swift	performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true)
    Tasks 4-5: iOS tests, removed with their screens	1	AppsTests/iOS/WorkoutReadModelTests.swift	#expect(chest.decayWarning?.accessibilityText == SkillDecayForecastContent.warning)
    Task 3: watchOS app	1	AppsTests/watchOS/WatchEquipmentReadTests.swift	("small", 162, .medium), ("wide", 198, .medium), ("large-text", 162, .accessibility1)
    Task 3: watchOS app	1	AppsTests/watchOS/WatchEquipmentReadTests.swift	@Test("Export actual server-backed item presentation for small, wide and large-text Watch review")
    Task 3: watchOS app	1	AppsTests/watchOS/WatchEquipmentReadTests.swift	for (name, width, size): (String, CGFloat, DynamicTypeSize) in [
    Task 3: watchOS app	1	AppsTests/watchOS/WatchEquipmentReadTests.swift	try export(WatchEquipmentItemFacts(item: item).environment(\.dynamicTypeSize, size),
    Task 3: watchOS app	1	AppsTests/watchOS/WatchEquipmentReadTests.swift	}.environment(\.dynamicTypeSize, size), width: width, name: "watch-inventory-\(name).png")
    Task 3: watchOS app	1	AppsTests/watchOS/WatchOutcomeReducerTests.swift	#expect(skills.snapshots.first { $0.skill == .chest }?.decayWarning?.accessibilityText
    Task 3: watchOS app	1	AppsTests/watchOS/WatchOutcomeReducerTests.swift	.environment(\.dynamicTypeSize, .accessibility2), width: 162,
    Task 3: watchOS app	1	AppsTests/watchOS/WatchOutcomeReducerTests.swift	.environment(\.dynamicTypeSize, typeSize)
    Task 3: watchOS app	1	AppsTests/watchOS/WatchOutcomeReducerTests.swift	for (sizeName, typeSize) in [("default", DynamicTypeSize.large), ("large", .accessibility3)] {
    Task 3: watchOS app	1	AppsTests/watchOS/WatchOutcomeReducerTests.swift	name: "watch-notification-large-text.png")
    Task 3: watchOS app	1	AppsTests/watchOS/WatchWorkoutStyleTests.swift	#expect(!WatchSkillTile(snapshot: snapshot).accessibilityValue.contains(SkillDecayForecastContent.warning))
    Task 3: watchOS app	1	AppsTests/watchOS/WatchWorkoutStyleTests.swift	#expect(WatchSkillTile(snapshot: snapshot).accessibilityValue.contains(SkillDecayForecastContent.warning))
    Task 3: watchOS app	1	AppsTests/watchOS/WatchWorkoutStyleTests.swift	("large-text", 162, .accessibility1)
    Task 3: watchOS app	2	AppsTests/watchOS/WatchWorkoutStyleTests.swift	.environment(\.dynamicTypeSize, size),
    Task 3: watchOS app	1	AppsTests/watchOS/WatchWorkoutStyleTests.swift	@Test("Export actual workout cards and launcher at small, wide and large-text sizes")
    Task 3: watchOS app	1	AppsTests/watchOS/WatchWorkoutStyleTests.swift	for (name, width, size): (String, CGFloat, DynamicTypeSize) in [
    Task 3: watchOS app	1	AppsTests/watchOS/WatchWorkoutStyleTests.swift	func forecastMarkerAccessibility() {
    Task 3: watchOS app	1	AppsTests/watchOS/WatchWorkoutStyleTests.swift	try export(workoutComponents.environment(\.dynamicTypeSize, size),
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
