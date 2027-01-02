import Foundation
import IronroadCore
import SwiftUI
import UIKit

@main
struct IronroadApp: App {
    @UIApplicationDelegateAdaptor(IronroadAppDelegate.self)
    private var appDelegate
    @StateObject private var settings: ConnectionSettings
    @StateObject private var viewModel: SkillGridViewModel
    @StateObject private var energyStore: RecoveryEnergyStore
    @StateObject private var cardioStore: CardioAwardStore
    @StateObject private var prayerStore: PrayerAwardStore
    @StateObject private var bodyMassHealthSync: BodyMassHealthSyncStore
    @StateObject private var notifications: PhoneNotificationCoordinator
    @StateObject private var lampSpends: PhoneLampSpendBook
    /// The workout in progress, which no screen owns.
    @State private var liveWorkout: LiveWorkoutStore
    /// The run being recorded. Nil where none can be.
    @State private var liveRun: LiveRun?
    @StateObject private var watchGrantKeeper: WatchGrantKeeper
    private let lockScreenPanel: TrainPanelHost
    /// The Watch as a helper. Nil where there can be none.
    private let watchBeside: WatchBeside?
    /// Passes the Watch's heart rate to the player's own iPad. Nil on an iPad, which only listens.
    private let nearbyHeart: NearbyHeart?
    @State private var keyboard = ShellKeyboard()
    private let runsLiveRefreshes: Bool
    #if DEBUG
    @State private var activityReceiptFixture = PhoneActivityReceiptDemoFixture()
    @State private var workoutXPPreviewDelivered = false
    #endif

