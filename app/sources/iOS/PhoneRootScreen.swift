import IronroadCore
import SwiftUI
import UIKit

struct PhoneRootScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var energyStore: RecoveryEnergyStore
    @ObservedObject var notifications: PhoneNotificationCoordinator
    @ObservedObject private var outcomeInbox: PhoneOutcomeInbox
    @StateObject private var equipmentModel: PhoneEquipmentViewModel
    @StateObject private var widgetPublisher: PhoneSkillsWidgetPublisher
    @StateObject private var fight: PhoneFightCoordinator
    @StateObject private var journey: PhoneJourneyStore
    @StateObject private var workoutCoordinator: PhoneWorkoutRefreshCoordinator
    @StateObject private var cardioStore: CardioAwardStore
    @StateObject private var prayerStore: PrayerAwardStore
    @StateObject private var bodyMassHealthSync: BodyMassHealthSyncStore
    @StateObject private var decayPause: PhoneDecayPauseStore
    @StateObject private var fadingSpeed: PhoneFadingSpeedStore
    @StateObject private var hevySwitch: PhoneHevySwitchStore
    @StateObject private var hevyConnection: PhoneHevyConnectionStore
    @StateObject private var randomEvents: PhoneRandomEventStore
    @StateObject private var bagStore: PhoneBagStore
    @StateObject private var petStore: PhonePetStore
    /// Nil while the world is closed, and then nothing says there is one.
    @State private var bestiary: PhoneBestiaryStore?
    @StateObject private var itemLogStore: PhoneItemLogStore
    @StateObject private var shopStore: PhoneShopStore
    /// Owned by the app, which installs the Watch relay on it at launch.
    @ObservedObject private var lampSpends: PhoneLampSpendBook
    /// The app's too: a workout outlives any one screen.
    @State private var liveWorkout: LiveWorkoutStore
    @State private var whetstones: WhetstoneBook
    /// Everybody who plays, for Friends, Settings and the welcome.
    @State private var friends: FriendsStore
    @StateObject private var clueScrolls: PhoneClueScrollStore
    @StateObject private var diaries: PhoneDiaryStore
    /// Stage 5, Task 3: lets a `--ironroad-demo-activity-receipts` fixture
    /// serve the Adventure Log's workout detail and "Same activity?" answer
    /// without a server, through the same shell a player uses. `nil` in
    /// production.
    private let activityDetailRequest: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)?
    private let activityAnswerRequest: (@Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload)?
    @StateObject private var diaryCelebration: PhoneDiaryCelebrationQueue
    @ObservedObject private var diaryPushRouter = PhoneDiaryPushRouter.shared
    @ObservedObject private var bonusWeekendRouter = PhoneBonusWeekendRouter.shared
    @ObservedObject private var forecastNudgeRouter = PhoneForecastNudgeRouter.shared
    /// Set by `handlePushTap`'s `.openDiary` outcome (the tapped tier is
    /// already acknowledged): switches the Notice Board tab to Achievements
    /// and pushes this diary's own page, consumed by `PhoneNoticeBoardScreen`.
    @State private var pendingDiaryPushRoute: DiaryID?
    /// Counts the times a sheet was waited for with a tapped diary notification.
    @State private var diaryPushLooks = 0
    /// The real workout name for the diary celebration's checklist header
    /// (DiaryCopy.workoutHeader), captured off the outcome sheet as it is
    /// shown — `presentIfNeeded` used to default to the placeholder "Today"
    /// unconditionally, since nothing ever passed the real one in
    /// (coordinator review 28 Sep, should-fix 11).
    @State private var lastWorkoutName = "Today"
    /// The XP Forecast (`pr-xp-forecast-screens`); shown only while
    /// `XPForecastFeature` is on.
    @State private var xpForecast = XPForecastDemo.makeStore() ?? XPForecastPhoneStore()
    @State private var presentsFind = false
    @State private var waitingBannerHeight: CGFloat = 0
    @State private var presentsRandomEvent = false
    @State private var showsLevelsLost = false
    @State private var challengesPresentation = ChallengesPresentation()
    @State private var smithPage: SmithPage?
    /// A marked entry may be above the current scroll position on a retained board.
    @State private var visitorOpening = 0
    @State private var widgetDefersRandomEvent = false
    @State private var widgetPresentationRevision = 0
    @State private var announcesRandomEvent = false
    @State private var randomEventReservation: (token: UUID, eventID: Int64, configurationVersion: Int)?
    @State private var encounterDismissalRevision = 0
    @State private var keyboardVisible = false
    /// The traveller's chart, open over the 3D road.
    @State private var chartIsOpen = false
    // The workout release exposes the closed world. Development previews are
    // explicit and are compiled out of Release builds.
    private static var previewsWorld: Bool {
        #if DEBUG
        return CommandLine.arguments.contains("--ironroad-demo-world")
            || CommandLine.arguments.contains("--ironroad-demo-fight")
            || VistaReview.isRequested
        #else
        return false
        #endif
    }
    private let runsLiveRefreshes: Bool
    private let runsPauseRefreshes: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.lockScreenPanel) private var lockScreenPanel
    @Environment(\.nearbyHeart) private var nearbyHeart
    /// Missing from the review fixtures, which take no keyboard.
    @Environment(ShellKeyboard.self) private var keyboard: ShellKeyboard?
    @State private var firstRunHidesGame = false
    /// Last night's Energy is on Home, or has yet to be looked for.
    @State private var morningIsDue = true

    @State private var shell: ShellOverlayPresentation
    // Remains true throughout the panel's closing animation, not just while
    // its logical destination is selected.
    @State private var shellOverlayVisible: Bool
    @State private var fitnessGuideSource: String?
    @State private var fitnessAnchors: [String: CGRect] = [:]
    @AppStorage("ironroad.shell.resource.horizontal") private var resourceHorizontal = 0.5
    @AppStorage("ironroad.shell.resource.vertical") private var resourceVertical = 1.0
    @State private var resourceDrag: CGSize = .zero
    private var chrome: ShellChrome {
        ShellChrome(destination: shell.openDestination, inFight: fight.isInFight,
                    isConnected: settings.configuration != nil)
    }
    private var fitnessGuide: FitnessLevelGuide {
        FitnessLevelGuide(
            levelsBySkill: Dictionary(uniqueKeysWithValues: viewModel.snapshots.map { ($0.skill, $0.level) }),
            totalXPBySkill: Dictionary(uniqueKeysWithValues: viewModel.snapshots.map { ($0.skill, $0.totalXP) }))
    }
    private var worldMusic: WorldMusic {
        WorldMusic(mix: WorldMusicMix(levels: Dictionary(uniqueKeysWithValues: viewModel.snapshots.map { ($0.skill, $0.level) })),
                   isInFront: shell.isShowingJourney)
    }
    @State private var tabFrames: [ShellDestination: CGRect] = [:]
    /// The frame last drawn. It remembers which side of the iPad's width the
    /// window was on, and places what floats above the shell.
    @State private var shellLayout = ShellLayout.make(size: .zero, inFight: false)
    /// What is open on each page, kept above anything a turn or a resize rearranges.
    @State private var place: ShellPlace
    @State private var settingsPresentationID = UUID()
    /// Set for one presentation of Settings: the one a CONNECT button opens,
    /// which arrives at Connection rather than the overview.
    @State private var settingsOpensConnection = false
    @State private var skillsPresentationID = UUID()
    @State private var sceneRefreshTask: Task<Void, Never>?

    // Task 4 (S1/S4): the baked character on the map. `avatarStore` is the
    // demo's bundled-only BakeStore (a server-side bake, S2, is out of
    // scope per the design); until plan A's bake pipeline produces real
    // output, app/sources/iOS/Resources/Bakes/index.json lists zero bakes, so
    // `avatarBake` stays nil and the map keeps drawing the pixel-art avatar
    // it always has -- nothing here regresses that.
    @State private var avatarDirector = AvatarDirector(bakeID: "")
    @State private var avatarStore: BakeStore = BundledBakeStore(bundle: .main)
    @State private var avatarBake: LoadedBake?
    @State private var avatarBakeIsApproximate = false
    /// The equipment-profile bake (Deviation 6): threaded down through
    /// PhoneSkillGridScreen to PhoneAdventurerSummaryCard/PhoneCompactAvatarStage/
    /// PhoneAdventurerAvatar so the Skills screen's compact avatar can show
    /// it, same as the map does with `avatarBake`.
    @State private var avatarEquipmentBake: LoadedBake?
    private var workoutHistory: PhoneAdventureLogViewModel { workoutCoordinator.history }
    private var bodyMass: PhoneBodyMassStore { workoutCoordinator.bodyMass }
    private var runsMixingReview: Bool {
        #if DEBUG
        ItemMixingReview.requested && !runsLiveRefreshes
        #else
        false
        #endif
    }
    private var showsTrain: Bool { liveWorkout.showsTrain }
    /// The player has the workout open and nothing may come up over it. A window
    /// just made wide is a moment behind in opening TRAIN's page, and counts too:
    /// a result let through in that moment would close the workout.
    private var workoutIsOpen: Bool { (place.train.isWorkoutOpen && liveWorkout.hasPage || place.train.run.isOpen) && !fight.isInFight }
    /// The workout has the screen: all of an iPhone, or an iPad's TRAIN page.
    private var workoutIsInFront: Bool {
        workoutIsOpen && (shellLayout.style == .phone || shell.openDestination == .train)
    }
    /// Nor does anything come up over the welcome when Settings has opened it.
    private func allows(_ what: WorkoutInterruption) -> Bool {
        !firstRunHidesGame && WorkoutCoverPolicy.allows(what, workoutInFront: workoutIsOpen, railShows: shellLayout.rail != nil && !place.train.isRoadOpen)
    }
    /// What the shrunk workout's bar asks the shell for. A fight has the whole well.
    private func liveBarHeight(on style: ShellLayout.Style) -> CGFloat {
        guard liveWorkout.workout != nil, !workoutIsOpen, !fight.isInFight else { return 0 }
        return style == .pad ? max(ShellLayout.padLiveBarHeight, place.train.barHeight + ShellLayout.padLiveBarGap)
            : max(ShellLayout.phoneLiveBarHeight, place.train.barHeight)
    }
    private var newestWorkoutEndDate: Date? { workoutHistory.workouts.map(\.endedAt).max() }

    init(
        viewModel: SkillGridViewModel,
        settings: ConnectionSettings,
        energyStore: RecoveryEnergyStore,
        notifications: PhoneNotificationCoordinator,
        lampSpends: PhoneLampSpendBook,
        liveWorkout: LiveWorkoutStore? = nil,
        runsLiveRefreshes: Bool = true,
        workoutCoordinator: PhoneWorkoutRefreshCoordinator? = nil,
        initialDestination: ShellDestination? = nil,
        cardioStore: CardioAwardStore? = nil,
        prayerStore: PrayerAwardStore? = nil,
        activityDetailRequest: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)? = nil,
        activityAnswerRequest: (@Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload)? = nil,
        bodyMassHealthSync: BodyMassHealthSyncStore? = nil,
        diaries: PhoneDiaryStore? = nil,
        randomEvents: PhoneRandomEventStore? = nil,
        pauseStore: (() -> PhoneDecayPauseStore)? = nil,
        equipment: PhoneEquipmentViewModel? = nil,
        place: ShellPlace? = nil
    ) {
        _place = State(initialValue: place ?? ShellPlace())
        self.viewModel = viewModel
        self.settings = settings
        self.energyStore = energyStore
        self.notifications = notifications
        self.runsLiveRefreshes = runsLiveRefreshes
        _whetstones = State(initialValue: WhetstoneBook(settings: settings))
        _liveWorkout = State(initialValue: liveWorkout
            ?? LiveWorkoutStore(.init(client: { nil }, scope: { "" }, energy: { nil }, isReady: false)))
        _friends = State(initialValue: .live(settings: settings))
        self.activityDetailRequest = activityDetailRequest
        self.activityAnswerRequest = activityAnswerRequest
        // An injected pause store may run independently of other live services.
        self.runsPauseRefreshes = runsLiveRefreshes || pauseStore != nil
        if let workoutCoordinator {
            precondition(workoutCoordinator.skills === viewModel,
                "The shell and workout coordinator must share Skills.")
            _workoutCoordinator = StateObject(wrappedValue: workoutCoordinator)
        } else {
            // Keep construction inside StateObject's lazy factory. A parent
            // update must retain the same history, receipt and body-mass owner.
            _workoutCoordinator = StateObject(wrappedValue: PhoneWorkoutRefreshCoordinator(
                settings: settings, inbox: notifications.inbox, skills: viewModel))
        }
        let sharedCardioStore = cardioStore ?? CardioAwardStore(settings: settings)
        _cardioStore = StateObject(wrappedValue: sharedCardioStore)
        let sharedPrayerStore = prayerStore ?? PrayerAwardStore(settings: settings)
        _prayerStore = StateObject(wrappedValue: sharedPrayerStore)
        _bodyMassHealthSync = StateObject(wrappedValue: bodyMassHealthSync ?? BodyMassHealthSyncStore(settings: settings))
        _decayPause = StateObject(wrappedValue: pauseStore?() ?? PhoneDecayPauseStore(settings: settings))
        _fadingSpeed = StateObject(wrappedValue: PhoneFadingSpeedStore(settings: settings))
        _hevySwitch = StateObject(wrappedValue: PhoneHevySwitchStore(settings: settings))
        _hevyConnection = StateObject(wrappedValue: PhoneHevyConnectionStore(settings: settings))
        _randomEvents = StateObject(wrappedValue: randomEvents ?? PhoneRandomEventStore(
            settings: settings, cardioAwards: sharedCardioStore, prayerAwards: sharedPrayerStore))
        _petStore = StateObject(wrappedValue: PhonePetStore(settings: settings, skills: viewModel))
        _bestiary = State(initialValue: Self.previewsWorld
            ? PhoneBestiaryStore(settings: settings, demo: runsLiveRefreshes ? nil : BestiaryPresentation.preview) : nil)
        _itemLogStore = StateObject(wrappedValue: PhoneItemLogStore(settings: settings))
        _shopStore = StateObject(wrappedValue: PhoneShopStore(settings: settings))
        _lampSpends = ObservedObject(wrappedValue: lampSpends)
        #if DEBUG
        let opensReviewCasket = !runsLiveRefreshes && CommandLine.arguments.contains("--ironroad-review-casket-opens")
        let clueStore = opensReviewCasket
            ? PhoneClueScrollStore(settings: settings, openDrop: { _, _, _, workoutID in Self.reviewCasketAnswer(workoutID) })
            : PhoneClueScrollStore(settings: settings)
        if !runsLiveRefreshes, CommandLine.arguments.contains("--ironroad-review-art-slots") {
            clueStore.seedForReview(Self.artSlotReviewClueBag)
        }
        #else
        let clueStore = PhoneClueScrollStore(settings: settings)
        #endif
        _clueScrolls = StateObject(wrappedValue: clueStore)
        let sharedDiaries = diaries ?? PhoneDiaryStore(
            settings: settings, healthEnabled: { sharedCardioStore.isOnForThisPlayer }
        )
        _diaries = StateObject(wrappedValue: sharedDiaries)
        _diaryCelebration = StateObject(wrappedValue: PhoneDiaryCelebrationQueue(diaries: sharedDiaries))
        _outcomeInbox = ObservedObject(wrappedValue: notifications.inbox)
        let sharedEquipment: PhoneEquipmentViewModel
        let sharedBag: PhoneBagStore
        #if DEBUG
        if !runsLiveRefreshes, CommandLine.arguments.contains("--ironroad-inventory-review") {
            sharedEquipment = PhoneEquipmentViewModel.preview(
                equipped: CommandLine.arguments.contains("--ironroad-review-equipped"))
            if ItemMixingReview.requested {
                sharedBag = ItemMixingReview.store(settings: settings)
            } else {
                sharedBag = PhoneBagStore.preview(
                    items: CommandLine.arguments.contains("--ironroad-lamp-ritual-review")
                        ? [ItemStack(itemID: LampGrade.lesser.itemID, quantity: 3),
                           ItemStack(itemID: LampGrade.greater.itemID, quantity: 5)]
                        : (CommandLine.arguments.contains("--ironroad-review-art-slots") ? Self.artSlotReviewStacks : []))
            }
        } else {
            sharedEquipment = PhoneEquipmentViewModel(settings: settings)
            sharedBag = PhoneBagStore(settings: settings)
        }
        #else
        sharedEquipment = PhoneEquipmentViewModel(settings: settings)
        sharedBag = PhoneBagStore(settings: settings)
        #endif
        _bagStore = StateObject(wrappedValue: sharedBag)
        let chosenEquipment = equipment ?? sharedEquipment
        _equipmentModel = StateObject(wrappedValue: chosenEquipment)
        _widgetPublisher = StateObject(wrappedValue: PhoneSkillsWidgetPublisher(
            settings: settings, skills: viewModel, equipment: chosenEquipment, bag: sharedBag, enabled: runsLiveRefreshes,
            appearanceCache: .init(kind: "widget-appearance", validate: { _ in })))
        #if DEBUG
            let demoFight = CommandLine.arguments.contains("--ironroad-demo-fight")
        #else
            let demoFight = false
        #endif
        let coordinator = demoFight
            ? PhoneFightCoordinator.demo()
            : PhoneFightCoordinator(settings: settings)
        _fight = StateObject(wrappedValue: coordinator)
        // The avatar's leg is the server's (wd-journey-phone). A DEBUG launch
        // with `--ironroad-demo-journey-leg=<n>` walks a local journey that
        // records nothing instead, for UI tests without a journey server.
        var journeyStore = PhoneJourneyStore(settings: settings)
        #if DEBUG
            let demoJourneyPrefix = "--ironroad-demo-journey-leg="
            if let argument = CommandLine.arguments.first(where: { $0.hasPrefix(demoJourneyPrefix) }),
               let leg = Int(argument.dropFirst(demoJourneyPrefix.count)) {
                journeyStore = PhoneJourneyStore.demo(at: leg)
            }
        #endif
        journeyStore.fight = coordinator
        _journey = StateObject(wrappedValue: journeyStore)

        var initialShell = ShellOverlayPresentation()
        if let initialDestination, initialDestination != .map {
            initialShell.select(initialDestination)
        } else if initialDestination == nil,
                  ShellLaunchPolicy.opensHome(arguments: ProcessInfo.processInfo.arguments) {
            // Open on Home rather than the bare gate, connected or not, so
            // the first thing a player sees says something. The gate stays
            // behind every panel and shows whenever none is open.
            initialShell.select(.home)
        }
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--ironroad-demo-equipment") {
                initialShell.select(.wornEquipment)
            } else if arguments.contains("--ironroad-demo-skills") {
                initialShell.select(.skills)
            } else if arguments.contains("--ironroad-demo-inventory") {
                initialShell.select(.inventory)
            } else if arguments.contains("--ironroad-demo-log") {
                initialShell.select(.adventureLog)
            }
            if let page = ShellPlace.openingPage, page != initialShell.openDestination { initialShell.select(page) }
        #endif
        _shell = State(initialValue: initialShell)
        _shellOverlayVisible = State(initialValue: initialShell.openDestination != nil)
    }

    #if DEBUG
    /// One of each art family, so a screenshot shows every item's slot proportion.
    private static let artSlotReviewStacks: [ItemStack] = ["lamp_lesser", "lamp_standard", "lamp_greater", "lamp_radiant",
        "wood_axe", "leather_hood", "plate_cuirass", "wayfarer_shield", "roadwarden_boots"]
        .map { ItemStack(itemID: ItemID(rawValue: $0), quantity: 1) }

    /// What the review bag's casket holds, for `--ironroad-review-casket-opens`.
    private nonisolated static func reviewCasketAnswer(_ workoutID: String) -> OpenDropsResponse {
        OpenDropsResponse(workoutID: workoutID, items: [SessionDropItemPayload(itemID: "lamp_standard", quantity: 1)],
                          opened: true, duplicate: false)
    }

    private static var artSlotReviewClueBag: ClueScrollBag {
        let scroll = ClueScrollPayload(id: "review-scroll", template: "workouts", conditionText: "Complete 3 workouts",
            skill: nil, target: 3, progress: 1, issuedAt: Date(timeIntervalSince1970: 1_788_000_000),
            completedAt: nil, completedWorkoutID: nil, reward: [])
        let ended = Date(timeIntervalSince1970: 1_788_000_000)
        let finished = ClueScrollPayload(id: "review-casket", template: "workouts", conditionText: "Complete 3 workouts",
            skill: nil, target: 3, progress: 3, issuedAt: ended,
            completedAt: ended, completedWorkoutID: "review-workout", reward: [])
        let bundle = SessionDropBundlePayload(workoutID: "review-workout", occurredAt: ended, state: .unopened,
            items: [SessionDropItemPayload(itemID: "lamp_standard", quantity: 1)])
        return try! ClueScrollBag(quests: QuestsPayload(active: [scroll], completed: [finished]),
                                  drops: SessionDropsPayload(bundles: [bundle], fragmentSets: []))
    }
    #endif

    private var shellPresentation: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            if shellLayout.style == .pad, !Self.previewsWorld {
                PadGateBackdrop(isDimmed: !shell.isShowingJourney, isBesideRail: true).ignoresSafeArea()
            }

            GeometryReader { proxy in
                let style = ShellLayout.style(windowWidth: proxy.size.width, previous: shellLayout.style)
                let size = style.frameSize(in: proxy.size)
                let layout = ShellLayout.make(size: size, style: style, inFight: fight.isInFight,
                                              showsTrain: showsTrain, liveBarHeight: liveBarHeight(on: style))
                let well = layout.well
                let pillarWidth = layout.style == .pad ? 0 : PhoneShellOverlayLayout.sideRailWidth
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        PhoneShellPillar().frame(width: pillarWidth)
                        TimelineView(.explicit(pauseTimelineDates)) { context in
                            let presentation = decayPause.presentation(at: context.date)
                            ZStack {
                                Group {
                                    if !Self.previewsWorld {
                                        PhoneClosedWorldView()
                                            .overlay {
                                                Color.black.opacity(shell.isShowingJourney ? 0 : 0.55)
                                                    .animation(PhoneShellOverlayLayout.dimming, value: shell.isShowingJourney)
                                                    .allowsHitTesting(false)
                                            }
                                            // The iPad's stands behind the whole window instead.
                                            .opacity(layout.style == .pad ? 0 : 1)
                                    } else if let session = fight.session {
                                        FightScreen(
                                            session: session,
                                            play: { fight.play($0) },
                                            setPrayer: { fight.setPrayer($0, lit: $1) },
                                            endTurn: { fight.endTurn() },
                                            flee: { fight.flee() }
                                        )
                                        .environment(\.travellerLooks, travellerLooks)
                                    } else if #available(iOS 27.0, *), VistaReview.isRequested {
                                        vista
                                    } else {
                                        WorldMapView(
                                            region: journey.region,
                                            avatarLegIndex: journey.displayedLeg,
                                            obscuredBottomFraction: 0,
                                            onSelectNode: { node in
                                                guard shell.isShowingJourney, journey.phase == .idle,
                                                      fight.phase == .idle else { return }
                                                if node.legIndex == journey.displayedLeg,
                                                   let speciesID = node.speciesToFight(bossDefeated: journey.state?.bossDefeated) {
                                                    Task { await fight.beginEncounter(speciesID: speciesID, leg: node.legIndex) }
                                                } else {
                                                    Task { await journey.tap(node) }
                                                }
                                            },
                                            allowsWalking: journey.phase == .idle && fight.phase == .idle,
                                            bossDefeated: journey.state?.bossDefeated,
                                            furthestLeg: journey.state?.furthestLeg,
                                            avatarPresentation: avatarDirector.presentation,
                                            avatarBake: isBakedAvatarEnabled ? avatarBake : nil,
                                            avatarWalkDuration: avatarDirector.walkDuration,
                                            avatarShowsApproximateGlyph: avatarBakeIsApproximate,
                                            avatarOnClipComplete: { avatarDirector.clipDidComplete() }
                                        )
                                    }
                                    if Self.previewsWorld {
                                        fightOverlay
                                        journeyOverlay
                                        // The 3D road brings its own.
                                        if !VistaReview.isRequested { worldMusic }
                                    }
                                }
                                pauseCurtain(presentation)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .allowsHitTesting(shell.isShowingJourney && !shellOverlayVisible)
                        PhoneShellPillar(isTrailing: true).frame(width: pillarWidth)
                    }
                    .frame(width: size.width, height: well.height)
                    .position(x: size.width / 2, y: well.midY)

                    PhoneShellOverlay(
                        destination: shell.openDestination,
                        tabFrames: tabFrames,
                        layout: layout,
                        title: { title(for: $0, in: layout) },
                        // Each has a foot of its own, where nothing runs on under it.
                        footFades: !(trainHasFoot || planHasFoot || layout.style == .pad && plansWeek),
                        page: { page(for: $0, in: layout) },
                        onDismiss: { shell.dismiss() },
                        didDismiss: {
                            shellOverlayVisible = false
                            if $0 == .settings {
                                settingsOpensConnection = false
                                settingsPresentationID = UUID()
                                place.settings.wasFoldedAway()
                            }
                        },
                        accessory: { titleAccessory(for: $0) },
                        trailing: { if $0 == .train, !workoutIsInFront { trainTrailing(layout) } }
                    ) { displayed, crossing in
                        ZStack {
                            ForEach(retainedPages(in: layout)) { destination in
                                retainedOverlayContent(for: destination, displayed: displayed.map { page(for: $0, in: layout) },
                                                       open: shell.openDestination.map { page(for: $0, in: layout) },
                                                       crossing: crossing, in: layout)
                            }
                        }
                    }

                    Color.clear
                        .frame(width: well.width, height: well.height)
                        .position(x: well.midX, y: well.midY)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("phone.shell.resource-boundary")
                    // On iPhone the shrunk workout stands where the figures do.
                    if chrome.capsule != .hidden, layout.style == .pad || layout.liveBar == nil {
                        floatingResources(in: layout)
                            .allowsHitTesting(fitnessGuideSource == nil)
                    }

                    if let rail = layout.rail {
                        PhoneShellRail(
                            groups: ShellDestination.railGroups(inFight: fight.isInFight, showsTrain: showsTrain), layout: layout,
                            selected: shell.selectedButton, select: { selectTab($0) },
                            mapLocked: !Self.previewsWorld, hasActiveVisitor: randomEvents.visitorUpdate != nil)
                            .frame(height: rail.height)
                            .position(x: rail.midX, y: rail.midY)
                        if let open = shell.openDestination, let tab = tabFrames[open] {
                            // The page's outline runs round its tab too, above the stone.
                            PhoneConnectedPanelShape(source: tab, panel: layout.panel, edge: .leading)
                                .stroke(PhoneShellOverlayLayout.outlineColour, lineWidth: 1.5)
                                .mask(alignment: .leading) { Rectangle().frame(width: rail.maxX) }
                                .allowsHitTesting(false)
                        }
                    } else { VStack(spacing: 0) {
                        if !fight.isInFight {
                            PhoneFrameNavigationBar(
                                items: ShellDestination.topRow,
                                selected: shell.selectedButton,
                                select: { selectTab($0) },
                                edge: .top,
                                unseenOutcomeCount: 0,
                                mapLocked: !Self.previewsWorld,
                                hasActiveVisitor: randomEvents.visitorUpdate != nil
                            )
                        }
                        Spacer(minLength: 0)
                        PhoneFrameNavigationBar(
                            items: ShellDestination.tabs(inFight: fight.isInFight, showsTrain: showsTrain).bottom,
                            selected: shell.selectedButton,
                            select: { selectTab($0) },
                            edge: .bottom,
                            unseenOutcomeCount: 0,
                                mapLocked: !Self.previewsWorld
                        )
                    } }
                }
                .frame(width: size.width, height: size.height)
                .overlay(alignment: .topLeading) {
                    if let source = fitnessGuideSource {
                        // A tab opens its page and puts the card away, so the iPad's rail is left alone.
                        let beside = layout.rail.map { CGRect(x: $0.maxX, y: 0, width: well.width - $0.maxX, height: well.height) } ?? well
                        Button { fitnessGuideSource = nil } label: {
                            Color.black.opacity(source == "skills" ? 0.48 : 0).contentShape(Rectangle())
                        }
                            .buttonStyle(.plain).frame(width: beside.width, height: beside.height)
                            .position(x: beside.midX, y: beside.midY)
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("phone.fitness.dismiss")
                        let panel = FloatingResourcePosition.guidePanel(
                            in: layout.panel, liveBar: layout.liveBar,
                            pill: layout.resources ?? (layout.liveBar == nil && chrome.capsule != .hidden
                                ? CGRect(x: well.minX, y: well.maxY - ShellLayout.resourceHeight,
                                         width: well.width, height: ShellLayout.resourceHeight) : nil))
                        let outfit = runsLiveRefreshes ? widgetPublisher.portraitWorn
                            : viewModel.ownBody(bag: bagStore.wardrobeOutfit)?.worn
                        let card = PhoneFitnessGuide(guide: fitnessGuide, worn: outfit) {
                            fitnessGuideSource = nil
                        }
                        PhoneGuidePlacement(anchor: source == "island" ? nil : fitnessAnchors[source],
                                            panel: panel, width: layout.style == .pad ? PhoneFitnessGuide.padWidth : 264) {
                            ViewThatFits(in: .vertical) {
                                card.fixedSize(horizontal: false, vertical: true)
                                ScrollView { card }.scrollIndicators(.hidden)
                            }
                        }
                    }
                }
                .onPreferenceChange(PhoneFitnessAnchors.self) { fitnessAnchors = $0 }
                .overlay(alignment: .topTrailing) {
                    PhoneNotificationOverlay(inbox: outcomeInbox,
                        showsBell: !fight.isInFight && (shell.openDestination == .home || shell.openDestination == .adventureLog)
                            // New routine stands there.
                            && !(layout.style == .phone && planHasFoot),
                        topInset: layout.bell.y - 22, trailingInset: size.width - layout.bell.x - 22,
                        availableHeight: max(240, well.height - 76))
                        .environment(\.shellLayout, layout)
                }
                .overlay(alignment: .top) {
                    PhoneEquipmentToastOverlay(equipment: equipmentModel, bag: bagStore, settings: settings,
                        mayPresent: outcomeInbox.banner == nil && !diaryCelebration.isPresenting && !fight.isInFight
                            && allows(.equipmentToast))
                        .shellNoticePlace(layout, isToast: true)
                        .shellNotice(layout, sides: 25)
                        .padding(.top, toastTop(in: layout, well: well))
                        .environment(\.shellLayout, layout)
                }
                .overlay(alignment: .top) {
                    PhoneMorningEnergyOverlay(store: energyStore, mayShow: mayShowMorning, isDue: $morningIsDue)
                        .shellNoticePlace(layout, isToast: false)
                        .shellNotice(layout, sides: 15)
                        .padding(.top, toastTop(in: layout, well: well))
                        .environment(\.shellLayout, layout)
                }
                .overlay {
                    if layout.style == .phone { PhoneShellBoundary().allowsHitTesting(false) }
                }
                // Retained panel outlines must not protrude beyond either rail.
                .clipped()
                .background {
                    if style == .phone {
                        PhoneFrameEdges(insets: proxy.safeAreaInsets, inFight: fight.isInFight)
                    }
                }
                .coordinateSpace(name: "phone.shell")
                .onPreferenceChange(PhoneShellTabFrames.self) { tabFrames = $0 }
                .environment(\.shellLayout, layout)
                .padding(.horizontal, style.margin)
                .padding(.bottom, style.foot)
                .onChange(of: layout, initial: true) { old, new in
                    shellLayout = new
                    if old.style == .pad, new.style == .phone { leavesOnePageForTheKit() }
                }
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // Foreground notifications float over the app's top navigation, using
        // the root safe area without taking space from any destination.
        .overlay(alignment: .top) {
            if outcomeInbox.banner != nil {
                PhoneWorkoutOutcomeBanner(inbox: outcomeInbox, inFight: fight.isInFight,
                    smallTopInset: shellLayout.style == .pad ? 0 : PhoneShellOverlayLayout.topRailHeight)
                .shellNotice(shellLayout, sides: 15, outside: ShellLayout.outerMargin)
                .padding(.top, shellLayout.style == .pad ? shellLayout.notice.minY : 8)
                .environment(\.shellLayout, shellLayout)
                // Its frame fills the screen, so a move from the edge would start a whole screen away.
                .transition(.offset(y: -160).combined(with: .opacity))
                .zIndex(5)
            } else if let count = resultsWaiting {
                PhoneOutcomeWaitingBanner(count: count) {
                    outcomeInbox.openOldest()
                } openInbox: {
                    outcomeInbox.openInbox()
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { waitingBannerHeight = $0 }
                .shellNoticePlace(shellLayout, isToast: false)
                .shellNotice(shellLayout, sides: 15, outside: ShellLayout.outerMargin)
                .padding(.top, shellLayout.style == .pad ? shellLayout.notice.minY : 8)
                .environment(\.shellLayout, shellLayout)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(5)
            }
        }
        .animation(.snappy(duration: 0.3), value: outcomeInbox.banner?.id)
        .modifier(RoutineHost(store: liveWorkout, place: place.train, forecast: xpForecast, plan: place.plan, isPhone: shellLayout.style == .phone))
        .modifier(ExercisesHost(store: liveWorkout, forecast: XPForecastFeature.isEnabled() || XPForecastDemo.isEnabled ? xpForecast : nil,
                                place: place.train, isPhone: shellLayout.style == .phone))
        .modifier(PlanExerciseHost(store: xpForecast, live: liveWorkout, place: place, isPhone: shellLayout.style == .phone))
        .modifier(LiveWorkoutHost(store: liveWorkout, place: place.train, layout: shellLayout, isInFront: workoutIsInFront,
                                  inbox: outcomeInbox, services: pourServices, openTrain: openTrain, finishClosed: finishClosed))
        .environment(\.freeVisitor, liveWorkout.rivalClient == nil || liveWorkout.rivalProfile?.match != nil ? nil : randomEvents.trainingVisit)
        .modifier(TrainRunHost(desk: place.train.run, isPad: shellLayout.style == .pad, inbox: outcomeInbox, services: pourServices,
                               client: { [settings] in
                                   settings.configuration.map { SkillsAPIClient(baseURL: $0.url, readKey: $0.key, appWriteKey: settings.appWriteKey) }
                               }, refresh: workoutLifecycle.refresh, finishClosed: finishClosed,
                               openTrain: { if showsTrain { openTrain() } }))
        .task { widgetPublisher.synchronize() }
        .onChange(of: xpForecast.holding, initial: true) { _, workouts in widgetPublisher.share(holding: workouts) }
        .onOpenURL { url in
            if PhoneWorkoutRouter.shared.open(url) || WorldRunDoor.shared.open(url) { return closeWhatIsOver() }
            PhoneSkillsWidgetRoute.open(url, shell: &shell) {
                shrinkWorkout()
                closeWhatIsOver()
                widgetDefersRandomEvent = true
                widgetPresentationRevision &+= 1
            }
        }
        .onChange(of: shell.openDestination) { old, destination in
            if destination != .skills { widgetDefersRandomEvent = false }
            // A page is only kept, so a field on the last one would hold on to the keyboard.
            if shellLayout.style == .pad {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
            // The strip under the bag drops its last result on leaving; a refused mix's is kept here.
            if old.map({ page(for: $0, in: shellLayout) }) == .inventory,
               destination.map({ page(for: $0, in: shellLayout) }) != .inventory { bagStore.forgetMixRefusal() }
            if destination.map({ page(for: $0, in: shellLayout) }) == .inventory, runsLiveRefreshes {
                Task {
                    async let bag: Void = bagStore.refresh()
                    async let clues: Void = clueScrolls.refresh()
                    async let equipment: Void = equipmentModel.refresh()
                    async let skills: Void = viewModel.refresh()
                    _ = await (bag, clues, equipment, skills)
                }
            }
            outcomeInbox.isShowingInbox = false
            if old == .settings, runsLiveRefreshes {
                Task { await workoutCoordinator.refresh() }
            }
        }
        .onChange(of: fight.isInFight) { _, inFight in
            if inFight { shrinkWorkout() }
            chartIsOpen = false
            if let destination = shell.openDestination,
               (inFight && (destination.opensFromTop || destination == .map || destination == .train))
                || (!inFight && destination == .bag) {
                shell.dismiss()
            }
        }
        .fullScreenCover(item: $outcomeInbox.presentedDetail, onDismiss: {
            // DESIGN.md §2's primary moment — "after the workout result
            // closes" — never fired: nothing refreshed the diary book on
            // this path, so `diaryCelebrationPresentationKey` never saw new
            // notices unless the player happened to open Challenges
            // (coordinator review 28 Sep, blocker 3).
            guard runsLiveRefreshes else { return }
            Task { await diaries.refresh() }
        }) { detail in
            PhoneWorkoutOutcomeScreen(
                detail: detail,
                inbox: outcomeInbox,
                performStoredAction: routeStoredAction,
                openAdventureLog: { openDestination(.adventureLog) },
                openSealedReward: openSealedReward,
                readSaved: readSaved,
                drops: workoutHistory.drops,
                itemLog: itemLogStore,
                settings: settings,
                readWorkout: readWorkout
            )
            .onAppear {
                lastWorkoutName = Self.workoutName(for: detail)
                if runsLiveRefreshes { Task { await whetstones.refresh() } }
            }
        }
        .modifier(PhoneDiscoveryNoticeModifier(settings: settings, dismissRevision: widgetPresentationRevision, layout: shellLayout,
                                               mayPresent: allows(.foundItem), leaveWorkout: shrinkWorkout,
                                               presents: $presentsFind))
        .modifier(PhoneKitCatchUp(page: shell.openDestination.map { page(for: $0, in: shellLayout) },
                                  coordinator: workoutCoordinator, bag: bagStore, equipment: equipmentModel,
                                  clueScrolls: clueScrolls))
        .onReceive(EquipmentDiscoveryChangeSignal.shared.$latest.compactMap { $0 }) { action in
            guard runsLiveRefreshes, action.matches(settings) else { return }
            Task {
                guard action.matches(settings) else { return }
                async let equipment: Void = equipmentModel.refresh()
                async let bag: Void = bagStore.refresh()
                _ = await (equipment, bag)
            }
        }
        .fullScreenCover(isPresented: $presentsRandomEvent,
            onDismiss: { encounterDismissalRevision &+= 1 }) {
            if let notice = randomEventNotice {
                PhoneRandomEventEncounter(notice: notice,
                    stage: RandomEventPresentationStage(rawValue: randomEvents.presentationStage) ?? .board,
                    artwork: notice.artwork,
                    advance: advanceRandomEvent, skip: skipRandomEvent)
                    .modifier(VisitorReceipt(entry: .visit(notice.eventID)))
                    .environment(\.visibleVisitor, visitorVisibility)
                    .environment(\.shellLayout, shellLayout)
            }
        }
        .modifier(LevelsLostHost(skills: viewModel, mayPresent: canTellOfLevelsLost, layout: shellLayout, isPresented: $showsLevelsLost))
        // The diary celebration (nt-diary-celebration, DESIGN.md §2): never
        // covers the outcome sheet, the casket reveal, a random event, the
        // keyboard or a system sheet — the same top-level-panel gate the
        // random event uses, since both are "the next safe foreground
        // moment" for a notice that is not itself the screen the player is
        // already looking at.
        .fullScreenCover(isPresented: Binding(
            get: { diaryCelebration.isPresenting },
            set: { presented in if !presented { diaryCelebration.closeAll() } }
        ), onDismiss: { encounterDismissalRevision &+= 1 }) {
            PhoneDiaryCelebrationView(queue: diaryCelebration, diaries: diaries)
        }
        .task(id: diaryCelebrationPresentationKey) {
            // Rule 3: a notice arriving mid-session joins its end if its
            // page has not been reached yet; presenting from cold only
            // happens at a safe moment.
            if diaryCelebration.isPresenting {
                diaryCelebration.refreshIfPossible(workoutName: lastWorkoutName)
                return
            }
            guard canPresentDiaryCelebration else { return }
            diaryCelebration.presentIfNeeded(workoutName: lastWorkoutName)
        }
        // nt-diary-notices: a tapped diaryTier/diaryComplete push, handed
        // here by `IronroadAppDelegate` through `PhoneDiaryPushRouter`.
        // `handlePushTap` refreshes the book itself.
        //
        // Two review fixes (28 Sep): (1) `pendingPush` is this task's own
        // `id` (via `diaryPushTapKey`), so it must not be cleared until
        // every await below has finished — clearing it first changed the id
        // while `handlePushTap`'s `await diaries.refresh()` was still in
        // flight, which cancelled that fetch as a side effect of reading
        // its own trigger. (2) the tap is gated on `canPresentDiaryCelebration`
        // the same way the random event is; a push arriving mid-fight (say)
        // is left queued in `pendingPush` and this task re-fires on its own
        // once `diaryPushTapKey` flips safe, rather than presenting over
        // whatever already has the screen. A page that only keeps such things
        // from coming up by themselves makes way: the player asked for this.
        .task(id: diaryPushTapKey) {
            guard let push = diaryPushRouter.pendingPush else { return }
            guard canPresentDiaryCelebration else {
                if mayLeaveForDiary { openDestination(.quests) } else { await lookAgainForDiary() }
                return
            }
            switch await diaryCelebration.handlePushTap(push, workoutName: lastWorkoutName) {
            case .openedCelebration:
                break // the fullScreenCover above is already bound to diaryCelebration.isPresenting
            case .openDiary(let id):
                openDestination(.quests)
                pendingDiaryPushRoute = id
            case .ignored:
                break
            }
            diaryPushRouter.finish(push)
        }
        // pr-xp-forecast-nudges: a tapped planner nudge opens Home's
        // forecast on the week, day and screen it names. Cleared only after
        // the open finishes, since it is this task's own id.
        .task {
            if let nudge = XPForecastDemo.tappedNudge() { forecastNudgeRouter.pending = nudge }
        }
        .task(id: bonusWeekendRouter.pending) {
            guard bonusWeekendRouter.pending else { return }
            openHomeItself()
            bonusWeekendRouter.pending = false
        }
        .modifier(PhoneVisitorNotice(open: openVisitorsBoard))
        .task(id: forecastNudgeRouter.pending) {
            await forecastNudgeRouter.open { nudge in
                guard XPForecastFeature.isEnabled() || XPForecastDemo.isEnabled else { return }
                openHomeItself()
                await xpForecast.open(nudge)
            }
        }
        .overlay(alignment: .top) {
            if announcesRandomEvent {
                PhoneRandomEventArrivalBanner(visitorName: randomEventNotice?.title ?? RandomEventPresentationCopy.visitor)
                    .shellNoticePlace(shellLayout, isToast: false)
                    .shellNotice(shellLayout, sides: 0, outside: ShellLayout.outerMargin)
                    .padding(.top, shellLayout.style == .pad ? shellLayout.notice.minY : 0)
                    .environment(\.shellLayout, shellLayout)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .task(id: randomEventPresentationKey) {
            guard canPresentRandomEvent, randomEvents.mayComeOn(),
                  let eventID = randomEvents.currentEvent?.id else { return }
            let token = UUID()
            let configurationVersion = settings.configurationVersion
            randomEventReservation = (token, eventID, configurationVersion)
            announcesRandomEvent = !randomEvents.isDepartureFarewell
            defer {
                // A cancelled task must not clear a replacement's reservation.
                if randomEventReservation?.token == token {
                    randomEventReservation = nil
                    announcesRandomEvent = false
                }
            }
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            guard canPresentRandomEvent, !Task.isCancelled,
                  settings.configurationVersion == configurationVersion,
                  randomEvents.currentEvent?.id == eventID else { return }
            guard await randomEvents.setReturnDestination(shell.openDestination?.rawValue, eventID: eventID),
                  canPresentRandomEvent, !Task.isCancelled,
                  settings.configurationVersion == configurationVersion,
                  randomEvents.currentEvent?.id == eventID else { return }
            presentsRandomEvent = true
        }
        .onChange(of: randomEvents.currentEvent?.id, initial: true) { _, id in
            challengesPresentation.updateVisitor(id)
            if id == nil { presentsRandomEvent = false }
            if randomEventReservation?.eventID != id {
                randomEventReservation = nil
                announcesRandomEvent = false
            }
        }
        .onChange(of: settings.configurationVersion) { _, version in
            smithPage = nil
            presentsRandomEvent = false
            if randomEventReservation?.configurationVersion != version {
                randomEventReservation = nil
                announcesRandomEvent = false
            }
        }
        // Whatever changes the bag, or has it read again, may have used, won or run down a Whetstone.
        .onChange(of: bagStore.lastSuccessfulReadStartedAt) {
            guard runsLiveRefreshes else { return }
            Task { await whetstones.refresh() }
        }
        .onChange(of: randomEvents.completionRevision) { _, _ in
            guard runsLiveRefreshes else { return }
            Task { await equipmentModel.refresh(); await bagStore.refresh() }
        }
        .onChange(of: liveWorkout.rivalProfile) { _, _ in
            guard runsLiveRefreshes, shell.openDestination == .friends else { return }
            Task { await friends.refreshPage() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .rivalGearChanged)) { _ in
            guard runsLiveRefreshes else { return }
            Task {
                await equipmentModel.refresh()
                await bagStore.refresh()
            }
        }
        .onChange(of: liveWorkout.workout?.rest?.startedAt) { _, began in
            guard began != nil, runsLiveRefreshes, liveWorkout.rivalClient != nil else { return }
            Task { await randomEvents.refreshVisitorAtRest() }
        }
        .onChange(of: cardioStore.pendingWorkoutCount) { _, _ in
            guard runsLiveRefreshes else { return }
            Task { await randomEvents.refresh() }
        }
        .onChange(of: cardioStore.enabled) { _, _ in
            guard runsLiveRefreshes else { return }
            Task { await randomEvents.refresh() }
        }
        .onChange(of: prayerStore.isEnabled) { _, _ in
            guard runsLiveRefreshes else { return }
            Task { await randomEvents.refresh() }
        }
    }

    /// On iPhone the player drags the figures to where they like them. On iPad
    /// they have a place of their own in the page's title strip, and the saved
    /// place is left alone for a window too narrow for it.
    private func floatingResources(in layout: ShellLayout) -> some View {
        let well = layout.well
        let size = CGSize(width: min(ShellLayout.resourceMaxWidth, max(0, well.width - 44)), height: ShellLayout.resourceHeight)
        let saved = FloatingResourcePosition(horizontal: resourceHorizontal, vertical: resourceVertical)
        let origin = saved.frame(in: well, size: size)
        let moved = layout.resources(on: shell.openDestination) ?? FloatingResourcePosition(
            center: CGPoint(x: origin.midX + resourceDrag.width, y: origin.midY + resourceDrag.height),
            in: well, size: size).frame(in: well, size: size)
        #if DEBUG
        let boardEnergy = TrainFixture.board?.energy
        #else
        let boardEnergy: Int? = nil
        #endif
        return PhoneResourceIsland(settings: settings, skills: viewModel, boardEnergy: boardEnergy,
            character: workoutCoordinator.character, chrome: chrome,
            // The card hangs over the page, where a workout would lie on top of it.
            showFitnessGuide: { shrinkWorkout(); fitnessGuideSource = "island" },
            openHome: { openDestination(.home) },
            openInventory: { openDestination(.inventory) },
            openConnection: { openConnection() })
            .frame(width: moved.width, height: moved.height)
            .contentShape(Capsule())
            .fitnessAnchor("island")
            .position(x: moved.midX, y: fitnessGuideSource != nil && layout.resources == nil
                      ? well.maxY - moved.height / 2 : moved.midY)
            // High priority, or a drag by one of its numbers also presses it.
            .highPriorityGesture(DragGesture(minimumDistance: 12)
                .onChanged { resourceDrag = $0.translation }
                .onEnded { value in
                    let dropped = FloatingResourcePosition(
                        center: CGPoint(x: origin.midX + value.translation.width,
                                        y: origin.midY + value.translation.height), in: well, size: size)
                    resourceHorizontal = dropped.horizontal
                    resourceVertical = dropped.vertical
                    resourceDrag = .zero
                }, including: layout.resources == nil ? .all : .subviews)
    }

    private func firstRunServices(joining world: ServerWorld?) -> FirstRunServices {
        .live(settings: settings,
              joining: world.map { .init(world: $0, settings: settings, signIn: .forThisLaunch(settings: settings)) },
              bodyMass: bodyMass, notifications: notifications, cardio: cardioStore,
              prayer: prayerStore, energy: energyStore, bodyMassSync: bodyMassHealthSync, hevy: hevyConnection,
              friends: friends)
    }

    /// Lifts, runs, Apple Health and Hevy all leave their result with the bell.
    private var hasShownSession: Bool {
        // TRAIN keeps other things from coming up by themselves, but it is where a lift leaves the player.
        allows(.diary) && canPresentDiaryCelebration(on: shell.openDestination == .train ? nil : shell.openDestination)
            && liveWorkout.workout == nil && !outcomeInbox.isHeldByWorkout && outcomeInbox.claimedResult == nil
            && outcomeInbox.notifications.contains { $0.workoutOutcome != nil }
    }

    // Keep layout and lifecycle as separate expressions so the complete shell
    // remains tractable for the SwiftUI type checker as services are added.
    var body: some View {
        shellPresentation
        .environment(place)
        .environment(\.smithRoute, smithRoute)
        .environment(whetstones)
        .environment(liveWorkout)
        .environment(bestiary)
        .wardrobe(for: settings, body: viewModel.ownBody(bag: bagStore.wardrobeOutfit), bodyScope: viewModel.acceptedRead?.identity.scope)
        .environment(\.openConnection, { openConnection() })
        .environment(\.openBodyWeight, { openBodyWeight() })
        .environment(\.signInHasEnded, settings.signInHasEnded)
        .modifier(workoutLifecycle)
        .modifier(iconShortcuts)
        .modifier(PhoneFirstRunHost(settings: settings, services: firstRunServices(joining:), hidesGame: $firstRunHidesGame,
                                    openConnection: openConnection(to:saying:ending:), mayAskForAlerts: hasShownSession,
                                    asksAboutHealth: cardioStore.asksAboutHealth && settings.writeConfiguration != nil,
                                    healthWasAsked: { await cardioStore.healthWasAsked() }))
        .onChange(of: keyboardTabs, initial: true) { _, tabs in keyboard?.available = tabs }
        // Not on the game itself, which is not there yet behind a new install's
        // welcome. A result that comes in then is held, or closing one of Apple's
        // sheets would mark it as seen, and the welcome would pass over its page of
        // the first session. The game lets it go (`TrainLifecycle`).
        .onChange(of: firstRunHidesGame) { _, hides in if hides { outcomeInbox.isHeldByWorkout = true } }
        // Nor this: a player can sign in on the welcome before there is a game.
        .onChange(of: settings.configurationVersion) {
            place.clear()
            friends.clear()
            liveWorkout.accountChanged()
        }
        .onChange(of: showsTrain, initial: true) { _, shows in
            keyboard?.showsTrain = shows
            // Its tab has gone, so nothing would say which page this is.
            if !shows, shell.openDestination == .train { openDestination(.home) }
        }
        .onChange(of: keyboard?.request) { _, request in
            switch request?.action {
            // A sheet would go on covering the page the key had changed.
            case .open(let tab):
                guard !UIApplication.shared.eventHasSystemPresentation else { break }
                if tab == .quests, randomEvents.visitorUpdate != nil, pendingDiaryPushRoute == nil {
                    selectTab(.quests)
                    break
                }
                // The rail's TRAIN goes back to a workout that is going, and so does its key.
                if tab == .train, liveWorkout.workout != nil { place.train.isWorkoutOpen = true } else { openDestination(tab) }
            case .refresh: refreshNow()
            case nil: break
            }
        }
        .task(id: "\(xpForecast.connection?.scope ?? "")-\(scenePhase)-\(friends.rival?.settings.revision ?? -1)-\(liveWorkout.rivalProfile?.meetingsThisWeek ?? 0)-\(liveWorkout.workout?.id.uuidString ?? "")") {
            guard scenePhase == .active, XPForecastFeature.isEnabled() else { return }
            await xpForecast.followRivalSchedule(training: liveWorkout)
        }
        // Pause restoration owns its own task: slow energy, Health or bag
        // requests must never delay protection status on launch/foreground.
        .task(id: "\(settings.configurationVersion)-\(scenePhase)") {
            let active = runsPauseRefreshes && scenePhase == .active
            decayPause.setActive(active)
            guard active else { return }
            await decayPause.refresh()
        }
        .task(id: decayPause.refreshDeadline) {
            guard runsPauseRefreshes, let deadline = decayPause.refreshDeadline else { return }
            let delay = deadline.timeIntervalSinceNow
            guard delay > 0 else { return }
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, scenePhase == .active else { return }
            await decayPause.refresh()
        }
        .onChange(of: shell.openDestination) { _, destination in
            if destination != .quests { smithPage = nil }
            if destination != nil { shellOverlayVisible = true }
        }
        .task(id: "mix-review-\(scenePhase)") {
            guard runsMixingReview, scenePhase == .active else { return }
            #if DEBUG
            ItemMixingReview.trace("Active-scene fixture refresh")
            #endif
            bagStore.setActive(true)
            await bagStore.refresh()
        }
        .task(id: settings.configurationVersion) {
            guard runsLiveRefreshes else { return }
            // These services cannot delay or own workout progress refresh.
            async let energy: Void = energyStore.start()
            async let equipment: Void = equipmentModel.refresh()
            async let cardio: Void = cardioStore.start()
            async let prayer: Void = prayerStore.start()
            async let bodyMassHealth: Void = bodyMassHealthSync.start()
            // Read before anybody opens it, so the list is there at once.
            async let everybody: Void = friends.refresh()
            _ = await (energy, equipment, cardio, prayer, bodyMassHealth, everybody)
            await refreshPlayerStores()
        }
        .onAppear {
            outcomeInbox.configureSmallXP(credentialsProvider: { [weak settings] in
                guard let settings else { return nil }
                return .current(settings)
            })
            outcomeInbox.setSmallXPActive(scenePhase == .active)
            equipmentModel.onBarbellWriteFinished = { [weak bagStore] in await bagStore?.refresh() }
            workoutCoordinator.onNewWorkouts = { [weak energyStore, weak bagStore, weak equipmentModel] _ in
                Task { await energyStore?.refresh() }
                // A workout wears what was worn, and what broke is off the body.
                Task { await bagStore?.refresh() }
                Task { await equipmentModel?.refresh() }
            }
            xpForecast.follow(workoutCoordinator)
            xpForecast.onUpdate = { [weak liveWorkout] library in
                liveWorkout?.updated(library)
                Task { await liveWorkout?.refreshHome() }
            }
            liveWorkout.onUpdate = { [weak xpForecast] in xpForecast?.updated($0) }
            liveWorkout.onRoutinesSaved = { [weak xpForecast] in xpForecast?.routinesWereSaved() }
            bagStore.onPayChanged = { [weak xpForecast] in Task { await xpForecast?.refreshShown() } }
            updateServiceActivity(for: scenePhase)
        }
        .onChange(of: PhoneOutcomeSmallXPCredentials.current(settings)) { _, _ in
            outcomeInbox.configureSmallXP(credentialsProvider: { [weak settings] in
                guard let settings else { return nil }
                return .current(settings)
            })
        }
        .onChange(of: scenePhase) { old, phase in
            outcomeInbox.setSmallXPActive(phase == .active)
            if phase == .active { Task { await outcomeInbox.acknowledgeShown() } }
            updateServiceActivity(for: phase)
            if phase == .background { notifications.didEnterBackground() }
            // Coming back, not a glance at a notification: each forecast
            // replays the player's whole history on the server.
            if runsLiveRefreshes, old == .background {
                Task { await xpForecast.refreshShown() }
            }
            sceneRefreshTask?.cancel()
            if phase == .active { refreshScene() }
        }
        // In the background it waits: coming back reads the new day anyway.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
            guard runsLiveRefreshes, scenePhase != .background else { return }
            Task { await xpForecast.refreshShown() }
        }
        .onDisappear {
            outcomeInbox.setSmallXPActive(false)
            // A full-screen result belongs to this same active app. Its
            // arrival follow-up remains alive while congratulations are open.
            if outcomeInbox.presentedDetail == nil {
                workoutCoordinator.setActive(false)
                sceneRefreshTask?.cancel()
            }
        }
        // The bundled index only ever has entries once plan A's bake
        // pipeline runs (app/sources/iOS/Resources/Bakes/index.json lists none
        // today), so this normally resolves to the empty default and
        // `avatarBake` stays nil -- re-runs whenever the live appearance key
        // changes (a level crossing a display step of 25, or the equipped
        // weapon changing).
        .task(id: liveAppearanceKey) {
            await refreshAvatarBake()
        }
        .modifier(PhoneJourneyWalkBridge(
            journey: journey, fight: fight, readsJourney: Self.previewsWorld,
            legChanged: { handleAvatarLegChange(from: $0, to: $1) }
        ))
        // `initial: true` seeds the director from IRONROAD_DEMO_IDLE_DAYS on
        // first appearance: that override makes `idleDays` a constant, so a
        // plain `.onChange` (which only fires on a transition) would never
        // fire at all and the override would be inert.
        .onChange(of: idleDays, initial: true) { _, newValue in
            avatarDirector.idleDays(newValue)
        }
        // Drives AvatarDirector.walkDidFinish(): `.task(id:)` automatically
        // cancels and restarts this whenever walkDuration changes (a new
        // walk queued, or it going back to nil), so an in-flight sleep from
        // a superseded walk never fires late.
        .task(id: avatarDirector.walkDuration) {
            guard let duration = avatarDirector.walkDuration, duration > 0 else { return }
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            avatarDirector.walkDidFinish()
        }
        .onChange(of: decayPause.isSaving) { _, saving in
            guard runsLiveRefreshes, saving else { return }
            viewModel.invalidateDecayWarnings()
        }
        .onChange(of: decayPause.snapshot?.active) { _, _ in
            guard runsLiveRefreshes else { return }
            workoutCoordinator.progressionDidChange()
        }
        .onChange(of: energyStore.xpFinalizationRevision) { _, _ in
            guard runsLiveRefreshes else { return }
            workoutCoordinator.progressionDidChange()
        }
        // A recorded cardio award moves skills and the Adventure Log exactly
        // as an Energy finalisation does; join the same follow-up refresh.
        .onChange(of: cardioStore.awardRevision) { _, _ in
            guard runsLiveRefreshes else { return }
            workoutCoordinator.progressionDidChange()
            Task { await randomEvents.refresh() }
        }
        // A recorded Prayer award moves the skill the same way.
        .onChange(of: prayerStore.awardRevision) { _, _ in
            guard runsLiveRefreshes else { return }
            workoutCoordinator.progressionDidChange()
            Task { await randomEvents.refresh() }
        }
        // A Health weigh-in reaching the server moves the recorded average
        // the Body weight screen shows; join the same follow-up refresh
        // rather than waiting for the next scheduled poll.
        .onChange(of: bodyMassHealthSync.syncRevision) { _, _ in
            guard runsLiveRefreshes else { return }
            workoutCoordinator.progressionDidChange()
        }
        .preferredColorScheme(.dark)
        .containerIdentifier("phone.root")
    }

    /// For something opened from outside the app.
    private func closeWhatIsOver() {
        fitnessGuideSource = nil
        outcomeInbox.presentedDetail = nil
        outcomeInbox.isShowingInbox = false
        presentsRandomEvent = false
        announcesRandomEvent = false
        randomEventReservation = nil
    }

    private var iconShortcuts: IconShortcutsHost {
        IconShortcutsHost(store: liveWorkout, place: place.train, player: settings.configuration == nil ? nil : .current(settings),
                          isFree: !firstRunHidesGame && !fight.isInFight, newestEntry: newestWorkoutEndDate, stakes: iconStakes, stakesReadAt: randomEvents.answeredAt,
                          clear: closeWhatIsOver, openTrain: { if showsTrain { openTrain() } }, openPage: openFromIcon,
                          refresh: readWhatIsLive)
    }

    private func readWhatIsLive() async {
        guard runsLiveRefreshes else { return }
        async let skills: Void = viewModel.refresh()
        async let events: Void = randomEvents.refresh()
        _ = await (skills, events)
    }

    private var iconStakes: IconShortcuts.Stakes {
        var stakes = IconShortcuts.Stakes()
        stakes.fading = viewModel.fading
        stakes.levels = Dictionary(viewModel.snapshots.map { ($0.skill, $0.level) }) { first, _ in first }
        stakes.holding = xpForecast.holdingAnswer
        stakes.weekend = viewModel.bonusWeekend
        stakes.visit = randomEvents.isDepartureFarewell ? nil : randomEvents.currentEvent
        stakes.wager = randomEvents.smithOnHome ? randomEvents.smithWager : nil
        stakes.hasResult = !outcomeInbox.outcomes.isEmpty || lastChestWaits
        return stakes
    }

    private var lastChestWaits: Bool {
        workoutHistory.workouts.max { $0.endedAt < $1.endedAt }.map { workoutHistory.drops.unopened(for: $0.id) != nil } ?? false
    }

    /// The page opens at once, and what it is about is looked for again.
    private func openFromIcon(_ page: IconShortcut.Page) async {
        switch page {
        case .weekend: openHomeItself()
        case .visitor: await openVisitorsBoard()
        case .smith(let id):
            await openVisitorsBoard()
            if shell.openDestination == .quests, randomEvents.hasSmithVisit, randomEvents.smithWager?.id == id { smithPage = SmithPage(id: id, origin: .visitors) }
        case .result:
            if let last = outcomeInbox.outcomes.last { outcomeInbox.open(last) } else { openDestination(.adventureLog) }
        case .save(let workoutID):
            openHomeItself()
            let scope = settings.accountScope
            if runsLiveRefreshes {
                await viewModel.refresh()
                await xpForecast.readHolding()
            }
            guard scope == settings.accountScope, shell.openDestination == .home, place.home.path.isEmpty,
                  IconShortcuts.saving(iconStakes, now: Date(), calendar: .current) != nil,
                  let workoutID, xpForecast.holdingWorkout(id: workoutID) != nil else { return }
            place.home.open(.holding(id: workoutID))
        }
    }

    private var workoutLifecycle: TrainLifecycle {
        TrainLifecycle(store: liveWorkout, place: place.train, inbox: outcomeInbox,
                       holdsResults: !allows(.resultBanner),
                       isPad: shellLayout.style == .pad, isOnTrain: shell.openDestination == .train,
                       configurationVersion: settings.configurationVersion,
                       // A workout is paid from the newest Energy reading taken before
                       // it started, so it is read as the page opens. A look is not paid.
                       readEnergy: { [runsLiveRefreshes, energyStore, liveWorkout] in
                           if runsLiveRefreshes, liveWorkout.canLog { await energyStore.refresh() }
                       },
                       refresh: { [runsLiveRefreshes, workoutCoordinator] in if runsLiveRefreshes { await workoutCoordinator.refresh() } },
                       refreshed: workoutCoordinator.cycleFinished,
                       finishClosed: finishClosed,
                       openTrain: openTrain)
    }

    private var pourServices: WorkoutPourServices {
        #if DEBUG
        if TrainFixture.board != nil { return TrainFixture.pourServices }
        #endif
        return WorkoutPourServices(readWorkout: readWorkout, openSealedReward: openSealedReward, drops: workoutHistory.drops,
                                   itemLog: itemLogStore, settings: settings)
            .withRook(files: liveWorkout.services.files, scope: settings.accountScope)
    }

    private func readWorkout(_ id: String) async throws -> WorkoutDetailPayload {
        guard let configuration = settings.configuration else { throw SkillsAPIError.notConfigured }
        return try await SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key).workout(id: id)
    }

    /// As after the result's own page closes: a diary the workout won is celebrated next, by its name.
    private func finishClosed(_ outcome: WorkoutOutcomePayload) {
        lastWorkoutName = Self.workoutName(for: .canonical(outcome))
        guard runsLiveRefreshes else { return }
        Task { await diaries.refresh() }
    }

    private func openTrain() {
        if shell.openDestination != .train { shell.select(.train) }
    }

    /// "Start now" on a workout that Home opened. TRAIN says why when it cannot.
    private func startFromHome(_ routineID: String) async {
        let isStarted = (try? await liveWorkout.start(routineID: routineID)) != nil
        openTrain()
        if isStarted { place.train.isWorkoutOpen = true }
    }

    private var randomEventNotice: RandomEventNotice? {
        guard let event = randomEvents.currentEvent else { return nil }
        let scope = settings.accountScope
        return RandomEventNotice(event: event, bestMetres: randomEvents.bestMetres,
            checking: randomEvents.checking, isDeparture: randomEvents.isDepartureFarewell,
            measuredHere: event.visitorID == .floatingLlama ? prayerStore.isEnabled : cardioStore.enabled,
            quickestMinutes: randomEvents.payload?.quickestMinutes(ofVisit: event.id),
            rivalBody: randomEvents.payload?.rivalBody,
            answer: { [weak randomEvents, weak settings] stretch in
                guard settings?.accountScope == scope else { return false }
                return await randomEvents?.answerRook(event.id, stretch: stretch) ?? false
            })
    }

    private var canPresentRandomEvent: Bool {
        guard runsLiveRefreshes, allows(.visitor), randomEvents.currentEvent != nil, !presentsRandomEvent,
              !widgetDefersRandomEvent, OpeningMoment.visitor.mayComeUp(waiting: openingMomentsWaiting) else { return false }
        return RandomEventPresentationPolicy.mayArrive(isActive: scenePhase == .active,
            hasBlockingPresentation: keyboardVisible || fight.isInFight || fitnessGuideSource != nil
                || outcomeInbox.presentedDetail != nil || outcomeInbox.isShowingInbox
                || outcomeInbox.banner != nil || diaryCelebration.isPresenting
                || UIApplication.shared.eventHasSystemPresentation,
            destination: shell.openDestination)
    }

    /// The server is asked before a reward is opened again. Meanwhile the player
    /// may have gone to another page, or something else may have come up.
    private func stillAwaitsVisit(on destination: ShellDestination?) -> Bool {
        shell.openDestination == destination && scenePhase == .active && !fight.isInFight
            && outcomeInbox.presentedDetail == nil && !outcomeInbox.isShowingInbox
            && !diaryCelebration.isPresenting && !UIApplication.shared.eventHasSystemPresentation
    }

    // Redraw the well once now and once at expiry. An unpaused world has
    // no ticking timer, and navigation remains outside this timeline.
    private var pauseTimelineDates: [Date] {
        let now = Date()
        guard let deadline = decayPause.refreshDeadline, deadline > now else { return [now] }
        return [now, deadline]
    }

    private func pauseCurtain(_ presentation: DecayPausePresentation) -> some View {
        PhonePauseCurtain(
            isClosed: presentation.isClosed,
            animationID: decayPause.curtainAnimationID,
            isWorldVisible: shell.openDestination == nil && !shellOverlayVisible,
            title: !presentation.isClosed ? "Welcome back" :
                (presentation.isConfirmed ? "Your place is kept" :
                    (decayPause.errorMessage == nil ? "Checking your pause" : "Pause status unconfirmed")),
            pauseDescription: pauseDescription(presentation),
            isSaving: decayPause.isSaving,
            errorMessage: decayPause.errorMessage,
            onResume: { Task { await decayPause.end() } }
        )
    }

    private func pauseDescription(_ presentation: DecayPausePresentation) -> String {
        if !presentation.isClosed { return "Atrophy has resumed." }
        guard let deadline = presentation.deadline else { return "Connect to check your pause." }
        let date = deadline.formatted(.dateTime.day().month(.wide))
        return presentation.isConfirmed ? "Until \(date)" : "Last checked: until \(date)"
    }

    private var randomEventPresentationKey: String {
        // A farewell waits on the server, so each answer is another chance.
        let answered = randomEvents.isDepartureFarewell ? randomEvents.answeredAt.timeIntervalSinceReferenceDate : 0
        return "\(settings.configurationVersion):\(randomEvents.currentEvent?.id ?? -1):\(randomEvents.presentationStage):\(canPresentRandomEvent):\(encounterDismissalRevision):\(answered)"
    }

    private var canPresentDiaryCelebration: Bool {
        allows(.diary) && OpeningMoment.diary.mayComeUp(waiting: openingMomentsWaiting)
            && canPresentDiaryCelebration(on: shell.openDestination)
    }

    private var canTellOfLevelsLost: Bool {
        allows(.levelsLost) && !showsLevelsLost && OpeningMoment.levelsLost.mayComeUp(waiting: openingMomentsWaiting)
            && canPresentDiaryCelebration(on: shell.openDestination)
    }

    /// Only the page open now keeps a tapped diary notification waiting.
    private var mayLeaveForDiary: Bool { canPresentDiaryCelebration(on: .quests) && !lampIsAlight }

    private func canPresentDiaryCelebration(on page: ShellDestination?) -> Bool {
        guard runsLiveRefreshes, !diaryCelebration.isPresenting, !presentsRandomEvent,
              randomEventReservation == nil else { return false }
        return RandomEventPresentationPolicy.mayArrive(
            isActive: scenePhase == .active, hasBlockingPresentation: pageIsCovered, destination: page)
    }

    /// Something stands over the page, or has the player's hands.
    private var pageIsCovered: Bool {
        keyboardVisible || fight.isInFight || fitnessGuideSource != nil
            || outcomeInbox.presentedDetail != nil || outcomeInbox.isShowingInbox
            || outcomeInbox.banner != nil || UIApplication.shared.eventHasSystemPresentation
    }

    /// Last night's Energy comes up over Home and nowhere else.
    private var mayShowMorning: Bool {
        allows(.morning) && shell.openDestination == .home && !plansWeek && !firstRunHidesGame && resultsWaiting == nil
            && !diaryCelebration.isPresenting && !presentsRandomEvent && randomEventReservation == nil && !showsLevelsLost
            && scenePhase == .active && !pageIsCovered
    }

    /// What is about to come up by itself, or has.
    private var openingMomentsWaiting: Set<OpeningMoment> {
        var waiting: Set<OpeningMoment> = []
        if mayShowMorning, morningIsDue || energyStore.morning != nil { waiting.insert(.morning) }
        if showsLevelsLost || viewModel.levelsLost != nil { waiting.insert(.levelsLost) }
        return waiting
    }

    private var diaryCelebrationPresentationKey: String {
        // Moves when it becomes safe to present, and with each answer while it is.
        let answered = canPresentDiaryCelebration ? diaries.answeredAt.timeIntervalSinceReferenceDate : 0
        return "\(diaries.book?.unseenIDs.joined(separator: ",") ?? ""):\(answered)"
    }

    /// "Today" for anything without a real workout title (a correction, a
    /// decay digest, a connection/unavailable placeholder) — those never
    /// carry diary notices anyway, so this only matters for `.canonical`.
    private static func workoutName(for detail: PhoneOutcomeDetail) -> String {
        if case .canonical(let outcome) = detail { return outcome.workoutTitle }
        return "Today"
    }

    /// Re-fires `.task(id: diaryPushTapKey)` whenever a new push lands or
    /// `canPresentDiaryCelebration` flips — the same "queue until safe"
    /// pattern `randomEventPresentationKey` already uses for the random
    /// event's own arrival gate (should-fix 5, coordinator review 28 Sep).
    private var diaryPushTapKey: String {
        let push = diaryPushRouter.pendingPush.map { "\($0.diary):\($0.tier):\($0.diaryComplete)" } ?? ""
        return "\(push):\(canPresentDiaryCelebration):\(mayLeaveForDiary):\(diaryPushLooks)"
    }

    /// SwiftUI does not say when a sheet has closed, so a tapped notification
    /// looks until it has. Otherwise the next refresh would move the page, long
    /// after the tap.
    private func lookAgainForDiary() async {
        guard UIApplication.shared.eventHasSystemPresentation else { return }
        while UIApplication.shared.eventHasSystemPresentation {
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        }
        diaryPushLooks += 1
    }

    private func advanceRandomEvent() {
        guard let notice = randomEventNotice else { return }
        let stage = RandomEventPresentationStage(rawValue: randomEvents.presentationStage) ?? .board
        let next: RandomEventPresentationStage = notice.isDeparture ? .finished : stage.next(verified: notice.verified, hasCosmetic: notice.cosmeticAwarded)
        let eventID = randomEvents.currentEvent?.id
        let returnDestination = randomEvents.returnDestination
        Task {
            guard await randomEvents.setPresentationStage(next.rawValue, eventID: eventID) else { return }
            if next == .board {
                guard let eventID, randomEvents.currentEvent?.id == eventID else { return }
                challengesPresentation.updateVisitor(eventID)
                challengesPresentation.select(.visitor)
                presentsRandomEvent = false
                openDestination(.quests)
            } else if next == .finished {
                presentsRandomEvent = false
                if returnDestination == "wiki" { openWiki(nil) }
                else if let destination = returnDestination.flatMap(ShellDestination.init(rawValue:)) { openDestination(destination) }
                else { shell.dismiss() }
            }
        }
    }

    private func skipRandomEvent() {
        // Skip bypasses decorative motion, never the challenge or an item receipt.
        advanceRandomEvent()
    }

    private var workoutProgressRevision: Int {
        outcomeInbox.canonicalRevision &+ energyStore.xpFinalizationRevision &+ bodyMass.mutationRevision
            &+ cardioStore.awardRevision &+ prayerStore.awardRevision
    }

    private func updateServiceActivity(for phase: ScenePhase) {
        let live = runsLiveRefreshes && phase == .active
        workoutCoordinator.setActive(live)
        randomEvents.setActive(live)
        bagStore.setActive((runsLiveRefreshes || runsMixingReview) && phase == .active)
        petStore.setActive(live)
        itemLogStore.setActive(live)
        shopStore.setActive(live)
        clueScrolls.setActive(live)
        decayPause.setActive(runsPauseRefreshes && phase == .active)
        diaries.setActive(live)
    }

    private func refreshPlayerStores() async {
        await randomEvents.refresh()
        await bagStore.refresh()
        await petStore.refresh()
        await itemLogStore.refresh()
        await clueScrolls.refresh()
        // Returning to the foreground can present a diary celebration.
        await diaries.refresh()
        if Self.previewsWorld { await journey.refresh() }
    }

    /// Everything the game reads again when it comes to the front.
    private func refreshScene() {
        sceneRefreshTask?.cancel()
        guard runsLiveRefreshes else { return }
        sceneRefreshTask = Task {
            async let energy: Void = energyStore.refresh()
            async let equipment: Void = equipmentModel.refresh()
            async let cardio: Void = cardioStore.refresh()
            async let prayer: Void = prayerStore.refresh()
            async let bodyMassHealth: Void = bodyMassHealthSync.refresh()
            async let notifications: Void = notifications
                .refreshAuthorizationAndRegistration()
            _ = await (energy, equipment, cardio, prayer, bodyMassHealth, notifications)
            await refreshPlayerStores()
        }
    }

    /// Command-R: as if the player had pulled every page down.
    private func refreshNow() {
        refreshScene()
        Task { await liveWorkout.refreshHome() }
        place.refreshRequests += 1
        guard runsLiveRefreshes else { return }
        Task {
            await decayPause.refresh()
            await workoutCoordinator.refresh()
            await xpForecast.refreshShown()
        }
    }

    /// The tabs a keyboard may open now.
    private var keyboardTabs: Set<ShellDestination> {
        guard !fight.isInFight, outcomeInbox.presentedDetail == nil,
              !presentsRandomEvent, !diaryCelebration.isPresenting, !lampIsAlight, allows(.tabKeys) else { return [] }
        let tabs = Set(ShellDestination.railGroups(inFight: false, showsTrain: showsTrain).joined())
        return Self.previewsWorld ? tabs : tabs.subtracting([.map])
    }

    private var outcomeSyncMessage: String? {
        outcomeInbox.receiptSyncMessage ?? outcomeInbox.errorMessage
    }

    /// On iPad the rail is still in view while a lamp's light plays, and rests until its result shows.
    private var lampIsAlight: Bool {
        shellLayout.style == .pad && place.kit.isRubbing
            && (shell.openDestination == .inventory || shell.openDestination == .wornEquipment)
    }

    private func selectTab(_ destination: ShellDestination) {
        guard !lampIsAlight else { return }
        fitnessGuideSource = nil
        if destination == .quests, pendingDiaryPushRoute == nil, let update = randomEvents.visitorUpdate {
            challengesPresentation.select(.visitor)
            visitorOpening &+= 1
            if case .offer(let id) = update.kind {
                smithPage = SmithPage(id: id, origin: .visitors)
            } else {
                smithPage = nil
            }
            openDestination(.quests)
            if runsLiveRefreshes, !randomEvents.visitorReadReady { Task { await randomEvents.refresh() } }
            return
        }
        if destination == .map {
            // The Map is the road itself, under every page. The chart is opened from there.
            guard Self.previewsWorld else { return }
            shrinkWorkout()
            chartIsOpen = false
            shell.dismiss()
        } else {
            // On iPad TRAIN's own tab leaves the workout for the page, a routine for
            // the list, and otherwise goes back to a workout that is going.
            if destination == .train, shellLayout.style == .pad, liveWorkout.workout != nil || place.train.isPageOpenInTrain || place.train.isEveryExerciseOpen {
                if workoutIsInFront { shrinkWorkout() }
                else if place.train.isPageOpenInTrain, shell.openDestination == .train { place.train.closeRoutine(liveWorkout) }
                else if place.train.isEveryExerciseOpen, shell.openDestination == .train { place.train.isEveryExerciseOpen = false }
                else if liveWorkout.workout != nil { place.train.isWorkoutOpen = true }
                if shell.openDestination != .train { shell.select(.train) }
                return
            }
            shrinkWorkout()
            // On iPad all fifteen are always in view, so the one being read stays open.
            if destination == .skills, shell.openDestination != .skills, shellLayout.style == .phone {
                skillsPresentationID = UUID()
                shell.setDepth(PhoneShellNavigationDepth.root, for: .skills)
            }
            if destination == .friends, shell.openDestination != .friends, shellLayout.style == .phone {
                place.friends.choose(nil)
            }
            shell.select(destination)
        }
    }

    /// Every unconnected screen's CONNECT: Settings, opened fresh at
    /// the Apple account page.
    private func openConnection() { openSettings(atConnection: true) }

    /// From a lift that waits for the player's weight.
    private func openBodyWeight() {
        openSettings(atConnection: false)
        place.settings.form(for: settingsPresentationID, on: shellLayout.style, opensConnection: false, settings: settings).chosen = .bodyWeight
    }

    private func openWiki(_ topic: PhoneWikiTopic?) {
        openSettings(atConnection: false)
        let form = place.settings.form(for: settingsPresentationID, on: shellLayout.style, opensConnection: false, settings: settings)
        form.chosen = .wiki
        form.wikiTopic = topic
    }

    private func openSettings(atConnection: Bool) {
        fitnessGuideSource = nil
        shrinkWorkout()
        settingsOpensConnection = atConnection
        settingsPresentationID = UUID()
        if shell.openDestination != .settings { shell.select(.settings) }
    }

    /// The same page from the welcome, with the reason for coming here.
    private func openConnection(to world: ServerWorld, saying problem: String?, ending: FirstRunEnding) {
        openConnection()
        place.settings.form(for: settingsPresentationID, on: shellLayout.style, opensConnection: true, settings: settings)
            .openFromWelcome(for: world, saying: problem, review: ending == .review)
    }

    private var visitorVisibility: VisitorVisibility? {
        guard scenePhase == .active, randomEvents.visitorReadReady else { return nil }
        return VisitorVisibility(visit: randomEvents.visitUpdate, offer: randomEvents.offerUpdate) { update in
            await randomEvents.saw(update)
        }
    }

    private var smithRoute: SmithRoute? {
        guard let wager = randomEvents.smithWager else { return nil }
        return SmithRoute(wager: wager, onHome: randomEvents.smithOnHome, clock: { randomEvents.smithNow }, open: {
            let origin: SmithPage.Origin = plansWeek ? .week : shell.openDestination == .train ? .train : .visitors
            challengesPresentation.select(.visitor)
            openDestination(.quests)
            smithPage = SmithPage(id: wager.id, origin: origin)
            Task { await randomEvents.refresh() }
        }, hide: { await randomEvents.hideSmith(wager.id) }, refresh: { await randomEvents.refresh() })
    }

    private func smithRoutine(_ wager: SmithWager) -> (() -> Void)? {
        guard showsTrain, !place.train.isPageOpen, place.train.lookedAtID == nil,
              liveWorkout.home?.routines.contains(where: { $0.routineID == wager.routineID }) == true else { return nil }
        return {
            leaveSmith(.train)
            place.train.list = .routines
            place.train.openRoutine(wager.routineID, liveWorkout)
        }
    }

    private func leaveSmith(_ origin: SmithPage.Origin) {
        smithPage = nil
        switch origin {
        case .visitors: challengesPresentation.select(.visitor)
        case .week: openDestination(.home)
        case .train: openDestination(.train)
        }
    }

    private func openDestination(_ destination: ShellDestination) {
        fitnessGuideSource = nil
        shrinkWorkout()
        if shell.openDestination != destination { shell.select(destination) }
    }

    /// Every way to another page leaves the workout first. It goes on in its bar.
    private func shrinkWorkout() {
        if place.train.isWorkoutOpen { place.train.isWorkoutOpen = false }
    }

    /// The visitors' board, for a tapped notice that somebody has come. Challenges
    /// opens at once; a visitor this iPhone had not heard of yet is then read.
    private func openVisitorsBoard() async {
        smithPage = nil
        challengesPresentation.select(.visitor)
        openDestination(.quests)
        guard runsLiveRefreshes else { return }
        let scope = settings.accountScope
        let requested = randomEvents.currentEvent?.id
        await randomEvents.refresh()
        guard scope == settings.accountScope, pendingDiaryPushRoute == nil, shell.openDestination == .quests,
              challengesPresentation.showsVisitor, requested == nil || requested == randomEvents.currentEvent?.id else { return }
        challengesPresentation.updateVisitor(randomEvents.currentEvent?.id)
    }

    /// Home, with nothing left open over what a tapped notification is about.
    private func openHomeItself() {
        openDestination(.home)
        place.plan.close()
        place.home.close()
    }

    private func readSaved(_ eventID: String) async throws -> WorkoutSavedPayload {
        guard let configuration = settings.configuration else { throw SkillsAPIError.notConfigured }
        return try await WorkoutOutcomeClient(baseURL: configuration.url, readKey: configuration.key).saved(eventID: eventID)
    }

    /// The result's sealed drop opens through the log's own idempotent route;
    /// afterwards the retained bag, the log row and the bag's clue casket
    /// reflect it, as they do after an open from the row.
    private func openSealedReward(_ dropID: String) async throws -> OpenDropsResponse {
        guard let configuration = settings.configuration else { throw SkillsAPIError.notConfigured }
        let response = try await SkillsAPIClient(
            baseURL: configuration.url, readKey: configuration.key, appWriteKey: settings.appWriteKey
        ).openDrop(workoutID: dropID)
        if response.workoutID == dropID, response.opened {
            workoutHistory.dropWasOpened(workoutID: dropID)
            await bagStore.refresh()
            await clueScrolls.refresh()
        }
        return response
    }

    private func routeStoredAction(_ outcome: ProgressionInboxItem) {
        let destination: ShellDestination
        switch outcome.presentation.actionIdentifier {
        case .viewWorkout:
            // The iPhone's Log opens at its list. An iPad's has a workout beside the list: this one.
            if shellLayout.style == .pad, let id = outcome.workoutOutcome?.workoutID,
               workoutHistory.workouts.contains(where: { $0.id == id }) { place.log.arrive(at: id) }
            destination = .adventureLog
        case .viewLevels, .viewSkill:
            destination = .skills
        case .openLoot:
            destination = .inventory
        case .viewVisitor:
            smithPage = nil
            challengesPresentation.select(.visitor)
            destination = .quests
        case .viewEquipment:
            destination = .inventory
        case .viewDiary:
            smithPage = nil
            challengesPresentation.select(.achievements)
            destination = .quests
        case .viewBonusWeekend, .viewPlan:
            // Planner nudges never enter the inbox; Home holds the forecast.
            destination = .home
        }
        // A stored destination action opens its panel; tab-button taps keep
        // their existing toggle behavior when that panel is already selected.
        openDestination(destination)
    }

    /// On iPad the bag and the body are one page, which both tabs open.
    private func page(for destination: ShellDestination, in layout: ShellLayout) -> ShellDestination {
        layout.style == .pad && destination == .wornEquipment ? .inventory : destination
    }

    private func retainedPages(in layout: ShellLayout) -> [ShellDestination] {
        let visited = Set(shell.retainedDestinations.map { page(for: $0, in: layout) })
        return ShellDestination.allCases.filter(visited.contains)
    }

    /// The window has been made narrow, and the iPad's one page for the bag and
    /// the body is two again. Equipment shows only the body, so whatever of the
    /// bag's was under way there goes on in Inventory.
    private func leavesOnePageForTheKit() {
        if shell.openDestination == .wornEquipment, place.kit.isUnderWay { openDestination(.inventory) }
        // Otherwise the item last looked at would open by itself on the next visit.
        else if shell.openDestination != .inventory { _ = place.kit.takesOver(.phone) }
    }

    /// Whether a key is for the page, and not for something lying over it.
    private var pageTakesKeys: Bool {
        fitnessGuideSource == nil && !outcomeInbox.isShowingInbox
            && outcomeInbox.presentedDetail == nil && !presentsRandomEvent && !diaryCelebration.isPresenting
            && !presentsFind && allows(.pageKeys)
    }

    /// How far down the page a toast hangs. On iPad it shares its place with
    /// the banner that says how many results are waiting, and goes below it.
    private func toastTop(in layout: ShellLayout, well: CGRect) -> CGFloat {
        guard layout.style == .pad else { return well.minY + 8 }
        return resultsWaiting == nil ? layout.notice.minY : layout.notice.minY + waitingBannerHeight + 8
    }

    /// How many results the banner says are waiting. On iPad the bell's panel
    /// and the cards of the title strip open where it hangs, so it makes way.
    private var resultsWaiting: Int? {
        guard case .waiting(let count) = outcomeInbox.launchRule, allows(.waitingBanner) else { return nil }
        return shellLayout.style == .phone || (fitnessGuideSource == nil && !outcomeInbox.isShowingInbox) ? count : nil
    }

    /// TRAIN keeps START, or a list's own button, at its foot.
    private var trainHasFoot: Bool { shell.openDestination == .train }

    /// The iPhone's list for a day of the week has a button there too.
    private var planHasFoot: Bool { shell.openDestination == .home && place.plan.pickerDay != nil }

    /// The week is being planned: on iPad a page of its own over Home, with its own name.
    private var plansWeek: Bool { shell.openDestination == .home && place.plan.isOpen }

    private func title(for destination: ShellDestination, in layout: ShellLayout) -> PhoneShellTitle? {
        // On an iPhone it is the first line of the list, as "ADD TO MONDAY 28" is of the week's (`ChooserHeader`).
        guard layout.style == .pad else {
            if destination == .friends { return PhoneShellTitle(text: "", isLeftOut: true) }
            if destination == .skills, place.skills.phonePath(in: skillsPresentationID).wrappedValue.isEmpty {
                return PhoneShellTitle(text: "", isLeftOut: true)
            }
            // That line has its own way back, and stands in the place of HOME.
            if destination == .home, place.plan.pickerDay != nil { return PhoneShellTitle(text: "", isLeftOut: true) }
            return destination == .train ? PhoneShellTitle(text: WorkoutLogCopy.trainNow, size: 22, colour: IronroadStyle.cream) : nil
        }
        switch destination {
        case .home where place.plan.isOpen: return PhoneShellTitle(text: "PLAN YOUR WEEK")
        case .train:
            if workoutIsInFront, let finish = liveWorkout.finish {
                let page = FinishPresentation(finish: finish, saved: nil, isSaved: false, hasWaited: false, device: DeviceWords.kind)
                return PhoneShellTitle(text: page.title, note: page.size, size: 34, colour: IronroadStyle.cream)
            }
            if workoutIsInFront, let workout = liveWorkout.workout {
                return PhoneShellTitle(text: workout.title, clockFrom: workout.startedAt, size: 34, colour: IronroadStyle.cream)
            }
            let size: CGFloat? = layout.panel.width < 760 ? nil : 36
            if place.train.isRoutineOpen, place.train.planningDay == nil {
                let name = place.train.routineTitle(liveWorkout)
                return PhoneShellTitle(text: name, field: AnyView(
                    RoutineName(store: liveWorkout.routines, title: name, size: size ?? 30, isPad: true) { place.train.closeRoutine(liveWorkout) }
                        .frame(maxWidth: 560)))
            }
            return PhoneShellTitle(text: "TRAIN", size: size)
        default: return nil
        }
    }

    /// Only beside the routines. While a workout goes there is no other list.
    private var offersNewRoutine: Bool { liveWorkout.canMakeRoutines && (place.train.list == .routines || liveWorkout.workout != nil) }

    /// What is wrong with the list, or else a new routine to put on it.
    @ViewBuilder
    private func trainTrailing(_ layout: ShellLayout) -> some View {
        if liveWorkout.homeProblem != nil {
            TrainProblemNotice(store: liveWorkout)
        } else if layout.style == .phone, offersNewRoutine {
            NewRoutineButton { place.train.makeRoutine(liveWorkout) }
        }
    }

    @ViewBuilder
    private func titleAccessory(for destination: ShellDestination) -> some View {
        switch destination {
        case .train:
            if !workoutIsInFront, !place.train.isPageOpenInTrain, !place.train.isEveryExerciseOpen, offersNewRoutine {
                NewRoutineButton { place.train.makeRoutine(liveWorkout) }
            }
        case .quests: PadChallengesSwitch(presentation: $challengesPresentation)
        case .adventureLog: PadLogTitleSwitch(place: place.log)
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func retainedOverlayContent(
        for destination: ShellDestination, displayed: ShellDestination?, open: ShellDestination?,
        crossing: PhoneShellCrossing, in layout: ShellLayout
    ) -> some View {
        overlayContent(for: destination, in: layout)
            .onPreferenceChange(
                PhoneShellNavigationDepthPreferenceKey.self
            ) { depth in
                guard shell.depth(for: destination) != depth else { return }
                shell.setDepth(depth, for: destination)
            }
            .containerBackground(.clear, for: .navigation)
            .environment(\.pageTakesKeys, pageTakesKeys)
            .environment(\.pageIsInFront, displayed == destination)
            .environment(\.visibleVisitor, open == destination && displayed == destination && pageTakesKeys
                         && pendingDiaryPushRoute == nil && !plansWeek ? visitorVisibility : nil)
            .animation(nil, value: displayed)
            .modifier(PhonePageTurn(page: destination, displayed: displayed, crossing: crossing))
            .allowsHitTesting(open == destination)
            .zIndex(displayed == destination ? 1 : 0)
    }

    @ViewBuilder
    private func skillsPage(in shellLayout: ShellLayout) -> some View {
        if shellLayout.style == .pad {
            PadSkillsPage(
                grid: viewModel, settings: settings, decayPause: decayPause, place: place.skills,
                opening: skillsPresentationID, xpFinalizationRevision: workoutProgressRevision,
                isOpen: shell.openDestination == .skills,
                isPowerCardOpen: fitnessGuideSource == "skills",
                showPowerCard: { fitnessGuideSource = "skills" },
                refreshSkills: { await workoutCoordinator.refresh() }
            )
            .id(settings.configurationVersion)
        } else {
            NavigationStack(path: place.skills.phonePath(in: skillsPresentationID)) {
                PhoneSkillGridScreen(
                    viewModel: viewModel,
                    settings: settings,
                    xpFinalizationRevision: workoutProgressRevision,
                    showFitnessGuide: { fitnessGuideSource = "skills" },
                    refreshAction: { await workoutCoordinator.refresh() }
                )
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: SkillsRoute.self) { route in
                        PhoneSkillsDestination(
                            route: route, place: place.skills, grid: viewModel, settings: settings,
                            xpFinalizationRevision: workoutProgressRevision,
                            refreshSkills: { await workoutCoordinator.refresh() })
                    }
            }
            .environment(\.skillsKeepsPlace, true)
            #if DEBUG
            .onAppear {
                if place.skills.opensPowerCard { fitnessGuideSource = "skills" }
            }
            #endif
            // Ledger destinations contain immutable rows from one account.
            // Changing the server or read key must discard that navigation
            // stack rather than resolving an old workout ID in a new account.
            .id("\(settings.configurationVersion):\(skillsPresentationID)")
        }
    }


    /// The frame is handed in: the stored one is a frame late, so an iPad would
    /// open on the iPhone's pages and start reads it at once throws away.
    @ViewBuilder
    private func overlayContent(
        for destination: ShellDestination, in shellLayout: ShellLayout
    ) -> some View {
        switch destination {
        case .train:
            TrainPage(store: liveWorkout, place: place.train, skills: viewModel,
                      forecast: XPForecastFeature.isEnabled() || XPForecastDemo.isEnabled ? xpForecast : nil,
                      openWorkout: { place.train.isWorkoutOpen = true })
                // On iPad the workout is this page's own, drawn over it by its host.
                .opacity(workoutIsInFront ? 0 : 1)
                .allowsHitTesting(!workoutIsInFront)
        case .map:
            PhoneClosedWorldView()
        case .settings:
            let form = place.settings.form(for: settingsPresentationID, on: shellLayout.style,
                                           opensConnection: settingsOpensConnection, settings: settings)
            let screen = SettingsScreen(
                settings: settings, energyStore: energyStore,
                notifications: notifications,
                bodyMassStore: bodyMass,
                bodyMassHealthSyncStore: bodyMassHealthSync,
                skillModel: viewModel,
                syncStatus: workoutCoordinator.syncStatus,
                refreshWorkoutProgress: { await workoutCoordinator.refresh() },
                onClose: {
                    shell.dismiss()
                },
                onConnected: {
                    // A full setup code has connected the phone: show Home,
                    // where the progress it unlocked appears, and start
                    // Settings afresh for next time.
                    settingsOpensConnection = false
                    settingsPresentationID = UUID()
                    place.settings.startAfresh()
                    openDestination(.home)
                },
                form: form,
                cardioStore: cardioStore,
                prayerStore: prayerStore,
                decayPauseStore: decayPause,
                fadingSpeedStore: fadingSpeed,
                lockScreenPanel: lockScreenPanel,
                nearbyHeart: nearbyHeart,
                hevySwitch: hevySwitch,
                hevyConnection: hevyConnection,
                workoutHistory: workoutHistory,
                friends: friends,
                wiki: SettingsWiki(form: form, skills: viewModel, place: place.wiki, showsWorldTopics: Self.previewsWorld,
                                   showsMixing: bagStore.mixingAvailable,
                                   showsOutfits: place.wiki.showsOutfits(bagStore.liftingXPMultiplier != nil),
                                   isPad: shellLayout.style == .pad, isActive: shell.openDestination == .settings)
            )
            if shellLayout.style == .pad {
                PadSettingsPage(screen: screen, form: form, presentation: settingsPresentationID,
                                isActive: shell.openDestination == .settings)
            } else {
                #if DEBUG
                (form.samples?.screen(in: screen, form: form) ?? screen).id(settingsPresentationID).task { await form.samples?.start() }
                #else
                screen.id(settingsPresentationID)
                #endif
            }
        case .home:
            HomePage(
                home: PhoneHomeScreen(
                    viewModel: viewModel,
                    settings: settings,
                    energyStore: energyStore,
                    history: workoutHistory,
                    syncStatus: workoutCoordinator.syncStatus,
                    unseenOutcomeCount: 0,
                    openOutcomeInbox: { outcomeInbox.openInbox() },
                    refreshWorkoutProgress: {
                        async let forecast: Void = xpForecast.refreshShown()
                        await workoutCoordinator.refresh()
                        await forecast
                    },
                    xpFinalizationRevision: workoutProgressRevision,
                    outcomeSyncMessage: outcomeSyncMessage,
                    outcomeInbox: outcomeInbox,
                    openFitnessWiki: { openWiki(.fitness) },
                    forecast: XPForecastFeature.isEnabled() || XPForecastDemo.isEnabled ? xpForecast : nil,
                    workoutRequest: activityDetailRequest,
                    training: HomeTraining(
                        card: { id in
                            guard let train = liveWorkout.home, train.parts[.lift] else { return nil }
                            return train.routines.first { $0.routineID == id } ?? train.suggested.flatMap { $0.routineID == id ? $0 : nil }
                        },
                        isGoing: { liveWorkout.workout != nil },
                        start: startFromHome),
                    needsWeight: bodyMass.hasNoneRecorded
                ),
                place: place.home, plan: place.plan, isOpen: shell.openDestination == .home,
                openLog: { id in
                    place.log.arrive(at: id)
                    openDestination(.adventureLog)
                }
            )
            // The plan is changed on pages above Home, where an alert of Home's own would not show.
            .alert(xpForecast.actionMessage ?? "", isPresented: Binding(
                get: { xpForecast.actionMessage != nil }, set: { if !$0 { xpForecast.actionMessage = nil } }
            )) { Button("OK", role: .cancel) {} }
            .modifier(FirstForecast(store: xpForecast, plan: place.plan, isPlanning: plansWeek))
            .id(settings.configurationVersion)
        case .skills:
            skillsPage(in: shellLayout)
        case .friends:
            FriendsPage(store: friends, place: place.friends, isPad: shellLayout.style == .pad,
                        isInFront: shell.openDestination == .friends)
        case .adventureLog:
            AdventureLogPage(
                settings: settings,
                place: place.log,
                xpFinalizationRevision: workoutProgressRevision,
                viewModel: workoutHistory,
                refresh: { await workoutCoordinator.refresh() },
                removed: {
                    workoutCoordinator.progressionDidChange()
                    await workoutCoordinator.refresh()
                    // Its loot, its pet and its achievements went with it.
                    await bagStore.refresh()
                    await equipmentModel.refresh()
                    await petStore.refresh()
                    await itemLogStore.refresh()
                    await clueScrolls.refresh()
                    await diaries.refresh()
                },
                // Opening a drop credits the bag on the server; the retained
                // bag must not keep showing the stacks from before it.
                // The log's drop and the bag's clue casket are two doors onto
                // one bundle, so both must learn it has been opened.
                dropOpened: { await bagStore.refresh(); await clueScrolls.refresh() },
                openOutcomeInbox: { outcomeInbox.openInbox() },
                outcomeInbox: outcomeInbox,
                detailRequest: activityDetailRequest,
                activityAnswerRequest: activityAnswerRequest,
                diaries: diaries,
                pets: petStore,
                itemLog: itemLogStore,
                isActive: shell.openDestination == .adventureLog
            )
        case .quests:
            let isActive = shell.openDestination == .quests && !presentsRandomEvent && scenePhase == .active
            let stage = RandomEventPresentationStage(rawValue: randomEvents.presentationStage) ?? .board
            let continueVisit = {
                guard let notice = randomEventNotice, let eventID = randomEvents.currentEvent?.id else { return }
                if notice.isDeparture {
                    Task { await randomEvents.setPresentationStage("finished", eventID: eventID) }
                    return
                }
                guard notice.verified else { return }
                let destination = shell.openDestination
                Task {
                    await randomEvents.askBeforeReopening()
                    guard stillAwaitsVisit(on: destination) else { return }
                    guard await randomEvents.setReturnDestination(destination?.rawValue,
                        eventID: eventID), randomEvents.currentEvent?.id == eventID else { return }
                    presentsRandomEvent = true
                }
            }
            if isActive, pendingDiaryPushRoute == nil, let expired = randomEvents.smithFarewell {
                SmithFarewellScreen(wager: expired, confirmed: randomEvents.smithExpiryConfirmed) {
                    guard await randomEvents.dismissSmithFarewell(expired.id) else { return false }
                    if smithPage?.id == expired.id { smithPage = nil }
                    return true
                }
                .id(expired.id)
                .task { if runsLiveRefreshes { await randomEvents.refresh() } }
            } else if let smithPage, let wager = randomEvents.smithWager, smithPage.id == wager.id,
               challengesPresentation.showsVisitor, pendingDiaryPushRoute == nil {
                SmithWagerScreen(wager: wager, origin: smithPage.origin, store: randomEvents,
                                 leave: leaveSmith, openRoutine: smithRoutine(wager))
                    .id(wager.id)
                    .modifier(VisitorReceipt(entry: .offer(wager.id)))
            } else if shellLayout.style == .pad {
                PadChallengesPage(diaries: diaries, presentation: $challengesPresentation, place: place.challenges,
                                  isActive: isActive, openDiaryID: $pendingDiaryPushRoute,
                                  notice: randomEventNotice, stage: stage, continueVisit: continueVisit,
                                  record: randomEvents.record)
            } else {
                PhoneNoticeBoardScreen(diaries: diaries, presentation: $challengesPresentation,
                                       place: place.challenges, isActive: isActive,
                                       openDiaryID: $pendingDiaryPushRoute) {
                    if let notice = randomEventNotice {
                        PhoneRandomEventBoard(notice: notice, stage: stage,
                            artwork: notice.artwork, continueAction: continueVisit,
                            record: randomEvents.record)
                            .id(visitorOpening)
                    } else {
                        PhoneRandomEventBoard(notice: nil, continueAction: {}, record: randomEvents.record)
                    }
                }
            }
        case .inventory:
            let isOpen = shell.openDestination.map { page(for: $0, in: shellLayout) } == .inventory
            let bag = InventoryBag(
                viewModel: equipmentModel, skills: viewModel, settings: settings,
                lampSpends: lampSpends, clueScrolls: clueScrolls, place: place.kit,
                bagItems: bagStore.items, bagReady: bagStore.ready,
                bagReadStartedAt: bagStore.lastSuccessfulReadStartedAt, bagIsLoading: bagStore.isLoading,
                bagWorn: bagStore.worn, liftingXPMultiplier: bagStore.liftingXPMultiplier, skillGear: bagStore.skillGear,
                gear: bagStore.gear,
                // Rubbing a lamp or opening a clue casket changes the bag
                // on the server.
                onBagChanged: {
                    async let bag: Void = bagStore.refresh()
                    async let skills: Void = viewModel.refresh()
                    _ = await (bag, skills)
                },
                onRefresh: {
                    async let bag: Void = bagStore.refresh()
                    async let clues: Void = clueScrolls.refresh()
                    async let equipment: Void = equipmentModel.refresh()
                    async let skills: Void = viewModel.refresh()
                    _ = await (bag, clues, equipment, skills)
                },
                onCasketOpened: { workoutHistory.dropWasOpened(workoutID: $0) },
                // Putting a weapon or shield on can take the Barbell (or
                // another held piece) off server-side, so the equipment
                // read follows, whatever the wear's outcome.
                onWear: { itemID, slot in await changeKit(itemID, in: slot) },
                onTakeOff: { slot in await changeKit(nil, in: slot) },
                onRepair: { itemID, price in await repairGear(itemID, for: price) },
                wearIsUpdating: bagStore.isUpdating,
                mixingAvailable: bagStore.mixingAvailable,
                mixNeedsRecovery: bagStore.needsMixRecovery,
                mixErrorMessage: bagStore.mixErrorMessage,
                onMix: { first, second in await bagStore.mix(first, with: second) },
                onRetryMix: { await bagStore.retryMix() },
                waitingDrinks: bagStore.waitingDrinks,
                bagIsLastKnown: bagStore.isLastKnown,
                onDrink: { await bagStore.drink($0) },
                stall: InventoryStall(store: shopStore, isReachable: bagStore.shopOpen || shopStore.pending != nil,
                                      worldIsOpen: Self.previewsWorld),
                whetstones: whetstones)
            if place.kit.page(in: shellLayout.style) == .pad {
                PadKitPage(bag: bag, itemLog: itemLogStore, isActive: isOpen,
                           opensAtBody: shell.openDestination == .wornEquipment)
            } else {
                NavigationStack {
                    PhoneInventoryScreen(bag: bag, itemLog: itemLogStore, isActive: isOpen)
                        .toolbar(.hidden, for: .navigationBar)
                }
            }
        case .wornEquipment:
            PhoneEquipmentScreen(
                viewModel: equipmentModel, bagWorn: bagStore.worn, liftingXPMultiplier: bagStore.liftingXPMultiplier,
                skillGear: bagStore.skillGear, gear: bagStore.gear,
                bagIsUpdating: bagStore.isUpdating,
                onTakeOff: { slot in await changeKit(nil, in: slot) },
                onRefreshBag: { await bagStore.refresh() })
        case .bag:
            // The fight's Bag tab: food and potions as cards. Empty outside
            // a fight, when the tile is not shown.
            FightBagScreen(coordinator: fight, onPlayed: { shell.dismiss() })
        }
    }

    /// Puts bag kit on or, with a nil item, takes it off. Putting a weapon or
    /// shield on can take the Barbell (or another held piece) off server-side,
    /// and so can taking one off, so the equipment read follows whatever the
    /// outcome. Returns the sentence to show when the change did not happen.
    private func changeKit(_ itemID: ItemID?, in slot: WornSlot) async -> String? {
        let notice = await bagStore.wearAndCatchUp(itemID, in: slot)
        if slot == .weapon || slot == .shield { await equipmentModel.refresh() }
        if shell.openDestination == .friends { await friends.refresh() }
        return notice
    }

    /// The one repair behind the piece's own page and the campfire. The skills
    /// are read after it, for they hold the Kinetics every other page shows.
    private func repairGear(_ itemID: ItemID, for price: Int64) async -> String? {
        let notice = await bagStore.repair(itemID, for: price)
        await viewModel.refresh()
        return notice
    }

    private var wakes: String {
        JourneyWalkCopy.wakes(fellOn: fight.leg, paidTo: journey.walkEnd, state: journey.state, region: journey.region)
    }

    /// The fight's own overlays: opening, the encounter card, the endings
    /// and an open failure. Nothing while idle or mid-fight.
    @ViewBuilder
    private var fightOverlay: some View {
        switch fight.shownPhase {
        case .opening:
            ProgressView().tint(IronroadStyle.cream)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.5))
        case .encounter(let encounter, let reveal):
            FightEncounterCard(encounter: encounter, revealState: reveal,
                               atStake: journey.pile.map { JourneyPileCopy.atStake($0, place: journey.title(ofLeg: $0.leg)) },
                               fight: { Task { await fight.fight() } }, walkOn: { fight.cancelEncounter() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.6))
        case .submitting(let session):
            FightEndingView(session: session, result: nil, isSubmitting: true, failure: nil,
                            wakes: wakes, place: { journey.title(ofLeg: $0) },
                            retry: {}, dismiss: {})
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.6))
        case .submitFailed(let session, let message):
            FightEndingView(session: session, result: nil, isSubmitting: false, failure: message,
                            wakes: wakes, place: { journey.title(ofLeg: $0) },
                            retry: { fight.retrySubmit() }, dismiss: { fight.dismissEnding() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.6))
        case .ended(let session, let result):
            FightEndingView(session: session, result: result, isSubmitting: false, failure: nil,
                            wakes: wakes, place: { journey.title(ofLeg: $0) },
                            retry: {}, dismiss: { fight.dismissEnding() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.6))
        case .failed(let message):
            VStack(spacing: 8) {
                Text(message).font(.system(size: 13)).foregroundStyle(IronroadStyle.decayText)
                    .multilineTextAlignment(.center)
                Button("Dismiss") { fight.cancelEncounter() }
                    .font(IronroadStyle.gameFont(size: 14))
                    .foregroundStyle(IronroadStyle.cream)
            }
            .padding(14)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_950)
            .accessibilityIdentifier("phone.fight.failed")
        case .idle, .fighting:
            EmptyView()
        }
    }

    /// The walk's own overlays: the confirmation, a refusal or failure, and
    /// an arrival's notice. Nothing while idle or walking, or while stopped on
    /// an encounter, which the fight's overlay shows.
    @available(iOS 27.0, *)
    private var vista: some View {
        VistaDoor(document: journey.state?.regionDocument, read: journey.land, askAgain: journey.refresh) { land in
            vista(on: land)
        }
    }

    @available(iOS 27.0, *)
    private func vista(on land: WorldRegion) -> some View {
        VistaView(
            region: land, music: worldMusic.mix,
            ways: Set(journey.region.forks.filter { !$0.isOpen }.flatMap(\.ways).map(\.id)), stop: journey.displayedLeg,
            purse: journey.state.map { VistaPurse($0, sentFor: journey.sentFor) },
            stops: VistaStops(
                bossDefeated: journey.state?.bossDefeated == true, pile: journey.pile?.leg,
                openGates: Set(journey.region.shortcuts.filter(\.isOpen).map(\.id))),
            looks: VistaReview.looks(travellerLooks), idleDays: idleDays, pet: petStore.collection?.active,
            isActive: shell.isShowingJourney && !shellOverlayVisible && !chartIsOpen && scenePhase == .active,
            onTapRoad: { touched in
                guard journey.phase == .idle, fight.phase == .idle else { return }
                let (region, here) = (journey.region, journey.displayedLeg)
                // Whatever lives where they stand may be fought again, unless a mark was meant.
                if touched == nil,
                   let speciesID = region.node(atLegIndex: here)?.speciesToFight(bossDefeated: journey.state?.bossDefeated) {
                    Task { await fight.beginEncounter(speciesID: speciesID, leg: here) }
                } else if region.nextFork(from: here) == here {
                    // The way on is chosen there.
                    chartIsOpen = true
                } else if let node = region.node(atLegIndex: touched ?? here + 1) {
                    Task { await journey.tap(node) }
                }
            },
            onOpen: { journey.hasArrived = $0 }
        )
        .overlay(alignment: .trailing) {
            if journey.phase == .idle, fight.phase == .idle { JourneyChartFolded { chartIsOpen = true }.padding(8) }
        }
        .overlay {
            if chartIsOpen {
                JourneyChartPage(journey: journey, canWalk: fight.phase == .idle, close: { chartIsOpen = false })
                    // The figures float over the foot of it on an iPhone.
                    .padding(.bottom, shellLayout.style == .phone ? ShellLayout.resourceHeight : 0)
                    .background(IronroadStyle.background)
                    .transition(.scale(scale: 0.2, anchor: .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: chartIsOpen)
    }

    @ViewBuilder
    private var journeyOverlay: some View {
        switch journey.phase {
        case .confirming(let plan):
            journeyCard(
                id: "phone.journey.confirm",
                title: JourneyWalkCopy.confirmTitle(destination: journey.title(of: plan.destination)),
                lines: JourneyWalkCopy.confirmLines(plan)
            ) {
                journeyButton(JourneyWalkCopy.notNow, id: "phone.journey.confirm.cancel") { journey.cancel() }
                journeyButton(JourneyWalkCopy.walk, id: "phone.journey.confirm.walk", prominent: true) {
                    Task { await journey.confirm() }
                }
            }
        case .spending, .reading:
            ProgressView().tint(IronroadStyle.cream)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("phone.journey.spending")
        case .notice(let message):
            // The boss's win can open a region while its spoils are still up.
            if fight.phase == .idle {
                journeyCard(id: "phone.journey.notice", title: nil, lines: [message]) {
                    journeyButton(JourneyWalkCopy.dismiss, id: "phone.journey.notice.dismiss") { journey.cancel() }
                }
            }
        case .failed(_, let message):
            journeyCard(id: "phone.journey.failed", title: nil, lines: [message]) {
                journeyButton(JourneyWalkCopy.dismiss, id: "phone.journey.failed.dismiss") { journey.cancel() }
                journeyButton(JourneyWalkCopy.tryAgain, id: "phone.journey.failed.retry", prominent: true) {
                    journey.retry()
                }
            }
        case .arrival(let step):
            if case .notice(let notice) = step.show {
                journeyCard(id: "phone.journey.arrival", title: notice.title, lines: notice.lines) {
                    journeyButton(JourneyWalkCopy.carryOn, id: "phone.journey.arrival.continue", prominent: true) {
                        Task { await journey.acknowledgeNotice() }
                    }
                }
            }
        case .pile(let pile, let failure):
            JourneyPileCard(
                pile: pile, place: journey.title(ofLeg: pile.leg), warning: journey.pileWarning, failure: failure, isWorking: false,
                pickUp: { Task { await journey.pickUpPile() } }, leave: { Task { await journey.leavePile() } }
            )
        case .pickingUp(let pile):
            JourneyPileCard(
                pile: pile, place: journey.title(ofLeg: pile.leg), warning: journey.pileWarning, failure: nil, isWorking: true,
                pickUp: {}, leave: {}
            )
        case .camp(let leg):
            JourneyCampPage(
                bag: bagStore, leg: leg, state: journey.state, region: journey.region,
                repair: { await repairGear($0, for: $1) }, leave: { Task { await journey.leaveCamp() } }
            )
        case .idle:
            if fight.phase == .idle, !chartIsOpen {
                VStack(spacing: 8) {
                    if let pile = journey.pile {
                        JourneyPilePlate(pile: pile, place: journey.title(ofLeg: pile.leg)) { journey.openPile() }
                    }
                    if let camp = journey.camp {
                        JourneyCampPlate(name: journey.title(ofLeg: camp)) { journey.openCamp() }
                    }
                    Spacer()
                }
                .padding(.top, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .walking:
            EmptyView()
        }
    }

    private func journeyCard<Buttons: View>(
        id: String, title: String?, lines: [String], @ViewBuilder buttons: () -> Buttons
    ) -> some View {
        VStack(spacing: 10) {
            if let title {
                IronroadStyle.numberText(title, size: 18)
                    .foregroundStyle(IronroadStyle.levelUp)
                    .multilineTextAlignment(.center)
            }
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.system(size: 13))
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 8) { buttons() }
        }
        .padding(14)
        .frame(maxWidth: 300)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_960)
        .containerIdentifier(id)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func journeyButton(
        _ title: String, id: String, prominent: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            IronroadStyle.numberText(title.uppercased(), size: 15)
                .lineLimit(2)
                .foregroundStyle(prominent ? IronroadStyle.levelUp : IronroadStyle.cream)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .skillTileSurface(
                    colour: prominent ? IronroadStyle.phoneSelectedTile : IronroadStyle.frame,
                    seed: prominent ? 7_961 : 7_962, cornerCut: 7
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: - Avatar (Task 4: S1, S4)

    /// The baked-sprite presentation is switchable, OFF by default: this is
    /// true only for a DEBUG build launched with `--ironroad-baked-avatar`
    /// or `IRONROAD_BAKED_AVATAR=1`. Off, the map marker and equipment
    /// avatar draw today's painted art even when a matching bake exists.
    private var isBakedAvatarEnabled: Bool {
        #if DEBUG
            return BakedAvatarToggle.isEnabled(
                arguments: ProcessInfo.processInfo.arguments,
                environment: ProcessInfo.processInfo.environment
            )
        #else
            return false
        #endif
    }

    #if DEBUG
        private var demoIdleDaysOverride: Int? {
            guard let raw = ProcessInfo.processInfo.environment["IRONROAD_DEMO_IDLE_DAYS"],
                  let parsed = Int(raw)
            else { return nil }
            return max(0, parsed)
        }

        private var demoBakeIDOverride: String? {
            guard let raw = ProcessInfo.processInfo.environment["IRONROAD_DEMO_BAKE"],
                  !raw.isEmpty
            else { return nil }
            return raw
        }
    #endif

    /// Whole days since the newest workout's end (design "The app": camp
    /// state comes from idle days). Defaults to 0 when there is no workout
    /// history yet -- offline, or a fresh account -- rather than treating a
    /// missing date as an infinitely long rest.
    private var idleDays: Int {
        #if DEBUG
            if let demoIdleDaysOverride { return demoIdleDaysOverride }
        #endif
        guard let newestWorkoutEndDate else { return 0 }
        let days = Calendar.current.dateComponents(
            [.day], from: newestWorkoutEndDate, to: Date()
        ).day ?? 0
        return max(0, days)
    }

    /// The live skill levels driving the appearance key: the server-backed
    /// grid once loaded, or `PreviewSkillState`'s levels offline/before the
    /// first load -- the same fallback the skill grid itself uses.
    private var liveSkillLevels: [Skill: Int] {
        if viewModel.snapshots.isEmpty {
            return Dictionary(
                uniqueKeysWithValues: PreviewSkillState.skills.map { ($0.skill, $0.level) }
            )
        }
        return Dictionary(uniqueKeysWithValues: viewModel.snapshots.map { ($0.skill, $0.level) })
    }

    /// The app only tracks one worn slot today (`EquipmentSlot.weapon`); the
    /// other ten §2.8 slots the contract defines have no app-side owner yet,
    /// so `AppearanceKey`'s slot lookup treats them as empty via its
    /// `worn[slot] ?? nil` default.
    private var liveWornItems: [String: String?] {
        guard let weapon = equipmentModel.equippedWeapon else { return [:] }
        return ["weapon": weapon.item.id.rawValue]
    }

    /// The traveller as they are now, for whatever draws them live.
    private var travellerLooks: TravellerLooks {
        var worn = bagStore.worn
        if let weapon = equipmentModel.equippedWeapon { worn[.weapon] = ItemID(rawValue: weapon.item.id.rawValue) }
        return TravellerLooks(
            channels: AvatarChannels(levels: liveSkillLevels), equipped: worn.values.sorted { $0.rawValue < $1.rawValue })
    }

    private var liveAppearanceKey: String {
        let channels = AvatarChannels(levels: liveSkillLevels)
        let aura = AvatarChannels.auraTier(prayerLevel: liveSkillLevels[.prayer] ?? 1)
        return AppearanceKey.key(channels: channels, worn: liveWornItems, aura: aura)
    }

    /// The bundled bake id for `profileID` ("journey" for the map,
    /// "equipment" for the equipment avatar) whose own recorded
    /// fingerprints recompute -- via `BakeIndex.matchingBakeID`, the
    /// design's actual §9.5 bake-id derivation, not a raw `appearance_key`
    /// string comparison -- to exactly its own bake id, given the live
    /// appearance key.
    private func matchingBakeID(profileID: String) -> String? {
        avatarStore.index.matchingBakeID(forKey: liveAppearanceKey, profileID: profileID)
    }

    private func resolvedBakeID(profileID: String) -> String {
        #if DEBUG
            if let demoBakeIDOverride { return demoBakeIDOverride }
        #endif
        return matchingBakeID(profileID: profileID) ?? avatarStore.defaultBakeID
    }

    private func refreshAvatarBake() async {
        let journeyBakeID = resolvedBakeID(profileID: "journey")
        avatarDirector.setBakeID(journeyBakeID)
        #if DEBUG
            let usedDemoOverride = demoBakeIDOverride != nil
        #else
            let usedDemoOverride = false
        #endif
        // True exactly when the live key had no matching bake and the
        // default was used -- not merely when the resolved id happens to
        // exist in the index (the default bake id is itself usually a real,
        // indexed entry, just not one matching the live appearance).
        avatarBakeIsApproximate = !usedDemoOverride && matchingBakeID(profileID: "journey") == nil
        avatarBake = try? await avatarStore.atlas(for: journeyBakeID)

        let equipmentBakeID = resolvedBakeID(profileID: "equipment")
        avatarEquipmentBake = try? await avatarStore.atlas(for: equipmentBakeID)
    }

    private func handleAvatarLegChange(from oldLegIndex: Int, to newLegIndex: Int) {
        guard let atlas = avatarBake?.atlas,
              let from = journey.region.node(atLegIndex: oldLegIndex)?.position,
              let to = journey.region.node(atLegIndex: newLegIndex)?.position
        else { return }
        let walkClip = atlas.clip(named: "walk")
        avatarDirector.legChanged(
            from: from,
            to: to,
            yawsDeg: atlas.yawsDeg,
            rootMotionMetresPerCycle: walkClip?.rootMotionZMPerCycle ?? 1.28,
            cycleSeconds: Double(walkClip?.frames ?? 32) / Double(walkClip?.fps ?? 30),
            pixelsPerMetre: atlas.canvas.pixelsPerMetre,
            spriteScale: AvatarSpriteView.journeyToMapMarkerScale
        )
    }
}

/// Joins the journey's walk to the map and the fight, kept apart from
/// `PhoneRootScreen.body` so its modifier chain stays type-checkable: the
/// avatar walks whenever the displayed leg moves, and a walk that stops for a
/// den, a boss or something met on the road opens its encounter card, walking
/// on once the card or the fight has closed, unless the fight was lost.
private struct PhoneJourneyWalkBridge: ViewModifier {
    @ObservedObject var journey: PhoneJourneyStore
    @ObservedObject var fight: PhoneFightCoordinator
    let readsJourney: Bool
    let legChanged: (Int, Int) -> Void

    func body(content: Content) -> some View {
        content
            // Woken at a campfire or let into another region, the traveller is
            // simply there: only a walk is shown as one.
            .onChange(of: journey.displayedLeg) { oldValue, newValue in
                if journey.phase == .walking { legChanged(oldValue, newValue) }
            }
            .onChange(of: journey.waitingEncounter) { _, waiting in
                guard let waiting else { return }
                if fight.phase == .idle {
                    Task { await fight.beginEncounter(speciesID: waiting.speciesID, leg: waiting.leg) }
                } else {
                    Task { await journey.encounterClosed() }
                }
            }
            // A knock-out moves the avatar on the server and a win can close the
            // region's boss, so the journey is read again while the ending still
            // covers the map. A result whose answer was lost may have been
            // recorded all the same. Closing the card reads once more, because
            // the connection that lost the answer may have lost that read too.
            .onChange(of: fight.phase) { closed, phase in
                guard readsJourney else { return }
                switch phase {
                case .idle: Task { await journey.fightClosed(closed) }
                case .ended, .submitFailed: Task { await journey.refresh() }
                default: break
                }
            }
            .task {
                if readsJourney { await journey.refresh() }
            }
    }
}

struct PhoneOutcomeCountBadge: View {
    let count: Int
    @Environment(\.shellLayout) private var layout

    var body: some View {
        ShellWords(count > 99 ? "99+" : String(count), size: 13)
            .font(.system(size: 9, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, count > 9 ? 5 : 4)
            .frame(minWidth: layout.style == .pad ? 20 : 17, minHeight: layout.style == .pad ? 20 : 17)
            .background(IronroadStyle.decay)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(.black.opacity(0.9), lineWidth: 1))
    }
}

struct PhoneOutcomeWaitingBanner: View {
    let count: Int
    let openOldest: () -> Void
    let openInbox: () -> Void
    @Environment(\.shellLayout) private var layout
    private var isPad: Bool { layout.style == .pad }

    var body: some View {
        HStack(spacing: 12) {
            Image("NavLog")
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .frame(width: 45, height: 45)

            VStack(alignment: .leading, spacing: 3) {
                Text("\(count) WORKOUT UPDATES")
                    .font(IronroadStyle.gameFont(size: isPad ? 22 : 21))
                    .foregroundStyle(IronroadStyle.figure)
                ShellWords("Your workout results are ready.", size: PadPanes.Size.small)
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.cream)
            }
            Spacer(minLength: 4)
            if isPad {
                Button("Oldest", action: openOldest)
                    .buttonStyle(PadNoticeButtonStyle())
            } else {
                Button("Oldest", action: openOldest)
                    .buttonStyle(.borderedProminent)
                    .tint(IronroadStyle.phoneBronze)
            }
            Button(action: openInbox) {
                Image(systemName: "bell")
                    .frame(width: isPad ? 44 : nil, height: isPad ? 44 : nil)
                    .contentShape(Rectangle())
            }
            .padNoticeBell(isPad)
            .accessibilityIdentifier("phone.outcome.waiting.open-inbox")
        }
        .padding(12)
        .frame(minHeight: isPad ? 72 : nil)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 7,
            seed: 9_700,
            shadow: true
        )
        .accessibilityIdentifier("phone.outcome.waiting")
    }
}

private struct PhoneShellPillar: View {
    var isTrailing = false

    var body: some View {
        LinearGradient(
            colors: [IronroadStyle.phoneBevelDark, IronroadStyle.phoneBronze.opacity(0.8),
                     IronroadStyle.phoneBevelDark],
            startPoint: .leading, endPoint: .trailing
        )
        .allowsHitTesting(false)
    }
}

private struct PhoneShellBoundary: View {
    var body: some View {
        HStack(spacing: 0) {
            PhoneShellPillar().frame(width: PhoneShellOverlayLayout.sideRailWidth)
            Spacer(minLength: 0)
            PhoneShellPillar(isTrailing: true).frame(width: PhoneShellOverlayLayout.sideRailWidth)
        }
    }
}

private struct PhoneClosedWorldView: View {
    var body: some View {
        GeometryReader { proxy in
            Image("WorldClosedGate")
                .resizable()
                .interpolation(.none)
                .scaledToFill()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
        .accessibilityIdentifier("phone.world.closed-gate")
    }
}

private struct PhoneResourceIsland: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var skills: SkillGridViewModel
    /// The Energy a Train board is drawn with, for its photograph (DEBUG only).
    let boardEnergy: Int?
    let character: WatchCharacterPayload?
    let chrome: ShellChrome
    let showFitnessGuide: () -> Void
    let openHome: () -> Void
    let openInventory: () -> Void
    let openConnection: () -> Void
    var body: some View {
        PhoneResourceCapsule(chrome: chrome, hitPoints: boardEnergy == nil ? character?.currentHitPoints : 62,
            powerLevel: skills.fitnessLevel,
            energyBalance: boardEnergy ?? (settings.recoveryEnergySnapshot.storeInstanceID == "uninitialised"
                ? nil : settings.recoveryEnergySnapshot.balance),
            kinetics: skills.kinetics?.standing,
            energyColour: RecoveryEnergyBalanceDisplay.colour(settings.recoveryEnergySnapshot.balance,
                                                              otherwise: IronroadStyle.figure),
            showFitnessGuide: showFitnessGuide,
            openHome: openHome, openInventory: openInventory, openConnection: openConnection)
    }
}

/// The shell's production capsule, independent of asynchronous resource reads.
struct PhoneResourceCapsule: View {
    let chrome: ShellChrome
    let hitPoints: Int?
    let powerLevel: Int
    let energyBalance: Int?
    let kinetics: Int64?
    let energyColour: Color
    let showFitnessGuide: () -> Void
    let openHome: () -> Void
    let openInventory: () -> Void
    let openConnection: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if chrome.capsule == .notConnected {
                Button(action: openConnection) {
                    Text(ConnectionCopy.promptTitle)
                        .font(IronroadStyle.gameFont(size: 17))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).foregroundStyle(IronroadStyle.figure)
                .accessibilityIdentifier("phone.resources.connect")
            } else {
                ForEach(ShellChrome.Fact.allCases, id: \.self) { resource in
                    resourceFact(resource)
                }
            }
        }
        .padding(.horizontal, 8)
        .background {
            Capsule().fill(IronroadStyle.phoneWell.opacity(0.96))
                .overlay { Capsule().stroke(IronroadStyle.phoneBronze.opacity(0.85), lineWidth: 1) }
                .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
        }
        .containerIdentifier("phone.resources.island")
    }

    private func resourceFact(_ resource: ShellChrome.Fact) -> some View {
        let value = ShellChrome.reading(resource, hitPoints: hitPoints, powerLevel: powerLevel,
            energyBalance: energyBalance, kinetics: kinetics)
        return switch resource {
        case .hitpoints: fact("Hitpoints", icon: "WatchHitPoints", value: value, action: openHome)
        case .powerLevel: fact("Power level", icon: "EquipmentWeapon", value: value, action: showFitnessGuide)
        case .energy: fact("Energy", icon: "RecoveryEnergyBoot", value: value,
            colour: energyColour, action: openHome)
        case .kinetics: fact("Kinetics", icon: "KineticCoin", value: value, numberSize: 17, action: openInventory)
        }
    }

    private func fact(_ title: String, icon: String, value: String, colour: Color = IronroadStyle.figure,
                      numberSize: CGFloat = 18,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(icon).resizable().interpolation(.none).scaledToFit().frame(width: 21, height: 21)
                    .blendMode(icon == "WatchHitPoints" ? .screen : .normal)
                // Grouping commas drawn as the house pixel comma, so "2,547"
                // never reads as "2.547" (owner review, 4 Oct 2026).
                IronroadStyle.numberText(value, size: numberSize)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(colour)
        .accessibilityIdentifier("phone.resources.\(icon)")
    }
}