    init() {
        #if DEBUG
            let isUISmokeTest = DeveloperLaunchMode.isIsolated
            if isUISmokeTest { URLProtocol.registerClass(ShutServerDoor.self) }
            let demoBundledWorlds: [ServerWorld] = ProcessInfo.processInfo.arguments
                .contains("--ironroad-demo-bundled-worlds") ? ServerWorld.all
                : (ProcessInfo.processInfo.arguments.contains("--ironroad-demo-bundled-worlds=dev") ? [.dev] : [])
            let settings = ProcessInfo.processInfo.arguments.contains("--ironroad-mindful-detail-proof")
                ? PhoneMindfulDetailProofScreen.makeSettings()
                : (PhonePauseCurtainShellProof.isRequested
                    ? PhonePauseCurtainShellProof.makeSettings()
                    // `--ironroad-energy-debt-review`: Energy in rules-v2 debt
                    // (-12), for review and the Energy pages.
                    : (isUISmokeTest
                        ? ConnectionSettings.preview(snapshot: ProcessInfo.processInfo.arguments
                            .contains("--ironroad-energy-debt-review") ? RecoveryEnergyPreviewFixtures.debt
                            : TrainFixture.board != nil ? RecoveryEnergyPreviewFixtures.noHistory : .initial(),
                            bundledCredentials: { world in
                                guard demoBundledWorlds.contains(world) else { return nil }
                                return .init(urlString: world.defaultURLString,
                                    readKey: "fixture-bundled-read-\(world.id)", appWriteKey: "",
                                    notificationWriteKey: "fixture-bundled-notification-\(world.id)")
                            })
                        : ConnectionSettings()))
        #else
            let isUISmokeTest = false
            let settings = ConnectionSettings()
        #endif
        #if DEBUG
        if isUISmokeTest, ItemMixingReview.requested {
            settings.serverURLString = "https://mixing-review.invalid"
            settings.readKey = "isolated-mixing-review-read"
            settings.appWriteKey = "isolated-mixing-review-write"
        }
        #endif
        runsLiveRefreshes = !isUISmokeTest
        #if DEBUG
            // Developer-only live demo bootstrap. A host-side script places
            // the read key in this simulator's sandbox without putting it in
            // source, a scheme, launch arguments or terminal output. The app
            // immediately moves it to Keychain and removes the one-use file.
            // Release builds contain none of this path.
            if !isUISmokeTest {
                let demoKeyURL = FileManager.default.urls(
                    for: .cachesDirectory,
                    in: .userDomainMask
                )[0].appendingPathComponent(".ironroad-live-demo-key")
                let environmentKey = ProcessInfo.processInfo.environment[
                    "IRONROAD_LIVE_DEMO_KEY"
                ]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let oneUseFileKey = try? String(
                    contentsOf: demoKeyURL,
                    encoding: .utf8
                ).trimmingCharacters(in: .whitespacesAndNewlines)
                if ProcessInfo.processInfo.arguments.contains("--ironroad-live-demo"),
                   let demoKey = [environmentKey, oneUseFileKey]
                       .compactMap({ $0 })
                       .first(where: { !$0.isEmpty }),
                   !demoKey.isEmpty {
                    settings.serverURLString = "https://ironroad.fly.dev"
                    settings.readKey = demoKey
                    if settings.save() {
                        if oneUseFileKey != nil {
                            try? FileManager.default.removeItem(at: demoKeyURL)
                        }
                    }
                }
            }
        #endif

        // A phone that has never been configured connects itself to the real
        // server using the keys inside this build, so a fresh install shows
        // training instead of an empty Settings sheet (Ollie, 2026-09-07).
        // It refuses if anything is already configured, and does nothing at
        // all in the UI-smoke profile or on a build made without stored
        // keys, so it can never replace a choice someone made.
        if !isUISmokeTest { settings.connectToDefaultWorldIfUnconfigured() }

        #if DEBUG
        // Stage 5, Task 3: `--ironroad-demo-activity-receipts` needs a
        // "configured" profile so `ConnectionSettings.configuration` resolves
        // and the Adventure Log's own read/write closures run — the fixture
        // below answers every one of them, so nothing here ever reaches
        // this made-up host.
        if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-demo-activity-receipts") {
            settings.serverURLString = "https://ironroad-activity-demo.invalid"
            settings.readKey = "demo-activity-read"
            settings.appWriteKey = "demo-activity-write"
        }
        // A Train board's Home and Log stand behind it as a connected player's.
        if TrainFixture.board != nil {
            settings.serverURLString = "https://ironroad-train-fixture.invalid"
            settings.readKey = "fixture"
        }
        // The same for a review casket that opens, which the root screen answers itself.
        if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-review-casket-opens") {
            settings.serverURLString = "https://ironroad-casket-review.invalid"
            settings.readKey = "review-casket-read"
            settings.appWriteKey = "review-casket-write"
        }
        #endif

        _settings = StateObject(wrappedValue: settings)
        #if DEBUG
        if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-lamp-ritual-review") {
            _viewModel = StateObject(wrappedValue: SkillGridViewModel.lampRitualReview())
        } else if isUISmokeTest, TrainFixture.isRequested {
            _viewModel = StateObject(wrappedValue: SkillGridViewModel.trainReview(TrainFixture.skills, coins: TrainFixture.board?.coins ?? 12))
        } else if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-inventory-review") {
            let balance = Int64(ProcessInfo.processInfo.environment["IRONROAD_REVIEW_BALANCE"] ?? "8") ?? 8
            _viewModel = StateObject(wrappedValue: SkillGridViewModel.preview(kineticsBalance: balance))
        } else {
            _viewModel = StateObject(wrappedValue: SkillGridViewModel(settings: settings))
        }
        #else
        _viewModel = StateObject(wrappedValue: SkillGridViewModel(settings: settings))
        #endif
        let energyStore = RecoveryEnergyStore(settings: settings, permitsRefresh: { !isUISmokeTest })
        _energyStore = StateObject(wrappedValue: energyStore)
        #if DEBUG
        if isUISmokeTest { energyStore.review(MorningEnergyMoment.requested) }
        #endif
        // Created at launch, like the Energy store, so a HealthKit background
        // delivery that wakes the app finds a store already listening.
        let cardioStore = CardioAwardStore(settings: settings, permitsRefresh: { !isUISmokeTest })
        _cardioStore = StateObject(wrappedValue: cardioStore)
        // Mindful minutes for Prayer share cardio's reasoning: a Health
        // background delivery must find a listening store at launch.
        _prayerStore = StateObject(wrappedValue: PrayerAwardStore(settings: settings, permitsRefresh: { !isUISmokeTest }))
        // Weigh-ins from Health share the same reasoning again: a background
        // delivery that wakes the app for a new bodyMass sample must find a
        // listening store already in place.
        _bodyMassHealthSync = StateObject(wrappedValue: BodyMassHealthSyncStore(settings: settings, permitsRefresh: { !isUISmokeTest }))
        let notifications = PhoneNotificationCoordinator.shared
        if !isUISmokeTest {
            notifications.configure(settings: settings)
        }
        #if DEBUG
        if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-demo-connection-backlog") {
            notifications.inbox.configure(clientProvider: { [weak settings] in
                guard let configuration = settings?.configuration else { return nil }
                return WorkoutOutcomeClient(baseURL: configuration.url, readKey: configuration.key,
                    transport: .init(send: { request in
                        guard let url = request.url, request.httpMethod == "GET",
                              url.path == "/outcomes" else {
                            throw WorkoutOutcomeClientError.notFound
                        }
                        return (try ConnectionBacklogPreview.response(),
                            HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
                    }))
            }, identityProvider: { [weak settings] in
                settings.map { .current($0) } ?? .isolated
            })
        }
        #endif
        #if DEBUG
        if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-demo-workout-xp") {
            settings.serverURLString = "https://xp-root-preview.invalid"
            settings.readKey = "isolated-xp-read"
            settings.notificationWriteKey = "isolated-xp-receipt"
            notifications.inbox.configure(clientProvider: { WorkoutXPRootPreview.client },
                identityProvider: { [weak settings] in settings.map { .current($0) } ?? .isolated })
        }
        #endif
        _notifications = StateObject(wrappedValue: notifications)

        // The Watch can wake Iron Road in the background to rub a lamp, with no
        // scene and so no shell. The book that spends it, and the handler the
        // Watch's message reaches, are therefore set up here at launch; until
        // this line runs the iPhone answers "not ready" and nothing is spent.
        // The handler holds the book strongly: both live as long as the app.
        #if DEBUG
        let lampSpends: PhoneLampSpendBook
        if isUISmokeTest, ProcessInfo.processInfo.arguments.contains("--ironroad-lamp-ritual-review") {
            lampSpends = PhoneLampSpendBook.review(settings: settings)
            // The review account now set, its slots start from the default
            // layout, so the UI tests' slot index is always the Lesser Lamp.
            settings.forgetInventoryArrangementForReview()
        } else {
            lampSpends = PhoneLampSpendBook(settings: settings)
        }
        #else
        let lampSpends = PhoneLampSpendBook(settings: settings)
        #endif
        settings.lampRelayHandler = { request in await lampSpends.relay(request) }
        _lampSpends = StateObject(wrappedValue: lampSpends)
        // Rest ends once: on the Lock Screen's panel, or by an ordinary notice.
        let lockScreen = TrainPanelController(panels: TrainPanelActivities(), defaults: .standard)
        let restEnd = RestEndAnnouncer(notice: LocalRestAlert(), panel: lockScreen, awake: AppAwake())
        let trainServices = LiveWorkoutStore.Services(
            client: {
                settings.configuration.map {
                    SkillsAPIClient(baseURL: $0.url, readKey: $0.key, appWriteKey: settings.appWriteKey)
                }
            },
            scope: { settings.accountScope },
            energy: { energyStore.isKnown ? RecoveryEnergyXPCalculator.tier(for: energyStore.balance) : nil },
            isReady: TrainBuild.isReady && !isUISmokeTest,
            restAlert: restEnd,
            askForAlerts: {
                await notifications.requestPermissionFromUser()
                return notifications.authorizationState.permitsDelivery
            },
            areAlertsAllowed: { await SystemPhoneNotificationCenter().authorizationState().permitsDelivery },
            health: isUISmokeTest ? nil : LiftHealthWriter(),
            trial: .shared)
        #if DEBUG
        let liveWorkout = TrainFixture.makeStore() ?? LiveWorkoutStore(trainServices)
        #else
        let liveWorkout = LiveWorkoutStore(trainServices)
        #endif
        restEnd.said = { [weak liveWorkout] in liveWorkout?.note($0, ofRest: $1) }
        _liveWorkout = State(initialValue: liveWorkout)
        // The notice of an event can start the app with no window.
        if !isUISmokeTest { IconShortcutWake.shared.services = .init(settings: settings, lifts: liveWorkout) }
        let runHeart = WatchFirstHeart()
        let liveRun = isUISmokeTest ? nil : RunRecording.make(
            settings: settings, cardio: cardioStore, inbox: notifications.inbox, heart: runHeart,
            askForAlerts: { await notifications.requestPermissionFromUser() })
        _liveRun = State(initialValue: liveRun)
        #if DEBUG
        let panelledRun: (any PanelledRun)? = RunLockProof.make() ?? liveRun
        #else
        let panelledRun: (any PanelledRun)? = liveRun
        #endif
        // A press on the Lock Screen can start the app with no scene, so what
        // answers it stands before any window does, and as long as the app.
        let lockScreenHost = TrainPanelHost(store: liveWorkout, run: panelledRun, panel: lockScreen)
        TrainPanelBridge.handler = { action, pressedAt in await lockScreenHost.press(action, at: pressedAt) }
        lockScreenPanel = lockScreenHost
        // A Watch that was helping when the app closed may be what has started it again.
        let beside = WatchBeside.make(settings: settings, store: liveWorkout, run: liveRun, heart: runHeart, restEnd: restEnd, panel: lockScreenHost,
                                      permitsWork: !isUISmokeTest)
        watchBeside = beside
        nearbyHeart = isUISmokeTest ? nil : beside.flatMap { NearbyHeart.make(settings: settings, store: liveWorkout, run: liveRun, watch: $0.link) }

        // The same for the Watch asking for its own key.
        let watchGrantKeeper = WatchGrantKeeper(settings: settings, permitsWork: { !isUISmokeTest })
        watchGrantKeeper.follow(cardioStore)
        settings.watchGrantHandler = { request in await watchGrantKeeper.answer(request) }
        _watchGrantKeeper = StateObject(wrappedValue: watchGrantKeeper)
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
                if PhoneFirstRunReviewScreen.isRequested {
                    PhoneFirstRunReviewScreen().preferredColorScheme(.dark)
                } else if PadResultProof.isRequested {
                    PadResultProof()
                } else if PhoneCommonDropProof.isRequested {
                    PhoneCommonDropProof()
                } else if PhoneBonusWeekendProof.isRequested {
                    PhoneBonusWeekendProof()
                } else if PhoneNotificationRetryProof.isRequested {
                    PhoneNotificationRetryProof()
                } else if PhoneBodyMassRefusedProof.isRequested {
                    PhoneBodyMassRefusedProof()
                } else if PhonePauseCurtainProof.isRequested {
                    PhonePauseCurtainProof()
                } else if PhoneDecayDigestProof.isRequested {
                    PhoneDecayDigestProof()
                } else if PadNoticesProof.isRequested {
                    PadNoticesProof { notifications, equipment in
                        PhoneRootScreen(viewModel: viewModel, settings: settings, energyStore: energyStore,
                            notifications: notifications, lampSpends: lampSpends, liveWorkout: liveWorkout, runsLiveRefreshes: runsLiveRefreshes,
                            cardioStore: cardioStore, prayerStore: prayerStore, bodyMassHealthSync: bodyMassHealthSync,
                            equipment: equipment)
                            .environment(keyboard)
                            .environmentObject(settings)
                    }
                } else if RoadwardenProofConfiguration.isRequested {
                    RoadwardenProof { rootScreen }
                } else if EquipmentArtProof.isRequested {
                    EquipmentArtProof()
                } else if EquipmentDiscoveryProof.isRequested {
                    PhoneEquipmentDiscoveryProof()
                } else if LootCasketReviewScreen.isRequested {
                    LootCasketReviewScreen()
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-lift-history-review") {
                    NavigationStack {
                        PhoneLiftRecordScreen(
                            record: LiftHistoryReviewSamples.record, skill: .biceps,
                            reviewHistory: LiftHistoryReviewSamples.history
                        )
                    }
                    .environmentObject(settings)
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-new-best-candidate-proof") {
                    PhoneNewBestCandidateProofScreen()
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-avatar-proof") {
                    AvatarRuntimeProofScreen()
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-demo-forge") {
                    PhoneForgeProof()
                } else if ProcessInfo.processInfo.arguments.contains(MedalClimbReview.argument) {
                    MedalClimbReview()
                } else if ProcessInfo.processInfo.arguments.contains(TravellerSheetReview.argument) {
                    TravellerSheetReview()
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-mindful-detail-proof") {
                    PhoneMindfulDetailProofScreen(settings: settings)
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-demo-set-ledger"
                ) {
                    PhoneSkillSetLedgerDemoScreen(settings: settings)
                        .environmentObject(settings)
                        .preferredColorScheme(.dark)
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-demo-item-log") {
                    PhoneItemLogDemoScreen()
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-demo-stall") {
                    PhoneShopDemoScreen()
                        .preferredColorScheme(.dark)
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-demo-drop-log"
                ) {
                    PhoneWorkoutDropDemoScreen()
                        .preferredColorScheme(.dark)
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-diaries-review"
                ) {
                    PhoneDiaryReviewScreen()
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-demo-activity-receipts"
                ) || TrainFixture.board?.log != nil {
                    // Stage 5, Task 3: the real app shell, opened on the
                    // Adventure Log, with the workout list, detail and
                    // "Same activity?" answer all served by the fixture
                    // instead of a network read — for manual review and
                    // `IronroadJourneyTests`.
                    let fixture = activityReceiptFixture
                    PhoneRootScreen(
                        viewModel: viewModel, settings: settings, energyStore: energyStore,
                        notifications: notifications, lampSpends: lampSpends, liveWorkout: liveWorkout,
                        // `--ironroad-ui-smoke`'s own `runsLiveRefreshes`
                        // would leave `workoutCoordinator` never `setActive`,
                        // so the Adventure Log would never read even this
                        // fixture. Every read this unlocks is answered by the
                        // fixture below, never a real network call.
                        runsLiveRefreshes: true,
                        workoutCoordinator: PhoneWorkoutRefreshCoordinator(
                            settings: settings, inbox: notifications.inbox, skills: viewModel,
                            history: PhoneAdventureLogViewModel(
                                settings: settings,
                                request: { _, _ in await fixture.workoutList }
                            )
                        ),
                        // No initial destination: `select(_:)` toggles a
                        // destination closed when it is tapped while already
                        // open, so the test's own first tap on Adventure Log
                        // must be the one that opens it.
                        cardioStore: cardioStore, prayerStore: prayerStore,
                        activityDetailRequest: { _, _, id in try await fixture.detail(for: id) },
                        activityAnswerRequest: { _, _, _, recordID, answer in
                            await fixture.answer(recordID: recordID, answer: answer)
                        }
                    )
                    .environmentObject(settings)
                    .preferredColorScheme(.dark)
                } else if ProcessInfo.processInfo.arguments.contains(LevelsLostReviewScreen.argument) {
                    LevelsLostReviewScreen().preferredColorScheme(.dark)
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-diary-celebration-review"
                ) {
                    PhoneDiaryCelebrationReviewScreen()
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-sealed-reward-review"
                ) {
                    PhoneSealedRewardReviewScreen()
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-diaries-review-lifts"
                ) {
                    // The Log tab's Lifts list and a lift's record page,
                    // seeded from the same fixed review book
                    // `--ironroad-diaries-review` uses, so a screenshot can
                    // show the diary mark and "Counts towards" with no
                    // simulator interaction (it-diaries-polish task 3).
                    if let entry = ApprovedLiftArtworkProof.selected {
                        ApprovedLiftArtworkProofScreen(entry: entry)
                    } else {
                        PhoneLogLiftsReviewScreen()
                    }
                } else if ProcessInfo.processInfo.arguments.contains("--ironroad-visitor-qualification") {
                    PhoneVisitorQualificationScreen(settings: settings, cardio: cardioStore) { events in
                        let book = DiarySamples.review(now: Date())
                        let overlap = ProcessInfo.processInfo.environment["IRONROAD_VISITOR_QUALIFICATION"] == "diary-overlap"
                        let clearedNotices = overlap ? Array(book.notices.dropFirst()) : book.notices
                        PhoneRootScreen(viewModel: viewModel, settings: settings, energyStore: energyStore,
                            notifications: notifications, lampSpends: lampSpends, liveWorkout: liveWorkout, runsLiveRefreshes: true, initialDestination: .quests,
                            cardioStore: cardioStore, prayerStore: prayerStore, bodyMassHealthSync: bodyMassHealthSync,
                            diaries: PhoneDiaryStore(settings: settings,
                                initialBook: book.removingNotices(Set(clearedNotices.map(\.taskID)))),
                            randomEvents: events)
                    }
                    .environmentObject(settings)
                    .preferredColorScheme(.dark)
                } else if ProcessInfo.processInfo.arguments.contains(
                    "--ironroad-diaries-review-shell"
                ) {
                    // The real app shell (top/bottom navigation intact),
                    // opened straight on Notice Board, with the diaries
                    // store seeded from the fixed review book instead of a
                    // fetch — for a screenshot that needs the whole chrome
                    // around the Board | Achievements switch, not just the
                    // isolated screen `--ironroad-diaries-review` shows.
                    PhoneRootScreen(
                        viewModel: viewModel, settings: settings, energyStore: energyStore,
                        notifications: notifications, lampSpends: lampSpends, liveWorkout: liveWorkout, runsLiveRefreshes: runsLiveRefreshes,
                        initialDestination: .quests, cardioStore: cardioStore, prayerStore: prayerStore,
                        bodyMassHealthSync: bodyMassHealthSync,
                        diaries: PhoneDiaryStore(settings: settings, initialBook: DiarySamples.review(now: Date()))
                    )
                    .environmentObject(settings)
                    .preferredColorScheme(.dark)
                } else {
                    rootScreen
                }
            #else
                rootScreen
            #endif
        }
        .commands { ShellCommands(keyboard: keyboard) }
    }

    private var rootScreen: some View {
        PhoneRootScreen(viewModel: viewModel, settings: settings, energyStore: energyStore,
            notifications: notifications, lampSpends: lampSpends, liveWorkout: liveWorkout, runsLiveRefreshes: runsLiveRefreshes,
            cardioStore: cardioStore, prayerStore: prayerStore, bodyMassHealthSync: bodyMassHealthSync,
            pauseStore: pauseReviewStore)
            .environment(keyboard)
            .environmentObject(settings)
            .environment(\.watchGrantKeeper, watchGrantKeeper)
            .environment(\.lockScreenPanel, lockScreenPanel)
            .environment(\.watchBeside, watchBeside)
            .modifier(PhoneSignInUpkeep(settings: settings, isOn: runsLiveRefreshes))
            .modifier(RunUpkeep(run: liveRun, settings: settings))
            .modifier(NearbyHeartUpkeep(heart: nearbyHeart, settings: settings))
            .modifier(WorldRunCover())
            .preferredColorScheme(.dark)
            #if DEBUG
            .task(id: settings.configurationVersion) {
                guard !runsLiveRefreshes,
                      ProcessInfo.processInfo.arguments.contains("--ironroad-demo-connection-backlog"),
                      settings.configuration != nil else { return }
                // Only this isolated review fixture refreshes the real inbox;
                // the normal smoke profile continues to disable live services.
                notifications.inbox.connectionDidChange(.current(settings))
                await notifications.inbox.refresh(evaluateLaunchRule: true)
            }
            .task {
                guard !runsLiveRefreshes, !workoutXPPreviewDelivered,
                      ProcessInfo.processInfo.arguments.contains("--ironroad-demo-workout-xp") else { return }
                await notifications.inbox.refresh(evaluateLaunchRule: true)
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                guard !Task.isCancelled, UIApplication.shared.applicationState == .active,
                      !workoutXPPreviewDelivered else { return }
                workoutXPPreviewDelivered = true
                await notifications.inbox.handle(userInfo: ["route": "workout_outcome",
                    "schema_version": 1, "event_id": WorkoutXPRootPreview.eventID], origin: .foreground)
            }
            #endif
    }

    private var pauseReviewStore: (() -> PhoneDecayPauseStore)? {
        #if DEBUG
        if PhonePauseCurtainShellProof.isRequested {
            return { PhonePauseCurtainShellProof.makeStore(settings: settings) }
        }
        #endif
        return nil
    }

}

#if DEBUG
/// Twenty fictional historical outcomes, served only by the explicitly isolated
/// connection review mode. No transport in this mode reaches a network or sends
/// a receipt, notification registration or preference mutation.
private enum ConnectionBacklogPreview {
    static func response() throws -> Data {
        let outcomes = try (1...20).map { index in
            try WorkoutOutcomePayload(
                id: "evt_" + String(format: "%032llx", Int64(index)), source: .hevy,
                sourceWorkoutID: "fixture-workout-\(index)", workoutID: "fixture-workout-\(index)",
                workoutTitle: "Training \(index)",
                occurredAt: Date(timeIntervalSince1970: 100 + Double(index)),
                finalizedAt: Date(timeIntervalSince1970: 200 + Double(index)),
                energyXP: .init(status: .applied, tier: .freshLegs,
                    multiplierNumerator: 11, multiplierDenominator: 10),
                totalXP: 374.10689745911264, totalLevelBefore: 15, totalLevelAfter: 18,
                skillAwards: [.init(skill: .chest, xpAwarded: 374.10689745911264,
                    totalXPBefore: 0, totalXPAfter: 374.10689745911264,
                    levelBefore: 1, levelAfter: 4)], reward: nil,
                presentation: .init(contentVersion: 1, category: .levelUp,
                    categoryIdentifier: .levelUp, title: "3 levels gained!",
                    body: "Chest 1 → 4 · +374 XP.", iconToken: .skill(.chest),
                    actionIdentifier: .viewLevels, actionTitle: "View levels", route: .workoutOutcome),
                seenAt: nil
            ).validated()
        }
        struct Page: Encodable {
            let schemaVersion = 1
            let outcomes: [WorkoutOutcomePayload]
            let unseenCount: Int
            let hasMore = false
        }
        return try APIJSONCoding.encode(Page(outcomes: outcomes, unseenCount: outcomes.count))
    }
}
#endif

#if DEBUG
/// Isolated input to the real root/inbox; every transport request stays in-process.
private enum WorkoutXPRootPreview {
    static let eventID = "evt_00000000000000000000000000000099"
    static var client: WorkoutOutcomeClient {
        WorkoutOutcomeClient(baseURL: URL(string: "https://xp-root-preview.invalid")!,
            readKey: "isolated-xp-read", notificationWriteKey: "isolated-xp-receipt",
            transport: .init(send: { request in
                let path = request.url!.path
                let data: Data
                if request.httpMethod == "GET", path == "/outcomes" {
                    data = Data(#"{"schemaVersion":1,"outcomes":[],"unseenCount":0,"hasMore":false}"#.utf8)
                } else if (request.httpMethod == "GET" && path == "/outcomes/" + eventID)
                    || (request.httpMethod == "POST" && path == "/outcomes/" + eventID + "/seen") {
                    data = try APIJSONCoding.encode(outcome(seen: request.httpMethod == "POST"))
                } else { throw WorkoutOutcomeClientError.notFound }
                return (data, HTTPURLResponse(url: request.url!, statusCode: 200,
                    httpVersion: nil, headerFields: nil)!)
            }))
    }
    static func outcome(seen: Bool) throws -> WorkoutOutcomePayload {
        let award = WorkoutOutcomeSkillAward(skill: .chest, xpAwarded: 1.75,
            totalXPBefore: 0, totalXPAfter: 1.75, levelBefore: 1, levelAfter: 1)
        let facts = WorkoutOutcomePresentationFacts(workoutTitle: "Root tap proof", totalXP: 1.75,
            skillAwards: [award], reward: nil)
        let presentation = try WorkoutOutcomePresenter.make(facts: facts,
            preferences: .defaults, content: EnglishWorkoutOutcomeContentV1()).presentation
        return try WorkoutOutcomePayload(id: eventID, source: .hevy,
            sourceWorkoutID: "root-tap-proof", workoutID: "root-tap-proof", workoutTitle: "Root tap proof",
            occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: Date(timeIntervalSince1970: 109),
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: 1.75, totalLevelBefore: Skill.allCases.count, totalLevelAfter: Skill.allCases.count,
            skillAwards: [award], reward: nil, presentation: presentation,
            seenAt: seen ? Date(timeIntervalSince1970: 110) : nil).validated()
    }
}
#endif
